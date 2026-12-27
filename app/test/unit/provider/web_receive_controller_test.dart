import 'dart:convert';
import 'dart:io';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/session_status.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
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

Future<(int statusCode, String body)> _httpRequest({
  required String method,
  required Uri uri,
  Object? jsonBody,
  List<int>? binaryBody,
  String? rawTextBody,
  String? contentTypeOverride,
  Map<String, String> extraHeaders = const {},
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    extraHeaders.forEach(req.headers.set);
    if (jsonBody != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(jsonBody));
    } else if (rawTextBody != null) {
      if (contentTypeOverride != null) {
        req.headers.contentType = ContentType.parse(contentTypeOverride);
      }
      req.write(rawTextBody);
    } else if (binaryBody != null) {
      req.headers.contentType = contentTypeOverride != null ? ContentType.parse(contentTypeOverride) : ContentType.binary;
      req.headers.contentLength = binaryBody.length;
      req.add(binaryBody);
    }
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    return (res.statusCode, body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  group('sanitizeWebReceiveFileName', () {
    test('allows normal software and archive file names', () {
      expect(sanitizeWebReceiveFileName('installer-v1.2.3.exe'), 'installer-v1.2.3.exe');
      expect(sanitizeWebReceiveFileName(' 我的工具 (1).zip '), '我的工具 (1).zip');
    });

    test('rejects empty, null-byte, separator, and path-traversal names', () {
      expect(sanitizeWebReceiveFileName(''), isNull);
      expect(sanitizeWebReceiveFileName('   '), isNull);
      expect(sanitizeWebReceiveFileName('.'), isNull);
      expect(sanitizeWebReceiveFileName('..'), isNull);
      expect(sanitizeWebReceiveFileName('../evil.exe'), isNull);
      expect(sanitizeWebReceiveFileName('a/../evil.exe'), isNull);
      expect(sanitizeWebReceiveFileName('/etc/passwd'), isNull);
      expect(sanitizeWebReceiveFileName(r'C:\Windows\evil.exe'), isNull);
      expect(sanitizeWebReceiveFileName('sub/file.exe'), isNull);
      expect(sanitizeWebReceiveFileName(r'sub\file.exe'), isNull);
      expect(sanitizeWebReceiveFileName('bad\x00.exe'), isNull);
    });
  });

  group('WebReceiveController HTTP & security integration', () {
    late Directory tempDir;
    late MockPersistenceService mockPersistence;
    late RefenaContainer container;
    late SimpleServer simpleServer;
    late int port;
    late ServerState? serverState;
    late WebReceiveController controller;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('localsend_web_receive_test_');
      mockPersistence = MockPersistenceService();
      when(mockPersistence.isSaveToHistory()).thenReturn(true);
      when(mockPersistence.getReceiveHistory()).thenReturn([]);

      final settingsState = SettingsState(
        showToken: 'show-token',
        alias: 'ReceiverPC',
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
        https: false,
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

      container = RefenaContainer(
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

      final router = SimpleServerRouteBuilder();
      late final ServerUtils serverUtils;
      serverUtils = ServerUtils(
        refFunc: () => container,
        getState: () => serverState!,
        getStateOrNull: () => serverState,
        setState: (builder) => serverState = builder(serverState),
      );

      controller = WebReceiveController(
        serverUtils,
        loadAsset: (assetPath) async {
          if (assetPath.endsWith('error-403.html')) return '<h1>403</h1>';
          if (assetPath.endsWith('receive.html')) return '<html>receive</html>';
          if (assetPath.endsWith('receive-app.js')) return 'console.log("ok");';
          return '';
        },
      );
      controller.installRoutes(router: router, alias: 'ReceiverPC');

      final rawHttpServer = await HttpServer.bind('127.0.0.1', 0);
      port = rawHttpServer.port;
      simpleServer = SimpleServer.start(server: rawHttpServer, routes: router);
      serverState = ServerState(
        httpServer: simpleServer,
        alias: 'ReceiverPC',
        port: port,
        https: false,
        session: null,
        webSendState: null,
        webReceiveState: null,
        pinAttempts: {},
      );
    });

    tearDown(() async {
      await controller.clearWebReceive();
      await simpleServer.close();
      container.disposeContainer();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Uri apiUri(String path, [Map<String, String>? query]) {
      return Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);
    }

    test('blocks all web-receive endpoints before initialization or with wrong token', () async {
      final resPageUninit = await _httpRequest(method: 'GET', uri: apiUri(webReceivePageRoute));
      expect(resPageUninit.$1, 403);

      final resInfoUninit = await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute));
      expect(resInfoUninit.$1, 403);

      final resPrepUninit = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute),
        jsonBody: {'message': 'hi'},
      );
      expect(resPrepUninit.$1, 403);

      await controller.initializeWebReceive(destinationDirectoryOverride: tempDir.path);
      final token = serverState!.webReceiveState!.shareToken;

      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceivePageRoute, {'token': 'wrong'}))).$1, 403);
      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceiveScriptRoute, {'token': 'wrong'}))).$1, 403);
      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': 'wrong'}))).$1, 403);

      final validPage = await _httpRequest(method: 'GET', uri: apiUri(webReceivePageRoute, {'token': token}));
      expect(validPage.$1, 200);
      expect(validPage.$2, contains('receive'));

      final validScript = await _httpRequest(method: 'GET', uri: apiUri(webReceiveScriptRoute, {'token': token}));
      expect(validScript.$1, 200);

      final validInfo = await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': token}));
      expect(validInfo.$1, 200);
      final infoJson = jsonDecode(validInfo.$2) as Map<String, dynamic>;
      expect(infoJson['receiverAlias'], 'ReceiverPC');
      expect(infoJson['maxUses'], 1);
      expect(infoJson['remainingUses'], 1);
      final i18nMap = infoJson['i18n'] as Map<String, dynamic>;
      expect(i18nMap['expiresIn'], isA<String>());
      expect(i18nMap['expiresIn'], contains('{time}'));
    });

    test('enforces PIN protection and locks out after 3 failed attempts', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        pin: '482910',
        maxUses: 5,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      // Missing PIN -> 401
      final noPin = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {'message': 'hello'},
      );
      expect(noPin.$1, 401);

      // Wrong PIN 3 times -> 401, 401, 429
      for (var attempt = 1; attempt <= 2; attempt++) {
        final wrong = await _httpRequest(
          method: 'POST',
          uri: apiUri(webReceivePrepareUploadRoute, {'token': token, 'pin': '000000'}),
          jsonBody: {'message': 'hello'},
        );
        expect(wrong.$1, 401);
      }

      final thirdWrong = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token, 'pin': '000000'}),
        jsonBody: {'message': 'hello'},
      );
      expect(thirdWrong.$1, 429);

      // Locked even with right PIN
      final lockedRight = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token, 'pin': '482910'}),
        jsonBody: {'message': 'hello'},
      );
      expect(lockedRight.$1, 429);
    });

    test('requires manual approval by default, handles decline and full streaming file upload', () async {
      await controller.initializeWebReceive(
        autoAccept: false,
        maxUses: 3,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      // 1. Decline flow
      final declinedFuture = _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'senderName': 'Friend Chrome',
          'files': [
            {'id': 'f1', 'fileName': 'setup.exe', 'size': 5},
          ],
        },
      );

      while (serverState!.webReceiveState!.sessions.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final declinedSessionId = serverState!.webReceiveState!.sessions.keys.first;
      controller.declineWebReceiveRequest(declinedSessionId);

      final declinedRes = await declinedFuture;
      expect(declinedRes.$1, 403);
      expect(serverState!.webReceiveState!.sessions[declinedSessionId]!.status, SessionStatus.declined);
      expect(serverState!.webReceiveState!.useCount, 0);

      // 2. Accept and upload binary payload flow
      final payloadBytes = List<int>.generate(128 * 1024 + 37, (i) => i % 251);
      final acceptedFuture = _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'senderName': 'Friend Edge',
          'files': [
            {'id': 'app_pkg', 'fileName': 'installer.exe', 'size': payloadBytes.length},
          ],
        },
      );

      while (serverState!.webReceiveState!.sessions.values.where((s) => s.isWaiting).isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final waitingSession = serverState!.webReceiveState!.sessions.values.firstWhere((s) => s.isWaiting);
      controller.acceptWebReceiveRequest(waitingSession.sessionId);

      final prepRes = await acceptedFuture;
      expect(prepRes.$1, 200);
      final prepJson = jsonDecode(prepRes.$2) as Map<String, dynamic>;
      final sessionId = prepJson['sessionId'] as String;
      final fileTokens = prepJson['files'] as Map<String, dynamic>;
      final fileToken = fileTokens['app_pkg'] as String;

      final uploadRes = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'app_pkg',
          'fileToken': fileToken,
        }),
        binaryBody: payloadBytes,
      );
      expect(uploadRes.$1, 200);

      final savedFile = File(p.join(tempDir.path, 'installer.exe'));
      expect(await savedFile.exists(), isTrue);
      expect(await savedFile.readAsBytes(), payloadBytes);

      final completedSession = serverState!.webReceiveState!.sessions[sessionId]!;
      expect(completedSession.status, SessionStatus.finished);
      expect(completedSession.files['app_pkg']!.status, FileStatus.finished);
      expect(serverState!.webReceiveState!.useCount, 1);

      // Uploading a duplicate file name creates "installer (2).exe" without overwriting
      controller.setWebReceiveAutoAccept(true);
      final dupPrep = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'id': 'app_pkg_2', 'fileName': 'installer.exe', 'size': 4},
          ],
        },
      );
      expect(dupPrep.$1, 200);
      final dupJson = jsonDecode(dupPrep.$2) as Map<String, dynamic>;
      final dupUpload = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadRoute, {
          'token': token,
          'sessionId': dupJson['sessionId'] as String,
          'fileId': 'app_pkg_2',
          'fileToken': (dupJson['files'] as Map<String, dynamic>)['app_pkg_2'] as String,
        }),
        binaryBody: [1, 2, 3, 4],
      );
      expect(dupUpload.$1, 200);
      expect(await File(p.join(tempDir.path, 'installer (2).exe')).exists(), isTrue);
    });

    test('blocks path traversal file names at prepare-upload', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      for (final badName in ['../outside.exe', r'..\..\outside.exe', '/etc/passwd', r'C:\Windows\evil.exe']) {
        final res = await _httpRequest(
          method: 'POST',
          uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
          jsonBody: {
            'files': [
              {'id': 'bad', 'fileName': badName, 'size': 10},
            ],
          },
        );
        expect(res.$1, 400, reason: 'Expected 400 for $badName');
      }
      expect(serverState!.webReceiveState!.useCount, 0);
    });

    test('enforces maxUses=1 while letting approved upload finish', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        maxUses: 1,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      final prep1 = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'id': 'f1', 'fileName': 'tool.zip', 'size': 3},
          ],
        },
      );
      expect(prep1.$1, 200);
      final prep1Json = jsonDecode(prep1.$2) as Map<String, dynamic>;

      // Second prepare-upload must be rejected immediately
      final prep2 = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {'message': 'second try'},
      );
      expect(prep2.$1, 403);
      expect((jsonDecode(prep2.$2) as Map<String, dynamic>)['reason'], 'consumed');

      // First approved session can still finish its upload
      final upload1 = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadRoute, {
          'token': token,
          'sessionId': prep1Json['sessionId'] as String,
          'fileId': 'f1',
          'fileToken': (prep1Json['files'] as Map<String, dynamic>)['f1'] as String,
        }),
        binaryBody: [7, 8, 9],
      );
      expect(upload1.$1, 200);
    });

    test('blocks expired link, invalidates old token on reset, and disables access on clear', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        expiry: const Duration(milliseconds: 50),
        destinationDirectoryOverride: tempDir.path,
      );
      final oldToken = serverState!.webReceiveState!.shareToken;

      await Future<void>.delayed(const Duration(milliseconds: 80));
      final expiredInfo = await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': oldToken}));
      expect(expiredInfo.$1, 403);
      expect((jsonDecode(expiredInfo.$2) as Map<String, dynamic>)['reason'], 'expired');

      // Regenerate token -> old token stays invalid, new token works
      controller.regenerateWebReceiveToken(expiry: const Duration(minutes: 10));
      final newToken = serverState!.webReceiveState!.shareToken;
      expect(newToken, isNot(oldToken));

      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': oldToken}))).$1, 403);
      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': newToken}))).$1, 200);

      // Clear web receive -> new token immediately returns 403
      await controller.clearWebReceive();
      expect(serverState!.webReceiveState, isNull);
      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceiveInfoRoute, {'token': newToken}))).$1, 403);
      expect((await _httpRequest(method: 'GET', uri: apiUri(webReceivePageRoute, {'token': newToken}))).$1, 403);
    });

    test('accepts plain text message and stores it in session and history', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      final msgRes = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'senderName': 'Office PC',
          'message': 'https://example.com/setup.exe',
        },
      );
      expect(msgRes.$1, 200);
      final msgJson = jsonDecode(msgRes.$2) as Map<String, dynamic>;
      expect(msgJson['messageAccepted'], isTrue);

      final session = serverState!.webReceiveState!.sessions[msgJson['sessionId']]!;
      expect(session.message, 'https://example.com/setup.exe');
      expect(session.status, SessionStatus.finished);
      expect(container.read(receiveHistoryProvider).first.fileName, 'https://example.com/setup.exe');
    });

    test('starts companion plain HTTP server when main server is HTTPS and stops it on clear', () async {
      serverState = ServerState(
        httpServer: simpleServer,
        alias: 'ReceiverPC',
        port: port,
        https: true,
        session: null,
        webSendState: null,
        webReceiveState: null,
        pinAttempts: {},
      );

      await controller.initializeWebReceive(destinationDirectoryOverride: tempDir.path);
      final companionPort = controller.httpReceivePort;
      expect(companionPort, isNotNull);
      expect(companionPort, greaterThan(port));

      final token = serverState!.webReceiveState!.shareToken;
      final companionInfo = await _httpRequest(
        method: 'GET',
        uri: Uri(
          scheme: 'http',
          host: '127.0.0.1',
          port: companionPort!,
          path: webReceiveInfoRoute,
          queryParameters: {'token': token},
        ),
      );
      expect(companionInfo.$1, 200);

      await controller.clearWebReceive();
      expect(controller.httpReceivePort, isNull);

      await expectLater(
        () => _httpRequest(
          method: 'GET',
          uri: Uri(
            scheme: 'http',
            host: '127.0.0.1',
            port: companionPort,
            path: webReceiveInfoRoute,
            queryParameters: {'token': token},
          ),
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('supports resumable chunked upload, SHA-256 verification, 409 offset recovery, and cleanup on cancel', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      final payloadBytes = utf8.encode('Chunked-Payload-Data-0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ');
      final expectedSha = sha256.convert(payloadBytes).toString();

      final prepRes = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'senderName': 'iPhone Safari',
          'files': [
            {'id': 'f_chunk', 'fileName': 'clip.bin', 'size': payloadBytes.length},
            {'id': 'f_abort', 'fileName': 'abort.bin', 'size': 50},
          ],
        },
      );
      expect(prepRes.$1, 200);
      final prepJson = jsonDecode(prepRes.$2) as Map<String, dynamic>;
      final sessionId = prepJson['sessionId'] as String;
      final fileTokens = prepJson['files'] as Map<String, dynamic>;
      final fChunkToken = fileTokens['f_chunk'] as String;
      final fAbortToken = fileTokens['f_abort'] as String;

      // Upload first chunk (20 bytes)
      final c1 = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadChunkRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_chunk',
          'fileToken': fChunkToken,
          'offset': '0',
        }),
        binaryBody: payloadBytes.sublist(0, 20),
      );
      expect(c1.$1, 200);

      // Query status after disconnect
      final statusRes = await _httpRequest(
        method: 'GET',
        uri: apiUri(webReceiveUploadStatusRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_chunk',
          'fileToken': fChunkToken,
        }),
      );
      expect(statusRes.$1, 200);
      expect((jsonDecode(statusRes.$2) as Map<String, dynamic>)['receivedBytes'], 20);

      // Wrong offset yields 409 with expected receivedBytes
      final badOffset = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadChunkRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_chunk',
          'fileToken': fChunkToken,
          'offset': '10',
        }),
        binaryBody: payloadBytes.sublist(10, 25),
      );
      expect(badOffset.$1, 409);
      expect((jsonDecode(badOffset.$2) as Map<String, dynamic>)['receivedBytes'], 20);

      // Resume remaining bytes
      final c2 = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadChunkRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_chunk',
          'fileToken': fChunkToken,
          'offset': '20',
        }),
        binaryBody: payloadBytes.sublist(20),
      );
      expect(c2.$1, 200);

      // Finalize with SHA-256
      final finishRes = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadFinishRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_chunk',
          'fileToken': fChunkToken,
        }),
        jsonBody: {'sha256': expectedSha},
      );
      expect(finishRes.$1, 200);
      final finishJson = jsonDecode(finishRes.$2) as Map<String, dynamic>;
      expect(finishJson['sha256'], expectedSha);

      final savedFile = serverState!.webReceiveState!.sessions[sessionId]!.files['f_chunk']!;
      expect(savedFile.status, FileStatus.finished);
      expect(savedFile.sha256, expectedSha);
      expect(await File(savedFile.path!).readAsBytes(), payloadBytes);
      expect(container.read(receiveHistoryProvider).first.sha256, expectedSha);

      // Partial second file cleaned up when session is canceled
      await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadChunkRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_abort',
          'fileToken': fAbortToken,
          'offset': '0',
        }),
        binaryBody: [1, 2, 3, 4, 5],
      );
      expect(
        tempDir.listSync().whereType<File>().any((f) => f.path.endsWith('.pulsedrop.part')),
        isTrue,
      );

      controller.cancelWebReceiveSession(sessionId);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        tempDir.listSync().whereType<File>().any((f) => f.path.endsWith('.pulsedrop.part')),
        isFalse,
      );
    });

    test('enforces CSRF & Content-Type on prepare-upload and upload-finish while allowing empty-body finish', () async {
      await controller.initializeWebReceive(
        autoAccept: true,
        destinationDirectoryOverride: tempDir.path,
      );
      final token = serverState!.webReceiveState!.shareToken;

      final crossPrep = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {'message': 'hi'},
        extraHeaders: {'sec-fetch-site': 'cross-site'},
      );
      expect(crossPrep.$1, HttpStatus.forbidden);

      final textPrep = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        rawTextBody: '{"message":"hi"}',
        contentTypeOverride: 'text/plain',
      );
      expect(textPrep.$1, HttpStatus.unsupportedMediaType);

      final prepRes = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceivePrepareUploadRoute, {'token': token}),
        jsonBody: {
          'files': [
            {'id': 'f_empty', 'fileName': 'empty.txt', 'size': 0},
          ],
        },
      );
      expect(prepRes.$1, 200);
      final prepJson = jsonDecode(prepRes.$2) as Map<String, dynamic>;
      final sessionId = prepJson['sessionId'] as String;
      final fileToken = (prepJson['files'] as Map<String, dynamic>)['f_empty'] as String;

      final badFinishCt = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadFinishRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_empty',
          'fileToken': fileToken,
        }),
        binaryBody: utf8.encode('bad'),
        contentTypeOverride: 'application/octet-stream',
      );
      expect(badFinishCt.$1, HttpStatus.unsupportedMediaType);

      final emptyFinishOk = await _httpRequest(
        method: 'POST',
        uri: apiUri(webReceiveUploadFinishRoute, {
          'token': token,
          'sessionId': sessionId,
          'fileId': 'f_empty',
          'fileToken': fileToken,
        }),
      );
      expect(emptyFinishOk.$1, 200);
    });
  });
}
