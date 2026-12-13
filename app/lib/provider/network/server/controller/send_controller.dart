import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common/api_route_builder.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/receive_request_response_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:common/util/stream.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/model/state/send/web/web_send_file.dart';
import 'package:localsend_app/model/state/send/web/web_send_session.dart';
import 'package:localsend_app/model/state/send/web/web_send_state.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/controller/common.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
const quickShareExpiry = Duration(minutes: 10);

/// Handles all requests for sending files.
class SendController {
  final ServerUtils server;

  SendController(this.server);

  SimpleServer? _httpShareServer;
  int? httpSharePort;

  String _routeAlias = '';
  String _routeFingerprint = '';

  WebSendState? get _webSendState => server.getState().webSendState;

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

  void clearWebSend() {
    _stopHttpShareServer();
    server.setState(
      (oldState) => oldState?.copyWith(webSendState: null),
    );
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
    if (state == null || !state.https || _httpShareServer != null) {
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
          getHttpSharePort: () => httpSharePort,
        ).installRoutes(
          router: router,
          alias: _routeAlias,
          scope: ShortCodeScope.sendOnly,
        );

        final httpServer = await HttpServer.bind('0.0.0.0', port);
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
          return await request.respondAsset(403, Assets.web.error403);
        }

        if (!_isWebShareActive()) {
          return await request.respondAsset(403, Assets.web.error403);
        }

        return await request.respondAsset(200, Assets.web.index);
      });
    }

    router.get('/main.js', (HttpRequest request) async {
      if (_webSendState == null) {
        return await request.respondAsset(403, Assets.web.error403);
      }

      if (!_isWebShareActive()) {
        return await request.respondAsset(403, Assets.web.error403);
      }

      return await request.respondAsset(200, Assets.web.main, 'text/javascript; charset=utf-8');
    });

    router.get('/i18n.json', (HttpRequest request) async {
      final webSendState = _webSendState;
      if (webSendState == null) {
        return await request.respondJson(403, message: 'Web send not initialized.');
      }

      if (!_isWebShareActive()) {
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
          'usesStatus': maxUses == null
              ? t.web.usesStatusUnlimited
              : t.web.usesStatusLimited(remaining: remainingUses ?? 0, total: maxUses),
        },
      );
    });

    router.post(ApiRoute.prepareDownload.v2, (HttpRequest request) async {
      final state = server.getState();
      if (state.webSendState == null) {
        return request.respondJson(403, message: 'Web send not initialized.');
      }

      final requestSessionId = request.uri.queryParameters['sessionId'];
      if (requestSessionId != null) {
        // Check if the user already has permission
        final session = server.getState().webSendState?.sessions[requestSessionId];
        if (session != null && session.responseHandler == null && session.ip == request.ip) {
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
                for (final entry in state.webSendState!.files.entries) entry.key: entry.value.file,
              },
            ).toJson(),
          );
        }
      }

      if (!_isWebShareActive() || !_isShareTokenValid(request.uri.queryParameters['token'])) {
        return request.respondJson(403, message: 'Web send expired or invalid.');
      }

      final pinCorrect = await checkPin(
        server: server,
        pin: state.webSendState!.pin,
        pinAttempts: state.webSendState!.pinAttempts,
        request: request,
      );
      if (!pinCorrect) {
        return;
      }

      final streamController = StreamController<bool>();
      final sessionId = request.ip;
      server.setState(
        (oldState) => oldState!.copyWith(
          webSendState: oldState.webSendState!.copyWith(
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

      final accepted = state.webSendState?.autoAccept == true || await streamController.stream.first;
      if (!accepted) {
        // user rejected the file transfer
        server.setState(
          (oldState) => oldState!.copyWith(
            webSendState: oldState.webSendState!.copyWith(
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
        (oldState) => oldState!.copyWith(
          webSendState: oldState.webSendState!.updateSession(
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
            for (final entry in state.webSendState!.files.entries) entry.key: entry.value.file,
          },
        ).toJson(),
      );
    });

    router.get(ApiRoute.download.v2, (HttpRequest request) async {
      final sessionId = request.uri.queryParameters['sessionId'];
      if (sessionId == null) {
        return await request.respondJson(400, message: 'Missing sessionId.');
      }

      final session = server.getState().webSendState?.sessions[sessionId];
      if (session == null || session.responseHandler != null || session.ip != request.ip) {
        return await request.respondJson(403, message: 'Invalid sessionId.');
      }

      final fileId = request.uri.queryParameters['fileId'];
      if (fileId == null) {
        return await request.respondJson(400, message: 'Missing fileId.');
      }

      final file = server.getState().webSendState?.files[fileId];
      if (file == null) {
        return await request.respondJson(403, message: 'Invalid fileId.');
      }

      final fileName = file.file.fileName.replaceAll('/', '-'); // File name may be inside directories

      request.response
        ..statusCode = 200
        ..headers.set('content-type', 'application/octet-stream')
        ..headers.set('content-disposition', 'attachment; filename="${Uri.encodeComponent(fileName)}"');

      final isInlineContent = file.bytes != null; // text message, clipboard content
      if (isInlineContent) {
        request.response.headers.set('content-length', '${file.bytes!.length}');
        request.response.add(file.bytes!);
        await request.response.close();
        unawaited(_recordSendHistory(file: file, session: session));
      } else {
        final path = file.path!;
        final isContentUri = path.startsWith('content://');

        // Read file size at download time, since the file could have changed since it was selected (#2359, #2043)
        final fileSize = isContentUri ? await UriContent().getContentLength(Uri.parse(path)) : await File(path).length();
        request.response.headers.set('content-length', '$fileSize');

        if (isContentUri) {
          final (streamController, subscription) = UriContent().getContentStream(Uri.parse(path)).digested();
          try {
            await request.response.addStream(streamController.stream);
          } finally {
            await request.response.close();
            await subscription.cancel();
          }
        } else {
          await request.response.addStream(_openLargeChunkFileStream(path));
          await request.response.close();
        }
        unawaited(_recordSendHistory(file: file, session: session));
      }
    });
  }

  Stream<List<int>> _openLargeChunkFileStream(String path) async* {
    const chunkSize = 1024 * 1024; // 1 MiB
    final raf = await File(path).open(mode: FileMode.read);
    try {
      while (true) {
        final chunk = await raf.read(chunkSize);
        if (chunk.isEmpty) {
          break;
        }
        yield chunk;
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
    final controller = server.getState().webSendState?.sessions[sessionId]?.responseHandler;
    if (controller == null) {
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
