import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/send_controller.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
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

Future<({int statusCode, String body, String? location})> _httpRequest({
  required String method,
  required Uri uri,
  Object? jsonBody,
  bool followRedirects = true,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    req.followRedirects = followRedirects;
    if (jsonBody != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(jsonBody));
    }
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    return (
      statusCode: res.statusCode,
      body: body,
      location: res.headers.value(HttpHeaders.locationHeader),
    );
  } finally {
    client.close(force: true);
  }
}

class _HostHarness {
  final Directory tempDir;
  final RefenaContainer container;
  final SimpleServer simpleServer;
  final int port;
  final SendController sendController;
  final WebReceiveController webReceiveController;
  final WebWorkspaceController webWorkspaceController;
  final ShortCodeController shortCodeController;
  ServerState? serverState;
  DateTime fakeNow = DateTime(2026, 12, 11, 14, 0, 0);

  _HostHarness._({
    required this.tempDir,
    required this.container,
    required this.simpleServer,
    required this.port,
    required this.sendController,
    required this.webReceiveController,
    required this.webWorkspaceController,
    required this.shortCodeController,
    required this.serverState,
  });

  static Future<_HostHarness> start({required String alias}) async {
    final tempDir = await Directory.systemTemp.createTemp('localsend_short_code_test_');
    final mockPersistence = MockPersistenceService();
    when(mockPersistence.isSaveToHistory()).thenReturn(true);
    when(mockPersistence.getReceiveHistory()).thenReturn([]);

    final settingsState = SettingsState(
      showToken: 'show-token',
      alias: alias,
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

    late _HostHarness harness;
    late final ServerUtils serverUtils;
    serverUtils = ServerUtils(
      refFunc: () => container,
      getState: () => harness.serverState!,
      getStateOrNull: () => harness.serverState,
      setState: (builder) => harness.serverState = builder(harness.serverState),
    );

    Future<String> loadAsset(String assetPath) async {
      if (assetPath.endsWith('error-403.html')) return 'ASSET:403';
      if (assetPath.endsWith('index.html')) return 'ASSET:INDEX';
      if (assetPath.endsWith('receive.html')) return 'ASSET:RECEIVE';
      if (assetPath.endsWith('code.html')) return 'ASSET:CODE';
      return 'ASSET:OTHER';
    }

    final sendController = SendController(serverUtils);
    final webReceiveController = WebReceiveController(serverUtils, loadAsset: loadAsset);
    final webWorkspaceController = WebWorkspaceController(serverUtils, loadAsset: loadAsset);
    late ShortCodeController shortCodeController;

    final router = SimpleServerRouteBuilder();
    sendController.installRoutes(
      router: router,
      alias: alias,
      fingerprint: 'fp-$alias',
      installRootRoute: false,
    );
    webReceiveController.installRoutes(router: router, alias: alias);
    webWorkspaceController.installRoutes(router: router, alias: alias);

    final rawHttpServer = await HttpServer.bind('127.0.0.1', 0);
    final port = rawHttpServer.port;
    final simpleServer = SimpleServer.start(server: rawHttpServer, routes: router);

    harness = _HostHarness._(
      tempDir: tempDir,
      container: container,
      simpleServer: simpleServer,
      port: port,
      sendController: sendController,
      webReceiveController: webReceiveController,
      webWorkspaceController: webWorkspaceController,
      shortCodeController: ShortCodeController(
        serverUtils,
        loadAsset: loadAsset,
        loadBinaryAsset: (_) async => Uint8List.fromList([0, 0, 1, 0, 1, 0]),
        getHttpSharePort: () => sendController.httpSharePort,
        getHttpReceivePort: () => webReceiveController.httpReceivePort,
        getHttpWorkspacePort: () => webWorkspaceController.httpWorkspacePort,
        nowProvider: () => harness.fakeNow,
      ),
      serverState: ServerState(
        httpServer: simpleServer,
        alias: alias,
        port: port,
        https: false,
        session: null,
        webSendState: null,
        webReceiveState: null,
        webWorkspaceState: null,
        pinAttempts: {},
      ),
    );

    shortCodeController = harness.shortCodeController;
    shortCodeController.installRoutes(router: router, alias: alias, scope: ShortCodeScope.all);
    return harness;
  }

  Uri uri(String path, [Map<String, String>? query]) {
    return Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);
  }

  Future<void> dispose() async {
    await webWorkspaceController.clearWebWorkspace();
    await webReceiveController.clearWebReceive();
    await sendController.clearWebSend();
    await simpleServer.close();
    container.disposeContainer();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

void main() {
  group('ShortCodeController & ShortCodeClient integration', () {
    late _HostHarness host;

    setUp(() async {
      host = await _HostHarness.start(alias: 'HostPC');
    });

    tearDown(() async {
      await host.dispose();
    });

    test('GET / routes correctly across inactive, webReceive, quickShare, and classic webSend', () async {
      // Inactive -> 403
      final inactive = await _httpRequest(method: 'GET', uri: host.uri('/'));
      expect(inactive.statusCode, 403);

      // Active WebReceive -> code.html
      await host.webReceiveController.initializeWebReceive(destinationDirectoryOverride: host.tempDir.path);
      final receiveRoot = await _httpRequest(method: 'GET', uri: host.uri('/'));
      expect(receiveRoot.statusCode, 200);
      expect(receiveRoot.body, 'ASSET:CODE');
      await host.webReceiveController.clearWebReceive();

      // Quick WebSend -> code.html without token, index.html with right token, 403 with wrong token
      final sampleFiles = [
        CrossFile(
          name: 'hello.txt',
          fileType: FileType.text,
          size: 5,
          thumbnail: null,
          asset: null,
          path: null,
          bytes: utf8.encode('hello'),
          lastModified: null,
          lastAccessed: null,
        ),
      ];
      await host.sendController.initializeWebSend(files: sampleFiles, quickShare: true, maxUses: 2);
      final sendToken = host.serverState!.webSendState!.shareToken!;

      expect((await _httpRequest(method: 'GET', uri: host.uri('/'))).body, 'ASSET:CODE');
      expect((await _httpRequest(method: 'GET', uri: host.uri('/', {'token': sendToken}))).body, 'ASSET:INDEX');
      expect((await _httpRequest(method: 'GET', uri: host.uri('/', {'token': 'bad'}))).statusCode, 403);
      await host.sendController.clearWebSend();

      // Classic WebSend (shareToken == null) -> index.html directly
      await host.sendController.initializeWebSend(files: sampleFiles, quickShare: false);
      expect((await _httpRequest(method: 'GET', uri: host.uri('/'))).body, 'ASSET:INDEX');
    });

    test('GET /<6-digit> redirects on match and redirects with error params on failure', () async {
      await host.webReceiveController.initializeWebReceive(
        maxUses: 3,
        destinationDirectoryOverride: host.tempDir.path,
      );
      final state = host.serverState!.webReceiveState!;
      final wrongCode = state.shortCode == '000000' ? '111111' : '000000';

      // Wrong 1 -> 302 to /?codeError=invalid_code&remaining=2&postCooldown=0
      final bad1 = await _httpRequest(method: 'GET', uri: host.uri('/$wrongCode'), followRedirects: false);
      expect(bad1.statusCode, 302);
      expect(bad1.location, contains('codeError=invalid_code'));
      expect(bad1.location, contains('remaining=2'));

      // Match with dash separator -> 302 to /web-receive?token=...
      final dashed = '${state.shortCode.substring(0, 3)}-${state.shortCode.substring(3)}';
      final good = await _httpRequest(method: 'GET', uri: host.uri('/$dashed'), followRedirects: false);
      expect(good.statusCode, 302);
      expect(good.location, '/web-receive?token=${state.shareToken}');
    });

    test('POST resolve enforces progressive lockout and rotating short code keeps shareToken alive', () async {
      await host.webReceiveController.initializeWebReceive(
        maxUses: 3,
        destinationDirectoryOverride: host.tempDir.path,
      );
      final initialState = host.serverState!.webReceiveState!;
      final originalToken = initialState.shareToken;
      final originalCode = initialState.shortCode;
      final wrongCode = originalCode == '000000' ? '111111' : '000000';

      // Trigger 3 wrong attempts -> 401, 401, 429 cooldown
      expect((await _httpRequest(method: 'POST', uri: host.uri(shortCodeResolveRoute), jsonBody: {'code': wrongCode})).statusCode, 401);
      expect((await _httpRequest(method: 'POST', uri: host.uri(shortCodeResolveRoute), jsonBody: {'code': wrongCode})).statusCode, 401);
      final third = await _httpRequest(method: 'POST', uri: host.uri(shortCodeResolveRoute), jsonBody: {'code': wrongCode});
      expect(third.statusCode, 429);
      expect((jsonDecode(third.body) as Map<String, dynamic>)['reason'], 'cooldown');

      // Rotate only short code -> shareToken stays identical, lockout clears, new shortCode works
      host.webReceiveController.regenerateWebReceiveShortCode();
      final rotatedState = host.serverState!.webReceiveState!;
      expect(rotatedState.shareToken, originalToken);
      expect(rotatedState.shortCodeGuard.ipRecords, isEmpty);

      final resolved = await _httpRequest(
        method: 'POST',
        uri: host.uri(shortCodeResolveRoute),
        jsonBody: {'code': rotatedState.shortCode},
      );
      expect(resolved.statusCode, 200);
      final resolvedJson = jsonDecode(resolved.body) as Map<String, dynamic>;
      expect(resolvedJson['mode'], 'receive');
      expect(resolvedJson['token'], originalToken);
      expect(resolvedJson['redirectPath'], '/web-receive?token=$originalToken');

      // Original token still works on webReceivePageRoute
      final pageRes = await _httpRequest(
        method: 'GET',
        uri: host.uri(webReceivePageRoute, {'token': originalToken}),
      );
      expect(pageRes.statusCode, 200);
    });

    test('ShortCodeClient resolves across idle + active hosts without false penalty and supports manual targets', () async {
      final idleHost = await _HostHarness.start(alias: 'IdlePC');
      addTearDown(idleHost.dispose);

      final sampleFiles = [
        CrossFile(
          name: 'note.txt',
          fileType: FileType.text,
          size: 4,
          thumbnail: null,
          asset: null,
          path: null,
          bytes: utf8.encode('test'),
          lastModified: null,
          lastAccessed: null,
        ),
      ];
      await host.sendController.initializeWebSend(files: sampleFiles, quickShare: true, maxUses: 2);
      final activeCode = host.serverState!.webSendState!.shortCode!;
      final activeToken = host.serverState!.webSendState!.shareToken!;
      final wrongCode = activeCode == '000000' ? '111111' : '000000';

      final devices = [
        Device(
          signalingId: null,
          ip: '127.0.0.1',
          version: protocolVersion,
          port: idleHost.port,
          https: false,
          fingerprint: 'fp-idle',
          alias: 'IdlePC',
          deviceModel: 'Windows',
          avatarUrl: null,
          deviceType: DeviceType.desktop,
          download: false,
          discoveryMethods: {const HttpDiscovery(ip: '127.0.0.1')},
        ),
        Device(
          signalingId: null,
          ip: '127.0.0.1',
          version: protocolVersion,
          port: host.port,
          https: false,
          fingerprint: 'fp-active',
          alias: 'HostPC',
          deviceModel: 'Windows',
          avatarUrl: null,
          deviceType: DeviceType.desktop,
          download: true,
          discoveryMethods: {const HttpDiscovery(ip: '127.0.0.1')},
        ),
      ];

      final client = ShortCodeClient();

      // Wrong code should only hit the active host once (remainingAttempts == 2)
      final wrongRes = await client.resolveAcrossDevices(devices: devices, code: wrongCode);
      expect(wrongRes.status, ShortCodeResolveStatus.invalidCode);
      expect(wrongRes.remainingAttempts, 2);
      expect(host.serverState!.webSendState!.shortCodeGuard.totalFailedAttempts, 1);

      // Right code across devices matches HostPC
      final matchRes = await client.resolveAcrossDevices(devices: devices, code: activeCode);
      expect(matchRes.status, ShortCodeResolveStatus.matched);
      expect(matchRes.mode, ShortCodeTargetMode.send);
      expect(matchRes.port, host.port);
      expect(matchRes.token, activeToken);

      // Manual target by IP:port and #1 tail
      final manualPortRes = await client.resolveManualTarget(
        targetInput: '127.0.0.1:${host.port}',
        localIps: const ['127.0.0.1'],
        defaultServerPort: host.port,
        defaultHttps: false,
        code: activeCode,
      );
      expect(manualPortRes.status, ShortCodeResolveStatus.matched);

      final manualTailRes = await client.resolveManualTarget(
        targetInput: '#1',
        localIps: const ['127.0.0.1'],
        defaultServerPort: host.port,
        defaultHttps: false,
        code: activeCode,
      );
      expect(manualTailRes.status, ShortCodeResolveStatus.matched);
    });

    test('blocks oversized resolve JSON with 413 and blocks Sec-Fetch-Dest image without consuming attempts', () async {
      await host.webReceiveController.initializeWebReceive(
        maxUses: 3,
        destinationDirectoryOverride: host.tempDir.path,
      );
      final code = host.serverState!.webReceiveState!.shortCode;
      final wrongCode = code == '000000' ? '111111' : '000000';

      // 1) Sec-Fetch-Dest: image on GET /<code> returns 403 and does NOT increment failed attempts
      final cli = HttpClient();
      try {
        final req = await cli.getUrl(host.uri('/$wrongCode'));
        req.headers.set('sec-fetch-dest', 'image');
        final res = await req.close();
        await res.drain<void>();
        expect(res.statusCode, HttpStatus.forbidden);
        expect(host.serverState!.webReceiveState!.shortCodeGuard.totalFailedAttempts, 0);

        // 2) Cross-site POST to /short-code/resolve returns 403 without consuming attempts
        final crossReq = await cli.postUrl(host.uri(shortCodeResolveRoute));
        crossReq.headers.set('sec-fetch-site', 'cross-site');
        crossReq.headers.contentType = ContentType.json;
        crossReq.write(jsonEncode({'code': wrongCode}));
        final crossRes = await crossReq.close();
        await crossRes.drain<void>();
        expect(crossRes.statusCode, HttpStatus.forbidden);
        expect(host.serverState!.webReceiveState!.shortCodeGuard.totalFailedAttempts, 0);

        // 3) Oversized body (>16 KiB) returns 413
        final bigReq = await cli.postUrl(host.uri(shortCodeResolveRoute));
        bigReq.headers.contentType = ContentType.json;
        bigReq.write(jsonEncode({'code': wrongCode, 'pad': 'x' * (20 * 1024)}));
        final bigRes = await bigReq.close();
        await bigRes.drain<void>();
        expect(bigRes.statusCode, HttpStatus.requestEntityTooLarge);
      } finally {
        cli.close(force: true);
      }
    });

    test('GET /favicon.ico returns cached icon bytes and /short-code/info includes workspaceModeSubtitle', () async {
      final client = HttpClient();
      try {
        final favReq = await client.getUrl(host.uri('/favicon.ico'));
        final favRes = await favReq.close();
        final favBytes = <int>[];
        await for (final chunk in favRes) {
          favBytes.addAll(chunk);
        }
        expect(favRes.statusCode, HttpStatus.ok);
        expect(favRes.headers.contentType?.mimeType, 'image/x-icon');
        expect(favRes.headers.value('cache-control'), 'public, max-age=86400');
        expect(favBytes, [0, 0, 1, 0, 1, 0]);
      } finally {
        client.close(force: true);
      }

      await host.webWorkspaceController.initializeWebWorkspace(
        destinationDirectoryOverride: host.tempDir.path,
      );
      final infoRes = await _httpRequest(method: 'GET', uri: host.uri(shortCodeInfoRoute));
      expect(infoRes.statusCode, 200);
      final infoJson = jsonDecode(infoRes.body) as Map<String, dynamic>;
      expect(infoJson['active'], isTrue);
      expect(infoJson['mode'], 'workspace');
      final i18n = infoJson['i18n'] as Map<String, dynamic>;
      expect(i18n['workspaceModeSubtitle'], isA<String>());
      expect((i18n['workspaceModeSubtitle'] as String).isNotEmpty, isTrue);
    });
  });
}
