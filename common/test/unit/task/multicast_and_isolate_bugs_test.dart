import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:common/src/isolate/child/http_provider.dart';
import 'package:common/src/isolate/child/sync_provider.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/parent/actions.dart';
import 'package:common/src/task/discovery/multicast_discovery.dart';
import 'package:refena/refena.dart';
import 'package:test/test.dart';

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

void main() {
  group('MulticastService lifecycle safety & 3-wave UDP announcement', () {
    test('calling restartListener multiple times rapidly must be idempotent and never throw StateError', () {
      final container = RefenaContainer();
      final service = container.read(multicastDiscoveryProvider);

      expect(() {
        service.restartListener();
        service.restartListener();
        service.restartListener();
      }, returnsNormally);
    });

    test('sendAnnouncement fires wave 0 immediately (0ms) and completes all 3 waves [0, 300, 1500]', () async {
      const testGroup = '224.0.0.167';
      final groupAddr = InternetAddress(testGroup);
      final receiver = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      receiver.multicastLoopback = true;
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final iface in interfaces) {
        try {
          receiver.joinMulticast(groupAddr, iface);
        } catch (_) {}
      }

      final receivedPayloads = <String>[];
      final firstWaveArrived = Completer<int>();
      final sw = Stopwatch()..start();
      receiver.listen((event) {
        if (event == RawSocketEvent.read) {
          Datagram? dg;
          while ((dg = receiver.receive()) != null) {
            receivedPayloads.add(utf8.decode(dg!.data));
            if (!firstWaveArrived.isCompleted) {
              firstWaveArrived.complete(sw.elapsedMilliseconds);
            }
          }
        }
      });

      try {
        final container = RefenaContainer(
          overrides: [
            syncProvider.overrideWithNotifier(
              (ref) => SyncService(
                initial: SyncState(
                  init: () async {},
                  rootIsolateToken: Object(),
                  httpClientFactory: (_, __) => _NoopHttpClient(),
                  securityContext: const StoredSecurityContext(
                    privateKey: '',
                    publicKey: '',
                    certificate: '',
                    certificateHash: 'test-fp-hash',
                  ),
                  deviceInfo: DeviceInfoResult(
                    deviceType: DeviceType.desktop,
                    deviceModel: 'TestHost',
                    androidSdkInt: null,
                  ),
                  alias: 'AnnouncerNode',
                  avatarUrl: null,
                  port: receiver.port,
                  networkWhitelist: null,
                  networkBlacklist: null,
                  networkExcludeVpnInterfaces: false,
                  protocol: ProtocolType.https,
                  multicastGroup: testGroup,
                  discoveryTimeout: 500,
                  serverRunning: true,
                  download: false,
                ),
              ),
            ),
          ],
        );

        final service = container.read(multicastDiscoveryProvider);
        await service.sendAnnouncement();
        await Future<void>.delayed(const Duration(milliseconds: 80));

        final firstWaveMs = await firstWaveArrived.future.timeout(const Duration(milliseconds: 500));
        expect(firstWaveMs, lessThan(80), reason: 'Wave 0 must fire immediately at 0ms');
        expect(
          receivedPayloads.length,
          greaterThanOrEqualTo(3),
          reason: 'All 3 announcement waves must be transmitted before sockets are closed',
        );
        expect(receivedPayloads.length % 3, 0, reason: 'Every active interface must emit all 3 waves');
        expect(receivedPayloads.first, contains('AnnouncerNode'));
      } finally {
        receiver.close();
      }
    });

    test('sendAnnouncement reuses active listener sockets without closing them', () async {
      const testGroup = '224.0.0.167';
      final probe = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final freePort = probe.port;
      probe.close();

      final container = RefenaContainer(
        overrides: [
          syncProvider.overrideWithNotifier(
            (ref) => SyncService(
              initial: SyncState(
                init: () async {},
                rootIsolateToken: Object(),
                httpClientFactory: (_, __) => _NoopHttpClient(),
                securityContext: const StoredSecurityContext(
                  privateKey: '',
                  publicKey: '',
                  certificate: '',
                  certificateHash: 'listener-fp',
                ),
                deviceInfo: DeviceInfoResult(
                  deviceType: DeviceType.desktop,
                  deviceModel: 'ListenerHost',
                  androidSdkInt: null,
                ),
                alias: 'ListenerNode',
                avatarUrl: null,
                port: freePort,
                networkWhitelist: null,
                networkBlacklist: null,
                networkExcludeVpnInterfaces: false,
                protocol: ProtocolType.https,
                multicastGroup: testGroup,
                discoveryTimeout: 500,
                serverRunning: false,
                download: false,
              ),
            ),
          ),
        ],
      );

      final service = container.read(multicastDiscoveryProvider);
      final discoveredPeers = <Device>[];
      final peerArrived = Completer<void>();
      final sub = service.startListener().listen((device) {
        discoveredPeers.add(device);
        if (device.fingerprint == 'peer-fp-after-announce' && !peerArrived.isCompleted) {
          peerArrived.complete();
        }
      });

      try {
        // Wait briefly for listener sockets to bind and initial announcement to complete.
        await Future<void>.delayed(const Duration(milliseconds: 2100));

        // Explicit announcement while listener is active must reuse sockets without closing them.
        await service.sendAnnouncement();

        // Send a peer announcement AFTER sendAnnouncement() returns; listener must still be open to receive it.
        final sender = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        try {
          sender.multicastLoopback = true;
          final payload = utf8.encode(
            jsonEncode(
              MulticastDto(
                alias: 'AfterAnnouncePeer',
                version: '2.1',
                deviceModel: 'PeerModel',
                deviceType: DeviceType.desktop,
                avatarUrl: null,
                fingerprint: 'peer-fp-after-announce',
                port: freePort,
                protocol: ProtocolType.https,
                download: false,
                announcement: false,
                announce: false,
              ).toJson(),
            ),
          );
          sender.send(payload, InternetAddress(testGroup), freePort);
          await peerArrived.future.timeout(const Duration(seconds: 2));
        } finally {
          sender.close();
        }

        expect(discoveredPeers.any((d) => d.fingerprint == 'peer-fp-after-announce'), isTrue);
      } finally {
        service.restartListener();
        await sub.cancel();
      }
    });
  });

  group('CustomCancelToken multi-listener & idempotency', () {
    test('notifies all registered listeners exactly once and immediately invokes late listeners', () {
      final token = CustomCancelToken();
      var a = 0;
      var b = 0;
      var late = 0;

      token.setCancel(() => a++);
      token.addListener(() => b++);
      expect(token.isCanceled, isFalse);

      token.cancel();
      token.cancel(); // idempotent

      expect(token.isCanceled, isTrue);
      expect(a, 1);
      expect(b, 1);

      token.addListener(() => late++);
      expect(late, 1);
    });
  });

  group('Isolate stream subscription cleanup', () {
    test('cancels upstream broadcast subscription on task error and consumer cancel', () async {
      final broadcast = StreamController<IsolateTaskStreamResult<double>>.broadcast();
      addTearDown(broadcast.close);

      final stream1 = convertIsolateResponseToStreamForTest<double>(
        taskId: 101,
        receiveFromIsolate: broadcast.stream,
      );
      final errors = <Object>[];
      final doneCompleter = Completer<void>();
      stream1.listen((_) {}, onError: errors.add, onDone: doneCompleter.complete);
      expect(broadcast.hasListener, isTrue);

      broadcast.add(IsolateTaskStreamResult<double>.error(id: 101, error: 'boom'));
      await doneCompleter.future;
      expect(errors, hasLength(1));
      expect(broadcast.hasListener, isFalse);

      final stream2 = convertIsolateResponseToStreamForTest<double>(
        taskId: 102,
        receiveFromIsolate: broadcast.stream,
      );
      final sub2 = stream2.listen((_) {});
      expect(broadcast.hasListener, isTrue);
      await sub2.cancel();
      expect(broadcast.hasListener, isFalse);
    });
  });
}
