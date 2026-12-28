import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/short_code_client.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';

import '../../mocks.mocks.dart';

class _TestSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _initial;

  _TestSettingsService(this._initial);

  @override
  SettingsState init() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['127.0.0.1'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<({int statusCode, HttpHeaders headers, List<int> body, String? location})> _httpRequest({
  required String method,
  required Uri uri,
  Object? jsonBody,
  List<int>? rawBody,
  String? rawTextBody,
  String? contentTypeOverride,
  Map<String, String> extraHeaders = const {},
  String? rangeHeader,
  bool followRedirects = true,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    req.followRedirects = followRedirects;
    extraHeaders.forEach(req.headers.set);
    if (rangeHeader != null) {
      req.headers.set(HttpHeaders.rangeHeader, rangeHeader);
    }
    if (jsonBody != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(jsonBody));
    } else if (rawTextBody != null) {
      if (contentTypeOverride != null) {
        req.headers.contentType = ContentType.parse(contentTypeOverride);
      }
      req.write(rawTextBody);
    } else if (rawBody != null) {
      req.headers.contentType = contentTypeOverride != null ? ContentType.parse(contentTypeOverride) : ContentType.binary;
      req.add(rawBody);
    } else if (contentTypeOverride != null) {
      req.headers.contentType = ContentType.parse(contentTypeOverride);
    }
    final res = await req.close();
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
    }
    return (
      statusCode: res.statusCode,
      headers: res.headers,
      body: bytes,
      location: res.headers.value(HttpHeaders.locationHeader),
    );
  } finally {
    client.close(force: true);
  }
}

class _WorkspaceHarness {
  final Directory tempDir;
  final RefenaContainer container;
  final SimpleServer simpleServer;
  final int port;
  final WebWorkspaceController workspaceController;
  final ShortCodeController shortCodeController;
  final List<String> hostClipboardWrites;
  ServerState? serverState;

  _WorkspaceHarness._({
    required this.tempDir,
    required this.container,
    required this.simpleServer,
    required this.port,
    required this.workspaceController,
    required this.shortCodeController,
    required this.hostClipboardWrites,
    required this.serverState,
  });

  static Future<_WorkspaceHarness> start({
    bool https = false,
    String? trustedProxySecret,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('web_workspace_test_');
    final mockPersistence = MockPersistenceService();
    when(mockPersistence.isSaveToHistory()).thenReturn(true);
    when(mockPersistence.getReceiveHistory()).thenReturn([]);

    final settingsState = SettingsState(
      showToken: 'show-token',
      alias: 'HostPC',
      theme: ThemeMode.system,
      colorMode: ColorMode.system,
      locale: null,
      port: 0,
      networkWhitelist: null,
      networkBlacklist: null,
      networkExcludeVpnInterfaces: true,
      multicastGroup: defaultMulticastGroup,
      destination: tempDir.path,
      saveToGallery: false,
      saveToHistory: true,
      quickSave: false,
      quickSaveFromFavorites: false,
      receivePin: null,
      minimizeToTray: false,
      https: https,
      sendMode: SendMode.single,
      saveWindowPlacement: false,
      enableAnimations: true,
      deviceType: DeviceType.desktop,
      deviceModel: 'Windows',
      avatarUrl: null,
      shareViaLinkAutoAccept: false,
      discoveryTimeout: 500,
      advancedSettings: false,
    );

    final container = RefenaContainer(
      overrides: [
        settingsProvider.overrideWithNotifier((_) => _TestSettingsService(settingsState)),
        deviceInfoProvider.overrideWithBuilder(
          (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
        ),
        localIpProvider.overrideWithNotifier((_) => _TestLocalIpService()),
        avatarLocalProvider.overrideWithNotifier((_) => _TestAvatarLocalService()),
        receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(mockPersistence)),
      ],
    );

    final clipboardWrites = <String>[];
    late _WorkspaceHarness harness;
    late final ServerUtils serverUtils;
    serverUtils = ServerUtils(
      refFunc: () => container,
      getState: () => harness.serverState!,
      getStateOrNull: () => harness.serverState,
      setState: (builder) => harness.serverState = builder(harness.serverState),
    );

    Future<String> loadAsset(String assetPath) async {
      if (assetPath.endsWith('error-403.html')) return 'ASSET:403';
      if (assetPath.endsWith('code.html')) return 'ASSET:CODE';
      if (assetPath.endsWith('workspace.html')) return 'ASSET:WORKSPACE';
      if (assetPath.endsWith('workspace-app.js')) return 'ASSET:WORKSPACE_JS';
      return 'ASSET:OTHER';
    }

    final workspaceController = WebWorkspaceController(
      serverUtils,
      loadAsset: loadAsset,
      writeHostClipboard: (text) async => clipboardWrites.add(text),
    );
    final shortCodeController = ShortCodeController(
      serverUtils,
      loadAsset: loadAsset,
      getHttpWorkspacePort: () => workspaceController.httpWorkspacePort,
    );

    final router = SimpleServerRouteBuilder();
    workspaceController.installRoutes(router: router, alias: 'HostPC');
    shortCodeController.installRoutes(router: router, alias: 'HostPC', scope: ShortCodeScope.all);

    final httpServer = await HttpServer.bind('127.0.0.1', 0);
    final simpleServer = SimpleServer.start(
      server: httpServer,
      routes: router,
      trustedProxySecret: trustedProxySecret,
    );

    harness = _WorkspaceHarness._(
      tempDir: tempDir,
      container: container,
      simpleServer: simpleServer,
      port: httpServer.port,
      workspaceController: workspaceController,
      shortCodeController: shortCodeController,
      hostClipboardWrites: clipboardWrites,
      serverState: ServerState(
        httpServer: simpleServer,
        alias: 'HostPC',
        port: httpServer.port,
        https: https,
        session: null,
        webSendState: null,
        webReceiveState: null,
        webWorkspaceState: null,
        pinAttempts: const {},
      ),
    );

    return harness;
  }

  Uri uri(String path, [Map<String, String>? query]) {
    return Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);
  }

  Future<void> dispose() async {
    await workspaceController.clearWebWorkspace();
    await simpleServer.close();
    container.disposeContainer();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

void main() {
  group('WebWorkspaceController integration', () {
    test('resolves 6-digit short code to /workspace and enforces PIN lock on info & endpoints', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        pin: '2580',
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final ws = harness.serverState!.webWorkspaceState!;

      // Short code path redirects to /workspace?token=...
      final redirect = await _httpRequest(
        method: 'GET',
        uri: harness.uri('/${ws.shortCode}'),
        followRedirects: false,
      );
      expect(redirect.statusCode, 302);
      expect(redirect.location, '$webWorkspacePageRoute?token=${ws.shareToken}');

      // Info without PIN returns locked:true + slang i18n dictionary
      final lockedInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': ws.shareToken}),
      );
      expect(lockedInfo.statusCode, 200);
      final lockedJson = jsonDecode(utf8.decode(lockedInfo.body)) as Map<String, dynamic>;
      expect(lockedJson['locked'], isTrue);
      expect(lockedJson['i18n'], isA<Map<String, dynamic>>());
      final lockedI18n = lockedJson['i18n'] as Map<String, dynamic>;
      expect(lockedI18n['pinTitle'], isNotEmpty);
      expect(lockedI18n['retryFailed'], isNotEmpty);
      expect(lockedI18n['reconnect'], isNotEmpty);

      // Clipboard without PIN rejected with 401
      final unauthClip = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': ws.shareToken}),
        jsonBody: {'text': 'hello'},
      );
      expect(unauthClip.statusCode, 401);

      // Info with right PIN returns full unlocked snapshot + slang i18n dictionary
      final unlockedInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': ws.shareToken, 'pin': '2580'}),
      );
      expect(unlockedInfo.statusCode, 200);
      final unlockedJson = jsonDecode(utf8.decode(unlockedInfo.body)) as Map<String, dynamic>;
      expect(unlockedJson['locked'], isFalse);
      expect(unlockedJson['i18n'], isA<Map<String, dynamic>>());
      final unlockedI18n = unlockedJson['i18n'] as Map<String, dynamic>;
      expect(unlockedI18n['brand'], isNotEmpty);
      expect(unlockedI18n['tabUpload'], isNotEmpty);
      expect(unlockedI18n['pasteHint'], isNotEmpty);
    });

    test('supports Range 206 download, folder ZIP download, chunked upload with resume & SHA-256', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      final shareBytes = List<int>.generate(1024, (i) => (i * 7 + 1) & 0xFF);
      final shareDiskFile = File('${harness.tempDir.path}${Platform.pathSeparator}shared.bin');
      await shareDiskFile.writeAsBytes(shareBytes);

      await harness.workspaceController.initializeWebWorkspace(
        initialFiles: [
          CrossFile(
            name: 'photos/shared.bin',
            fileType: FileType.other,
            size: shareBytes.length,
            thumbnail: null,
            asset: null,
            path: shareDiskFile.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
          CrossFile(
            name: 'other/note.txt',
            fileType: FileType.text,
            size: 5,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: utf8.encode('hello'),
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        destinationDirectoryOverride: harness.tempDir.path,
      );

      final token = harness.serverState!.webWorkspaceState!.shareToken;
      final sharedIds = harness.serverState!.webWorkspaceState!.sharedFiles.keys.toList();

      // 206 partial download
      final partRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceDownloadRoute, {'token': token, 'fileId': sharedIds.first}),
        rangeHeader: 'bytes=100-199',
      );
      expect(partRes.statusCode, HttpStatus.partialContent);
      expect(partRes.body, shareBytes.sublist(100, 200));

      // Folder-filtered ZIP download
      final zipRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceDownloadZipRoute, {'token': token, 'folder': 'photos'}),
      );
      expect(zipRes.statusCode, HttpStatus.ok);
      final decoded = ZipDecoder().decodeBytes(zipRes.body);
      expect(decoded.files.map((f) => f.name).toList(), ['photos/shared.bin']);
      expect(decoded.files.first.content, shareBytes);

      // Chunked upload + resume + SHA-256
      final uploadPayload = utf8.encode('Workspace-Chunked-Upload-Payload-1234567890');
      final uploadHash = sha256.convert(uploadPayload).toString();
      final initRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'senderName': 'Pixel 9',
          'files': [
            {'fileName': 'camera.jpg', 'size': uploadPayload.length},
          ],
        },
      );
      expect(initRes.statusCode, 200);
      final initJson = jsonDecode(utf8.decode(initRes.body)) as Map<String, dynamic>;
      final fileMap = initJson['files'] as Map<String, dynamic>;
      final fileId = fileMap.keys.single;
      final fileToken = fileMap[fileId] as String;

      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {
          'token': token,
          'fileId': fileId,
          'fileToken': fileToken,
          'offset': '0',
        }),
        rawBody: uploadPayload.sublist(0, 15),
      );

      final statusRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceUploadStatusRoute, {
          'token': token,
          'fileId': fileId,
          'fileToken': fileToken,
        }),
      );
      expect((jsonDecode(utf8.decode(statusRes.body)) as Map<String, dynamic>)['receivedBytes'], 15);

      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {
          'token': token,
          'fileId': fileId,
          'fileToken': fileToken,
          'offset': '15',
        }),
        rawBody: uploadPayload.sublist(15),
      );

      final finRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {
          'token': token,
          'fileId': fileId,
          'fileToken': fileToken,
        }),
        jsonBody: {'sha256': uploadHash},
      );
      expect(finRes.statusCode, 200);

      final received = harness.serverState!.webWorkspaceState!.receivedFiles[fileId]!;
      expect(received.status, FileStatus.finished);
      expect(received.sha256, uploadHash);
      expect(await File(received.path!).readAsBytes(), uploadPayload);
    });

    test('streams live SSE events and respects autoCopyClipboard toggle', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        autoCopyClipboard: true,
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;

      // Connect SSE client
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final sseReq = await client.getUrl(harness.uri(webWorkspaceEventsRoute, {'token': token}));
      final sseRes = await sseReq.close();
      expect(sseRes.statusCode, 200);
      expect(sseRes.headers.contentType?.mimeType, 'text/event-stream');

      final sseChunks = <String>[];
      final sseSub = utf8.decoder.bind(sseRes).listen(sseChunks.add);
      addTearDown(sseSub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      final initialSse = sseChunks.join();
      expect(initialSse, contains('retry: 3000\n\n'));
      expect(initialSse, contains('event: init'));

      // Host pushes clipboard -> SSE receives clipboard_updated
      harness.workspaceController.pushHostClipboard('https://pulsedrop.local');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final joined1 = sseChunks.join();
      expect(joined1, contains('event: clipboard_updated'));
      expect(joined1, contains('https://pulsedrop.local'));

      // Phone posts clipboard with autoCopyClipboard=true -> writes host clipboard
      final post1 = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': token}),
        jsonBody: {'senderName': 'iPhone', 'text': 'OTP: 482910'},
      );
      expect(post1.statusCode, 200);
      expect(harness.hostClipboardWrites, ['OTP: 482910']);

      // Toggle autoCopyClipboard=false -> does not overwrite host clipboard
      harness.workspaceController.setAutoCopyClipboard(false);
      final post2 = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': token}),
        jsonBody: {'senderName': 'iPhone', 'text': 'Second message'},
      );
      expect(post2.statusCode, 200);
      expect(harness.hostClipboardWrites, ['OTP: 482910']);

      // Clear closes SSE cleanly with session_closed
      await harness.workspaceController.clearWebWorkspace();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(sseChunks.join(), contains('event: session_closed'));
    });

    test('rejects dangerous URI schemes in clipboard isLink, maps workspace in ShortCodeClient, and handles 400/422/abort/regenerateToken', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        autoAcceptUploads: true,
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final ws = harness.serverState!.webWorkspaceState!;

      // ShortCodeClient resolves workspace mode & direct link
      final resolved = await ShortCodeClient().resolveOnHost(
        scheme: 'http',
        host: '127.0.0.1',
        port: harness.port,
        code: ws.shortCode,
      );
      expect(resolved.status, ShortCodeResolveStatus.matched);
      expect(resolved.mode, ShortCodeTargetMode.workspace);
      expect(resolved.token, ws.shareToken);

      final parsedLink = ShortCodeClient.tryParseDirectLink(
        'http://127.0.0.1:${harness.port}/workspace?token=${ws.shareToken}',
      );
      expect(parsedLink?.mode, ShortCodeTargetMode.workspace);
      expect(parsedLink?.token, ws.shareToken);

      // Dangerous clipboard schemes must NOT be marked as isLink
      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': ws.shareToken}),
        jsonBody: {'text': 'javascript:alert(document.domain)'},
      );
      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': ws.shareToken}),
        jsonBody: {'text': 'data:text/html,<script>alert(1)</script>'},
      );
      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': ws.shareToken}),
        jsonBody: {'text': 'https://pulsedrop.app/guide'},
      );
      final clipEntries = harness.serverState!.webWorkspaceState!.clipboardEntries;
      expect(clipEntries.firstWhere((e) => e.text.startsWith('javascript:')).isLink, isFalse);
      expect(clipEntries.firstWhere((e) => e.text.startsWith('data:')).isLink, isFalse);
      expect(clipEntries.firstWhere((e) => e.text.startsWith('https://')).isLink, isTrue);

      // Incomplete finish returns 400 and marks file status as failed (not stuck in sending)
      final initRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': ws.shareToken}),
        jsonBody: {
          'files': [
            {'fileName': 'incomplete.bin', 'size': 100},
            {'fileName': 'to_abort.bin', 'size': 50},
          ],
        },
      );
      final filesMap = (jsonDecode(utf8.decode(initRes.body)) as Map<String, dynamic>)['files'] as Map<String, dynamic>;
      final incId = filesMap.keys.first;
      final incToken = filesMap[incId] as String;
      final abortId = filesMap.keys.last;
      final abortToken = filesMap[abortId] as String;

      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {
          'token': ws.shareToken,
          'fileId': incId,
          'fileToken': incToken,
          'offset': '0',
        }),
        rawBody: [1, 2, 3],
      );
      final badFinish = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {
          'token': ws.shareToken,
          'fileId': incId,
          'fileToken': incToken,
        }),
      );
      expect(badFinish.statusCode, 400);
      expect(harness.serverState!.webWorkspaceState!.receivedFiles[incId]!.status, FileStatus.failed);

      // Abort second upload cleans up .part and marks failed
      await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {
          'token': ws.shareToken,
          'fileId': abortId,
          'fileToken': abortToken,
          'offset': '0',
        }),
        rawBody: [4, 5, 6],
      );
      final abortRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadAbortRoute, {
          'token': ws.shareToken,
          'fileId': abortId,
          'fileToken': abortToken,
        }),
      );
      expect(abortRes.statusCode, 200);
      expect(harness.serverState!.webWorkspaceState!.receivedFiles[abortId]!.status, FileStatus.failed);
      expect(harness.serverState!.webWorkspaceState!.hasActiveUploads, isFalse);

      // regenerateToken invalidates old token cleanly
      final oldToken = ws.shareToken;
      await harness.workspaceController.regenerateToken();
      expect(harness.serverState!.webWorkspaceState!.shareToken, isNot(oldToken));
      final oldInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': oldToken}),
      );
      expect(oldInfo.statusCode, 403);
    });

    test('enforces PIN lockout even when right PIN is later submitted, blocks >8MiB chunks with 413, and workspace.html forwards ?token=', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        pin: '4321',
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;

      // 1. workspace.html injects ?token= when loading /workspace-app.js
      final workspaceHtml = await File('assets/web/workspace.html').readAsString();
      expect(workspaceHtml, isNot(contains('<script src="/workspace-app.js"></script>')));
      expect(workspaceHtml, contains('/workspace-app.js'));
      expect(workspaceHtml, contains('token='));

      // 2. 3 wrong PIN guesses lock out the IP; subsequent RIGHT PIN must still return 429
      for (var i = 0; i < 3; i++) {
        final bad = await _httpRequest(
          method: 'GET',
          uri: harness.uri(webWorkspaceInfoRoute, {'token': token, 'pin': '000$i'}),
        );
        expect(bad.statusCode, i == 2 ? 429 : 401);
      }
      final rightAfterLockout = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': token, 'pin': '4321'}),
      );
      expect(rightAfterLockout.statusCode, 429);

      // Reset lockout and test >8 MiB chunk rejection (413)
      harness.workspaceController.setPin('4321');
      final initRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token, 'pin': '4321'}),
        jsonBody: {
          'senderName': 'Attacker',
          'files': [
            {'fileName': 'huge.bin', 'size': 9 * 1024 * 1024},
          ],
        },
      );
      expect(initRes.statusCode, 200);
      final filesMap = (jsonDecode(utf8.decode(initRes.body)) as Map<String, dynamic>)['files'] as Map<String, dynamic>;
      final fileId = filesMap.keys.single;
      final fileToken = filesMap[fileId] as String;

      final sock = await Socket.connect('127.0.0.1', harness.port);
      try {
        final uri = harness.uri(webWorkspaceUploadChunkRoute, {
          'token': token,
          'pin': '4321',
          'fileId': fileId,
          'fileToken': fileToken,
          'offset': '0',
        });
        final responseFuture = utf8.decodeStream(sock).timeout(const Duration(seconds: 10));
        try {
          sock.write(
            'POST ${uri.path}?${uri.query} HTTP/1.1\r\n'
            'Host: 127.0.0.1:${harness.port}\r\n'
            'Content-Type: application/octet-stream\r\n'
            'Transfer-Encoding: chunked\r\n'
            'Connection: close\r\n'
            '\r\n',
          );
          final oneMb = List<int>.filled(1024 * 1024, 0x33);
          final chunkHeader = utf8.encode('${oneMb.length.toRadixString(16)}\r\n');
          final chunkTrailer = utf8.encode('\r\n');
          for (var i = 0; i < 8; i++) {
            sock.add(chunkHeader);
            sock.add(oneMb);
            sock.add(chunkTrailer);
          }
          // Send 64 extra bytes + EOF cleanly to exceed 8 MiB
          sock.write('40\r\n${'A' * 64}\r\n0\r\n\r\n');
          await sock.flush();
        } on SocketException catch (_) {
          // Server may abort connection immediately upon exceeding 8 MiB after writing 413.
        }
        final rawResponse = await responseFuture;
        expect(rawResponse, startsWith('HTTP/1.1 413'));
      } finally {
        await sock.close();
      }
    });

    test('short-circuits manual approval on first decline and rejects offset > 0 chunk after abort with 404', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        autoAcceptUploads: false,
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;

      // 1) Multi-file manual approval: declining the first file immediately resolves the pending HTTP init request
      final initFuture = _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'fileName': 'a.bin', 'size': 16},
            {'fileName': 'b.bin', 'size': 16},
          ],
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final pendingIds = harness.serverState!.webWorkspaceState!.receivedFiles.keys.toList();
      expect(pendingIds, hasLength(2));

      harness.workspaceController.declineUpload(pendingIds.first);
      final initRes = await initFuture.timeout(const Duration(seconds: 2));
      expect(initRes.statusCode, HttpStatus.forbidden);
      for (final id in pendingIds) {
        final item = harness.serverState!.webWorkspaceState!.receivedFiles[id]!;
        expect(item.status, FileStatus.skipped);
        expect(item.approvalHandler, isNull);
      }

      // 2) Switch to auto-accept, init, and verify offset > 0 chunk without existing chunked session returns 404
      harness.workspaceController.setAutoAcceptUploads(true);
      final okInit = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'fileName': 'recheck.bin', 'size': 100},
          ],
        },
      );
      final filesMap = (jsonDecode(utf8.decode(okInit.body)) as Map<String, dynamic>)['files'] as Map<String, dynamic>;
      final fid = filesMap.keys.single;
      final ftok = filesMap[fid] as String;

      final orphanChunk = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {'token': token, 'fileId': fid, 'fileToken': ftok, 'offset': '10'}),
        rawBody: List.filled(10, 2),
      );
      expect(orphanChunk.statusCode, HttpStatus.notFound);

      final orphanFinish = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {'token': token, 'fileId': fid, 'fileToken': ftok}),
      );
      expect(orphanFinish.statusCode, HttpStatus.notFound);

      final c0 = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadChunkRoute, {'token': token, 'fileId': fid, 'fileToken': ftok, 'offset': '0'}),
        rawBody: List.filled(10, 1),
      );
      expect(c0.statusCode, 200);
      await harness.workspaceController.clearWebWorkspace();
    });

    test('setPin disconnects existing SSE subscribers with pin_changed', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final sseReq = await client.getUrl(harness.uri(webWorkspaceEventsRoute, {'token': token}));
      final sseRes = await sseReq.close();
      final chunks = <String>[];
      final sub = utf8.decoder.bind(sseRes).listen(chunks.add);
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      harness.workspaceController.setPin('9876');
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final combined = chunks.join();
      expect(combined, contains('event: session_closed'));
      expect(combined, contains('pin_changed'));
      expect(harness.serverState!.webWorkspaceState!.connectedClients, isEmpty);
    });

    test('shares PIN lockout bucket across rotating IPv6 /64 interface IDs on /workspace/info and enforces JSON/CSRF on finish & clipboard', () async {
      const proxySecret = 'ws-ipv6-secret';
      final harness = await _WorkspaceHarness.start(trustedProxySecret: proxySecret);
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        pin: '2580',
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;

      // Attempts 1..3 from distinct IPv6 /64 IIDs share the same /64 rate-limit key
      for (var i = 1; i <= 3; i++) {
        final res = await _httpRequest(
          method: 'GET',
          uri: harness.uri(webWorkspaceInfoRoute, {'token': token, 'pin': '000$i'}),
          extraHeaders: {
            kProxySecretHeader: proxySecret,
            kProxyClientIpHeader: '2409:8a00:1:2::$i',
            kProxyClientProtoHeader: 'http',
          },
        );
        expect(res.statusCode, i == 3 ? 429 : 401);
      }

      // Attempt 4 from yet another IID in the same /64 — even with the RIGHT PIN — must be locked out (429)
      final locked = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': token, 'pin': '2580'}),
        extraHeaders: {
          kProxySecretHeader: proxySecret,
          kProxyClientIpHeader: '2409:8a00:1:2::4',
          kProxyClientProtoHeader: 'http',
        },
      );
      expect(locked.statusCode, 429);

      // Clear PIN for CSRF/Content-Type checks on upload/finish & clipboard
      harness.workspaceController.setPin(null);

      final crossClip = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': token}),
        jsonBody: {'text': 'hi'},
        extraHeaders: {'sec-fetch-site': 'cross-site'},
      );
      expect(crossClip.statusCode, HttpStatus.forbidden);

      final textClip = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': token}),
        rawTextBody: '{"text":"hi"}',
        contentTypeOverride: 'text/plain',
      );
      expect(textClip.statusCode, HttpStatus.unsupportedMediaType);

      // upload/finish rejects non-JSON non-empty payload with 415 while still allowing empty-body finish
      final initRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'fileName': 'empty.txt', 'size': 0},
          ],
        },
      );
      expect(initRes.statusCode, 200);
      final filesMap = (jsonDecode(utf8.decode(initRes.body)) as Map<String, dynamic>)['files'] as Map<String, dynamic>;
      final fid = filesMap.keys.single;
      final ftok = filesMap[fid] as String;

      final badFinishCt = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {'token': token, 'fileId': fid, 'fileToken': ftok}),
        rawBody: utf8.encode('not-json'),
        contentTypeOverride: 'application/octet-stream',
      );
      expect(badFinishCt.statusCode, HttpStatus.unsupportedMediaType);

      final emptyFinishOk = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {'token': token, 'fileId': fid, 'fileToken': ftok}),
      );
      expect(emptyFinishOk.statusCode, HttpStatus.ok);
    });

    test('sanitizeWorkspaceRelativePath validates safe folder paths and rejects traversal/illegal inputs', () {
      expect(sanitizeWorkspaceRelativePath('photo.jpg'), 'photo.jpg');
      expect(sanitizeWorkspaceRelativePath('album/2026/photo.jpg'), 'album/2026/photo.jpg');
      expect(
        sanitizeWorkspaceRelativePath(List.generate(16, (i) => 'd$i').join('/')),
        isNotNull,
      );

      final invalidInputs = [
        '',
        '   ',
        '../secret.txt',
        'a/../b.txt',
        'a/..',
        '.',
        'a/./b.txt',
        r'a\b.txt',
        '/abs/path.txt',
        'trailing/',
        'a//b.txt',
        r'C:\Users\a.txt',
        'C:rel.txt',
        'null\x00byte.txt',
        'ctrl\nchar.txt',
        'bad*char.txt',
        'bad?char.txt',
        'bad"char.txt',
        'bad<char.txt',
        'bad>char.txt',
        'bad|char.txt',
        'dir/a:b',
        r'foo.txt:$DATA',
        List.generate(17, (i) => 'd$i').join('/'),
        'a' * 513,
      ];
      for (final bad in invalidInputs) {
        expect(sanitizeWorkspaceRelativePath(bad), isNull, reason: 'Should reject "$bad"');
      }
    });

    test('/workspace/preview supports Range 206 media and forces active-doc extensions to sandboxed text/plain', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      final videoBytes = List<int>.generate(512, (i) => (i * 5 + 9) & 0xFF);
      final videoFile = File('${harness.tempDir.path}${Platform.pathSeparator}clip.mp4');
      await videoFile.writeAsBytes(videoBytes);

      final activePayload = utf8.encode('<svg onload="alert(1)"><script>alert(document.cookie)</script></svg>');
      final dangerousFiles = <CrossFile>[];
      for (final name in [
        'evil.html',
        'page.htm',
        'doc.xhtml',
        'icon.svg',
        'feed.xml',
        'app.js',
        'style.css',
        'notes.txt',
      ]) {
        dangerousFiles.add(
          CrossFile(
            name: name,
            fileType: FileType.text,
            size: activePayload.length,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: activePayload,
            lastModified: null,
            lastAccessed: null,
          ),
        );
      }

      await harness.workspaceController.initializeWebWorkspace(
        initialFiles: [
          CrossFile(
            name: 'media/clip.mp4',
            fileType: FileType.video,
            size: videoBytes.length,
            thumbnail: null,
            asset: null,
            path: videoFile.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
          CrossFile(
            name: 'thumb.png',
            fileType: FileType.image,
            size: 4,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: const [0x89, 0x50, 0x4E, 0x47],
            lastModified: null,
            lastAccessed: null,
          ),
          CrossFile(
            name: 'manual.pdf',
            fileType: FileType.pdf,
            size: 4,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: utf8.encode('%PDF'),
            lastModified: null,
            lastAccessed: null,
          ),
          ...dangerousFiles,
        ],
        destinationDirectoryOverride: harness.tempDir.path,
      );

      final ws = harness.serverState!.webWorkspaceState!;
      final token = ws.shareToken;
      final byName = {
        for (final item in ws.sharedFiles.values) item.fileName: item.id,
      };

      // Video Range 206 + HEAD
      final videoPart = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': byName['media/clip.mp4']!}),
        rangeHeader: 'bytes=100-199',
      );
      expect(videoPart.statusCode, HttpStatus.partialContent);
      expect(videoPart.body, videoBytes.sublist(100, 200));
      expect(videoPart.headers.contentType?.mimeType, 'video/mp4');
      expect(videoPart.headers.value('content-disposition'), startsWith('inline;'));
      expect(videoPart.headers.value('x-content-type-options'), 'nosniff');
      expect(videoPart.headers.value('x-frame-options'), 'DENY');
      expect(videoPart.headers.value('referrer-policy'), 'no-referrer');

      final videoHead = await _httpRequest(
        method: 'HEAD',
        uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': byName['media/clip.mp4']!}),
      );
      expect(videoHead.statusCode, HttpStatus.ok);
      expect(videoHead.headers.value('accept-ranges'), 'bytes');
      expect(videoHead.body, isEmpty);

      // Safe image & PDF
      final imgRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': byName['thumb.png']!}),
      );
      expect(imgRes.statusCode, HttpStatus.ok);
      expect(imgRes.headers.contentType?.mimeType, 'image/png');
      expect(imgRes.headers.value('content-security-policy'), "default-src 'none'");

      final pdfRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': byName['manual.pdf']!}),
      );
      expect(pdfRes.statusCode, HttpStatus.ok);
      expect(pdfRes.headers.contentType?.mimeType, 'application/pdf');

      // Active / scriptable documents MUST downgrade to text/plain; charset=utf-8 + sandbox CSP
      for (final name in [
        'evil.html',
        'page.htm',
        'doc.xhtml',
        'icon.svg',
        'feed.xml',
        'app.js',
        'style.css',
        'notes.txt',
      ]) {
        final res = await _httpRequest(
          method: 'GET',
          uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': byName[name]!}),
        );
        expect(res.statusCode, HttpStatus.ok, reason: '$name preview failed');
        expect(res.headers.value('content-type'), 'text/plain; charset=utf-8', reason: '$name must downgrade to text/plain');
        expect(res.headers.value('content-disposition'), startsWith('inline;'), reason: '$name disposition');
        expect(res.headers.value('x-content-type-options'), 'nosniff');
        expect(res.headers.value('content-security-policy'), "default-src 'none'; sandbox");
        expect(res.headers.value('referrer-policy'), 'no-referrer');
        expect(res.headers.value('x-frame-options'), 'DENY');
      }
    });

    test('enforces permission presets, broadcasts policy_updated on expiry/permission changes, and supports single-device kick', () async {
      final harness = await _WorkspaceHarness.start();
      addTearDown(harness.dispose);

      await harness.workspaceController.initializeWebWorkspace(
        initialFiles: [
          CrossFile(
            name: 'shared.txt',
            fileType: FileType.text,
            size: 5,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: utf8.encode('hello'),
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        destinationDirectoryOverride: harness.tempDir.path,
      );
      final token = harness.serverState!.webWorkspaceState!.shareToken;
      final sharedId = harness.serverState!.webWorkspaceState!.sharedFiles.keys.single;

      // Connect SSE client
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final sseReq = await client.getUrl(harness.uri(webWorkspaceEventsRoute, {'token': token}));
      final sseRes = await sseReq.close();
      final chunks = <String>[];
      final sub = utf8.decoder.bind(sseRes).listen(chunks.add);
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 60));
      final clients = harness.serverState!.webWorkspaceState!.connectedClients;
      expect(clients, hasLength(1));
      final clientId = clients.keys.single;

      // Switch to readOnly -> upload/init & clipboard blocked with 403, policy_updated sent
      harness.workspaceController.setPermission(WebWorkspacePermission.readOnly);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(chunks.join(), contains('event: policy_updated'));
      expect(chunks.join(), contains('"permission":"readOnly"'));

      final roUpload = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'fileName': 'a.txt', 'size': 4},
          ],
        },
      );
      expect(roUpload.statusCode, HttpStatus.forbidden);
      expect((jsonDecode(utf8.decode(roUpload.body)) as Map<String, dynamic>)['reason'], 'read_only');

      final roClip = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceClipboardRoute, {'token': token}),
        jsonBody: {'text': 'blocked'},
      );
      expect(roClip.statusCode, HttpStatus.forbidden);

      // Switch to uploadOnly -> download/preview/zip blocked with 403 & sharedFiles hidden in /info
      harness.workspaceController.setPermission(WebWorkspacePermission.uploadOnly);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final uoInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': token}),
      );
      expect((jsonDecode(utf8.decode(uoInfo.body)) as Map<String, dynamic>)['sharedFiles'], isEmpty);

      final uoPreview = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspacePreviewRoute, {'token': token, 'fileId': sharedId}),
      );
      expect(uoPreview.statusCode, HttpStatus.forbidden);
      expect((jsonDecode(utf8.decode(uoPreview.body)) as Map<String, dynamic>)['reason'], 'upload_only');

      final uoDownload = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceDownloadRoute, {'token': token, 'fileId': sharedId}),
      );
      expect(uoDownload.statusCode, HttpStatus.forbidden);

      // Switch back to bidirectional and test folder relative upload + 3-way concurrent status
      harness.workspaceController.setPermission(WebWorkspacePermission.bidirectional);
      harness.workspaceController.setExpiry(const Duration(minutes: 30));
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(harness.serverState!.webWorkspaceState!.expiryDuration, const Duration(minutes: 30));

      harness.workspaceController.setExpiry(null);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(harness.serverState!.webWorkspaceState!.expiresAt, isNull);
      expect(chunks.join(), contains('"expiresAtMs":null'));

      final folderPayload = utf8.encode('folder-upload-concurrent-payload');
      final initRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadInitRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'fileName': 'trip/day1/note.txt', 'size': folderPayload.length},
          ],
        },
      );
      expect(initRes.statusCode, HttpStatus.ok);
      final fmap = (jsonDecode(utf8.decode(initRes.body)) as Map<String, dynamic>)['files'] as Map<String, dynamic>;
      final fid = fmap.keys.single;
      final ftok = fmap[fid] as String;

      // /upload/status initializes store and returns receivedRanges + maxConcurrentChunks: 3
      final statusRes = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceUploadStatusRoute, {'token': token, 'fileId': fid, 'fileToken': ftok}),
      );
      expect(statusRes.statusCode, HttpStatus.ok);
      final statusJson = jsonDecode(utf8.decode(statusRes.body)) as Map<String, dynamic>;
      expect(statusJson['maxConcurrentChunks'], 3);
      expect(statusJson['receivedRanges'], isEmpty);

      // Upload second half BEFORE first half (out-of-order concurrent chunks)
      await Future.wait([
        _httpRequest(
          method: 'POST',
          uri: harness.uri(webWorkspaceUploadChunkRoute, {
            'token': token,
            'fileId': fid,
            'fileToken': ftok,
            'offset': '12',
          }),
          rawBody: folderPayload.sublist(12),
        ),
        _httpRequest(
          method: 'POST',
          uri: harness.uri(webWorkspaceUploadChunkRoute, {
            'token': token,
            'fileId': fid,
            'fileToken': ftok,
            'offset': '0',
          }),
          rawBody: folderPayload.sublist(0, 12),
        ),
      ]);
      final finRes = await _httpRequest(
        method: 'POST',
        uri: harness.uri(webWorkspaceUploadFinishRoute, {'token': token, 'fileId': fid, 'fileToken': ftok}),
      );
      expect(finRes.statusCode, HttpStatus.ok);
      expect(
        await File('${harness.tempDir.path}${Platform.pathSeparator}trip${Platform.pathSeparator}day1${Platform.pathSeparator}note.txt')
            .readAsBytes(),
        folderPayload,
      );

      // Kick client -> SSE receives reason: 'kicked', client removed, /info & API return 403 kicked
      await harness.workspaceController.kickClient(clientId);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final combinedSse = chunks.join();
      expect(combinedSse, contains('event: session_closed'));
      expect(combinedSse, contains('"reason":"kicked"'));
      expect(harness.serverState!.webWorkspaceState!.connectedClients, isEmpty);

      final kickedInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': token}),
      );
      expect(kickedInfo.statusCode, HttpStatus.forbidden);
      expect((jsonDecode(utf8.decode(kickedInfo.body)) as Map<String, dynamic>)['reason'], 'kicked');

      final kickedDownload = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceDownloadRoute, {'token': token, 'fileId': sharedId}),
      );
      expect(kickedDownload.statusCode, HttpStatus.forbidden);
      expect((jsonDecode(utf8.decode(kickedDownload.body)) as Map<String, dynamic>)['reason'], 'kicked');

      // Resetting token clears kickedIps
      await harness.workspaceController.regenerateToken();
      final newToken = harness.serverState!.webWorkspaceState!.shareToken;
      final afterResetInfo = await _httpRequest(
        method: 'GET',
        uri: harness.uri(webWorkspaceInfoRoute, {'token': newToken}),
      );
      expect(afterResetInfo.statusCode, HttpStatus.ok);
    });
  });
}
