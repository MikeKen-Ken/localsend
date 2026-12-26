import 'dart:convert';
import 'dart:io';

import 'package:common/api_route_builder.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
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
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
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

Future<({int statusCode, String body})> _sendWithHeaders({
  required String method,
  required Uri uri,
  Map<String, String> headers = const {},
  List<MapEntry<String, String>> rawHeaders = const [],
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    headers.forEach(req.headers.set);
    for (final entry in rawHeaders) {
      req.headers.add(entry.key, entry.value);
    }
    final res = await req.close();
    final body = await utf8.decodeStream(res);
    return (statusCode: res.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;
  MapperContainer.globals.use(const FileDtoMapper());

  group('SimpleServer trusted proxy headers & public IPv6 gate', () {
    test('extracts forwarded client IP only when loopback secret matches and rejects forged headers', () async {
      final router = SimpleServerRouteBuilder();
      router.get('/whoami', (HttpRequest request) async {
        await request.respondJson(
          200,
          body: {
            'ip': request.ip,
            'secure': request.isSecureOrigin,
            'public': request.isExternalPublicClient,
          },
        );
      });

      final httpServer = await bindDualStackHttpServer(port: 0, addressOverride: InternetAddress.loopbackIPv4);
      final simple = SimpleServer.start(
        server: httpServer,
        routes: router,
        trustedProxySecret: 'gw-secret-123',
      );
      addTearDown(simple.close);

      // Untrusted / wrong secret -> ignores spoofed IP and falls back to 127.0.0.1
      final spoofRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/whoami'),
        headers: {
          kProxySecretHeader: 'wrong-secret',
          kProxyClientIpHeader: '2409:8a00::8888',
          kProxyClientProtoHeader: 'https',
        },
      );
      final spoofJson = jsonDecode(spoofRes.body) as Map<String, dynamic>;
      expect(spoofJson['ip'], '127.0.0.1');
      expect(spoofJson['secure'], isFalse);
      expect(spoofJson['public'], isFalse);

      // Trusted secret -> uses forwarded public IPv6 & proto
      final trustedRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/whoami'),
        headers: {
          kProxySecretHeader: 'gw-secret-123',
          kProxyClientIpHeader: '2409:8a00::8888',
          kProxyClientProtoHeader: 'https',
        },
      );
      final trustedJson = jsonDecode(trustedRes.body) as Map<String, dynamic>;
      expect(trustedJson['ip'], '2409:8a00::8888');
      expect(trustedJson['secure'], isTrue);
      expect(trustedJson['public'], isTrue);

      // IPv4-mapped IPv6 forwarded header -> unwrapped to IPv4 LAN address
      final mappedRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/whoami'),
        headers: {
          kProxySecretHeader: 'gw-secret-123',
          kProxyClientIpHeader: '::ffff:192.168.1.5',
          kProxyClientProtoHeader: 'http',
        },
      );
      final mappedJson = jsonDecode(mappedRes.body) as Map<String, dynamic>;
      expect(mappedJson['ip'], '192.168.1.5');
      expect(mappedJson['secure'], isFalse);
      expect(mappedJson['public'], isFalse);

      // Duplicate proxy headers -> does not throw 500; safely falls back to socket peer
      final dupRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/whoami'),
        rawHeaders: const [
          MapEntry(kProxySecretHeader, 'gw-secret-123'),
          MapEntry(kProxyClientIpHeader, '2409:8a00::1'),
          MapEntry(kProxyClientIpHeader, '2409:8a00::2'),
          MapEntry(kProxyClientProtoHeader, 'https'),
          MapEntry(kProxyClientProtoHeader, 'http'),
        ],
      );
      expect(dupRes.statusCode, 200);
      final dupJson = jsonDecode(dupRes.body) as Map<String, dynamic>;
      expect(dupJson['ip'], '127.0.0.1');
      expect(dupJson['secure'], isFalse);
      expect(dupJson['public'], isFalse);

      // IPv6 zone ID in trusted proxy header -> stripped cleanly
      final zoneRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/whoami'),
        headers: {
          kProxySecretHeader: 'gw-secret-123',
          kProxyClientIpHeader: 'fe80::1%eth0',
          kProxyClientProtoHeader: 'http',
        },
      );
      expect(zoneRes.statusCode, 200);
      final zoneJson = jsonDecode(zoneRes.body) as Map<String, dynamic>;
      expect(zoneJson['ip'], 'fe80::1');
      expect(zoneJson['public'], isFalse);
    });

    test('blocks unprotected classic Web Send from public IPv6 while allowing token-protected Quick Share', () async {
      final tempDir = await Directory.systemTemp.createTemp('ipv6_gate_test_');
      final mockPersistence = MockPersistenceService();
      when(mockPersistence.isSaveToHistory()).thenReturn(true);
      when(mockPersistence.getReceiveHistory()).thenReturn([]);

      final settingsState = SettingsState(
        showToken: 'show-token',
        alias: 'GateHost',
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
        shareViaLinkAutoAccept: true,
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

      late ServerState? serverState;
      final serverUtils = ServerUtils(
        refFunc: () => container,
        getState: () => serverState!,
        getStateOrNull: () => serverState,
        setState: (b) => serverState = b(serverState),
      );

      final sendController = SendController(
        serverUtils,
        loadAsset: (asset) async => asset,
      );
      final shortCodeController = ShortCodeController(
        serverUtils,
        loadAsset: (asset) async => asset,
      );
      final router = SimpleServerRouteBuilder();
      sendController.installRoutes(router: router, alias: 'GateHost', fingerprint: 'fp', installRootRoute: false);
      shortCodeController.installRoutes(router: router, alias: 'GateHost', scope: ShortCodeScope.all);

      final httpServer = await bindDualStackHttpServer(port: 0, addressOverride: InternetAddress.loopbackIPv4);
      const secret = 'gate-test-secret';
      final simple = SimpleServer.start(
        server: httpServer,
        routes: router,
        trustedProxySecret: secret,
      );
      serverState = ServerState(
        httpServer: simple,
        alias: 'GateHost',
        port: httpServer.port,
        https: false,
        session: null,
        webSendState: null,
        dualProtocolEnabled: true,
        pinAttempts: const {},
      );

      addTearDown(() async {
        await sendController.clearWebSend();
        await simple.close();
        container.disposeContainer();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final file = CrossFile(
        name: 'demo.txt',
        fileType: FileType.text,
        size: 5,
        thumbnail: null,
        asset: null,
        path: null,
        bytes: utf8.encode('hello'),
        lastModified: null,
        lastAccessed: null,
      );

      // 1. Classic Web Send (no token, no pin) -> LAN allowed (200), Public IPv6 blocked (403)
      await sendController.initializeWebSend(files: [file], quickShare: false);
      final lanRoot = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/'),
      );
      expect(lanRoot.statusCode, 200);

      final publicRootBlocked = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/'),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '2409:8a00::9999',
        },
      );
      expect(publicRootBlocked.statusCode, 403);

      final publicPrepareBlocked = await _sendWithHeaders(
        method: 'POST',
        uri: Uri.http('127.0.0.1:${httpServer.port}', ApiRoute.prepareDownload.v2),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '2409:8a00::9999',
        },
      );
      expect(publicPrepareBlocked.statusCode, 403);

      final publicMainJsBlocked = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/main.js'),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '2409:8a00::9999',
        },
      );
      expect(publicMainJsBlocked.statusCode, 403);

      final publicI18nBlocked = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/i18n.json'),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '2409:8a00::9999',
        },
      );
      expect(publicI18nBlocked.statusCode, 403);

      // 2. Token-protected Quick Share -> requires ?token= on /, /main.js, /i18n.json, and prepare-download; sessionId is UUID
      await sendController.initializeWebSend(files: [file], quickShare: true, maxUses: 2);
      final token = serverState!.webSendState!.shareToken!;

      final noTokenMainJs = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/main.js'),
      );
      expect(noTokenMainJs.statusCode, 403);

      final noTokenI18n = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/i18n.json'),
      );
      expect(noTokenI18n.statusCode, 403);

      final withTokenMainJs = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/main.js', {'token': token}),
      );
      expect(withTokenMainJs.statusCode, 200);

      final publicTokenAllowed = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/', {'token': token}),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '2409:8a00::9999',
        },
      );
      expect(publicTokenAllowed.statusCode, 200);

      final prepareRes = await _sendWithHeaders(
        method: 'POST',
        uri: Uri.http('127.0.0.1:${httpServer.port}', ApiRoute.prepareDownload.v2, {'token': token}),
      );
      expect(prepareRes.statusCode, 200);
      final prepareJson = jsonDecode(prepareRes.body) as Map<String, dynamic>;
      expect(prepareJson['sessionId'], isNot('127.0.0.1'));
      expect((prepareJson['sessionId'] as String).length, greaterThanOrEqualTo(32));
    });

    test('AvatarService formats IPv6 URLs and resolveAvatarUrlForRequest honors dualProtocolEnabled', () async {
      expect(
        AvatarService.buildServeUrl(
          ip: '2409:8a00::1',
          port: 53317,
          https: true,
          revision: 3,
        ),
        'https://[2409:8a00::1]:53317${ApiRoute.avatar.v2}?v=3',
      );

      final device = Device(
        signalingId: null,
        ip: 'fe80::1%eth0',
        version: '2.1',
        port: 53317,
        https: true,
        fingerprint: 'fp-v6',
        alias: 'Peer',
        deviceModel: 'Windows',
        deviceType: DeviceType.desktop,
        avatarUrl: null,
        download: false,
        discoveryMethods: const {},
      );
      expect(
        AvatarService.normalizeAvatarUrlForDevice(
          'http://192.168.1.2:53317${ApiRoute.avatar.v2}?v=1',
          device,
        ),
        'https://[fe80::1]:53317${ApiRoute.avatar.v2}?v=1',
      );

      final settingsState = SettingsState(
        showToken: 'show-token',
        alias: 'AvatarHost',
        theme: ThemeMode.system,
        colorMode: ColorMode.system,
        locale: null,
        port: 53317,
        networkWhitelist: null,
        networkBlacklist: null,
        networkExcludeVpnInterfaces: true,
        multicastGroup: defaultMulticastGroup,
        destination: null,
        saveToGallery: false,
        saveToHistory: true,
        quickSave: false,
        quickSaveFromFavorites: false,
        receivePin: null,
        minimizeToTray: false,
        https: true,
        sendMode: SendMode.single,
        saveWindowPlacement: false,
        enableAnimations: true,
        deviceType: DeviceType.desktop,
        deviceModel: 'Windows',
        avatarUrl: null,
        shareViaLinkAutoAccept: true,
        discoveryTimeout: 500,
        advancedSettings: false,
      );

      final container = RefenaContainer(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _TestSettingsService(settingsState)),
          localIpProvider.overrideWithNotifier((_) => _TestLocalIpService()),
          avatarLocalProvider.overrideWithNotifier((_) => _TestPositiveAvatarLocalService()),
        ],
      );

      late ServerState? serverState;
      final serverUtils = ServerUtils(
        refFunc: () => container,
        getState: () => serverState!,
        getStateOrNull: () => serverState,
        setState: (b) => serverState = b(serverState),
      );

      final router = SimpleServerRouteBuilder();
      router.get('/avatar-url', (HttpRequest request) async {
        await request.respondJson(
          200,
          body: {'avatarUrl': resolveAvatarUrlForRequest(serverUtils, request)},
        );
      });

      final httpServer = await bindDualStackHttpServer(port: 0, addressOverride: InternetAddress.loopbackIPv4);
      const secret = 'avatar-secret';
      final simple = SimpleServer.start(
        server: httpServer,
        routes: router,
        trustedProxySecret: secret,
      );
      serverState = ServerState(
        httpServer: simple,
        alias: 'AvatarHost',
        port: 53317,
        https: true,
        session: null,
        webSendState: null,
        dualProtocolEnabled: true,
        pinAttempts: const {},
      );
      addTearDown(() async {
        await simple.close();
        container.disposeContainer();
      });

      final httpRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/avatar-url'),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '127.0.0.1',
          kProxyClientProtoHeader: 'http',
        },
      );
      final httpJson = jsonDecode(httpRes.body) as Map<String, dynamic>;
      expect(httpJson['avatarUrl'], 'http://127.0.0.1:53317${ApiRoute.avatar.v2}?v=2');

      final httpsRes = await _sendWithHeaders(
        method: 'GET',
        uri: Uri.http('127.0.0.1:${httpServer.port}', '/avatar-url'),
        headers: {
          kProxySecretHeader: secret,
          kProxyClientIpHeader: '127.0.0.1',
          kProxyClientProtoHeader: 'https',
        },
      );
      final httpsJson = jsonDecode(httpsRes.body) as Map<String, dynamic>;
      expect(httpsJson['avatarUrl'], 'https://127.0.0.1:53317${ApiRoute.avatar.v2}?v=2');
    });
  });
}

class _TestPositiveAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 2;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
