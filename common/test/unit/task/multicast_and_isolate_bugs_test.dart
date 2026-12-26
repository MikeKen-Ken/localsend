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

    test('sendAnnouncement keeps sockets open across all 3 waves (100ms, 500ms, 2000ms)', () async {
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
      receiver.listen((event) {
        if (event == RawSocketEvent.read) {
          Datagram? dg;
          while ((dg = receiver.receive()) != null) {
            receivedPayloads.add(utf8.decode(dg!.data));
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

        // Must be an exact multiple of 3 (>= 3, i.e. 3 waves * active interfaces);
        // before the fix, socket.close() inside wave 1 caused only 1 wave per interface!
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
