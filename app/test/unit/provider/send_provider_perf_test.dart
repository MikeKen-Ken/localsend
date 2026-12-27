import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:common/src/isolate/child/upload_isolate.dart';
import 'package:common/src/isolate/dto/isolate_task.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/dto/send_to_isolate_data.dart';
import 'package:common/src/util/isolate_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/rust/api/http.dart' as rust_http;
import 'package:localsend_app/rust/api/model.dart' as rust_model;
import 'package:refena_flutter/refena_flutter.dart';

class _MemPersistenceService implements PersistenceService {
  List<ReceiveHistoryEntry> history = [];
  bool saveHistory = true;

  @override
  bool isSaveToHistory() => saveHistory;

  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => history;

  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    history = entries;
  }

  @override
  StoredSecurityContext getSecurityContext() => const StoredSecurityContext(
        privateKey: '',
        publicKey: '',
        certificate: '',
        certificateHash: 'sender-fp',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _state;
  _StubSettingsService(this._state);

  @override
  SettingsState init() => _state;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRsHttpClient implements rust_http.RsHttpClient {
  Future<rust_http.PrepareUploadResult> Function(rust_model.PrepareUploadRequestDto payload)? onPrepareUpload;

  @override
  Future<rust_http.PrepareUploadResult> prepareUpload({
    required rust_model.ProtocolType protocol,
    required String ip,
    required int port,
    required rust_model.PrepareUploadRequestDto payload,
    String? publicKey,
    String? pin,
  }) async {
    if (onPrepareUpload != null) {
      return onPrepareUpload!(payload);
    }
    return rust_http.PrepareUploadResult(
      statusCode: 200,
      response: rust_model.PrepareUploadResponseDto(
        sessionId: 'remote-sess-1',
        files: {
          for (final id in payload.files.keys) id: 'tok-$id',
        },
      ),
    );
  }

  @override
  Future<void> cancel({
    required rust_model.ProtocolType protocol,
    required String ip,
    required int port,
    required String sessionId,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUploadIsolateConnector implements IsolateConnector<IsolateTaskStreamResult<double>, SendToIsolateData<IsolateTask<BaseHttpUploadTask>>> {
  final StreamController<IsolateTaskStreamResult<double>> _controller = StreamController<IsolateTaskStreamResult<double>>.broadcast();
  final Future<void> Function(int taskId, HttpUploadTask task, StreamController<IsolateTaskStreamResult<double>> controller) onUpload;

  _FakeUploadIsolateConnector({
    required this.onUpload,
  });

  @override
  Stream<IsolateTaskStreamResult<double>> get receiveFromIsolate => _controller.stream;

  @override
  void sendToIsolate(SendToIsolateData<IsolateTask<BaseHttpUploadTask>> message) {
    final isolateTask = message.data;
    if (isolateTask == null) return;
    final task = isolateTask.data;
    if (task is HttpUploadTask) {
      unawaited(onUpload(isolateTask.id, task, _controller));
    }
  }

  @override
  Isolate get isolate => throw UnimplementedError();

  Future<void> dispose() => _controller.close();
}

const _originDevice = Device(
  signalingId: null,
  ip: '127.0.0.1',
  version: protocolVersion,
  port: 53317,
  https: false,
  fingerprint: 'sender-fp',
  alias: 'Sender',
  deviceModel: 'PC',
  deviceType: DeviceType.desktop,
  download: false,
  avatarUrl: null,
  discoveryMethods: {},
);

const _targetDevice = Device(
  signalingId: null,
  ip: '127.0.0.1',
  version: protocolVersion,
  port: 53317,
  https: false,
  fingerprint: 'target-fp',
  alias: 'TargetDevice',
  deviceModel: 'Desktop',
  deviceType: DeviceType.desktop,
  download: false,
  avatarUrl: null,
  discoveryMethods: {},
);

SettingsState _defaultSettings() => const SettingsState(
      showToken: 'tok',
      alias: 'Sender',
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
    );

SyncState _dummySyncState() => SyncState(
      init: () async {},
      rootIsolateToken: Object(),
      httpClientFactory: (_, __) => throw UnimplementedError(),
      securityContext: const StoredSecurityContext(
        privateKey: '',
        publicKey: '',
        certificate: '',
        certificateHash: 'sender-fp',
      ),
      deviceInfo: DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
      alias: 'Sender',
      avatarUrl: null,
      port: 53317,
      networkWhitelist: null,
      networkBlacklist: null,
      networkExcludeVpnInterfaces: true,
      protocol: ProtocolType.http,
      multicastGroup: defaultMulticastGroup,
      discoveryTimeout: 500,
      serverRunning: true,
      download: false,
    );

CrossFile _fileWithSize(String name, int size, {String? path}) => CrossFile(
      name: name,
      fileType: FileType.other,
      size: size,
      thumbnail: null,
      asset: null,
      path: path ?? '/tmp/$name',
      bytes: null,
      lastModified: null,
      lastAccessed: null,
    );

void main() {
  group('SendNotifier performance & outgoing history', () {
    test('dual-lane scheduling caps large files at 3 without blocking small files and tracks active tasks outside Refena state', () async {
      final persistence = _MemPersistenceService();
      final fakeHttp = _FakeRsHttpClient();
      final largeGates = <Completer<void>>[];
      var activeLarge = 0;
      var maxLargeObserved = 0;
      var smallCompletedWhileLargeHeld = 0;
      final threeLargeStarted = Completer<void>();

      late _FakeUploadIsolateConnector connector;
      connector = _FakeUploadIsolateConnector(
        onUpload: (taskId, task, controller) async {
          if (task.fileSize > 512 * 1024) {
            activeLarge++;
            if (activeLarge > maxLargeObserved) {
              maxLargeObserved = activeLarge;
            }
            if (activeLarge == 3 && !threeLargeStarted.isCompleted) {
              threeLargeStarted.complete();
            }
            final gate = Completer<void>();
            largeGates.add(gate);
            await gate.future;
            activeLarge--;
          } else {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            if (activeLarge > 0) {
              smallCompletedWhileLargeHeld++;
            }
          }
          controller.add(IsolateTaskStreamResult<double>.event(id: taskId, data: 1.0));
          controller.add(IsolateTaskStreamResult<double>.done(id: taskId));
        },
      );
      addTearDown(connector.dispose);

      final connectors = List.generate(maxUploadIsolateCount, (_) => connector);
      final container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(_defaultSettings().copyWith(sendMode: SendMode.multiple)),
          ),
          deviceInfoProvider.overrideWithBuilder((_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null)),
          deviceFullInfoProvider.overrideWithBuilder((_) => _originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: fakeHttp)),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
          parentIsolateProvider.overrideWithNotifier(
            (_) => IsolateController(
              initialState: ParentIsolateState(
                syncState: _dummySyncState(),
                httpScanDiscovery: null,
                multicastDiscovery: null,
                httpUpload: connectors,
              ),
            ),
          ),
        ],
      );

      final files = <CrossFile>[
        for (var i = 0; i < 5; i++) _fileWithSize('large_$i.bin', 1024 * 1024),
        for (var i = 0; i < 6; i++) _fileWithSize('small_$i.bin', 4096),
      ];

      final sendFuture = container.notifier(sendProvider).startSession(
            target: _targetDevice,
            files: files,
            background: true,
          );

      await threeLargeStarted.future.timeout(const Duration(seconds: 2));
      // Give small-lane workers time to finish while 3 large files are still held open.
      await Future<void>.delayed(const Duration(milliseconds: 80));

      final sessionId = container.read(sendProvider).keys.single;
      final midSession = container.read(sendProvider)[sessionId]!;
      expect(midSession.sendingTasks, isNull, reason: 'Active tasks must live in private _sendingTasks, not Refena state');
      expect(container.notifier(sendProvider).activeTaskCountForTest(sessionId), greaterThanOrEqualTo(3));
      expect(maxLargeObserved, lessThanOrEqualTo(3));
      expect(smallCompletedWhileLargeHeld, 6, reason: 'All 6 small files must finish without HoL blocking from large files');

      // Release initial 3 large gates, then wait briefly and release remaining 2 large gates.
      for (final g in List<Completer<void>>.from(largeGates)) {
        if (!g.isCompleted) g.complete();
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
      for (final g in List<Completer<void>>.from(largeGates)) {
        if (!g.isCompleted) g.complete();
      }

      await sendFuture;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final doneSession = container.read(sendProvider)[sessionId]!;
      expect(doneSession.status, SessionStatus.finished);
      expect(doneSession.finishedCount, 11);
      expect(doneSession.failedCount, 0);
      expect(doneSession.totalBytes, 5 * 1024 * 1024 + 6 * 4096);
      expect(container.notifier(sendProvider).activeTaskCountForTest(sessionId), 0);
      expect(persistence.history.where((e) => e.isOutgoing).length, 11);
    });

    test('coalesces >16 file completions, flushes synchronously before _finish/retry, and maintains incremental counters', () async {
      final persistence = _MemPersistenceService();
      final fakeHttp = _FakeRsHttpClient();
      var failFirstAttempt = true;

      late _FakeUploadIsolateConnector connector;
      connector = _FakeUploadIsolateConnector(
        onUpload: (taskId, task, controller) async {
          if (failFirstAttempt && (task.filePath?.endsWith('tiny_0.bin') == true || task.filePath?.endsWith('tiny_1.bin') == true)) {
            controller.add(IsolateTaskStreamResult<double>.error(id: taskId, error: 'simulated network drop'));
            return;
          }
          controller.add(IsolateTaskStreamResult<double>.event(id: taskId, data: 1.0));
          controller.add(IsolateTaskStreamResult<double>.done(id: taskId));
        },
      );
      addTearDown(connector.dispose);

      final container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(_defaultSettings().copyWith(sendMode: SendMode.multiple)),
          ),
          deviceInfoProvider.overrideWithBuilder((_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null)),
          deviceFullInfoProvider.overrideWithBuilder((_) => _originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: fakeHttp)),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
          parentIsolateProvider.overrideWithNotifier(
            (_) => IsolateController(
              initialState: ParentIsolateState(
                syncState: _dummySyncState(),
                httpScanDiscovery: null,
                multicastDiscovery: null,
                httpUpload: List.generate(maxUploadIsolateCount, (_) => connector),
              ),
            ),
          ),
        ],
      );

      final files = List.generate(24, (i) => _fileWithSize('tiny_$i.bin', 1024));
      await container.notifier(sendProvider).startSession(
            target: _targetDevice,
            files: files,
            background: true,
          );

      final sessionId = container.read(sendProvider).keys.single;
      final afterFirstRun = container.read(sendProvider)[sessionId]!;
      expect(container.notifier(sendProvider).pendingUpdateCountForTest(sessionId), 0);
      expect(afterFirstRun.status, SessionStatus.finishedWithErrors);
      expect(afterFirstRun.finishedCount, 22);
      expect(afterFirstRun.failedCount, 2);
      expect(afterFirstRun.totalBytes, 24 * 1024);

      failFirstAttempt = false;
      await container.notifier(sendProvider).retryFailedFiles(sessionId);

      final afterRetry = container.read(sendProvider)[sessionId]!;
      expect(afterRetry.status, SessionStatus.finished);
      expect(afterRetry.finishedCount, 24);
      expect(afterRetry.failedCount, 0);
    });

    test('records App-to-App outgoing history on HTTP 204 single-text-message path', () async {
      final persistence = _MemPersistenceService();
      final fakeHttp = _FakeRsHttpClient()
        ..onPrepareUpload = (_) async => const rust_http.PrepareUploadResult(
              statusCode: 204,
              response: null,
            );

      final container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(_defaultSettings().copyWith(sendMode: SendMode.multiple)),
          ),
          deviceInfoProvider.overrideWithBuilder((_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null)),
          deviceFullInfoProvider.overrideWithBuilder((_) => _originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: fakeHttp)),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
          parentIsolateProvider.overrideWithNotifier(
            (_) => IsolateController(
              initialState: ParentIsolateState.initial(_dummySyncState()),
            ),
          ),
        ],
      );

      const message = 'Hello from PulseDrop Wave 2';
      final textBytes = utf8.encode(message);
      await container.notifier(sendProvider).startSession(
            target: _targetDevice,
            files: [
              CrossFile(
                name: 'msg.txt',
                fileType: FileType.text,
                size: textBytes.length,
                thumbnail: null,
                asset: null,
                path: null,
                bytes: textBytes,
                lastModified: null,
                lastAccessed: null,
              ),
            ],
            background: true,
          );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      final history = container.read(receiveHistoryProvider);
      expect(history, hasLength(1));
      expect(history.single.isOutgoing, isTrue);
      expect(history.single.isMessage, isTrue);
      expect(history.single.fileName, message);
      expect(history.single.senderAlias, _targetDevice.alias);
    });
  });
}
