import 'package:common/model/device.dart';
import 'package:common/src/isolate/child/http_provider.dart';
import 'package:common/src/task/discovery/http_scan_discovery.dart';
import 'package:common/src/task/discovery/http_target_discovery.dart';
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

class _RecordingTargetDiscoveryService extends HttpTargetDiscoveryService {
  final List<String> probedIps = [];

  _RecordingTargetDiscoveryService() : super(_NoopHttpClient(), 'test-fp');

  @override
  Future<Device?> discover({
    required String ip,
    required int port,
    required bool https,
    void Function(String url, Object? error)? onError = HttpTargetDiscoveryService.defaultErrorPrinter,
  }) async {
    probedIps.add(ip);
    return null;
  }
}

void main() {
  test('HttpScanDiscoveryService.getStream probes 1..254 only and excludes local IP', () async {
    final recorder = _RecordingTargetDiscoveryService();
    final container = RefenaContainer(
      overrides: [
        httpTargetDiscoveryProvider.overrideWithBuilder((_) => recorder),
      ],
    );

    final service = container.read(httpScanDiscoveryProvider);
    final devices = await service
        .getStream(
          networkInterface: '192.168.10.42',
          port: 53317,
          https: false,
        )
        .toList();

    expect(devices, isEmpty);
    expect(recorder.probedIps, hasLength(253));
    expect(recorder.probedIps, contains('192.168.10.1'));
    expect(recorder.probedIps, contains('192.168.10.254'));
    expect(recorder.probedIps, isNot(contains('192.168.10.0')));
    expect(recorder.probedIps, isNot(contains('192.168.10.255')));
    expect(recorder.probedIps, isNot(contains('192.168.10.42')));
  });
}
