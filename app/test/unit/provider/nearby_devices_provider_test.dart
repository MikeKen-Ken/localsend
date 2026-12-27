import 'dart:async';
import 'dart:isolate';

import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:common/src/isolate/child/http_provider.dart';
import 'package:common/src/isolate/child/http_scan_discovery_isolate.dart';
import 'package:common/src/isolate/child/sync_provider.dart';
import 'package:common/src/isolate/dto/isolate_task.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/dto/send_to_isolate_data.dart';
import 'package:common/src/isolate/parent/parent_isolate_provider.dart';
import 'package:common/src/util/isolate_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';

import '../../mocks.mocks.dart';

class _NoopHttpClient implements CustomHttpClient {
  @override
  Future<String> get({required String uri, required Map<String, String> query}) async => '';

  @override
  Future<String> post({required String uri, Map<String, String> query = const {}, required Map<String, dynamic> json}) async => '';

  @override
  Future<void> postStream({
    required String uri,
    required Map<String, String> query,
    required Map<String, String> headers,
    required Stream<List<int>> stream,
    required void Function(double) onSendProgress,
    required CustomCancelToken cancelToken,
  }) async {}
}

class _FakeHttpScanConnector
    implements IsolateConnector<IsolateTaskStreamResult<Device>, SendToIsolateData<IsolateTask<HttpScanTask>>> {
  final StreamController<IsolateTaskStreamResult<Device>> _controller = StreamController.broadcast();
  final Device? Function(HttpFavoriteScanTask task) onFavoriteScan;
  int favoriteScanCalls = 0;

  _FakeHttpScanConnector({required this.onFavoriteScan});

  @override
  Stream<IsolateTaskStreamResult<Device>> get receiveFromIsolate => _controller.stream;

  @override
  Isolate get isolate => Isolate.current;

  @override
  void sendToIsolate(SendToIsolateData<IsolateTask<HttpScanTask>> message) {
    final isolateTask = message.data;
    if (isolateTask != null && isolateTask.data is HttpFavoriteScanTask) {
      final task = isolateTask.data as HttpFavoriteScanTask;
      favoriteScanCalls++;
      final result = onFavoriteScan(task);
      scheduleMicrotask(() {
        if (result != null) {
          _controller.add(IsolateTaskStreamResult.event(id: isolateTask.id, data: result));
        }
        _controller.add(IsolateTaskStreamResult.done(id: isolateTask.id));
      });
    }
  }

  Future<void> close() => _controller.close();
}

Device _makeDevice({
  String ip = '192.168.1.50',
  int port = 53317,
  String fingerprint = 'peer-fp-1',
  String? avatarUrl,
}) {
  return Device(
    signalingId: null,
    ip: ip,
    version: '2.1',
    port: port,
    https: true,
    fingerprint: fingerprint,
    alias: 'Peer',
    deviceModel: 'Desktop',
    deviceType: DeviceType.desktop,
    avatarUrl: avatarUrl,
    download: false,
    discoveryMethods: {MulticastDiscovery()},
  );
}

void main() {
  test('RefreshDeviceInfoAction negatively caches avatarUrl == null for 5 minutes and refreshes after expiry or avatar appearance', () async {
    var currentNow = DateTime(2026, 1, 1, 12, 0, 0);
    Device? nextInfoResponse = _makeDevice(avatarUrl: null);

    final connector = _FakeHttpScanConnector(
      onFavoriteScan: (_) => nextInfoResponse,
    );
    addTearDown(connector.close);

    final persistence = MockPersistenceService();
    when(persistence.getFavorites()).thenReturn([]);

    final container = RefenaContainer(
      overrides: [
        parentIsolateProvider.overrideWithNotifier(
          (ref) => IsolateController(
            initialState: ParentIsolateState(
              syncState: SyncState(
                init: () async {},
                rootIsolateToken: Object(),
                httpClientFactory: (_, __) => _NoopHttpClient(),
                securityContext: const StoredSecurityContext(
                  privateKey: '',
                  publicKey: '',
                  certificate: '',
                  certificateHash: 'self-fp',
                ),
                deviceInfo: DeviceInfoResult(
                  deviceType: DeviceType.desktop,
                  deviceModel: 'Self',
                  androidSdkInt: null,
                ),
                alias: 'Self',
                avatarUrl: null,
                port: 53317,
                networkWhitelist: null,
                networkBlacklist: null,
                networkExcludeVpnInterfaces: false,
                protocol: ProtocolType.https,
                multicastGroup: '224.0.0.167',
                discoveryTimeout: 500,
                serverRunning: true,
                download: false,
              ),
              httpScanDiscovery: connector,
              multicastDiscovery: null,
              httpUpload: const [],
            ),
          ),
        ),
        favoritesProvider.overrideWithNotifier((ref) => FavoritesService(persistence)),
        discoveryLoggerProvider.overrideWithNotifier((ref) => DiscoveryLogger()),
        nearbyDevicesProvider.overrideWithNotifier(
          (ref) => NearbyDevicesService(
            isolateController: ref.notifier(parentIsolateProvider),
            favoriteService: ref.notifier(favoritesProvider),
            discoveryLogs: ref.notifier(discoveryLoggerProvider),
            now: () => currentNow,
          ),
        ),
      ],
    );

    final udpDevice = _makeDevice(avatarUrl: null);

    // 1. First refresh fetches /info and sees avatarUrl == null -> caches negative entry.
    await container.redux(nearbyDevicesProvider).dispatchAsync(RefreshDeviceInfoAction(udpDevice));
    expect(connector.favoriteScanCalls, 1);

    // 2. Within 5-minute TTL, subsequent UDP broadcasts must skip /info.
    currentNow = currentNow.add(const Duration(minutes: 4, seconds: 59));
    await container.redux(nearbyDevicesProvider).dispatchAsync(RefreshDeviceInfoAction(udpDevice));
    expect(connector.favoriteScanCalls, 1);

    // 3. After 5-minute TTL expires, /info is re-queried.
    currentNow = currentNow.add(const Duration(seconds: 2));
    nextInfoResponse = _makeDevice(avatarUrl: 'https://192.168.1.50:53317/api/localsend/v2/avatar');
    await container.redux(nearbyDevicesProvider).dispatchAsync(RefreshDeviceInfoAction(udpDevice));
    expect(connector.favoriteScanCalls, 2);
    expect(
      container.read(nearbyDevicesProvider).devices['192.168.1.50']?.avatarUrl,
      'https://192.168.1.50:53317/api/localsend/v2/avatar',
    );
  });

  test('RegisterDeviceAction with non-null avatarUrl clears negative cache', () async {
    var currentNow = DateTime(2026, 1, 1, 12, 0, 0);
    final connector = _FakeHttpScanConnector(
      onFavoriteScan: (_) => _makeDevice(avatarUrl: null),
    );
    addTearDown(connector.close);

    final persistence = MockPersistenceService();
    when(persistence.getFavorites()).thenReturn([]);

    final container = RefenaContainer(
      overrides: [
        parentIsolateProvider.overrideWithNotifier(
          (ref) => IsolateController(
            initialState: ParentIsolateState(
              syncState: SyncState(
                init: () async {},
                rootIsolateToken: Object(),
                httpClientFactory: (_, __) => _NoopHttpClient(),
                securityContext: const StoredSecurityContext(
                  privateKey: '',
                  publicKey: '',
                  certificate: '',
                  certificateHash: 'self-fp',
                ),
                deviceInfo: DeviceInfoResult(
                  deviceType: DeviceType.desktop,
                  deviceModel: 'Self',
                  androidSdkInt: null,
                ),
                alias: 'Self',
                avatarUrl: null,
                port: 53317,
                networkWhitelist: null,
                networkBlacklist: null,
                networkExcludeVpnInterfaces: false,
                protocol: ProtocolType.https,
                multicastGroup: '224.0.0.167',
                discoveryTimeout: 500,
                serverRunning: true,
                download: false,
              ),
              httpScanDiscovery: connector,
              multicastDiscovery: null,
              httpUpload: const [],
            ),
          ),
        ),
        favoritesProvider.overrideWithNotifier((ref) => FavoritesService(persistence)),
        discoveryLoggerProvider.overrideWithNotifier((ref) => DiscoveryLogger()),
        nearbyDevicesProvider.overrideWithNotifier(
          (ref) => NearbyDevicesService(
            isolateController: ref.notifier(parentIsolateProvider),
            favoriteService: ref.notifier(favoritesProvider),
            discoveryLogs: ref.notifier(discoveryLoggerProvider),
            now: () => currentNow,
          ),
        ),
      ],
    );

    final noAvatar = _makeDevice(avatarUrl: null);
    await container.redux(nearbyDevicesProvider).dispatchAsync(RefreshDeviceInfoAction(noAvatar));
    expect(connector.favoriteScanCalls, 1);

    // Registering device with an avatar clears negative cache & stores avatarUrl.
    final withAvatar = _makeDevice(avatarUrl: 'https://192.168.1.50:53317/api/localsend/v2/avatar');
    await container.redux(nearbyDevicesProvider).dispatchAsync(RegisterDeviceAction(withAvatar));
    expect(
      container.read(nearbyDevicesProvider).devices['192.168.1.50']?.avatarUrl,
      'https://192.168.1.50:53317/api/localsend/v2/avatar',
    );
  });
}
