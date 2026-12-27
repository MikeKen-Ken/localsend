import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:common/api_route_builder.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/receive_request_response_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:common/util/stream.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/state/send/web/web_send_file.dart';
import 'package:localsend_app/model/state/send/web/web_send_session.dart';
import 'package:localsend_app/model/state/send/web/web_send_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/controller/common.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/http_range_helper.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/util/streaming_zip_writer.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
const quickShareExpiry = Duration(minutes: 10);
const webShareDownloadZipRoute = '/api/localsend/v2/download-zip';

/// Enforces Q9=A: external public IP clients (e.g. public IPv6) cannot access
/// unprotected classic Web Send shares that have neither shareToken nor PIN.
bool isPublicClassicShareBlocked(WebSendState? webSendState, HttpRequest request) {
  if (webSendState == null) {
    return false;
  }
  return webSendState.shareToken == null && webSendState.pin == null && request.isExternalPublicClient;
}

/// Handles all requests for sending files.
class SendController {
  final ServerUtils server;
  final Future<String> Function(String assetPath)? _loadAsset;
  final Set<String> _countedRangeDownloads = {};

  SendController(
    this.server, {
    Future<String> Function(String assetPath)? loadAsset,
  }) : _loadAsset = loadAsset;

  Future<void> _respondAsset(
    HttpRequest request,
    int statusCode,
    String assetPath, [
    String contentType = 'text/html; charset=utf-8',
  ]) async {
    final loader = _loadAsset ?? rootBundle.loadString;
    final body = await loader(assetPath);
    final parsedType = ContentType.parse(contentType);
    if (parsedType.mimeType == 'text/html') {
      await respondHtmlWithSecurityHeaders(request, statusCode, body, noStore: true);
      return;
    }
    request.response
      ..statusCode = statusCode
      ..headers.contentType = parsedType
      ..headers.set('cache-control', 'no-store')
      ..write(body);
    await request.response.close();
  }

  SimpleServer? _httpShareServer;
  int? httpSharePort;
  Timer? _quickShareExpiryTimer;

  String _routeAlias = '';
  String _routeFingerprint = '';

  WebSendState? get _webSendState => server.getStateOrNull()?.webSendState;

  bool _isWebShareActive() {
    final state = _webSendState;
    if (state == null) {
      return false;
    }

    return !state.isInvalid;
  }

  bool _isShareTokenValid(String? token) {
    final state = _webSendState;
    if (state == null) {
      return false;
    }

    if (state.shareToken != null && state.shareToken != token) {
      return false;
    }

    return true;
  }

  void _incrementUseCount() {
    final state = _webSendState;
    if (state == null || state.maxUses == null || state.isUsesExhausted) {
      return;
    }

    server.setState(
      (oldState) => oldState!.copyWith(
        webSendState: oldState.webSendState!.copyWith(useCount: state.useCount + 1),
      ),
    );
  }

  Future<void> _recordSendHistory({
    required WebSendFile file,
    required WebSendSession session,
  }) async {
    final peerLabel = session.deviceInfo.isNotEmpty ? session.deviceInfo : session.ip;
    await server.ref.redux(receiveHistoryProvider).dispatchAsync(
      AddHistoryEntryAction(
        entryId: _uuid.v4(),
        fileName: file.file.fileName,
        fileType: file.file.fileType,
        path: file.path,
        savedToGallery: false,
        isMessage: file.file.fileType == FileType.text,
        fileSize: file.file.size,
        senderAlias: peerLabel,
        senderDeviceType: DeviceType.web,
        isOutgoing: true,
        timestamp: DateTime.now().toUtc(),
      ),
    );
  }

  Future<bool> _verifySendPinAtomically(HttpRequest request) {
    return checkPinWithAtomicUpdate(
      pin: _webSendState?.pin,
      readPinAttempts: () => _webSendState?.pinAttempts ?? const {},
      updatePinAttempts: (updater) {
        server.setState(
          (oldState) => oldState?.copyWith(
            webSendState: oldState.webSendState?.copyWith(
              pinAttempts: updater(oldState.webSendState!.pinAttempts),
            ),
          ),
        );
      },
      request: request,
    );
  }

  void _scheduleQuickShareExpiryCleanup(String shareToken, Duration delay) {
    _quickShareExpiryTimer?.cancel();
    _quickShareExpiryTimer = Timer(delay, () {
      _quickShareExpiryTimer = null;
      final current = _webSendState;
      if (current == null || current.shareToken != shareToken) {
        return;
      }
      final hasActiveSessions = current.sessions.values.any((session) => session.responseHandler == null);
      if (hasActiveSessions) {
        _scheduleQuickShareExpiryCleanup(shareToken, const Duration(seconds: 5));
        return;
      }
      unawaited(clearWebSend());
    });
  }

  Future<void> clearWebSend() async {
    _quickShareExpiryTimer?.cancel();
    _quickShareExpiryTimer = null;
    final current = _webSendState;
    server.setState(
      (oldState) => oldState?.copyWith(webSendState: null),
    );
    if (current != null) {
      for (final session in current.sessions.values) {
        final controller = session.responseHandler;
        if (controller != null && !controller.isClosed) {
          controller.add(false);
          await controller.close();
        }
      }
    }
    _countedRangeDownloads.clear();
    await _stopHttpShareServer();
  }

  Future<void> _stopHttpShareServer() async {
    final httpServer = _httpShareServer;
    _httpShareServer = null;
    httpSharePort = null;
    if (httpServer != null) {
      await httpServer.close();
    }
  }

  Future<void> _startHttpShareServer() async {
    final state = server.getStateOrNull();
    if (state == null || !state.https || state.dualProtocolEnabled || _httpShareServer != null) {
      return;
    }

    for (var offset = 1; offset <= 10; offset++) {
      final port = state.port + offset;
      if (port > 65535) {
        break;
      }

      try {
        final router = SimpleServerRouteBuilder();
        installRoutes(
          router: router,
          alias: _routeAlias,
          fingerprint: _routeFingerprint,
          installRootRoute: false,
        );
        _installAvatarRoute(router);
        ShortCodeController(
          server,
          loadAsset: _loadAsset,
          getHttpSharePort: () => httpSharePort,
        ).installRoutes(
          router: router,
          alias: _routeAlias,
          scope: ShortCodeScope.sendOnly,
        );

        final httpServer = await bindDualStackHttpServer(port: port);
        _httpShareServer = SimpleServer.start(server: httpServer, routes: router);
        httpSharePort = port;
        return;
      } on SocketException {
        continue;
      }
    }
  }

  void _installAvatarRoute(SimpleServerRouteBuilder router) {
    for (final route in [ApiRoute.avatar.v1, ApiRoute.avatar.v2]) {
      router.get(route, (HttpRequest request) async {
        final bytes = await AvatarService.readLocalAvatarBytes();
        if (bytes == null) {
          return request.respondJson(404, message: 'Avatar not found');
        }

        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('image', 'png')
          ..add(bytes);
        await request.response.close();
      });
    }
  }

  /// Installs all routes for receiving files.
  void installRoutes({
    required SimpleServerRouteBuilder router,
    required String alias,
    required String fingerprint,
    bool installRootRoute = true,
  }) {
    _routeAlias = alias;
    _routeFingerprint = fingerprint;

    if (installRootRoute) {
      router.get('/', (HttpRequest request) async {
        if (_webSendState == null) {
          return await _respondAsset(request, 403, Assets.web.error403);
        }

        if (!_isWebShareActive() || isPublicClassicShareBlocked(_webSendState, request)) {
          return await _respondAsset(request, 403, Assets.web.error403);
        }

        return await _respondAsset(request, 200, Assets.web.index);
      });
    }

    router.get('/main.js', (HttpRequest request) async {
      final webSendState = _webSendState;
      if (webSendState == null) {
        return await _respondAsset(request, 403, Assets.web.error403);
      }

      if (!_isWebShareActive() ||
          !_isShareTokenValid(request.uri.queryParameters['token']) ||
          isPublicClassicShareBlocked(webSendState, request)) {
        return await _respondAsset(request, 403, Assets.web.error403);
      }

      return await _respondAsset(request, 200, Assets.web.main, 'text/javascript; charset=utf-8');
    });

    router.get('/i18n.json', (HttpRequest request) async {
      final webSendState = _webSendState;
      if (webSendState == null) {
        return await request.respondJson(403, message: 'Web send not initialized.');
      }

      if (!_isWebShareActive() ||
          !_isShareTokenValid(request.uri.queryParameters['token']) ||
          isPublicClassicShareBlocked(webSendState, request)) {
        return await request.respondJson(403, message: 'Web send expired or invalid.');
      }

      final maxUses = webSendState.maxUses;
      final remainingUses = webSendState.remainingUses;

      return await request.respondJson(
        200,
        body: {
          'waiting': t.web.waiting,
          'enterPin': t.web.enterPin,
          'invalidPin': t.web.invalidPin,
          'tooManyAttempts': t.web.tooManyAttempts,
          'rejected': t.web.rejected,
          'files': t.web.files,
          'fileName': t.web.fileName,
          'size': t.web.size,
          'senderAlias': _routeAlias,
          'avatarUrl': resolveAvatarUrlForRequest(server, request),
          'remainingUses': remainingUses,
          'maxUses': maxUses,
          'downloadAllZip': t.web.downloadAllZip,
          'usesStatus': maxUses == null
              ? t.web.usesStatusUnlimited
              : t.web.usesStatusLimited(remaining: remainingUses ?? 0, total: maxUses),
        },
      );
    });

    router.post(ApiRoute.prepareDownload.v2, (HttpRequest request) async {
      final state = server.getStateOrNull();
      final webSendState = state?.webSendState;
      if (webSendState == null) {
        return request.respondJson(403, message: 'Web send not initialized.');
      }

      if (!_isWebShareActive() ||
          !_isShareTokenValid(request.uri.queryParameters['token']) ||
          isPublicClassicShareBlocked(webSendState, request)) {
        return request.respondJson(403, message: 'Web send expired, invalid, or requires token/PIN for public access.');
      }

      final pinCorrect = await _verifySendPinAtomically(request);
      if (!pinCorrect) {
        return;
      }

      final requestSessionId = request.uri.queryParameters['sessionId'];
      if (requestSessionId != null) {
        // Check if the user already has permission
        final latestWebSend = server.getStateOrNull()?.webSendState;
        final session = latestWebSend?.sessions[requestSessionId];
        if (latestWebSend != null && session != null && session.responseHandler == null && session.ip == request.ip) {
          final deviceInfo = server.ref.read(deviceInfoProvider);
          final avatarUrl = resolveAvatarUrlForRequest(server, request);
          return await request.respondJson(
            200,
            body: ReceiveRequestResponseDto(
              info: InfoDto(
                alias: alias,
                version: protocolVersion,
                deviceModel: deviceInfo.deviceModel,
                avatarUrl: avatarUrl,
                deviceType: deviceInfo.deviceType,
                fingerprint: fingerprint,
                download: true,
              ),
              sessionId: session.sessionId,
              files: {
                for (final entry in latestWebSend.files.entries) entry.key: entry.value.file,
              },
            ).toJson(),
          );
        }
      }

      final streamController = StreamController<bool>();
      final sessionId = _uuid.v4();
      server.setState(
        (oldState) => oldState?.copyWith(
          webSendState: oldState.webSendState?.copyWith(
            sessions: {
              ...oldState.webSendState!.sessions,
              sessionId: WebSendSession(
                sessionId: sessionId,
                responseHandler: streamController,
                ip: request.ip,
                deviceInfo: request.deviceInfo,
              ),
            },
          ),
        ),
      );

      final accepted = webSendState.autoAccept == true || await streamController.stream.first;
      if (server.getStateOrNull()?.webSendState == null) {
        return await request.respondJson(403, message: 'Web send closed.');
      }
      if (!accepted) {
        // user rejected the file transfer
        server.setState(
          (oldState) => oldState?.copyWith(
            webSendState: oldState.webSendState?.copyWith(
              sessions: {
                for (final entry in oldState.webSendState!.sessions.entries)
                  if (entry.key != sessionId) entry.key: entry.value, // remove session
              },
            ),
          ),
        );
        return await request.respondJson(403, message: 'File transfer rejected.');
      }

      server.setState(
        (oldState) => oldState?.copyWith(
          webSendState: oldState.webSendState?.updateSession(
            sessionId: sessionId,
            update: (oldSession) {
              return oldSession.copyWith(
                responseHandler: null, // this indicates that the session is active
              );
            },
          ),
        ),
      );
      _incrementUseCount();
      final deviceInfo = server.ref.read(deviceInfoProvider);
      final avatarUrl = resolveAvatarUrlForRequest(server, request);
      return await request.respondJson(
        200,
        body: ReceiveRequestResponseDto(
          info: InfoDto(
            alias: alias,
            version: protocolVersion,
            deviceModel: deviceInfo.deviceModel,
            avatarUrl: avatarUrl,
            deviceType: deviceInfo.deviceType,
            fingerprint: fingerprint,
            download: true,
          ),
          sessionId: sessionId,
          files: {
            for (final entry in (server.getStateOrNull()?.webSendState ?? webSendState).files.entries)
              entry.key: entry.value.file,
          },
        ).toJson(),
      );
    });

    router.get(ApiRoute.download.v2, (HttpRequest request) async {
      await _handleDownload(request, headOnly: false);
    });

    router.head(ApiRoute.download.v2, (HttpRequest request) async {
      await _handleDownload(request, headOnly: true);
    });

    router.get(webShareDownloadZipRoute, (HttpRequest request) async {
      await _handleDownloadZip(request);
    });
  }

  void _incrementDownloadCounts(Iterable<String> fileIds) {
    server.setState((oldState) {
      final ws = oldState?.webSendState;
      if (oldState == null || ws == null) {
        return oldState;
      }
      final updated = Map<String, int>.from(ws.downloadCounts);
      for (final id in fileIds) {
        updated[id] = (updated[id] ?? 0) + 1;
      }
      return oldState.copyWith(
        webSendState: ws.copyWith(downloadCounts: updated),
      );
    });
  }

  Future<void> _handleDownloadZip(HttpRequest request) async {
    final sessionId = request.uri.queryParameters['sessionId'];
    if (sessionId == null) {
      return await request.respondJson(400, message: 'Missing sessionId.');
    }

    final webSend = server.getStateOrNull()?.webSendState;
    final session = webSend?.sessions[sessionId];
    if (webSend == null ||
        webSend.isExpired ||
        isPublicClassicShareBlocked(webSend, request) ||
        session == null ||
        session.responseHandler != null ||
        session.ip != request.ip) {
      return await request.respondJson(403, message: 'Invalid sessionId.');
    }

    if (webSend.files.isEmpty) {
      return await request.respondJson(400, message: 'No files available.');
    }

    final zipEntries = <StreamingZipEntry>[];
    final fileIds = <String>[];
    for (final entry in webSend.files.entries) {
      final f = entry.value;
      fileIds.add(entry.key);
      if (f.bytes != null) {
        zipEntries.add(
          StreamingZipEntry.bytes(
            archivePath: f.file.fileName,
            bytes: Uint8List.fromList(f.bytes!),
            lastModified: f.file.metadata?.lastModified,
          ),
        );
      } else if (f.path != null && f.path!.startsWith('content://')) {
        final uri = Uri.parse(f.path!);
        final size = await UriContent().getContentLength(uri);
        zipEntries.add(
          StreamingZipEntry.stream(
            archivePath: f.file.fileName,
            streamFactory: () => UriContent().getContentStream(uri),
            size: size,
            lastModified: f.file.metadata?.lastModified,
          ),
        );
      } else if (f.path != null) {
        final size = await File(f.path!).length();
        zipEntries.add(
          StreamingZipEntry.file(
            archivePath: f.file.fileName,
            filePath: f.path!,
            size: size,
            lastModified: f.file.metadata?.lastModified,
          ),
        );
      }
    }

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.set('content-type', 'application/zip')
      ..headers.set('content-disposition', 'attachment; filename="PulseDrop-Share.zip"');

    try {
      await request.response.addStream(streamZipArchive(zipEntries));
      _incrementDownloadCounts(fileIds);
      for (final id in fileIds) {
        final f = webSend.files[id];
        if (f != null) {
          unawaited(_recordSendHistory(file: f, session: session));
        }
      }
    } finally {
      await request.response.close();
    }
  }

  Future<void> _handleDownload(HttpRequest request, {required bool headOnly}) async {
    final sessionId = request.uri.queryParameters['sessionId'];
    if (sessionId == null) {
      return await request.respondJson(400, message: 'Missing sessionId.');
    }

    final webSend = server.getStateOrNull()?.webSendState;
    final session = webSend?.sessions[sessionId];
    if (webSend == null ||
        webSend.isExpired ||
        isPublicClassicShareBlocked(webSend, request) ||
        session == null ||
        session.responseHandler != null ||
        session.ip != request.ip) {
      return await request.respondJson(403, message: 'Invalid sessionId.');
    }

    final fileId = request.uri.queryParameters['fileId'];
    if (fileId == null) {
      return await request.respondJson(400, message: 'Missing fileId.');
    }

    final file = webSend.files[fileId];
    if (file == null) {
      return await request.respondJson(403, message: 'Invalid fileId.');
    }

    final fileName = file.file.fileName.replaceAll('/', '-'); // File name may be inside directories
    final isInlineContent = file.bytes != null; // text message, clipboard content

    if (!isInlineContent) {
      final path = file.path!;
      final isContentUri = path.startsWith('content://');
      if (isContentUri) {
        final fileSize = await UriContent().getContentLength(Uri.parse(path));
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.set('content-type', 'application/octet-stream')
          ..headers.set('content-disposition', 'attachment; filename="${Uri.encodeComponent(fileName)}"')
          ..headers.set(HttpHeaders.acceptRangesHeader, 'none');
        if (fileSize != null && fileSize >= 0) {
          request.response.headers.set('content-length', '$fileSize');
        }

        if (headOnly) {
          await request.response.close();
          return;
        }

        final (streamController, subscription) = UriContent().getContentStream(Uri.parse(path)).digested();
        try {
          await request.response.addStream(streamController.stream);
          _incrementDownloadCounts([fileId]);
          unawaited(_recordSendHistory(file: file, session: session));
        } finally {
          await request.response.close();
          await subscription.cancel();
          await streamController.close();
        }
        return;
      }
    }

    // Read file size at download time, since the file could have changed since it was selected (#2359, #2043)
    final fileSize = isInlineContent ? file.bytes!.length : await File(file.path!).length();
    final etag = 'W/"$fileId-$fileSize-${file.file.metadata?.lastModified?.millisecondsSinceEpoch ?? 0}"';
    final ifRangeHeaders = request.headers[HttpHeaders.ifRangeHeader];
    final ifRange = ifRangeHeaders != null && ifRangeHeaders.length == 1 ? ifRangeHeaders.first.trim() : null;
    final hasAmbiguousIfRange = ifRangeHeaders != null && ifRangeHeaders.length > 1;
    final ifRangeMatches = !hasAmbiguousIfRange &&
        (ifRange == null || ifRange.isEmpty || ifRange == etag || ifRange == etag.substring(2));
    final rangeHeaders = request.headers[HttpHeaders.rangeHeader];
    final singleRangeHeader = (ifRangeMatches && rangeHeaders != null && rangeHeaders.length == 1) ? rangeHeaders.first : null;
    final rangeResult = parseHttpRangeHeader(singleRangeHeader, fileSize);

    if (rangeResult.status == HttpRangeParseStatus.unsatisfiable) {
      request.response
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..headers.set(HttpHeaders.etagHeader, etag)
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$fileSize');
      await request.response.close();
      return;
    }

    final range = rangeResult.range;
    request.response
      ..statusCode = range != null ? HttpStatus.partialContent : HttpStatus.ok
      ..headers.set('content-type', 'application/octet-stream')
      ..headers.set('content-disposition', 'attachment; filename="${Uri.encodeComponent(fileName)}"')
      ..headers.set(HttpHeaders.etagHeader, etag)
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

    if (range != null) {
      request.response.headers
        ..set(HttpHeaders.contentRangeHeader, 'bytes ${range.start}-${range.end}/$fileSize')
        ..set('content-length', '${range.length}');
    } else {
      request.response.headers.set('content-length', '$fileSize');
    }

    if (headOnly) {
      await request.response.close();
      return;
    }

    try {
      if (isInlineContent) {
        final bytes = file.bytes!;
        final payload = range != null
            ? Uint8List.sublistView(Uint8List.fromList(bytes), range.start, range.end + 1)
            : bytes;
        request.response.add(payload);
      } else {
        await request.response.addStream(
          _openLargeChunkFileStream(
            file.path!,
            start: range?.start ?? 0,
            end: range?.end,
          ),
        );
      }
      final rangeKey = '$sessionId:$fileId';
      if (range == null || (range.start == 0 && _countedRangeDownloads.add(rangeKey))) {
        _incrementDownloadCounts([fileId]);
        unawaited(_recordSendHistory(file: file, session: session));
      }
    } finally {
      await request.response.close();
    }
  }

  Stream<List<int>> _openLargeChunkFileStream(String path, {int start = 0, int? end}) async* {
    const chunkSize = 1024 * 1024; // 1 MiB
    final raf = await File(path).open(mode: FileMode.read);
    try {
      if (start > 0) {
        await raf.setPosition(start);
      }

      var remaining = end != null ? (end - start + 1) : null;
      while (remaining == null || remaining > 0) {
        final toRead = remaining == null ? chunkSize : min(chunkSize, remaining);
        final chunk = await raf.read(toRead);
        if (chunk.isEmpty) {
          break;
        }
        yield chunk;
        if (remaining != null) {
          remaining -= chunk.length;
        }
      }
    } finally {
      await raf.close();
    }
  }

  Future<void> initializeWebSend({
    required List<CrossFile> files,
    int? maxUses,
    bool quickShare = false,
    Duration? expiry,
  }) async {
    _quickShareExpiryTimer?.cancel();
    _quickShareExpiryTimer = null;
    final shareToken = quickShare ? _uuid.v4() : null;
    final shortCode = quickShare ? generateShortCode() : null;
    final expiresAt = quickShare ? DateTime.now().add(expiry ?? quickShareExpiry) : null;

    final webSendState = WebSendState(
      sessions: {},
      files: Map.fromEntries(
        await Future.wait(
          files.map((file) async {
            final id = _uuid.v4();
            return MapEntry(
              id,
              WebSendFile(
                file: FileDto(
                  id: id,
                  fileName: file.name.normalizeRelativePath(),
                  size: file.size,
                  fileType: file.fileType,
                  hash: null,
                  preview: files.length == 1 && file.fileType == FileType.text && file.bytes != null
                      ? utf8.decode(file.bytes!) // send simple message by embedding it into the preview
                      : null,
                  metadata: file.lastModified != null || file.lastAccessed != null
                      ? FileMetadata(
                          lastModified: file.lastModified,
                          lastAccessed: file.lastAccessed,
                        )
                      : null,
                ),
                asset: file.asset,
                path: file.path,
                bytes: file.bytes,
              ),
            );
          }),
        ),
      ),
      autoAccept: quickShare ? true : server.ref.read(settingsProvider).shareViaLinkAutoAccept,
      pin: null,
      pinAttempts: {},
      maxUses: quickShare ? maxUses : null,
      shareToken: shareToken,
      shortCode: shortCode,
      shortCodeGuard: const ShortCodeGuardState(),
      expiresAt: expiresAt,
      useCount: 0,
    );

    server.setState(
      (oldState) => oldState?.copyWith(
        webSendState: webSendState,
      ),
    );

    if (quickShare) {
      await _startHttpShareServer();
      if (expiresAt != null && shareToken != null) {
        final delay = expiresAt.difference(DateTime.now());
        _scheduleQuickShareExpiryCleanup(shareToken, delay.isNegative ? Duration.zero : delay);
      }
    }
  }

  /// Rotates only the 6-digit short code and clears per-IP lockouts while
  /// keeping [shareToken] and ongoing download sessions intact.
  void regenerateWebSendShortCode() {
    final current = _webSendState;
    if (current == null || current.shareToken == null) {
      return;
    }

    server.setState(
      (oldState) => oldState?.copyWith(
        webSendState: current.copyWith(
          shortCode: generateShortCode(),
          shortCodeGuard: const ShortCodeGuardState(),
        ),
      ),
    );
  }

  void acceptRequest(String sessionId) {
    _respondRequest(sessionId, true);
  }

  void declineRequest(String sessionId) {
    _respondRequest(sessionId, false);
  }

  void _respondRequest(String sessionId, bool accepted) {
    final controller = server.getStateOrNull()?.webSendState?.sessions[sessionId]?.responseHandler;
    if (controller == null || controller.isClosed) {
      return;
    }

    controller.add(accepted);
    controller.close(); // ignore: discarded_futures
  }
}

extension on WebSendState {
  WebSendState updateSession({
    required String sessionId,
    required WebSendSession Function(WebSendSession oldSession) update,
  }) {
    return copyWith(
      sessions: {...sessions}
        ..update(
          sessionId,
          (session) => update(session),
        ),
    );
  }
}
