import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:common/model/device.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/util/stream.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/controller/common.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/http_range_helper.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/util/streaming_zip_writer.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:uri_content/uri_content.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
final _logger = Logger('WebWorkspaceController');

const defaultWebWorkspaceExpiry = Duration(hours: 2);
const maxWebWorkspaceFilesPerInit = 200;
const maxWebWorkspaceClipboardLength = 200000;
const maxWebWorkspaceSseClients = 32;
const webWorkspacePageRoute = '/workspace';
const webWorkspaceScriptRoute = '/workspace-app.js';
const webWorkspaceInfoRoute = '/api/localsend/v2/workspace/info';
const webWorkspaceEventsRoute = '/api/localsend/v2/workspace/events';
const webWorkspaceDownloadRoute = '/api/localsend/v2/workspace/download';
const webWorkspacePreviewRoute = '/api/localsend/v2/workspace/preview';
const webWorkspaceDownloadZipRoute = '/api/localsend/v2/workspace/download-zip';
const webWorkspaceUploadInitRoute = '/api/localsend/v2/workspace/upload/init';
const webWorkspaceUploadStatusRoute = '/api/localsend/v2/workspace/upload/status';
const webWorkspaceUploadChunkRoute = '/api/localsend/v2/workspace/upload/chunk';
const webWorkspaceUploadFinishRoute = '/api/localsend/v2/workspace/upload/finish';
const webWorkspaceUploadAbortRoute = '/api/localsend/v2/workspace/upload/abort';
const webWorkspaceClipboardRoute = '/api/localsend/v2/workspace/clipboard';
const maxWebWorkspaceConcurrentChunks = 3;

const Set<String> _blockedPreviewExtensions = {
  '.html',
  '.htm',
  '.xhtml',
  '.xht',
  '.shtml',
  '.svg',
  '.svgz',
  '.xml',
  '.xsl',
  '.xslt',
  '.xsd',
  '.mhtml',
  '.mht',
  '.swf',
  '.jsp',
  '.asp',
  '.aspx',
  '.php',
  '.js',
  '.mjs',
  '.ecmascript',
  '.css',
};

const Set<String> _blockedPreviewMimeTypes = {
  'text/html',
  'application/xhtml+xml',
  'application/vnd.wap.xhtml+xml',
  'image/svg+xml',
  'text/xml',
  'application/xml',
  'application/javascript',
  'text/javascript',
  'application/ecmascript',
  'text/ecmascript',
  'application/x-shockwave-flash',
  'multipart/related',
  'text/css',
  'application/x-httpd-php',
};

const Set<String> _textPreviewExtensions = {
  '.txt',
  '.md',
  '.markdown',
  '.json',
  '.csv',
  '.tsv',
  '.log',
  '.yaml',
  '.yml',
  '.toml',
  '.ini',
  '.conf',
  '.cfg',
  '.env',
  '.dart',
  '.ts',
  '.tsx',
  '.jsx',
  '.py',
  '.rs',
  '.go',
  '.java',
  '.kt',
  '.kts',
  '.c',
  '.cpp',
  '.cc',
  '.h',
  '.hpp',
  '.cs',
  '.rb',
  '.sh',
  '.bash',
  '.zsh',
  '.ps1',
  '.sql',
  '.gradle',
  '.properties',
  '.gitignore',
  '.dockerfile',
};

const Map<String, String> _safeImagePreviewMimes = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
  '.bmp': 'image/bmp',
  '.avif': 'image/avif',
};

const Map<String, String> _safeMediaPreviewMimes = {
  '.mp4': 'video/mp4',
  '.m4v': 'video/mp4',
  '.webm': 'video/webm',
  '.ogv': 'video/ogg',
  '.mov': 'video/quicktime',
  '.mp3': 'audio/mpeg',
  '.m4a': 'audio/mp4',
  '.ogg': 'audio/ogg',
  '.oga': 'audio/ogg',
  '.wav': 'audio/wav',
  '.flac': 'audio/flac',
  '.aac': 'audio/aac',
};

/// Validates and normalizes a workspace upload relative path (including folder uploads).
/// Rejects path traversal (`..`, `.`), backslashes, leading/trailing `/`, empty segments (`//`),
/// drive prefixes (`C:`), null/control chars, Windows-illegal chars (`[*?"<>|]`),
/// depth > 16, and paths exceeding 512 UTF-8 bytes.
String? sanitizeWorkspaceRelativePath(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || utf8.encode(trimmed).length > 512) {
    return null;
  }
  if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed)) {
    return null;
  }
  if (trimmed.contains('\\') || trimmed.startsWith('/') || trimmed.endsWith('/') || trimmed.contains('//')) {
    return null;
  }
  if (RegExp(r'^[A-Za-z]:').hasMatch(trimmed)) {
    return null;
  }
  if (RegExp(r'[*?"<>|]').hasMatch(trimmed)) {
    return null;
  }
  final segments = trimmed.split('/');
  if (segments.length > 16) {
    return null;
  }
  for (final seg in segments) {
    if (seg.isEmpty || seg == '.' || seg == '..' || seg.contains(':')) {
      return null;
    }
  }
  return trimmed;
}

class _SseSubscriber {
  static const int _maxQueuedEvents = 64;
  static const Duration _flushTimeout = Duration(seconds: 5);

  final String clientId;
  final HttpResponse response;
  final Queue<String> _pending = Queue<String>();
  bool closed = false;
  bool _draining = false;
  bool _closing = false;
  Future<void>? _activeDrain;

  _SseSubscriber({
    required this.clientId,
    required this.response,
  });

  void _enqueue(String frame) {
    if (closed || _closing) {
      return;
    }
    if (_pending.length >= _maxQueuedEvents) {
      closed = true;
      _pending.clear();
      unawaited(close());
      return;
    }
    _pending.add(frame);
    if (!_draining) {
      _activeDrain = _drain();
      unawaited(_activeDrain);
    }
  }

  Future<void> _drain() async {
    if (_draining) {
      return;
    }
    _draining = true;
    try {
      while (_pending.isNotEmpty && !closed) {
        final batch = StringBuffer();
        while (_pending.isNotEmpty) {
          batch.write(_pending.removeFirst());
        }
        try {
          response.write(batch.toString());
          await response.flush().timeout(_flushTimeout);
        } catch (_) {
          closed = true;
          _pending.clear();
          break;
        }
      }
    } finally {
      _draining = false;
      _activeDrain = null;
    }
  }

  void sendRetry([int ms = 3000]) {
    _enqueue('retry: $ms\n\n');
  }

  void sendEvent(String eventName, Map<String, dynamic> data) {
    _enqueue('event: $eventName\ndata: ${jsonEncode(data)}\n\n');
  }

  void sendKeepAlive() {
    _enqueue(': keepalive\n\n');
  }

  Future<void> close() async {
    if (_closing) {
      return;
    }
    _closing = true;
    final inFlight = _activeDrain;
    if (inFlight != null) {
      try {
        await inFlight.timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    } else if (!closed && _pending.isNotEmpty) {
      try {
        await _drain().timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
    closed = true;
    _pending.clear();
    try {
      await response.close();
    } catch (_) {}
  }
}

/// Controller powering the unified bi-directional Web Workspace (file share + chunked upload + live clipboard + SSE).
class WebWorkspaceController {
  final ServerUtils server;
  final Future<String> Function(String assetPath)? _loadAsset;
  final Future<void> Function(String text) _writeHostClipboard;

  WebWorkspaceController(
    this.server, {
    Future<String> Function(String assetPath)? loadAsset,
    Future<void> Function(String text)? writeHostClipboard,
  })  : _loadAsset = loadAsset,
        _writeHostClipboard = writeHostClipboard ?? _defaultWriteClipboard;

  static Future<void> _defaultWriteClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      _logger.fine('Host clipboard write skipped: $e');
    }
  }

  SimpleServer? _httpWorkspaceServer;
  int? httpWorkspacePort;

  final ChunkedUploadStore _chunkedStore = ChunkedUploadStore();
  final Set<_SseSubscriber> _sseSubscribers = {};
  final Set<String> _createdDirectories = {};
  final Set<String> _countedRangeDownloads = {};
  Timer? _sseHeartbeatTimer;
  String _routeAlias = '';

  WebWorkspaceState? get _state => server.getStateOrNull()?.webWorkspaceState;

  bool _isTokenValid(String? token) {
    final s = _state;
    return s != null && token != null && token.isNotEmpty && s.shareToken == token;
  }

  Future<void> _respondAsset(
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

  Future<void> _startHttpWorkspaceServer() async {
    final serverState = server.getStateOrNull();
    if (serverState == null || !serverState.https || serverState.dualProtocolEnabled || _httpWorkspaceServer != null) {
      return;
    }

    for (var offset = 1; offset <= 30; offset++) {
      final port = serverState.port + offset;
      if (port > 65535) {
        break;
      }

      try {
        final router = SimpleServerRouteBuilder();
        installRoutes(router: router, alias: _routeAlias);
        _installAvatarRoute(router);
        ShortCodeController(
          server,
          loadAsset: _loadAsset,
          getHttpWorkspacePort: () => httpWorkspacePort,
        ).installRoutes(
          router: router,
          alias: _routeAlias,
          scope: ShortCodeScope.workspaceOnly,
        );

        final httpServer = await bindDualStackHttpServer(port: port);
        _httpWorkspaceServer = SimpleServer.start(server: httpServer, routes: router);
        httpWorkspacePort = port;
        return;
      } on SocketException {
        continue;
      }
    }
  }

  Future<void> _stopHttpWorkspaceServer() async {
    final httpServer = _httpWorkspaceServer;
    _httpWorkspaceServer = null;
    httpWorkspacePort = null;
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

    router.get(webWorkspacePageRoute, (HttpRequest request) async {
      final token = request.uri.queryParameters['token'];
      if (!_isTokenValid(token)) {
        return await _respondAsset(request, 403, Assets.web.error403, 'text/html; charset=utf-8');
      }
      return await _respondAsset(request, 200, Assets.web.workspace, 'text/html; charset=utf-8');
    });

    router.get(webWorkspaceScriptRoute, (HttpRequest request) async {
      final token = request.uri.queryParameters['token'];
      if (!_isTokenValid(token)) {
        return await _respondAsset(request, 403, Assets.web.error403, 'text/html; charset=utf-8');
      }
      return await _respondAsset(request, 200, Assets.web.workspaceApp, 'text/javascript; charset=utf-8');
    });

    router.get(webWorkspaceInfoRoute, _handleInfo);
    router.get(webWorkspaceEventsRoute, _handleEvents);
    router.get(webWorkspaceDownloadRoute, (req) => _handleDownload(req, headOnly: false));
    router.head(webWorkspaceDownloadRoute, (req) => _handleDownload(req, headOnly: true));
    router.get(webWorkspacePreviewRoute, (req) => _handlePreview(req, headOnly: false));
    router.head(webWorkspacePreviewRoute, (req) => _handlePreview(req, headOnly: true));
    router.get(webWorkspaceDownloadZipRoute, _handleDownloadZip);
    router.postJson(webWorkspaceUploadInitRoute, _handleUploadInit);
    router.get(webWorkspaceUploadStatusRoute, _handleUploadStatus);
    router.post(webWorkspaceUploadChunkRoute, _handleUploadChunk);
    router.post(webWorkspaceUploadFinishRoute, _handleUploadFinish);
    router.post(webWorkspaceUploadAbortRoute, _handleUploadAbort);
    router.postJson(webWorkspaceClipboardRoute, _handleClipboardPost);
  }

  Future<bool> _verifyPinAtomically(HttpRequest request, String? pin) {
    return checkPinWithAtomicUpdate(
      pin: pin,
      readPinAttempts: () => _state?.pinAttempts ?? const {},
      updatePinAttempts: (updater) {
        _updateState((s) => s.copyWith(pinAttempts: updater(s.pinAttempts)));
      },
      request: request,
    );
  }

  Future<bool> _authorizeRequest(HttpRequest request, {bool verifyPin = true}) async {
    final token = request.uri.queryParameters['token'];
    if (!_isTokenValid(token)) {
      await request.respondJson(403, body: {'message': 'Workspace is disabled or invalid.', 'reason': 'invalid'});
      return false;
    }

    final current = _state!;
    final reqClientId = request.uri.queryParameters['clientId'];
    if (current.kickedIps.contains(request.ip) ||
        (reqClientId != null && reqClientId.isNotEmpty && current.kickedClientIds.contains(reqClientId))) {
      await request.respondJson(403, body: {'message': 'Disconnected by host.', 'reason': 'kicked'});
      return false;
    }

    if (current.isExpired) {
      await request.respondJson(403, body: {'message': 'Workspace session has expired.', 'reason': 'expired'});
      return false;
    }

    if (verifyPin && current.pin != null) {
      final pinOk = await _verifyPinAtomically(request, current.pin);
      if (!pinOk) {
        return false;
      }
    }

    return true;
  }

  Map<String, String> _buildWorkspaceI18n() {
    final ui = t.webWorkspacePage.webUi;
    return {
      'brand': ui.brand,
      'connecting': ui.connecting,
      'connected': ui.connected,
      'reconnecting': ui.reconnecting,
      'closed': ui.closed,
      'expired': ui.expired,
      'invalid': ui.invalid,
      'pinTitle': ui.pinTitle,
      'pinPlaceholder': ui.pinPlaceholder,
      'unlock': ui.unlock,
      'wrongPin': ui.wrongPin,
      'tooManyPin': ui.tooManyPin,
      'uploadTitle': ui.uploadTitle,
      'devicePlaceholder': ui.devicePlaceholder,
      'dropHint': ui.dropHint,
      'pickMedia': ui.pickMedia,
      'pickFiles': ui.pickFiles,
      'pickFolder': ui.pickFolder,
      'cancel': ui.cancel,
      'clear': ui.clear,
      'sendFiles': ui.sendFiles,
      'pause': ui.pause,
      'resume': ui.resume,
      'paused': ui.paused,
      'queued': ui.queued,
      'sending': ui.sending,
      'finished': ui.finished,
      'failed': ui.failed,
      'uploadOk': ui.uploadOk,
      'uploadCanceled': ui.uploadCanceled,
      'waitingApproval': ui.waitingApproval,
      'uploadDeclined': ui.uploadDeclined,
      'sharedTitle': ui.sharedTitle,
      'downloadZip': ui.downloadZip,
      'downloadFolderZip': ui.downloadFolderZip,
      'download': ui.download,
      'preview': ui.preview,
      'previewUnsupported': ui.previewUnsupported,
      'previewTooLarge': ui.previewTooLarge,
      'downloadedCount': ui.downloadedCount(n: '{n}'),
      'noShared': ui.noShared,
      'clipTitle': ui.clipTitle,
      'clipAutoOn': ui.clipAutoOn,
      'clipPlaceholder': ui.clipPlaceholder,
      'clipSend': ui.clipSend,
      'clipEmpty': ui.clipEmpty,
      'fromHost': ui.fromHost,
      'fromPhone': ui.fromPhone,
      'copy': ui.copy,
      'copied': ui.copied,
      'open': ui.open,
      'expiresIn': ui.expiresIn(time: '{time}'),
      'noExpiry': ui.noExpiry,
      'retryFailed': ui.retryFailed,
      'reconnect': ui.reconnect,
      'tabUpload': ui.tabUpload,
      'tabShared': ui.tabShared,
      'tabClipboard': ui.tabClipboard,
      'pasteHint': ui.pasteHint,
      'kicked': ui.kicked,
      'permReadOnlyHint': ui.permReadOnlyHint,
      'permUploadOnlyHint': ui.permUploadOnlyHint,
    };
  }

  Map<String, dynamic> _buildSnapshotPayload(WebWorkspaceState s, {String? avatarUrl, String? clientId}) {
    final shared = s.permission == WebWorkspacePermission.uploadOnly
        ? const <Map<String, dynamic>>[]
        : s.sharedFiles.values.map((f) => f.toJsonSummary()).toList();
    return {
      'hostAlias': _routeAlias,
      if (avatarUrl != null) 'avatarUrl': avatarUrl,
      if (clientId != null) 'clientId': clientId,
      'requirePin': s.pin != null,
      'permission': s.permission.name,
      'autoCopyClipboard': s.autoCopyClipboard,
      'autoAcceptUploads': s.autoAcceptUploads,
      'expiresAtMs': s.expiresAt?.millisecondsSinceEpoch,
      'serverNowMs': DateTime.now().millisecondsSinceEpoch,
      'sharedFiles': shared,
      'receivedFiles': s.receivedFiles.values.map((f) => f.toJsonSummary()).toList(),
      'clipboardEntries': s.clipboardEntries.map((e) => e.toJson()).toList(),
      'connectedCount': s.connectedClients.length,
      'totalBytesUp': s.totalBytesUp,
      'totalBytesDown': s.totalBytesDown,
      'i18n': _buildWorkspaceI18n(),
    };
  }

  Future<void> _handleInfo(HttpRequest request) async {
    final token = request.uri.queryParameters['token'];
    if (!_isTokenValid(token)) {
      return await request.respondJson(403, body: {'message': 'Workspace is disabled or invalid.', 'reason': 'invalid'});
    }
    final current = _state!;
    final reqClientId = request.uri.queryParameters['clientId'];
    if (current.kickedIps.contains(request.ip) ||
        (reqClientId != null && reqClientId.isNotEmpty && current.kickedClientIds.contains(reqClientId))) {
      return await request.respondJson(403, body: {'message': 'Disconnected by host.', 'reason': 'kicked'});
    }
    if (current.isExpired) {
      return await request.respondJson(403, body: {'message': 'Workspace session has expired.', 'reason': 'expired'});
    }

    // Always check IP lockout before comparing PIN so matching guesses cannot bypass attempts >= 3.
    if (current.pin != null) {
      final attempts = current.pinAttempts[rateLimitKeyForIp(request.ip)] ?? 0;
      if (attempts >= 3) {
        return await request.respondJson(429, message: 'Too many attempts.');
      }

      final submittedPin = request.uri.queryParameters['pin'];
      if (submittedPin == null || submittedPin.isEmpty) {
        return await request.respondJson(
          200,
          body: {
            'hostAlias': _routeAlias,
            'avatarUrl': resolveAvatarUrlForRequest(server, request),
            'requirePin': true,
            'locked': true,
            'expiresAtMs': current.expiresAt?.millisecondsSinceEpoch,
            'serverNowMs': DateTime.now().millisecondsSinceEpoch,
            'i18n': _buildWorkspaceI18n(),
          },
        );
      }

      final ok = await _verifyPinAtomically(request, current.pin);
      if (!ok) {
        return;
      }
    }

    return await request.respondJson(
      200,
      body: {
        ..._buildSnapshotPayload(current, avatarUrl: resolveAvatarUrlForRequest(server, request)),
        'locked': false,
      },
    );
  }

  Future<void> _handleEvents(HttpRequest request) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_sseSubscribers.length >= maxWebWorkspaceSseClients) {
      await request.respondJson(429, message: 'Too many SSE subscribers.');
      return;
    }

    final clientId = _uuid.v4();
    final client = WebWorkspaceClient(
      clientId: clientId,
      ip: request.ip,
      deviceInfo: request.deviceInfo,
      connectedAt: DateTime.now(),
    );

    _updateState((s) {
      return s.copyWith(
        connectedClients: {
          ...s.connectedClients,
          clientId: client,
        },
      );
    });

    request.response
      ..statusCode = HttpStatus.ok
      ..bufferOutput = false
      ..headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8')
      ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache, no-store')
      ..headers.set(HttpHeaders.connectionHeader, 'keep-alive');

    final subscriber = _SseSubscriber(clientId: clientId, response: request.response);
    _sseSubscribers.add(subscriber);
    _ensureSseHeartbeat();

    subscriber.sendRetry(3000);
    final snapshot = _state;
    if (snapshot != null) {
      subscriber.sendEvent('init', _buildSnapshotPayload(snapshot, clientId: clientId));
    }
    _broadcastSse('clients_updated', {'connectedCount': _state?.connectedClients.length ?? 0});

    try {
      await request.response.done;
    } catch (_) {
      // Client disconnected
    } finally {
      _removeStaleSubscriber(subscriber);
    }
  }

  void _removeStaleSubscriber(_SseSubscriber sub) {
    final removedSub = _sseSubscribers.remove(sub);
    unawaited(sub.close());
    final hadClient = _state?.connectedClients.containsKey(sub.clientId) ?? false;
    if (!removedSub && !hadClient) {
      return;
    }
    _updateState((s) {
      final next = Map<String, WebWorkspaceClient>.from(s.connectedClients)..remove(sub.clientId);
      return s.copyWith(connectedClients: next);
    });
    _broadcastSse('clients_updated', {'connectedCount': _state?.connectedClients.length ?? 0});
  }

  void _ensureSseHeartbeat() {
    if (_sseHeartbeatTimer != null) {
      return;
    }
    _sseHeartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_sseSubscribers.isEmpty) {
        _sseHeartbeatTimer?.cancel();
        _sseHeartbeatTimer = null;
        return;
      }
      final stale = <_SseSubscriber>[];
      for (final sub in _sseSubscribers) {
        sub.sendKeepAlive();
        if (sub.closed) {
          stale.add(sub);
        }
      }
      for (final s in stale) {
        _removeStaleSubscriber(s);
      }
    });
  }

  void _broadcastSse(String eventName, Map<String, dynamic> data) {
    if (_sseSubscribers.isEmpty) {
      return;
    }
    final stale = <_SseSubscriber>[];
    for (final sub in _sseSubscribers) {
      sub.sendEvent(eventName, data);
      if (sub.closed) {
        stale.add(sub);
      }
    }
    for (final s in stale) {
      _removeStaleSubscriber(s);
    }
  }

  Future<void> _handleDownload(HttpRequest request, {required bool headOnly}) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_state!.permission == WebWorkspacePermission.uploadOnly) {
      return await request.respondJson(
        403,
        body: {'message': 'Upload-only mode: shared downloads are disabled.', 'reason': 'upload_only'},
      );
    }

    final fileId = request.uri.queryParameters['fileId'];
    if (fileId == null) {
      return await request.respondJson(400, message: 'Missing fileId.');
    }

    final file = _state?.sharedFiles[fileId];
    if (file == null) {
      return await request.respondJson(404, message: 'Shared file not found.');
    }

    final fileName = file.fileName.replaceAll('/', '-');
    final isInline = file.bytes != null;
    if (!isInline && file.path != null && file.path!.startsWith('content://')) {
      final uri = Uri.parse(file.path!);
      final size = await UriContent().getContentLength(uri);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.set('content-type', 'application/octet-stream')
        ..headers.set('content-disposition', 'attachment; filename="${Uri.encodeComponent(fileName)}"')
        ..headers.set(HttpHeaders.acceptRangesHeader, 'none');
      if (size != null && size >= 0) {
        request.response.headers.set('content-length', '$size');
      }
      if (headOnly) {
        await request.response.close();
        return;
      }
      final (sc, sub) = UriContent().getContentStream(uri).digested();
      try {
        await request.response.addStream(sc.stream);
        _recordDownloadCompleted([fileId], size ?? 0);
      } finally {
        await request.response.close();
        await sub.cancel();
        await sc.close();
      }
      return;
    }

    final fileSize = isInline ? file.bytes!.length : await File(file.path!).length();
    final etag = 'W/"$fileId-$fileSize-${file.lastModified?.millisecondsSinceEpoch ?? 0}"';
    final ifRangeHeaders = request.headers[HttpHeaders.ifRangeHeader];
    final ifRange = ifRangeHeaders != null && ifRangeHeaders.length == 1 ? ifRangeHeaders.first.trim() : null;
    final hasAmbiguousIfRange = ifRangeHeaders != null && ifRangeHeaders.length > 1;
    final ifRangeMatches = !hasAmbiguousIfRange &&
        (ifRange == null || ifRange.isEmpty || ifRange == etag || ifRange == etag.substring(2));
    final rangeHeaders = request.headers[HttpHeaders.rangeHeader];
    final singleRange = (ifRangeMatches && rangeHeaders != null && rangeHeaders.length == 1) ? rangeHeaders.first : null;
    final rangeResult = parseHttpRangeHeader(singleRange, fileSize);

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

    final sentBytes = range?.length ?? fileSize;
    try {
      if (isInline) {
        final payload = range != null
            ? Uint8List.sublistView(file.bytes!, range.start, range.end + 1)
            : file.bytes!;
        request.response.add(payload);
      } else {
        await request.response.addStream(
          _openLargeFileStream(file.path!, start: range?.start ?? 0, end: range?.end),
        );
      }
      final rangeKey = '${request.ip}:$fileId';
      if (range == null || (range.start == 0 && _countedRangeDownloads.add(rangeKey))) {
        _recordDownloadCompleted([fileId], sentBytes);
      } else {
        _updateState((s) => s.copyWith(totalBytesDown: s.totalBytesDown + sentBytes));
      }
    } finally {
      await request.response.close();
    }
  }

  Future<void> _handleDownloadZip(HttpRequest request) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_state!.permission == WebWorkspacePermission.uploadOnly) {
      return await request.respondJson(
        403,
        body: {'message': 'Upload-only mode: shared downloads are disabled.', 'reason': 'upload_only'},
      );
    }

    final current = _state!;
    final folderFilter = request.uri.queryParameters['folder']?.trim();
    final items = current.sharedFiles.values.where((item) {
      if (folderFilter == null || folderFilter.isEmpty) {
        return true;
      }
      return item.fileName == folderFilter || item.fileName.startsWith('$folderFilter/');
    }).toList();

    if (items.isEmpty) {
      return await request.respondJson(404, message: 'No matching shared files.');
    }

    final zipEntries = <StreamingZipEntry>[];
    final ids = <String>[];
    var estimatedBytes = 0;
    for (final item in items) {
      ids.add(item.id);
      if (item.bytes != null) {
        estimatedBytes += item.bytes!.length;
        zipEntries.add(
          StreamingZipEntry.bytes(
            archivePath: item.fileName,
            bytes: item.bytes!,
            lastModified: item.lastModified,
          ),
        );
      } else if (item.path != null && item.path!.startsWith('content://')) {
        final uri = Uri.parse(item.path!);
        final size = await UriContent().getContentLength(uri);
        estimatedBytes += size ?? 0;
        zipEntries.add(
          StreamingZipEntry.stream(
            archivePath: item.fileName,
            streamFactory: () => UriContent().getContentStream(uri),
            size: size,
            lastModified: item.lastModified,
          ),
        );
      } else if (item.path != null) {
        final size = await File(item.path!).length();
        estimatedBytes += size;
        zipEntries.add(
          StreamingZipEntry.file(
            archivePath: item.fileName,
            filePath: item.path!,
            size: size,
            lastModified: item.lastModified,
          ),
        );
      }
    }

    final zipName = (folderFilter != null && folderFilter.isNotEmpty)
        ? '${p.posix.basename(folderFilter)}.zip'
        : 'PulseDrop-Workspace.zip';
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.set('content-type', 'application/zip')
      ..headers.set('content-disposition', 'attachment; filename="${Uri.encodeComponent(zipName)}"');

    try {
      await request.response.addStream(streamZipArchive(zipEntries));
      _recordDownloadCompleted(ids, estimatedBytes);
    } finally {
      await request.response.close();
    }
  }

  void _recordDownloadCompleted(List<String> fileIds, int bytesDown) {
    _updateState((s) {
      final updatedShared = Map<String, WebWorkspaceSharedItem>.from(s.sharedFiles);
      for (final id in fileIds) {
        final existing = updatedShared[id];
        if (existing != null) {
          updatedShared[id] = existing.copyWith(downloadCount: existing.downloadCount + 1);
        }
      }
      return s.copyWith(
        sharedFiles: updatedShared,
        totalBytesDown: s.totalBytesDown + bytesDown,
      );
    });
    _broadcastSharedUpdated();
  }

  Stream<List<int>> _openLargeFileStream(String path, {int start = 0, int? end}) async* {
    const chunkSize = 1024 * 1024;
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

  ({String contentType, bool isAttachment, bool sandboxCsp}) _resolvePreviewPolicy(String fileName) {
    final ext = p.posix.extension(fileName.trim()).toLowerCase();
    final guessedMime = _safeImagePreviewMimes[ext] ??
        _safeMediaPreviewMimes[ext] ??
        (ext == '.pdf' ? 'application/pdf' : null);

    if (_blockedPreviewExtensions.contains(ext) ||
        (guessedMime != null && (_blockedPreviewMimeTypes.contains(guessedMime) || guessedMime.endsWith('+xml')))) {
      return (
        contentType: 'text/plain; charset=utf-8',
        isAttachment: false,
        sandboxCsp: true,
      );
    }

    if (_textPreviewExtensions.contains(ext)) {
      return (
        contentType: 'text/plain; charset=utf-8',
        isAttachment: false,
        sandboxCsp: true,
      );
    }

    if (guessedMime != null) {
      return (
        contentType: guessedMime,
        isAttachment: false,
        sandboxCsp: false,
      );
    }

    return (
      contentType: 'application/octet-stream',
      isAttachment: true,
      sandboxCsp: true,
    );
  }

  void _applyPreviewSecurityHeaders(
    HttpResponse response, {
    required ({String contentType, bool isAttachment, bool sandboxCsp}) policy,
    required String fileName,
  }) {
    final disposition = policy.isAttachment ? 'attachment' : 'inline';
    final csp = policy.sandboxCsp ? "default-src 'none'; sandbox" : "default-src 'none'";
    response.headers
      ..set('content-type', policy.contentType)
      ..set('content-disposition', '$disposition; filename="${Uri.encodeComponent(fileName)}"')
      ..set('x-content-type-options', 'nosniff')
      ..set('content-security-policy', csp)
      ..set('referrer-policy', 'no-referrer')
      ..set('x-frame-options', 'DENY');
  }

  Future<void> _handlePreview(HttpRequest request, {required bool headOnly}) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_state!.permission == WebWorkspacePermission.uploadOnly) {
      return await request.respondJson(
        403,
        body: {'message': 'Upload-only mode: shared previews are disabled.', 'reason': 'upload_only'},
      );
    }

    final fileId = request.uri.queryParameters['fileId'];
    if (fileId == null) {
      return await request.respondJson(400, message: 'Missing fileId.');
    }

    final file = _state?.sharedFiles[fileId];
    if (file == null) {
      return await request.respondJson(404, message: 'Shared file not found.');
    }

    final fileName = p.posix.basename(file.fileName.replaceAll('\\', '/'));
    final policy = _resolvePreviewPolicy(fileName);
    final isInline = file.bytes != null;

    if (!isInline && file.path != null && file.path!.startsWith('content://')) {
      final uri = Uri.parse(file.path!);
      final size = await UriContent().getContentLength(uri);
      request.response.statusCode = HttpStatus.ok;
      _applyPreviewSecurityHeaders(request.response, policy: policy, fileName: fileName);
      request.response.headers.set(HttpHeaders.acceptRangesHeader, 'none');
      if (size != null && size >= 0) {
        request.response.headers.set('content-length', '$size');
      }
      if (headOnly) {
        await request.response.close();
        return;
      }
      final (sc, sub) = UriContent().getContentStream(uri).digested();
      try {
        await request.response.addStream(sc.stream);
      } finally {
        await request.response.close();
        await sub.cancel();
        await sc.close();
      }
      return;
    }

    final fileSize = isInline ? file.bytes!.length : await File(file.path!).length();
    final etag = 'W/"preview-$fileId-$fileSize-${file.lastModified?.millisecondsSinceEpoch ?? 0}"';
    final ifRangeHeaders = request.headers[HttpHeaders.ifRangeHeader];
    final ifRange = ifRangeHeaders != null && ifRangeHeaders.length == 1 ? ifRangeHeaders.first.trim() : null;
    final hasAmbiguousIfRange = ifRangeHeaders != null && ifRangeHeaders.length > 1;
    final ifRangeMatches = !hasAmbiguousIfRange &&
        (ifRange == null || ifRange.isEmpty || ifRange == etag || ifRange == etag.substring(2));
    final rangeHeaders = request.headers[HttpHeaders.rangeHeader];
    final singleRange = (ifRangeMatches && rangeHeaders != null && rangeHeaders.length == 1) ? rangeHeaders.first : null;
    final rangeResult = parseHttpRangeHeader(singleRange, fileSize);

    if (rangeResult.status == HttpRangeParseStatus.unsatisfiable) {
      request.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      _applyPreviewSecurityHeaders(request.response, policy: policy, fileName: fileName);
      request.response.headers
        ..set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..set(HttpHeaders.etagHeader, etag)
        ..set(HttpHeaders.contentRangeHeader, 'bytes */$fileSize');
      await request.response.close();
      return;
    }

    final range = rangeResult.range;
    request.response.statusCode = range != null ? HttpStatus.partialContent : HttpStatus.ok;
    _applyPreviewSecurityHeaders(request.response, policy: policy, fileName: fileName);
    request.response.headers
      ..set(HttpHeaders.etagHeader, etag)
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');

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
      if (isInline) {
        final payload = range != null
            ? Uint8List.sublistView(file.bytes!, range.start, range.end + 1)
            : file.bytes!;
        request.response.add(payload);
      } else {
        await request.response.addStream(
          _openLargeFileStream(file.path!, start: range?.start ?? 0, end: range?.end),
        );
      }
    } finally {
      await request.response.close();
    }
  }

  Future<void> _handleUploadInit(HttpRequest request) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_state!.permission == WebWorkspacePermission.readOnly) {
      return await request.respondJson(
        403,
        body: {'message': 'Read-only mode: uploads and clipboard push are disabled.', 'reason': 'read_only'},
      );
    }

    final Map<String, dynamic> body;
    final raw = await request.readStringBoundedOrRespond413(512 * 1024);
    if (raw == null) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return await request.respondJson(400, message: 'Request body malformed.');
      }
      body = decoded;
    } catch (_) {
      return await request.respondJson(400, message: 'Request body malformed.');
    }

    final senderNameRaw = body['senderName'];
    final senderLabel = (senderNameRaw is String && senderNameRaw.trim().isNotEmpty)
        ? senderNameRaw.trim()
        : request.deviceInfo;

    final rawFiles = body['files'];
    if (rawFiles is! List || rawFiles.isEmpty || rawFiles.length > maxWebWorkspaceFilesPerInit) {
      return await request.respondJson(400, message: 'Invalid files list.');
    }

    final validEntries = <({String fileName, int size})>[];
    for (final entry in rawFiles) {
      if (entry is! Map) {
        return await request.respondJson(400, message: 'Invalid file entry.');
      }
      final rawName = entry['fileName'];
      final rawSize = entry['size'];
      if (rawName is! String || rawSize is! int || rawSize < 0) {
        return await request.respondJson(400, message: 'Invalid file metadata.');
      }
      final safeName = sanitizeWorkspaceRelativePath(rawName);
      if (safeName == null) {
        return await request.respondJson(400, message: 'Invalid file name.');
      }
      validEntries.add((fileName: safeName, size: rawSize));
    }

    final current = _state!;
    final tokens = <String, String>{};
    final newItems = <String, WebWorkspaceReceivedItem>{};
    final approvalControllers = <StreamController<bool>>[];

    for (final valid in validEntries) {
      final fileId = _uuid.v4();
      final uploadToken = _uuid.v4();
      tokens[fileId] = uploadToken;

      final approvalController = current.autoAcceptUploads ? null : StreamController<bool>();
      if (approvalController != null) {
        approvalControllers.add(approvalController);
      }

      newItems[fileId] = WebWorkspaceReceivedItem(
        id: fileId,
        fileName: valid.fileName,
        size: valid.size,
        fileType: valid.fileName.guessFileType(),
        uploadToken: uploadToken,
        status: FileStatus.queue,
        senderLabel: senderLabel,
        senderIp: request.ip,
        timestamp: DateTime.now(),
        approvalHandler: approvalController,
      );
    }

    _updateState((s) {
      return s.copyWith(
        receivedFiles: {
          ...s.receivedFiles,
          ...newItems,
        },
      );
    });
    _broadcastReceivedUpdated();

    if (approvalControllers.isNotEmpty) {
      final startToken = current.shareToken;
      final batchCompleter = Completer<bool>();
      var approvedCount = 0;
      final subscriptions = <StreamSubscription<bool>>[];

      void completeBatch(bool accepted) {
        if (!batchCompleter.isCompleted) {
          batchCompleter.complete(accepted);
        }
      }

      for (final controller in approvalControllers) {
        subscriptions.add(
          controller.stream.listen(
            (accepted) {
              if (!accepted) {
                completeBatch(false);
                return;
              }
              approvedCount++;
              if (approvedCount == approvalControllers.length) {
                completeBatch(true);
              }
            },
            onDone: () {
              if (approvedCount < approvalControllers.length) {
                completeBatch(false);
              }
            },
            onError: (_, __) => completeBatch(false),
            cancelOnError: true,
          ),
        );
      }

      unawaited(
        request.response.done.then(
          (_) => completeBatch(false),
          onError: (_, __) => completeBatch(false),
        ),
      );

      final timeoutTimer = Timer(const Duration(minutes: 5), () => completeBatch(false));
      final acceptedAll = await batchCompleter.future;
      timeoutTimer.cancel();
      for (final sub in subscriptions) {
        unawaited(sub.cancel());
      }
      for (final controller in approvalControllers) {
        if (!controller.isClosed) {
          unawaited(controller.close());
        }
      }

      if (_state == null || _state!.shareToken != startToken || _state!.isExpired) {
        return;
      }
      if (!acceptedAll) {
        for (final id in newItems.keys) {
          _updateReceivedItem(
            id,
            (f) => f.copyWith(
              status: f.status == FileStatus.queue ? FileStatus.skipped : f.status,
              approvalHandler: null,
            ),
          );
        }
        _broadcastReceivedUpdated();
        try {
          await request.respondJson(403, body: {'message': 'Upload declined.', 'reason': 'rejected'});
        } catch (_) {}
        return;
      }
      for (final id in newItems.keys) {
        _updateReceivedItem(id, (f) => f.copyWith(approvalHandler: null));
      }
    }

    if (checkPlatform([TargetPlatform.android, TargetPlatform.iOS])) {
      try {
        await Permission.storage.request();
      } catch (_) {}
    }

    return await request.respondJson(
      200,
      body: {
        'files': tokens,
        'chunkSize': kDefaultWebUploadChunkSize,
      },
    );
  }

  Future<WebWorkspaceReceivedItem?> _validateChunkRequest(HttpRequest request) async {
    if (!await _authorizeRequest(request, verifyPin: false)) {
      return null;
    }

    if (_state!.permission == WebWorkspacePermission.readOnly) {
      await request.respondJson(
        403,
        body: {'message': 'Read-only mode: uploads and clipboard push are disabled.', 'reason': 'read_only'},
      );
      return null;
    }

    final fileId = request.uri.queryParameters['fileId'];
    final fileToken = request.uri.queryParameters['fileToken'];
    if (fileId == null || fileToken == null) {
      await request.respondJson(400, message: 'Missing fileId or fileToken.');
      return null;
    }

    final item = _state?.receivedFiles[fileId];
    if (item == null ||
        item.uploadToken != fileToken ||
        item.senderIp != request.ip ||
        (item.status != FileStatus.queue && item.status != FileStatus.sending)) {
      await request.respondJson(403, message: 'Invalid upload file token.');
      return null;
    }
    return item;
  }

  Future<ChunkedUploadSessionSnapshot> _ensureChunkedUpload(WebWorkspaceReceivedItem item) async {
    final existing = _chunkedStore.getStatus(item.id);
    if (existing != null) {
      return existing;
    }

    final current = _state!;
    final settings = server.ref.read(settingsProvider);
    final saveToGallery = checkPlatformWithGallery() && settings.saveToGallery;
    final shouldSaveToGallery = saveToGallery && (item.fileType == FileType.image || item.fileType == FileType.video);

    return _chunkedStore.initUpload(
      uploadId: item.id,
      destinationDirectory: current.destinationDirectory,
      fileName: item.fileName,
      expectedSize: item.size,
      saveToGallery: shouldSaveToGallery,
      isImage: item.fileType == FileType.image,
      androidSdkInt: server.ref.read(deviceInfoProvider).androidSdkInt,
      onProgress: (savedBytes) {
        server.ref.notifier(progressProvider).setProgress(
              sessionId: 'web_workspace',
              fileId: item.id,
              progress: item.size > 0 ? savedBytes / item.size : 1,
              fileSize: item.size >= 0 ? item.size : null,
            );
      },
    );
  }

  Future<void> _handleUploadStatus(HttpRequest request) async {
    final item = await _validateChunkRequest(request);
    if (item == null) {
      return;
    }
    try {
      final snapshot = await _ensureChunkedUpload(item);
      await request.respondJson(
        200,
        body: {
          'receivedBytes': snapshot.receivedBytes,
          'totalReceivedBytes': snapshot.totalReceivedBytes,
          'receivedRanges': snapshot.receivedRanges.map((r) => [r.start, r.end]).toList(),
          'expectedSize': snapshot.expectedSize,
          'chunkSize': kDefaultWebUploadChunkSize,
          'maxConcurrentChunks': maxWebWorkspaceConcurrentChunks,
        },
      );
    } on ChunkedUploadBusyException catch (e) {
      await request.respondJson(409, message: e.toString());
    }
  }

  Future<void> _handleUploadChunk(HttpRequest request) async {
    final item = await _validateChunkRequest(request);
    if (item == null) {
      return;
    }

    final offset = int.tryParse(request.uri.queryParameters['offset'] ?? '0');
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

    final latestItem = _state?.receivedFiles[item.id];
    if (latestItem == null ||
        _state?.isAcceptingRequests != true ||
        (latestItem.status != FileStatus.queue && latestItem.status != FileStatus.sending)) {
      return await request.respondJson(409, message: 'Upload item is no longer active.');
    }
    if (offset > 0 && _chunkedStore.getStatus(latestItem.id) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted.');
    }

    try {
      await _ensureChunkedUpload(latestItem);
      if (latestItem.status == FileStatus.queue) {
        _updateReceivedItem(latestItem.id, (f) => f.copyWith(status: FileStatus.sending, errorMessage: null));
        final sendingItem = _state?.receivedFiles[latestItem.id];
        if (sendingItem != null) {
          _broadcastReceivedItemUpdated(sendingItem);
        }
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

      final totalReceivedBytes = await _chunkedStore.appendChunkStream(
        uploadId: latestItem.id,
        offset: offset,
        stream: request,
        maxChunkBytes: kDefaultWebUploadChunkSize,
        onChunkTooLarge: send413,
        allowOutOfOrder: true,
        onBytesCommitted: (newBytes) {
          _updateState((s) => s.copyWith(totalBytesUp: s.totalBytesUp + newBytes));
        },
      );
      final latestSnap = _chunkedStore.getStatus(latestItem.id);
      return await request.respondJson(
        200,
        body: {
          'receivedBytes': latestSnap?.receivedBytes ?? totalReceivedBytes,
          'totalReceivedBytes': totalReceivedBytes,
        },
      );
    } on ChunkedUploadChunkTooLargeException {
      return;
    } on ChunkedUploadBusyException catch (e) {
      return await request.respondJson(409, message: e.toString());
    } on ChunkedUploadNotFoundException catch (e) {
      return await request.respondJson(404, message: e.toString());
    } on ChunkedUploadOffsetException catch (e) {
      return await request.respondJson(409, body: {'message': e.toString(), 'receivedBytes': e.expectedOffset});
    } on ChunkedUploadSizeException catch (e) {
      return await request.respondJson(400, message: e.message);
    }
  }

  Future<void> _handleUploadFinish(HttpRequest request) async {
    final item = await _validateChunkRequest(request);
    if (item == null) {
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
    String? raw;
    if (request.contentLength != 0) {
      raw = await request.readStringBoundedOrRespond413(16 * 1024);
      if (raw == null) {
        return;
      }
      if (raw.isNotEmpty && mimeType != 'application/json') {
        return await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Content-Type must be application/json.');
      }
    }
    if (expectedSha256 == null && raw != null) {
      try {
        if (raw.trim().isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['sha256'] is String) {
            expectedSha256 = decoded['sha256'] as String;
          }
        }
      } catch (_) {}
    }

    final latestItem = _state?.receivedFiles[item.id];
    if (latestItem == null ||
        _state?.isAcceptingRequests != true ||
        (latestItem.status != FileStatus.queue && latestItem.status != FileStatus.sending)) {
      return await request.respondJson(409, message: 'Upload item is no longer active.');
    }
    if (latestItem.size > 0 && _chunkedStore.getStatus(latestItem.id) == null) {
      return await request.respondJson(404, message: 'Chunked upload not found or aborted.');
    }

    try {
      await _ensureChunkedUpload(latestItem);
      final result = await _chunkedStore.finalize(
        uploadId: item.id,
        createdDirectories: _createdDirectories,
        expectedSha256: expectedSha256,
      );

      _updateReceivedItem(
        item.id,
        (f) => f.copyWith(
          status: FileStatus.finished,
          savedBytes: result.size,
          path: result.savedToGallery ? null : result.finalPath,
          savedToGallery: result.savedToGallery,
          sha256: result.sha256,
          errorMessage: null,
        ),
      );
      server.ref.notifier(progressProvider).setProgress(
            sessionId: 'web_workspace',
            fileId: item.id,
            progress: 1,
            fileSize: result.size,
          );
      final finishedItem = _state?.receivedFiles[item.id];
      if (finishedItem != null) {
        _broadcastReceivedItemUpdated(finishedItem);
      }

      unawaited(
        server.ref
            .redux(receiveHistoryProvider)
            .dispatchAsync(
              AddHistoryEntryAction(
                entryId: item.id,
                fileName: item.fileName,
                fileType: item.fileType,
                path: result.savedToGallery ? null : result.finalPath,
                savedToGallery: result.savedToGallery,
                isMessage: false,
                fileSize: result.size,
                senderAlias: item.senderLabel,
                senderDeviceType: DeviceType.web,
                sha256: result.sha256,
                timestamp: DateTime.now().toUtc(),
              ),
            ),
      );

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
      _updateReceivedItem(item.id, (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.toString()));
      _broadcastReceivedUpdated();
      return await request.respondJson(422, message: e.toString());
    } on ChunkedUploadSizeException catch (e) {
      _updateReceivedItem(item.id, (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.message));
      _broadcastReceivedUpdated();
      return await request.respondJson(400, message: e.message);
    } catch (e, st) {
      _logger.severe('Failed to finalize workspace upload', e, st);
      _updateReceivedItem(item.id, (f) => f.copyWith(status: FileStatus.failed, errorMessage: e.toString()));
      _broadcastReceivedUpdated();
      return await request.respondJson(500, message: 'Failed to finalize upload.');
    }
  }

  Future<void> _handleUploadAbort(HttpRequest request) async {
    final item = await _validateChunkRequest(request);
    if (item == null) {
      return;
    }

    await _chunkedStore.abort(item.id);
    _updateReceivedItem(item.id, (f) => f.copyWith(status: FileStatus.failed, errorMessage: 'Canceled by sender'));
    _broadcastReceivedUpdated();
    return await request.respondJson(200, body: {'status': 'aborted'});
  }

  Future<void> _handleClipboardPost(HttpRequest request) async {
    if (!await _authorizeRequest(request)) {
      return;
    }

    if (_state!.permission == WebWorkspacePermission.readOnly) {
      return await request.respondJson(
        403,
        body: {'message': 'Read-only mode: uploads and clipboard push are disabled.', 'reason': 'read_only'},
      );
    }

    final Map<String, dynamic> body;
    final raw = await request.readStringBoundedOrRespond413(256 * 1024);
    if (raw == null) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return await request.respondJson(400, message: 'Request body malformed.');
      }
      body = decoded;
    } catch (_) {
      return await request.respondJson(400, message: 'Request body malformed.');
    }

    final rawText = body['text'];
    if (rawText is! String || rawText.trim().isEmpty) {
      return await request.respondJson(400, message: 'Clipboard text cannot be empty.');
    }
    if (rawText.length > maxWebWorkspaceClipboardLength) {
      return await request.respondJson(400, message: 'Clipboard text too long.');
    }

    final senderNameRaw = body['senderName'];
    final senderLabel = (senderNameRaw is String && senderNameRaw.trim().isNotEmpty)
        ? senderNameRaw.trim()
        : request.deviceInfo;

    final entry = WebWorkspaceClipboardEntry(
      id: _uuid.v4(),
      text: rawText,
      fromHost: false,
      senderLabel: senderLabel,
      timestamp: DateTime.now(),
    );

    final shouldAutoCopy = _state?.autoCopyClipboard ?? false;
    _updateState((s) {
      return s.copyWith(
        clipboardEntries: [entry, ...s.clipboardEntries],
      );
    });

    if (shouldAutoCopy) {
      await _writeHostClipboard(rawText);
    }

    _broadcastClipboardAdded(entry);

    unawaited(
      server.ref
          .redux(receiveHistoryProvider)
          .dispatchAsync(
            AddHistoryEntryAction(
              entryId: entry.id,
              fileName: rawText,
              fileType: FileType.text,
              path: null,
              savedToGallery: false,
              isMessage: true,
              fileSize: utf8.encode(rawText).length,
              senderAlias: senderLabel,
              senderDeviceType: DeviceType.web,
              timestamp: DateTime.now().toUtc(),
            ),
          ),
    );

    return await request.respondJson(200, body: {'entry': entry.toJson()});
  }

  Future<void> initializeWebWorkspace({
    List<CrossFile> initialFiles = const [],
    Duration? expiry = defaultWebWorkspaceExpiry,
    WebWorkspacePermission permission = WebWorkspacePermission.bidirectional,
    bool autoCopyClipboard = true,
    bool autoAcceptUploads = true,
    String? pin,
    String? destinationDirectoryOverride,
  }) async {
    await clearWebWorkspace();

    final settings = server.ref.read(settingsProvider);
    final destDir = destinationDirectoryOverride ?? settings.destination ?? await getDefaultDestinationDirectory();

    final shared = <String, WebWorkspaceSharedItem>{};
    for (final file in initialFiles) {
      final id = _uuid.v4();
      shared[id] = WebWorkspaceSharedItem(
        id: id,
        fileName: file.name.normalizeRelativePath(),
        size: file.size,
        fileType: file.fileType,
        path: file.path,
        bytes: file.bytes != null ? Uint8List.fromList(file.bytes!) : null,
        lastModified: file.lastModified,
      );
    }

    final workspaceState = WebWorkspaceState(
      shareToken: _uuid.v4(),
      shortCode: generateShortCode(),
      shortCodeGuard: const ShortCodeGuardState(),
      pin: pin,
      pinAttempts: const {},
      expiresAt: expiry != null ? DateTime.now().add(expiry) : null,
      expiryDuration: expiry,
      permission: permission,
      autoCopyClipboard: autoCopyClipboard,
      autoAcceptUploads: autoAcceptUploads,
      destinationDirectory: destDir,
      sharedFiles: shared,
      kickedIps: const {},
      kickedClientIds: const {},
    );

    server.setState(
      (oldState) => oldState?.copyWith(webWorkspaceState: workspaceState),
    );

    await _startHttpWorkspaceServer();
  }

  Future<void> clearWebWorkspace() async {
    _sseHeartbeatTimer?.cancel();
    _sseHeartbeatTimer = null;

    final current = _state;
    // Clear state immediately so in-flight requests cannot pass token validation during async cleanup.
    server.setState(
      (oldState) => oldState?.copyWith(webWorkspaceState: null),
    );

    if (current != null) {
      for (final item in current.receivedFiles.values) {
        final c = item.approvalHandler;
        if (c != null && !c.isClosed) {
          c.add(false);
          await c.close();
        }
      }
    }

    _broadcastSse('session_closed', {'reason': 'closed'});
    final subs = _sseSubscribers.toList();
    _sseSubscribers.clear();
    for (final sub in subs) {
      await sub.close();
    }

    server.ref.notifier(progressProvider).removeSession('web_workspace');
    await _chunkedStore.cleanupAll();
    _createdDirectories.clear();
    _countedRangeDownloads.clear();
    await _stopHttpWorkspaceServer();
  }

  void addSharedFiles(List<CrossFile> files) {
    final current = _state;
    if (current == null || files.isEmpty) {
      return;
    }

    final next = Map<String, WebWorkspaceSharedItem>.from(current.sharedFiles);
    for (final file in files) {
      final id = _uuid.v4();
      next[id] = WebWorkspaceSharedItem(
        id: id,
        fileName: file.name.normalizeRelativePath(),
        size: file.size,
        fileType: file.fileType,
        path: file.path,
        bytes: file.bytes != null ? Uint8List.fromList(file.bytes!) : null,
        lastModified: file.lastModified,
      );
    }

    _updateState((s) => s.copyWith(sharedFiles: next));
    _broadcastSharedUpdated();
  }

  void removeSharedFile(String fileId) {
    final current = _state;
    if (current == null || !current.sharedFiles.containsKey(fileId)) {
      return;
    }
    final next = Map<String, WebWorkspaceSharedItem>.from(current.sharedFiles)..remove(fileId);
    _updateState((s) => s.copyWith(sharedFiles: next));
    _broadcastSharedUpdated();
  }

  void clearSharedFiles() {
    if (_state == null) {
      return;
    }
    _updateState((s) => s.copyWith(sharedFiles: const {}));
    _broadcastSharedUpdated();
  }

  void pushHostClipboard(String text) {
    if (_state == null || text.trim().isEmpty) {
      return;
    }
    final entry = WebWorkspaceClipboardEntry(
      id: _uuid.v4(),
      text: text,
      fromHost: true,
      senderLabel: _routeAlias.isNotEmpty ? _routeAlias : 'Host',
      timestamp: DateTime.now(),
    );
    _updateState((s) => s.copyWith(clipboardEntries: [entry, ...s.clipboardEntries]));
    _broadcastClipboardAdded(entry);
  }

  void clearClipboardEntries() {
    if (_state == null) {
      return;
    }
    _updateState((s) => s.copyWith(clipboardEntries: const []));
    _broadcastClipboardUpdated();
  }

  void setAutoCopyClipboard(bool enabled) {
    _updateState((s) => s.copyWith(autoCopyClipboard: enabled));
  }

  void setAutoAcceptUploads(bool enabled) {
    _updateState((s) => s.copyWith(autoAcceptUploads: enabled));
  }

  void setPin(String? pin) {
    final normalized = (pin == null || pin.trim().isEmpty) ? null : pin.trim();
    final previous = _state?.pin;
    _updateState((s) => s.copyWith(
      pin: normalized,
      pinAttempts: const {},
      connectedClients: (normalized != null && normalized != previous) ? const {} : s.connectedClients,
    ));
    if (normalized != null && normalized != previous && _sseSubscribers.isNotEmpty) {
      _broadcastSse('session_closed', {'reason': 'pin_changed'});
      final subs = _sseSubscribers.toList();
      _sseSubscribers.clear();
      for (final sub in subs) {
        unawaited(sub.close());
      }
    }
  }

  void setDestinationDirectory(String directoryPath) {
    _updateState((s) => s.copyWith(destinationDirectory: directoryPath));
  }

  void regenerateShortCode() {
    _updateState(
      (s) => s.copyWith(
        shortCode: generateShortCode(),
        shortCodeGuard: const ShortCodeGuardState(),
      ),
    );
  }

  Future<void> regenerateToken({Duration? expiry}) async {
    final current = _state;
    if (current == null) {
      return;
    }

    final nextExpires = expiry != null
        ? DateTime.now().add(expiry)
        : (current.expiresAt != null ? DateTime.now().add(defaultWebWorkspaceExpiry) : null);

    final updatedReceived = <String, WebWorkspaceReceivedItem>{};
    for (final entry in current.receivedFiles.entries) {
      final item = entry.value;
      if (item.status == FileStatus.queue || item.status == FileStatus.sending) {
        updatedReceived[entry.key] = item.copyWith(
          status: FileStatus.failed,
          errorMessage: 'Workspace link reset',
          approvalHandler: null,
        );
      } else {
        updatedReceived[entry.key] = item.copyWith(approvalHandler: null);
      }
    }

    // Rotate shareToken synchronously first so requests arriving during cleanup immediately fail validation.
    _updateState(
      (s) => s.copyWith(
        shareToken: _uuid.v4(),
        shortCode: generateShortCode(),
        shortCodeGuard: const ShortCodeGuardState(),
        pinAttempts: const {},
        expiresAt: nextExpires,
        expiryDuration: expiry ?? (nextExpires != null ? (current.expiryDuration ?? defaultWebWorkspaceExpiry) : null),
        receivedFiles: updatedReceived,
        connectedClients: const {},
        kickedIps: const {},
        kickedClientIds: const {},
      ),
    );

    _broadcastSse('session_closed', {'reason': 'reset'});
    final subs = _sseSubscribers.toList();
    _sseSubscribers.clear();
    for (final sub in subs) {
      await sub.close();
    }
    await _chunkedStore.cleanupAll();

    for (final item in current.receivedFiles.values) {
      final c = item.approvalHandler;
      if (c != null && !c.isClosed) {
        c.add(false);
        await c.close();
      }
    }
  }

  void acceptUpload(String fileId) {
    final c = _state?.receivedFiles[fileId]?.approvalHandler;
    if (c != null && !c.isClosed) {
      c.add(true);
      c.close(); // ignore: discarded_futures
    }
    _updateReceivedItem(fileId, (f) => f.copyWith(approvalHandler: null));
  }

  void declineUpload(String fileId) {
    final c = _state?.receivedFiles[fileId]?.approvalHandler;
    if (c != null && !c.isClosed) {
      c.add(false);
      c.close(); // ignore: discarded_futures
    }
    _updateReceivedItem(fileId, (f) => f.copyWith(status: FileStatus.skipped, approvalHandler: null));
    _broadcastReceivedUpdated();
  }

  void setPermission(WebWorkspacePermission permission) {
    final current = _state;
    if (current == null || current.permission == permission) {
      return;
    }
    _updateState((s) => s.copyWith(permission: permission));
    final updated = _state;
    if (updated != null) {
      _broadcastPolicyUpdated(updated, includeSharedFiles: true);
    }
  }

  void setExpiry(Duration? expiry) {
    final current = _state;
    if (current == null) {
      return;
    }
    _updateState(
      (s) => s.copyWith(
        expiryDuration: expiry,
        expiresAt: expiry != null ? DateTime.now().add(expiry) : null,
      ),
    );
    final updated = _state;
    if (updated != null) {
      _broadcastPolicyUpdated(updated);
    }
  }

  Future<void> kickClient(String clientId) async {
    final current = _state;
    if (current == null) {
      return;
    }
    final client = current.connectedClients[clientId];
    if (client == null) {
      return;
    }

    final targetSubs = _sseSubscribers.where((sub) => sub.clientId == clientId).toList();
    for (final sub in targetSubs) {
      _sseSubscribers.remove(sub);
      sub.sendEvent('session_closed', {'reason': 'kicked'});
      await sub.close();
    }

    final abortIds = <String>[];
    final updatedReceived = Map<String, WebWorkspaceReceivedItem>.from(current.receivedFiles);
    for (final entry in current.receivedFiles.entries) {
      final item = entry.value;
      if (item.senderIp == client.ip && (item.status == FileStatus.queue || item.status == FileStatus.sending)) {
        abortIds.add(item.id);
        final c = item.approvalHandler;
        if (c != null && !c.isClosed) {
          c.add(false);
          await c.close();
        }
        updatedReceived[entry.key] = item.copyWith(
          status: FileStatus.failed,
          errorMessage: 'Disconnected by host',
          approvalHandler: null,
        );
      }
    }

    _updateState((s) {
      final nextClients = Map<String, WebWorkspaceClient>.from(s.connectedClients)..remove(clientId);
      final nextKickedIps = Set<String>.from(s.kickedIps);
      if (client.ip.isNotEmpty) {
        nextKickedIps.add(client.ip);
      }
      final nextKickedIds = Set<String>.from(s.kickedClientIds)..add(clientId);
      return s.copyWith(
        connectedClients: nextClients,
        kickedIps: nextKickedIps,
        kickedClientIds: nextKickedIds,
        receivedFiles: updatedReceived,
      );
    });

    for (final id in abortIds) {
      await _chunkedStore.abort(id);
    }

    _broadcastSse('clients_updated', {'connectedCount': _state?.connectedClients.length ?? 0});
    if (abortIds.isNotEmpty) {
      _broadcastReceivedUpdated();
    }
  }

  void _broadcastPolicyUpdated(WebWorkspaceState s, {bool includeSharedFiles = false}) {
    final shared = s.permission == WebWorkspacePermission.uploadOnly
        ? const <Map<String, dynamic>>[]
        : s.sharedFiles.values.map((f) => f.toJsonSummary()).toList();
    _broadcastSse('policy_updated', {
      'expiresAtMs': s.expiresAt?.millisecondsSinceEpoch,
      'serverNowMs': DateTime.now().millisecondsSinceEpoch,
      'permission': s.permission.name,
      if (includeSharedFiles) 'sharedFiles': shared,
    });
  }

  void _broadcastSharedUpdated() {
    final s = _state;
    if (s == null) return;
    final shared = s.permission == WebWorkspacePermission.uploadOnly
        ? const <Map<String, dynamic>>[]
        : s.sharedFiles.values.map((f) => f.toJsonSummary()).toList();
    _broadcastSse('shared_updated', {
      'sharedFiles': shared,
      'totalBytesDown': s.totalBytesDown,
    });
  }

  void _broadcastReceivedUpdated() {
    final s = _state;
    if (s == null) return;
    _broadcastSse('received_updated', {
      'mode': 'replace',
      'receivedFiles': s.receivedFiles.values.map((f) => f.toJsonSummary()).toList(),
      'totalBytesUp': s.totalBytesUp,
    });
  }

  void _broadcastReceivedItemUpdated(WebWorkspaceReceivedItem item) {
    final s = _state;
    if (s == null) return;
    _broadcastSse('received_updated', {
      'mode': 'delta',
      'item': item.toJsonSummary(),
      'totalBytesUp': s.totalBytesUp,
    });
  }

  void _broadcastClipboardUpdated() {
    final s = _state;
    if (s == null) return;
    _broadcastSse('clipboard_updated', {
      'mode': 'replace',
      'clipboardEntries': s.clipboardEntries.map((e) => e.toJson()).toList(),
    });
  }

  void _broadcastClipboardAdded(WebWorkspaceClipboardEntry entry) {
    if (_state == null) return;
    _broadcastSse('clipboard_updated', {
      'mode': 'delta',
      'entry': entry.toJson(),
    });
  }

  void _updateState(WebWorkspaceState Function(WebWorkspaceState old) updater) {
    server.setState((oldState) {
      final current = oldState?.webWorkspaceState;
      if (oldState == null || current == null) {
        return oldState;
      }
      return oldState.copyWith(webWorkspaceState: updater(current));
    });
  }

  void _updateReceivedItem(
    String fileId,
    WebWorkspaceReceivedItem Function(WebWorkspaceReceivedItem old) updater,
  ) {
    _updateState((s) {
      final existing = s.receivedFiles[fileId];
      if (existing == null) {
        return s;
      }
      return s.copyWith(
        receivedFiles: {
          ...s.receivedFiles,
          fileId: updater(existing),
        },
      );
    });
  }
}
