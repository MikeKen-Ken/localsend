import 'dart:async';

import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/webrtc/signaling_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/rust/api/crypto.dart' as crypto;
import 'package:localsend_app/rust/api/webrtc.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _StubPersistenceService implements PersistenceService {
  final List<String>? signalingServers;
  final bool webrtcEnabled;
  final Future<crypto.KeyPair> Function()? keyPairLoader;

  _StubPersistenceService({
    this.signalingServers,
    this.webrtcEnabled = false,
    this.keyPairLoader,
  });

  @override
  bool isWebrtcEnabled() => webrtcEnabled;

  @override
  List<String>? getSignalingServers() => signalingServers;

  @override
  List<String>? getStunServers() => const ['stun:stun.example:3478'];

  @override
  Future<crypto.KeyPair> getOrCreateSignalingKeyPair() async {
    if (keyPairLoader != null) {
      return await keyPairLoader!();
    }
    return const crypto.KeyPair(
      privateKey: 'test-private-key',
      publicKey: 'test-public-key',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _state;
  _StubSettingsService(this._state);
  @override
  SettingsState init() => _state;

  void setEnableWebrtcSync(bool enabled) {
    state = state.copyWith(enableWebrtc: enabled);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  @override
  List<FavoriteDevice> init() => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSecurityService extends ReduxNotifier<StoredSecurityContext> implements SecurityService {
  @override
  StoredSecurityContext init() => const StoredSecurityContext(
        privateKey: 'priv',
        publicKey: 'pub',
        certificate: 'cert',
        certificateHash: 'hash',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubIsolateController implements IsolateController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSignalingConnection implements LsSignalingConnection {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SettingsState _buildSettings({bool enableWebrtc = false}) => SettingsState(
      showToken: 'tok',
      alias: 'Tester',
      theme: ThemeMode.system,
      colorMode: ColorMode.system,
      locale: null,
      port: defaultPort,
      networkWhitelist: null,
      networkBlacklist: null,
      networkExcludeVpnInterfaces: true,
      multicastGroup: defaultMulticastGroup,
      destination: null,
      saveToGallery: false,
      saveToHistory: false,
      quickSave: false,
      quickSaveFromFavorites: false,
      receivePin: null,
      minimizeToTray: false,
      https: false,
      sendMode: SendMode.single,
      saveWindowPlacement: false,
      enableAnimations: false,
      deviceType: DeviceType.desktop,
      deviceModel: 'PC',
      avatarUrl: null,
      shareViaLinkAutoAccept: false,
      discoveryTimeout: 500,
      advancedSettings: false,
      enableWebrtc: enableWebrtc,
    );

RefenaContainer _createContainer({
  SettingsState? settings,
  _StubSettingsService? settingsService,
  required PersistenceService persistence,
  required SignalingConnectFn connectFn,
}) {
  final effectiveSettingsService = settingsService ?? _StubSettingsService(settings ?? _buildSettings());
  final favoritesService = _StubFavoritesService();
  final discoveryLogger = DiscoveryLogger();
  return RefenaContainer(
    overrides: [
      persistenceProvider.overrideWithValue(persistence),
      settingsProvider.overrideWithNotifier((_) => effectiveSettingsService),
      deviceInfoProvider.overrideWithBuilder(
        (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
      ),
      favoritesProvider.overrideWithNotifier((_) => favoritesService),
      discoveryLoggerProvider.overrideWithNotifier((_) => discoveryLogger),
      securityProvider.overrideWithNotifier((_) => _StubSecurityService()),
      nearbyDevicesProvider.overrideWithNotifier(
        (_) => NearbyDevicesService(
          isolateController: _StubIsolateController(),
          favoriteService: favoritesService,
          discoveryLogs: discoveryLogger,
        ),
      ),
      signalingProvider.overrideWithNotifier(
        (ref) => SignalingService(
          persistence: persistence,
          connectFn: connectFn,
          isWebrtcEnabled: () => ref.read(settingsProvider).enableWebrtc,
        ),
      ),
    ],
  );
}

void main() {
  group('WebRTC startup gate & signaling config', () {
    test('shouldAutoConnectSignaling is false for default SettingsState and true when enableWebrtc is enabled', () {
      final defaultSettings = _buildSettings();
      expect(defaultSettings.enableWebrtc, isFalse);
      expect(shouldAutoConnectSignaling(defaultSettings), isFalse);
      expect(shouldAutoConnectSignaling(defaultSettings.copyWith(enableWebrtc: true)), isTrue);
    });

    test('SetupSignalingConnection does not invoke connectFn when enableWebrtc is false', () async {
      final invokedUris = <String>[];
      final persistence = _StubPersistenceService(
        signalingServers: const ['wss://custom-signal.example/v1/ws'],
        webrtcEnabled: false,
      );
      final container = _createContainer(
        settings: _buildSettings(enableWebrtc: false),
        persistence: persistence,
        connectFn: ({required uri, required info, required privateKey, required onConnection}) {
          invokedUris.add(uri);
          return const Stream.empty();
        },
      );
      addTearDown(container.disposeContainer);

      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(invokedUris, isEmpty);
      expect(container.read(signalingProvider).connections, isEmpty);
    });

    test('uses configured signaling URI instead of hardcoded default and deduplicates repeated SetupSignalingConnection calls', () async {
      const customUri = 'wss://custom-signal.example/v1/ws';
      final invokedUris = <String>[];
      final connectStarted = Completer<void>();
      late final StreamController<WsServerMessage> streamController;
      var subscriptionCanceled = false;
      streamController = StreamController<WsServerMessage>(
        onCancel: () {
          subscriptionCanceled = true;
        },
      );

      final persistence = _StubPersistenceService(
        signalingServers: const [customUri],
        webrtcEnabled: true,
      );
      final container = _createContainer(
        settings: _buildSettings(enableWebrtc: true),
        persistence: persistence,
        connectFn: ({required uri, required info, required privateKey, required onConnection}) {
          invokedUris.add(uri);
          unawaited(Future<void>.sync(() => onConnection(_FakeSignalingConnection())));
          if (!connectStarted.isCompleted) {
            connectStarted.complete();
          }
          return streamController.stream;
        },
      );
      addTearDown(() async {
        await container.global.dispatchAsync(DisconnectSignalingAction());
        await streamController.close();
        container.disposeContainer();
      });

      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await connectStarted.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Dispatching again while already connected/connecting must NOT open a duplicate connection
      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(invokedUris, [customUri]);
      expect(invokedUris, isNot(contains('wss://public.localsend.org/v1/ws')));
      expect(container.read(signalingProvider).connections.containsKey(customUri), isTrue);

      // Register a signaling device, then disconnect and verify subscription cancel + state cleanup
      container.redux(nearbyDevicesProvider).dispatch(
            RegisterSignalingDeviceAction(
              Device(
                signalingId: 'peer-1',
                ip: null,
                version: protocolVersion,
                port: -1,
                https: false,
                fingerprint: 'peer-fp',
                alias: 'Peer',
                deviceModel: 'PC',
                deviceType: DeviceType.desktop,
                download: false,
                avatarUrl: null,
                discoveryMethods: {const SignalingDiscovery(signalingServer: customUri)},
              ),
            ),
          );
      expect(container.read(nearbyDevicesProvider).signalingDevices['peer-fp'], hasLength(1));

      await container.global.dispatchAsync(DisconnectSignalingAction());

      expect(subscriptionCanceled, isTrue);
      expect(container.read(signalingProvider).connections, isEmpty);
      expect(
        container.read(nearbyDevicesProvider).signalingDevices.values.expand((s) => s),
        isEmpty,
      );
    });

    test('skips invalid or empty signaling server URIs without invoking connectFn', () async {
      expect(normalizeSignalingServerUri('http://not-ws'), isNull);
      expect(normalizeSignalingServerUri('   '), isNull);
      expect(normalizeSignalingServerUri('wss://'), isNull);
      expect(normalizeSignalingServerUri('  ws://127.0.0.1:8080/ws  '), 'ws://127.0.0.1:8080/ws');

      final invokedUris = <String>[];
      final persistence = _StubPersistenceService(
        signalingServers: const ['http://not-ws', '   ', 'ftp://invalid.example/ws'],
        webrtcEnabled: true,
      );
      final container = _createContainer(
        settings: _buildSettings(enableWebrtc: true),
        persistence: persistence,
        connectFn: ({required uri, required info, required privateKey, required onConnection}) {
          invokedUris.add(uri);
          return const Stream.empty();
        },
      );
      addTearDown(container.disposeContainer);

      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(invokedUris, isEmpty);
      expect(container.read(signalingProvider).connections, isEmpty);
    });

    test('[BUG-R4-01] ignores stale onConnection callback invoked after DisconnectSignalingAction and allows clean reconnect', () async {
      const customUri = 'wss://custom-signal.example/v1/ws';
      final settingsService = _StubSettingsService(_buildSettings(enableWebrtc: true));
      final firstConnectCalled = Completer<void>();
      final secondConnectCalled = Completer<void>();
      FutureOr<void> Function(LsSignalingConnection)? staleOnConnection;
      final controllers = <StreamController<WsServerMessage>>[];
      var connectCount = 0;
      final freshConn = _FakeSignalingConnection();

      final container = _createContainer(
        settingsService: settingsService,
        persistence: _StubPersistenceService(
          signalingServers: const [customUri],
          webrtcEnabled: true,
        ),
        connectFn: ({required uri, required info, required privateKey, required onConnection}) {
          connectCount++;
          final controller = StreamController<WsServerMessage>();
          controllers.add(controller);
          if (connectCount == 1) {
            staleOnConnection = onConnection;
            if (!firstConnectCalled.isCompleted) {
              firstConnectCalled.complete();
            }
          } else {
            unawaited(Future<void>.sync(() => onConnection(freshConn)));
            if (!secondConnectCalled.isCompleted) {
              secondConnectCalled.complete();
            }
          }
          return controller.stream;
        },
      );
      addTearDown(() async {
        await container.global.dispatchAsync(DisconnectSignalingAction());
        for (final c in controllers) {
          await c.close();
        }
        container.disposeContainer();
      });

      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await firstConnectCalled.future;
      expect(staleOnConnection, isNotNull);

      settingsService.setEnableWebrtcSync(false);
      await container.global.dispatchAsync(DisconnectSignalingAction());

      // Stale onConnection arrives late -> must be ignored
      await Future<void>.sync(() => staleOnConnection!(_FakeSignalingConnection()));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(signalingProvider).connections, isEmpty);
      expect(container.notifier(signalingProvider).isServerConnecting(customUri), isFalse);

      // Re-enable WebRTC and reconnect -> fresh connection opens cleanly
      settingsService.setEnableWebrtcSync(true);
      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await secondConnectCalled.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(connectCount, 2);
      expect(identical(container.read(signalingProvider).connections[customUri], freshConn), isTrue);
    });

    test('[BUG-R4-01] late epoch-0 teardown does not clear epoch-1 connecting guard or connection', () async {
      const customUri = 'wss://custom-signal.example/v1/ws';
      final settingsService = _StubSettingsService(_buildSettings(enableWebrtc: true));
      final epoch0KeyGate = Completer<crypto.KeyPair>();
      final epoch1KeyGate = Completer<crypto.KeyPair>();
      var keyLoadCount = 0;
      var connectCount = 0;
      final epoch1Connected = Completer<void>();
      final epoch1Conn = _FakeSignalingConnection();
      final controllers = <StreamController<WsServerMessage>>[];

      final container = _createContainer(
        settingsService: settingsService,
        persistence: _StubPersistenceService(
          signalingServers: const [customUri],
          webrtcEnabled: true,
          keyPairLoader: () {
            keyLoadCount++;
            return keyLoadCount == 1 ? epoch0KeyGate.future : epoch1KeyGate.future;
          },
        ),
        connectFn: ({required uri, required info, required privateKey, required onConnection}) {
          connectCount++;
          final controller = StreamController<WsServerMessage>();
          controllers.add(controller);
          unawaited(Future<void>.sync(() => onConnection(epoch1Conn)));
          if (!epoch1Connected.isCompleted) {
            epoch1Connected.complete();
          }
          return controller.stream;
        },
      );
      addTearDown(() async {
        if (!epoch0KeyGate.isCompleted) {
          epoch0KeyGate.complete(const crypto.KeyPair(privateKey: 'p', publicKey: 'k'));
        }
        if (!epoch1KeyGate.isCompleted) {
          epoch1KeyGate.complete(const crypto.KeyPair(privateKey: 'p', publicKey: 'k'));
        }
        await container.global.dispatchAsync(DisconnectSignalingAction());
        for (final c in controllers) {
          await c.close();
        }
        container.disposeContainer();
      });

      // Start epoch 0 (paused inside keyPairLoader)
      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.notifier(signalingProvider).connectionEpoch, 0);
      expect(container.notifier(signalingProvider).isServerConnecting(customUri), isTrue);

      // Disconnect (advances to epoch 1), then immediately re-enable and start epoch 1
      settingsService.setEnableWebrtcSync(false);
      await container.global.dispatchAsync(DisconnectSignalingAction());
      expect(container.notifier(signalingProvider).connectionEpoch, 1);

      settingsService.setEnableWebrtcSync(true);
      container.redux(signalingProvider).dispatch(SetupSignalingConnection());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.notifier(signalingProvider).isServerConnecting(customUri), isTrue);

      // Release epoch 0 late while epoch 1 is still connecting -> epoch 0 finally must NOT unmark epoch 1!
      epoch0KeyGate.complete(const crypto.KeyPair(privateKey: 'p0', publicKey: 'k0'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.notifier(signalingProvider).isServerConnecting(customUri), isTrue);
      expect(connectCount, 0);

      // Release epoch 1 -> connects cleanly and keeps connection intact
      epoch1KeyGate.complete(const crypto.KeyPair(privateKey: 'p1', publicKey: 'k1'));
      await epoch1Connected.future;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(connectCount, 1);
      expect(identical(container.read(signalingProvider).connections[customUri], epoch1Conn), isTrue);
    });
  });
}
