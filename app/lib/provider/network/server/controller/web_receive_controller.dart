import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common/model/device.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/state/server/web_receive_file.dart';
import 'package:localsend_app/model/state/server/web_receive_session.dart';
import 'package:localsend_app/model/state/server/web_receive_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/controller/common.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:logging/logging.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';
import 'package:window_manager/window_manager.dart';

const _uuid = Uuid();
final _logger = Logger('WebReceiveController');

const defaultWebReceiveExpiry = Duration(minutes: 10);
const defaultWebReceiveMaxUses = 1;
const maxWebReceiveFilesPerRequest = 200;
const maxWebReceiveMessageLength = 100000;
const webReceivePageRoute = '/web-receive';
const webReceiveScriptRoute = '/web-receive-app.js';
const webReceiveInfoRoute = '/api/localsend/v2/web-receive/info';
const webReceivePrepareUploadRoute = '/api/localsend/v2/web-receive/prepare-upload';
const webReceiveUploadRoute = '/api/localsend/v2/web-receive/upload';
const webReceiveUploadStatusRoute = '/api/localsend/v2/web-receive/upload-status';
const webReceiveUploadChunkRoute = '/api/localsend/v2/web-receive/upload-chunk';
const webReceiveUploadFinishRoute = '/api/localsend/v2/web-receive/upload-finish';
const webReceiveCancelRoute = '/api/localsend/v2/web-receive/cancel';

class _WebReceiveAbortedException implements Exception {
  final String reason;
  const _WebReceiveAbortedException(this.reason);

  @override
  String toString() => 'WebReceiveAborted: $reason';
}

/// Validates and normalizes an uploaded file name to a single safe file name.
/// Returns `null` when the input attempts path traversal or is empty/invalid.
String? sanitizeWebReceiveFileName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.contains('\x00')) {
    return null;
  }

  // Reject any path separators, drive letters, or parent directory segments.
  if (trimmed.startsWith('/') ||
      trimmed.startsWith('\\') ||
      trimmed.contains('/') ||
      trimmed.contains('\\') ||
      trimmed.contains('..') ||
      RegExp(r'^[A-Za-z]:').hasMatch(trimmed)) {
    return null;
  }

  if (trimmed == '.' || trimmed == '..') {
    return null;
  }

  return trimmed;
}

/// Handles browser-to-device uploads via a temporary, token-protected link.
class WebReceiveController {
  final ServerUtils server;
  final Future<String> Function(String assetPath)? _loadAsset;

  WebReceiveController(
    this.server, {
    Future<String> Function(String assetPath)? loadAsset,
  }) : _loadAsset = loadAsset;

  SimpleServer? _httpReceiveServer;
  int? httpReceivePort;

  final ChunkedUploadStore _chunkedStore = ChunkedUploadStore();

  String _routeAlias = '';
  String? _destinationDirectoryOverride;

  WebReceiveState? get _webReceiveState => server.getStateOrNull()?.webReceiveState;

  bool _isTokenValid(String? token) {
    final state = _webReceiveState;
    if (state == null || token == null || token.isEmpty) {
      return false;
    }
    return state.shareToken == token;
  }

  Future<void> _respondHtmlOrScript(
    HttpRequest request,
    int statusCode,
    String assetPath,
    String contentType,
  ) async {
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

  Future<void> _startHttpReceiveServer() async {
    final state = server.getStateOrNull();
    if (state == null || !state.https || state.dualProtocolEnabled || _httpReceiveServer != null) {
      return;
    }

    for (var offset = 1; offset <= 20; offset++) {
      final port = state.port + offset;
      if (port > 65535) {
        break;
      }

      try {
        final router = SimpleServerRouteBuilder();
        installRoutes(
          router: router,
          alias: _routeAlias,
        );
        _installAvatarRoute(router);
        ShortCodeController(
          server,
          loadAsset: _loadAsset,
          getHttpReceivePort: () => httpReceivePort,
        ).installRoutes(
          router: router,
          alias: _routeAlias,
          scope: ShortCodeScope.receiveOnly,
        );

        final httpServer = await bindDualStackHttpServer(port: port);
        _httpReceiveServer = SimpleServer.start(server: httpServer, routes: router);
        httpReceivePort = port;
        return;
      } on SocketException {
        continue;
      }
    }
  }

  Future<void> _stopHttpReceiveServer() async {
    final httpServer = _httpReceiveServer;
    _httpReceiveServer = null;
    httpReceivePort = null;
    if (httpServer != null) {
      await httpServer.close();
    }
  }

  void _installAvatarRoute(SimpleServerRouteBuilder router) {
    router.get('/api/localsend/v2/avatar', (HttpRequest request) async {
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

  void installRoutes({
    required SimpleServerRouteBuilder router,
    required String alias,
  }) {
    _routeAlias = alias;

    router.get(webReceivePageRoute, (HttpRequest request) async {
      final token = request.uri.queryParameters['token'];
      if (!_isTokenValid(token)) {
        return await _respondHtmlOrScript(request, 403, Assets.web.error403, 'text/html; charset=utf-8');
      }

      return await _respondHtmlOrScript(request, 200, Assets.web.receive, 'text/html; charset=utf-8');
    });

    router.get(webReceiveScriptRoute, (HttpRequest request) async {
      final token = request.uri.queryParameters['token'];
      if (!_isTokenValid(token)) {
        return await _respondHtmlOrScript(request, 403, Assets.web.error403, 'text/html; charset=utf-8');
      }

      return await _respondHtmlOrScript(request, 200, Assets.web.receiveApp, 'text/javascript; charset=utf-8');
    });

    router.get(webReceiveInfoRoute, (HttpRequest request) async {
      final token = request.uri.queryParameters['token'];
      if (!_isTokenValid(token)) {
        return await request.respondJson(403, body: {'message': 'Web receive is disabled or invalid.', 'reason': 'invalid'});
      }

      final state = _webReceiveState!;
      if (state.isExpired) {
        return await request.respondJson(403, body: {'message': 'This receive link has expired.', 'reason': 'expired'});
      }
      if (state.isUsesExhausted) {
        return await request.respondJson(403, body: {'message': 'Use limit reached.', 'reason': 'consumed'});
      }

      final maxUses = state.maxUses;
      final remainingUses = state.remainingUses;
      return await request.respondJson(
        200,
        body: {
          'receiverAlias': _routeAlias,
          'avatarUrl': resolveAvatarUrlForRequest(server, request),
          'requirePin': state.pin != null,
          'autoAccept': state.autoAccept,
          'remainingUses': remainingUses,
          'maxUses': maxUses,
          'expiresAtMs': state.expiresAt?.millisecondsSinceEpoch,
          'serverNowMs': DateTime.now().millisecondsSinceEpoch,
          'i18n': _buildWebUploadI18n(remainingUses: remainingUses, maxUses: maxUses),
        },
      );
    });

    router.postJson(webReceivePrepareUploadRoute, (HttpRequest request) async {
      await _handlePrepareUpload(request);
    });

    router.post(webReceiveUploadRoute, (HttpRequest request) async {
      await _handleUpload(request);
    });

    router.get(webReceiveUploadStatusRoute, (HttpRequest request) async {
      await _handleUploadStatus(request);
    });

    router.post(webReceiveUploadChunkRoute, (HttpRequest request) async {
      await _handleUploadChunk(request);
    });

    router.post(webReceiveUploadFinishRoute, (HttpRequest request) async {
      await _handleUploadFinish(request);
    });

    router.post(webReceiveCancelRoute, (HttpRequest request) async {
      await _handleCancel(request);
    });
  }

  Map<String, dynamic> _buildWebUploadI18n({
    required int? remainingUses,
    required int? maxUses,
  }) {
    final uploadT = t.webReceivePage.webUpload;
    return {
      'title': uploadT.title,
      'sendTo': uploadT.sendTo(alias: _routeAlias),
      'usesStatus': maxUses == null
          ? uploadT.usesStatusUnlimited
          : uploadT.usesStatusLimited(remaining: remainingUses ?? 0, total: maxUses),
      'expiresIn': uploadT.expiresIn(time: '{time}'),
      'noExpiry': uploadT.noExpiry,
      'senderNameLabel': uploadT.senderNameLabel,
      'senderNamePlaceholder': uploadT.senderNamePlaceholder,
      'pinLabel': uploadT.pinLabel,
      'pinPlaceholder': uploadT.pinPlaceholder,
      'dropHint': uploadT.dropHint,
      'selectFiles': uploadT.selectFiles,
      'selectedFiles': uploadT.selectedFiles,
      'clearAll': uploadT.clearAll,
      'sendFiles': uploadT.sendFiles,
      'sendMessageTitle': uploadT.sendMessageTitle,
      'messagePlaceholder': uploadT.messagePlaceholder,
      'sendMessage': uploadT.sendMessage,
      'waitingConfirmation': uploadT.waitingConfirmation,
      'uploading': uploadT.uploading,
      'cancel': uploadT.cancel,
      'uploadSuccess': uploadT.uploadSuccess,
      'messageSuccess': uploadT.messageSuccess,
      'rejected': uploadT.rejected,
      'invalidPin': uploadT.invalidPin,
      'tooManyAttempts': uploadT.tooManyAttempts,
      'expiredError': uploadT.expiredError,
      'consumedError': uploadT.consumedError,
      'invalidLinkError': uploadT.invalidLinkError,
      'canceled': uploadT.canceled,
      'uploadFailed': uploadT.uploadFailed,
      'noFilesSelected': uploadT.noFilesSelected,
      'emptyMessage': uploadT.emptyMessage,
      'queue': uploadT.queue,
      'sending': uploadT.sending,
      'finished': uploadT.finished,
      'failed': uploadT.failed,
    };
  }

  Future<void> _handlePrepareUpload(HttpRequest request) async {
    final token = request.uri.queryParameters['token'];
    if (!_isTokenValid(token)) {
      return await request.respondJson(403, body: {'message': 'Web receive is disabled or invalid.', 'reason': 'invalid'});
    }

    final initialState = _webReceiveState!;
    if (initialState.isExpired) {
      return await request.respondJson(403, body: {'message': 'This receive link has expired.', 'reason': 'expired'});
    }
    if (initialState.isUsesExhausted) {
      return await request.respondJson(403, body: {'message': 'Use limit reached.', 'reason': 'consumed'});
    }

    final pinCorrect = await checkPinWithAtomicUpdate(
      pin: initialState.pin,
      readPinAttempts: () => _webReceiveState?.pinAttempts ?? const {},
      updatePinAttempts: (updater) {
        _updateWebReceiveState((s) => s.copyWith(pinAttempts: updater(s.pinAttempts)));
      },
      request: request,
    );
    if (!pinCorrect) {
      return;
    }

    final Map<String, dynamic> body;
    final rawBody = await request.readStringBoundedOrRespond413(512 * 1024);
    if (rawBody == null) {
      return;
    }
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, dynamic>) {
        return await request.respondJson(400, message: 'Request body malformed.');
      }
      body = decoded;
    } catch (_) {
      return await request.respondJson(400, message: 'Request body malformed.');
    }

    final senderNameRaw = body['senderName'];
    final senderName = (senderNameRaw is String && senderNameRaw.trim().isNotEmpty) ? senderNameRaw.trim() : request.deviceInfo;

    final rawMessage = body['message'];
    final rawFiles = body['files'];

    final hasMessage = rawMessage is String && rawMessage.trim().isNotEmpty;
    final hasFiles = rawFiles is List && rawFiles.isNotEmpty;

    if (!hasMessage && !hasFiles) {
      return await request.respondJson(400, message: 'Request must contain files or message.');
    }
    if (hasMessage && hasFiles) {
      return await request.respondJson(400, message: 'Cannot send files and message in the same request.');
    }

    String? messageText;
    final parsedFiles = <String, WebReceiveFile>{};
    if (hasMessage) {
      if (rawMessage.length > maxWebReceiveMessageLength) {
        return await request.respondJson(400, message: 'Message too long.');
      }
      messageText = rawMessage;
    } else {
      if (rawFiles is! List || rawFiles.length > maxWebReceiveFilesPerRequest) {
        return await request.respondJson(400, message: 'Invalid files list.');
      }

      for (final item in rawFiles) {
        if (item is! Map) {
          return await request.respondJson(400, message: 'Invalid file entry.');
        }

        final rawId = item['id'];
        final rawFileName = item['fileName'];
        final rawSize = item['size'];
        if (rawFileName is! String || rawSize is! int || rawSize < 0) {
          return await request.respondJson(400, message: 'Invalid file metadata.');
        }

        final safeName = sanitizeWebReceiveFileName(rawFileName);
        if (safeName == null) {
          return await request.respondJson(400, message: 'Invalid file name.');
        }

        final fileId = (rawId is String && rawId.trim().isNotEmpty && !parsedFiles.containsKey(rawId.trim()))
            ? rawId.trim()
            : _uuid.v4();
        final fileType = safeName.guessFileType();
        parsedFiles[fileId] = WebReceiveFile(
          id: fileId,
          fileName: safeName,
          size: rawSize,
          fileType: fileType,
        );
      }
    }

    final settings = server.ref.read(settingsProvider);
    final destinationDir = _destinationDirectoryOverride ?? settings.destination ?? await getDefaultDestinationDirectory();
    final sessionId = _uuid.v4();
    final responseController = initialState.autoAccept ? null : StreamController<bool>();

    final session = WebReceiveSession(
      sessionId: sessionId,
      ip: request.ip,
      deviceInfo: senderName,
      message: messageText,
      files: parsedFiles,
      status: SessionStatus.waiting,
      responseHandler: responseController,
      createdAt: DateTime.now(),
      createdDirectories: {},
      destinationDirectory: destinationDir,
    );

    _updateWebReceiveState(
      (s) => s.copyWith(
        sessions: {
          ...s.sessions,
          sessionId: session,
        },
      ),
    );

    bool accepted;
    if (responseController == null) {
      accepted = true;
    } else {
      if (checkPlatformHasTray()) {
        try {
          if (await windowManager.isMinimized() || !(await windowManager.isVisible()) || !(await windowManager.isFocused())) {
            await showFromTray();
          }
        } catch (e) {
          _logger.fine('Tray attention skipped: $e');
        }
      }
      accepted = await responseController.stream.first;
    }

    final postDecisionState = _webReceiveState;
    if (postDecisionState == null || postDecisionState.shareToken != token) {
      return await request.respondJson(403, body: {'message': 'Web receive closed.', 'reason': 'invalid'});
    }

    if (!accepted) {
      _updateSession(
        sessionId,
        (old) => old.copyWith(
          status: old.status == SessionStatus.canceledBySender ? SessionStatus.canceledBySender : SessionStatus.declined,
          responseHandler: null,
        ),
      );
      return await request.respondJson(403, body: {'message': 'File transfer rejected.', 'reason': 'rejected'});
    }

    if (postDecisionState.isExpired) {
      _updateSession(
        sessionId,
        (old) => old.copyWith(status: SessionStatus.declined, responseHandler: null),
      );
      return await request.respondJson(403, body: {'message': 'This receive link has expired.', 'reason': 'expired'});
    }

    if (postDecisionState.isUsesExhausted) {
      _updateSession(
        sessionId,
        (old) => old.copyWith(status: SessionStatus.declined, responseHandler: null),
      );
      return await request.respondJson(403, body: {'message': 'Use limit reached.', 'reason': 'consumed'});
    }

    if (messageText != null) {
      _updateWebReceiveState(
        (s) => s.copyWith(
          useCount: s.useCount + 1,
          sessions: {
            ...s.sessions,
            sessionId: (s.sessions[sessionId] ?? session).copyWith(
              status: SessionStatus.finished,
              responseHandler: null,
            ),
          },
        ),
      );

      await server.ref
          .redux(receiveHistoryProvider)
          .dispatchAsync(
            AddHistoryEntryAction(
              entryId: sessionId,
              fileName: messageText,
              fileType: FileType.text,
              path: null,
              savedToGallery: false,
              isMessage: true,
              fileSize: utf8.encode(messageText).length,
              senderAlias: senderName,
              senderDeviceType: DeviceType.web,
              timestamp: DateTime.now().toUtc(),
            ),
          );

      final updatedState = _webReceiveState;
      return await request.respondJson(
        200,
        body: {
          'sessionId': sessionId,
          'messageAccepted': true,
          'files': <String, String>{},
          'remainingUses': updatedState?.remainingUses,
        },
      );
    }

    final fileTokens = <String, String>{};
    final updatedFiles = <String, WebReceiveFile>{};
    for (final entry in parsedFiles.entries) {
      final uploadToken = _uuid.v4();
      fileTokens[entry.key] = uploadToken;
      updatedFiles[entry.key] = entry.value.copyWith(uploadToken: uploadToken, status: FileStatus.queue);
    }

    _updateWebReceiveState(
      (s) => s.copyWith(
        useCount: s.useCount + 1,
        sessions: {
          ...s.sessions,
          sessionId: (s.sessions[sessionId] ?? session).copyWith(
            files: updatedFiles,
            status: SessionStatus.sending,
            responseHandler: null,
          ),
        },
      ),
    );

    if (checkPlatform([TargetPlatform.android, TargetPlatform.iOS])) {
      try {
        await Permission.storage.request();
      } catch (e) {
        _logger.warning('Could not request storage permission', e);
      }
    }

    final updatedState = _webReceiveState;
    return await request.respondJson(
      200,
      body: {
        'sessionId': sessionId,
        'files': fileTokens,
        'remainingUses': updatedState?.remainingUses,
      },
    );
  }

  Future<void> _handleUpload(HttpRequest request) async {
    final token = request.uri.queryParameters['token'];
    final sessionId = request.uri.queryParameters['sessionId'];
    final fileId = request.uri.queryParameters['fileId'];
    final fileToken = request.uri.queryParameters['fileToken'];

    if (token == null || sessionId == null || fileId == null || fileToken == null) {
      return await request.respondJson(400, message: 'Missing parameters.');
    }

    final state = _webReceiveState;
    if (state == null || state.shareToken != token) {
      return await request.respondJson(403, message: 'Web receive is disabled or invalid.');
    }
    if (state.isExpired) {
      return await request.respondJson(403, message: 'This receive link has expired.');
    }

    final session = state.sessions[sessionId];
    if (session == null || session.ip != request.ip) {
      return await request.respondJson(403, message: 'Invalid session.');
    }
    if (session.status != SessionStatus.sending && session.status != SessionStatus.finishedWithErrors) {
      return await request.respondJson(409, message: 'Session is not accepting uploads.');
    }

    final receivingFile = session.files[fileId];
    if (receivingFile == null || receivingFile.uploadToken != fileToken || receivingFile.status != FileStatus.queue) {
      return await request.respondJson(403, message: 'Invalid file token.');
    }

    if (receivingFile.size >= 0 && request.contentLength >= 0 && request.contentLength != receivingFile.size) {
      return await request.respondJson(400, message: 'Content-Length mismatch.');
    }

    _updateSessionFile(
      sessionId,
      fileId,
      (file) => file.copyWith(status: FileStatus.sending, savedBytes: 0, errorMessage: null),
    );

    final settings = server.ref.read(settingsProvider);
    final saveToGallery = checkPlatformWithGallery() && settings.saveToGallery;
    final shouldSaveToGallery = saveToGallery && (receivingFile.fileType == FileType.image || receivingFile.fileType == FileType.video);

    String? filePath;
    bool savedToGallery = false;
    String? computedSha256;
    try {
      final guardedStream = _guardUploadStream(
        source: request,
        expectedToken: token,
        sessionId: sessionId,
      );

      (savedToGallery, filePath) = await saveFile(
        destinationDirectory: session.destinationDirectory,
        fileName: receivingFile.fileName,
        saveToGallery: shouldSaveToGallery,
        isImage: receivingFile.fileType == FileType.image,
        stream: guardedStream,
        expectedSize: receivingFile.size >= 0 ? receivingFile.size : null,
        onSha256Computed: (digest) => computedSha256 = digest,
        onProgress: (savedBytes) {
          server.ref.notifier(progressProvider).setProgress(
                sessionId: 'web_receive_$sessionId',
                fileId: fileId,
                progress: receivingFile.size > 0 ? savedBytes / receivingFile.size : 1,
                fileSize: receivingFile.size >= 0 ? receivingFile.size : null,
              );
        },
        createdDirectories: session.createdDirectories,
        androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
      );

      _updateSessionFile(
        sessionId,
        fileId,
        (file) => file.copyWith(
          status: FileStatus.finished,
          savedBytes: receivingFile.size,
          path: filePath,
          savedToGallery: savedToGallery,
          errorMessage: null,
          sha256: computedSha256,
        ),
      );
      server.ref.notifier(progressProvider).setProgress(
            sessionId: 'web_receive_$sessionId',
            fileId: fileId,
            progress: 1,
            fileSize: receivingFile.size >= 0 ? receivingFile.size : null,
          );

      unawaited(
        server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: fileId,
                fileName: receivingFile.fileName,
                fileType: receivingFile.fileType,
                path: filePath,
                savedToGallery: savedToGallery,
                isMessage: false,
                fileSize: receivingFile.size,
                senderAlias: session.deviceInfo,
                senderDeviceType: DeviceType.web,
                sha256: computedSha256,
                timestamp: DateTime.now().toUtc(),
                persistImmediately: false,
              ),
            ),
      );

      _finalizeSessionStatusIfDone(sessionId);
      return await request.respondJson(200, body: {'status': 'ok'});
    } on _WebReceiveAbortedException catch (e) {
      _updateSessionFile(
        sessionId,
        fileId,
        (file) => file.copyWith(status: FileStatus.failed, errorMessage: e.reason),
      );
      _finalizeSessionStatusIfDone(sessionId);
      return await request.respondJson(403, message: 'Transfer aborted.');
    } catch (e, st) {
      _logger.severe('Failed to save web receive file', e, st);
      _updateSessionFile(
        sessionId,
        fileId,
        (file) => file.copyWith(status: FileStatus.failed, errorMessage: e.toString()),
      );
      _finalizeSessionStatusIfDone(sessionId);
      return await request.respondJson(500, message: 'Failed to save file.');
    }
  }

  Stream<Uint8List> _guardUploadStream({
    required Stream<Uint8List> source,
    required String expectedToken,
    required String sessionId,
  }) async* {
    await for (final chunk in source) {
      final state = _webReceiveState;
      final session = state?.sessions[sessionId];
      if (state == null || state.shareToken != expectedToken) {
        throw const _WebReceiveAbortedException('Link disabled or reset');
      }
      if (session == null ||
          session.status == SessionStatus.canceledByReceiver ||
          session.status == SessionStatus.canceledBySender) {
        throw const _WebReceiveAbortedException('Transfer canceled');
      }
      yield chunk;
    }
  }

  Future<({WebReceiveSession session, WebReceiveFile file, String uploadId})?> _validateChunkedRequest(
    HttpRequest request,
  ) async {
    final token = request.uri.queryParameters['token'];
    final sessionId = request.uri.queryParameters['sessionId'];
    final fileId = request.uri.queryParameters['fileId'];
    final fileToken = request.uri.queryParameters['fileToken'];

    if (token == null || sessionId == null || fileId == null || fileToken == null) {
      await request.respondJson(400, message: 'Missing parameters.');
      return null;
    }

    final state = _webReceiveState;
    if (state == null || state.shareToken != token) {
      await request.respondJson(403, message: 'Web receive is disabled or invalid.');
      return null;
    }
    if (state.isExpired) {
      await request.respondJson(403, message: 'This receive link has expired.');
      return null;
    }

    final session = state.sessions[sessionId];
    if (session == null || session.ip != request.ip) {
      await request.respondJson(403, message: 'Invalid session.');
      return null;
    }
    if (session.status != SessionStatus.sending && session.status != SessionStatus.finishedWithErrors) {
      await request.respondJson(409, message: 'Session is not accepting uploads.');
      return null;
    }

    final receivingFile = session.files[fileId];
    if (receivingFile == null ||
        receivingFile.uploadToken != fileToken ||
        (receivingFile.status != FileStatus.queue && receivingFile.status != FileStatus.sending)) {
      await request.respondJson(403, message: 'Invalid file token.');
      return null;
    }

    return (session: session, file: receivingFile, uploadId: '${sessionId}_$fileId');
  }

  Future<ChunkedUploadSessionSnapshot> _ensureChunkedUploadInitialized({
    required WebReceiveSession session,
    required WebReceiveFile file,
    required String uploadId,
  }) async {
    final existing = _chunkedStore.getStatus(uploadId);
    if (existing != null) {
      return existing;
    }

    final settings = server.ref.read(settingsProvider);
    final saveToGallery = checkPlatformWithGallery() && settings.saveToGallery;
    final shouldSaveToGallery = saveToGallery && (file.fileType == FileType.image || file.fileType == FileType.video);

    return _chunkedStore.initUpload(
      uploadId: uploadId,
      destinationDirectory: session.destinationDirectory,
      fileName: file.fileName,
      expectedSize: file.size,
      saveToGallery: shouldSaveToGallery,
      isImage: file.fileType == FileType.image,
      androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
      onProgress: (savedBytes) {
        server.ref.notifier(progressProvider).setProgress(
              sessionId: 'web_receive_${session.sessionId}',
              fileId: file.id,
              progress: file.size > 0 ? savedBytes / file.size : 1,
              fileSize: file.size >= 0 ? file.size : null,
            );
      },
    );
  }

  Future<void> _handleUploadStatus(HttpRequest request) async {
    final validated = await _validateChunkedRequest(request);
    if (validated == null) {
      return;
    }
    try {
      final snapshot = await _ensureChunkedUploadInitialized(
        session: validated.session,
        file: validated.file,
        uploadId: validated.uploadId,
      );
      await request.respondJson(
        200,
        body: {
          'receivedBytes': snapshot.receivedBytes,
          'expectedSize': snapshot.expectedSize,
          'chunkSize': kDefaultWebUploadChunkSize,
        },
      );
    } on ChunkedUploadBusyException catch (e) {
      await request.respondJson(409, message: e.toString());
    }
  }

  Future<void> _handleUploadChunk(HttpRequest request) async {
    final validated = await _validateChunkedRequest(request);
    if (validated == null) {
      return;
    }
    final rawOffset = request.uri.queryParameters['offset'] ?? '0';
    final offset = int.tryParse(rawOffset);
    if (offset == null || offset < 0) {
      return await request.respondJson(400, message: 'Invalid offset.');
    }

    if (request.contentLength > kDefaultWebUploadChunkSize) {
      request.response.persistentConnection = false;
      request.response.headers.set(HttpHeaders.connectionHeader, 'close');
      return await request.respondJson(
        HttpStatus.requestEntityTooLarge,
        message: 'Chunk exceeds maximum size of $kDefaultWebUploadChunkSize bytes.',
      );
    }

    final latestSession = _webReceiveState?.sessions[validated.session.sessionId];
    final latestFile = latestSession?.files[validated.file.id];
    if (latestSession == null ||
        (latestSession.status != SessionStatus.sending && latestSession.status != SessionStatus.finishedWithErrors) ||
        latestFile == null ||
        (latestFile.status != FileStatus.queue && latestFile.status != FileStatus.sending)) {
      return await request.respondJson(409, message: 'Upload session is no longer active.');
    }
    if (offset > 0 && _chunkedStore.getStatus(validated.uploadId) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted.');
    }

    try {
      await _ensureChunkedUploadInitialized(
        session: latestSession,
        file: latestFile,
        uploadId: validated.uploadId,
      );

      if (latestFile.status == FileStatus.queue) {
        _updateSessionFile(
          latestSession.sessionId,
          latestFile.id,
          (f) => f.copyWith(status: FileStatus.sending, errorMessage: null),
        );
      }

      var responded413 = false;
      Future<void> send413() async {
        if (responded413) {
          return;
        }
        responded413 = true;
        request.response
          ..persistentConnection = false
          ..statusCode = HttpStatus.requestEntityTooLarge
          ..headers.set(HttpHeaders.connectionHeader, 'close')
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'message': 'Chunk exceeds maximum size of $kDefaultWebUploadChunkSize bytes.'}));
        await request.response.flush();
        await request.response.close();
      }

      final receivedBytes = await _chunkedStore.appendChunkStream(
        uploadId: validated.uploadId,
        offset: offset,
        stream: request,
        maxChunkBytes: kDefaultWebUploadChunkSize,
        onChunkTooLarge: send413,
      );
      return await request.respondJson(200, body: {'receivedBytes': receivedBytes});
    } on ChunkedUploadChunkTooLargeException {
      return;
    } on ChunkedUploadBusyException catch (e) {
      return await request.respondJson(409, message: e.toString());
    } on ChunkedUploadNotFoundException catch (e) {
      return await request.respondJson(404, message: e.toString());
    } on ChunkedUploadOffsetException catch (e) {
      return await request.respondJson(
        409,
        body: {
          'message': e.toString(),
          'receivedBytes': e.expectedOffset,
        },
      );
    } on ChunkedUploadSizeException catch (e) {
      return await request.respondJson(400, message: e.message);
    }
  }

  Future<void> _handleUploadFinish(HttpRequest request) async {
    final validated = await _validateChunkedRequest(request);
    if (validated == null) {
      return;
    }

    final ct = inspectRequestMimeType(request);
    if (ct.invalidOrAmbiguous) {
      return await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Unsupported Content-Type.');
    }
    final mimeType = ct.mimeType;
    if (request.contentLength > 0 && mimeType != 'application/json') {
      return await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Content-Type must be application/json.');
    }

    String? expectedSha256 = request.uri.queryParameters['sha256'];
    String? bodyStr;
    if (request.contentLength != 0) {
      bodyStr = await request.readStringBoundedOrRespond413(16 * 1024);
      if (bodyStr == null) {
        return;
      }
      if (bodyStr.isNotEmpty && mimeType != 'application/json') {
        return await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Content-Type must be application/json.');
      }
    }
    if (expectedSha256 == null && bodyStr != null) {
      try {
        if (bodyStr.trim().isNotEmpty) {
          final decoded = jsonDecode(bodyStr);
          if (decoded is Map && decoded['sha256'] is String) {
            expectedSha256 = decoded['sha256'] as String;
          }
        }
      } catch (_) {}
    }

    final latestSession = _webReceiveState?.sessions[validated.session.sessionId];
    final latestFile = latestSession?.files[validated.file.id];
    if (latestSession == null ||
        (latestSession.status != SessionStatus.sending && latestSession.status != SessionStatus.finishedWithErrors) ||
        latestFile == null ||
        (latestFile.status != FileStatus.queue && latestFile.status != FileStatus.sending)) {
      return await request.respondJson(409, message: 'Upload session is no longer active.');
    }
    if (latestFile.size > 0 && _chunkedStore.getStatus(validated.uploadId) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted.');
    }

    try {
      await _ensureChunkedUploadInitialized(
        session: latestSession,
        file: latestFile,
        uploadId: validated.uploadId,
      );

      final result = await _chunkedStore.finalize(
        uploadId: validated.uploadId,
        createdDirectories: validated.session.createdDirectories,
        expectedSha256: expectedSha256,
      );

      _updateSessionFile(
        validated.session.sessionId,
        validated.file.id,
        (f) => f.copyWith(
          status: FileStatus.finished,
          savedBytes: result.size,
          path: result.savedToGallery ? null : result.finalPath,
          savedToGallery: result.savedToGallery,
          errorMessage: null,
          sha256: result.sha256,
        ),
      );

      unawaited(
        server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: validated.file.id,
                fileName: validated.file.fileName,
                fileType: validated.file.fileType,
                path: result.savedToGallery ? null : result.finalPath,
                savedToGallery: result.savedToGallery,
                isMessage: false,
                fileSize: result.size,
                senderAlias: validated.session.deviceInfo,
                senderDeviceType: DeviceType.web,
                sha256: result.sha256,
                timestamp: DateTime.now().toUtc(),
                persistImmediately: false,
              ),
            ),
      );

      _finalizeSessionStatusIfDone(validated.session.sessionId);
      return await request.respondJson(
        200,
        body: {
          'status': 'ok',
          'sha256': result.sha256,
        },
      );
    } on ChunkedUploadBusyException catch (e) {
      return await request.respondJson(409, message: e.toString());
    } on ChunkedUploadIntegrityException catch (e) {
      _updateSessionFile(
        validated.session.sessionId,
        validated.file.id,
        (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.toString()),
      );
      _finalizeSessionStatusIfDone(validated.session.sessionId);
      return await request.respondJson(422, message: e.toString());
    } on ChunkedUploadSizeException catch (e) {
      _updateSessionFile(
        validated.session.sessionId,
        validated.file.id,
        (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.message),
      );
      _finalizeSessionStatusIfDone(validated.session.sessionId);
      return await request.respondJson(400, message: e.message);
    } catch (e, st) {
      _logger.severe('Failed to finalize chunked upload', e, st);
      _updateSessionFile(
        validated.session.sessionId,
        validated.file.id,
        (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.toString()),
      );
      _finalizeSessionStatusIfDone(validated.session.sessionId);
      return await request.respondJson(500, message: 'Failed to finalize upload.');
    }
  }

  Future<void> _abortSessionChunks(String sessionId) async {
    final session = _webReceiveState?.sessions[sessionId];
    if (session == null) {
      return;
    }
    for (final fileId in session.files.keys) {
      await _chunkedStore.abort('${sessionId}_$fileId');
    }
  }

  Future<void> _handleCancel(HttpRequest request) async {
    final token = request.uri.queryParameters['token'];
    final sessionId = request.uri.queryParameters['sessionId'];
    if (!_isTokenValid(token) || sessionId == null) {
      return await request.respondJson(403, message: 'No permission.');
    }

    final session = _webReceiveState?.sessions[sessionId];
    if (session == null || session.ip != request.ip) {
      return await request.respondJson(403, message: 'No permission.');
    }

    final controller = session.responseHandler;
    if (controller != null && !controller.isClosed) {
      controller.add(false);
      await controller.close();
    }

    _updateSession(
      sessionId,
      (old) => old.copyWith(
        status: SessionStatus.canceledBySender,
        responseHandler: null,
      ),
    );
    await _abortSessionChunks(sessionId);
    return await request.respondJson(200, body: {'status': 'canceled'});
  }

  Future<void> initializeWebReceive({
    int? maxUses = defaultWebReceiveMaxUses,
    Duration? expiry = defaultWebReceiveExpiry,
    bool autoAccept = false,
    String? pin,
    String? destinationDirectoryOverride,
  }) async {
    await clearWebReceive();
    _destinationDirectoryOverride = destinationDirectoryOverride;

    final webReceiveState = WebReceiveState(
      shareToken: _uuid.v4(),
      shortCode: generateShortCode(),
      shortCodeGuard: const ShortCodeGuardState(),
      sessions: {},
      autoAccept: autoAccept,
      pin: pin,
      pinAttempts: {},
      maxUses: maxUses,
      useCount: 0,
      expiresAt: expiry != null ? DateTime.now().add(expiry) : null,
    );

    server.setState(
      (oldState) => oldState?.copyWith(webReceiveState: webReceiveState),
    );

    await _startHttpReceiveServer();
  }

  Future<void> clearWebReceive() async {
    final current = _webReceiveState;
    server.setState(
      (oldState) => oldState?.copyWith(webReceiveState: null),
    );
    if (current != null) {
      final progressNotifier = server.ref.notifier(progressProvider);
      for (final session in current.sessions.values) {
        progressNotifier.removeSession('web_receive_${session.sessionId}');
        final controller = session.responseHandler;
        if (controller != null && !controller.isClosed) {
          controller.add(false);
          await controller.close();
        }
      }
    }

    await _chunkedStore.cleanupAll();
    _destinationDirectoryOverride = null;
    await _stopHttpReceiveServer();
  }

  void regenerateWebReceiveToken({Duration? expiry}) {
    unawaited(_chunkedStore.cleanupAll());
    final current = _webReceiveState;
    if (current == null) {
      return;
    }

    final updatedSessions = <String, WebReceiveSession>{};
    for (final entry in current.sessions.entries) {
      final session = entry.value;
      final controller = session.responseHandler;
      if (controller != null && !controller.isClosed) {
        controller.add(false);
        controller.close(); // ignore: discarded_futures
      }
      if (session.status == SessionStatus.waiting || session.status == SessionStatus.sending) {
        updatedSessions[entry.key] = session.copyWith(
          status: SessionStatus.canceledByReceiver,
          responseHandler: null,
        );
      } else {
        updatedSessions[entry.key] = session;
      }
    }

    final nextExpiresAt = expiry != null
        ? DateTime.now().add(expiry)
        : (current.expiresAt != null ? DateTime.now().add(defaultWebReceiveExpiry) : null);

    server.setState(
      (oldState) => oldState?.copyWith(
        webReceiveState: current.copyWith(
          shareToken: _uuid.v4(),
          shortCode: generateShortCode(),
          shortCodeGuard: const ShortCodeGuardState(),
          sessions: updatedSessions,
          useCount: 0,
          pinAttempts: {},
          expiresAt: nextExpiresAt,
        ),
      ),
    );
  }

  /// Rotates only the 6-digit short code and clears per-IP lockouts while
  /// keeping [shareToken] and ongoing upload sessions intact.
  void regenerateWebReceiveShortCode() {
    final current = _webReceiveState;
    if (current == null) {
      return;
    }

    server.setState(
      (oldState) => oldState?.copyWith(
        webReceiveState: current.copyWith(
          shortCode: generateShortCode(),
          shortCodeGuard: const ShortCodeGuardState(),
        ),
      ),
    );
  }

  void setWebReceivePin(String? pin) {
    final normalized = (pin == null || pin.trim().isEmpty) ? null : pin.trim();
    _updateWebReceiveState(
      (s) => s.copyWith(
        pin: normalized,
        pinAttempts: {},
      ),
    );
  }

  void setWebReceiveAutoAccept(bool autoAccept) {
    _updateWebReceiveState((s) => s.copyWith(autoAccept: autoAccept));
  }

  void setWebReceiveMaxUses(int? maxUses) {
    _updateWebReceiveState((s) => s.copyWith(maxUses: maxUses));
  }

  void setWebReceiveExpiry(Duration? expiry) {
    _updateWebReceiveState(
      (s) => s.copyWith(
        expiresAt: expiry != null ? DateTime.now().add(expiry) : null,
      ),
    );
  }

  void acceptWebReceiveRequest(String sessionId) {
    _respondRequest(sessionId, true);
  }

  void declineWebReceiveRequest(String sessionId) {
    _respondRequest(sessionId, false);
  }

  void cancelWebReceiveSession(String sessionId) {
    final session = _webReceiveState?.sessions[sessionId];
    if (session == null) {
      return;
    }

    final controller = session.responseHandler;
    if (controller != null && !controller.isClosed) {
      controller.add(false);
      controller.close(); // ignore: discarded_futures
    }

    _updateSession(
      sessionId,
      (old) => old.copyWith(
        status: SessionStatus.canceledByReceiver,
        responseHandler: null,
      ),
    );
    unawaited(_abortSessionChunks(sessionId));
  }

  void _respondRequest(String sessionId, bool accepted) {
    final controller = _webReceiveState?.sessions[sessionId]?.responseHandler;
    if (controller == null || controller.isClosed) {
      return;
    }

    controller.add(accepted);
    controller.close(); // ignore: discarded_futures
  }

  void _updateWebReceiveState(WebReceiveState Function(WebReceiveState old) updater) {
    server.setState((oldState) {
      final current = oldState?.webReceiveState;
      if (oldState == null || current == null) {
        return oldState;
      }
      return oldState.copyWith(webReceiveState: updater(current));
    });
  }

  void _updateSession(String sessionId, WebReceiveSession Function(WebReceiveSession old) updater) {
    _updateWebReceiveState((state) {
      final session = state.sessions[sessionId];
      if (session == null) {
        return state;
      }
      return state.copyWith(
        sessions: {
          ...state.sessions,
          sessionId: updater(session),
        },
      );
    });
  }

  void _updateSessionFile(
    String sessionId,
    String fileId,
    WebReceiveFile Function(WebReceiveFile old) updater,
  ) {
    _updateSession(sessionId, (session) {
      final file = session.files[fileId];
      if (file == null) {
        return session;
      }
      return session.copyWith(
        files: {
          ...session.files,
          fileId: updater(file),
        },
      );
    });
  }

  void _finalizeSessionStatusIfDone(String sessionId) {
    final session = _webReceiveState?.sessions[sessionId];
    if (session == null) {
      return;
    }

    if (session.status == SessionStatus.canceledByReceiver || session.status == SessionStatus.canceledBySender) {
      return;
    }

    if (session.files.values.map((e) => e.status).isFinishedOrError) {
      unawaited(server.ref.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction()));
      final hasError = session.files.values.any((f) => f.status == FileStatus.failed);
      _updateSession(
        sessionId,
        (old) => old.copyWith(
          status: hasError ? SessionStatus.finishedWithErrors : SessionStatus.finished,
        ),
      );
    }
  }
}
