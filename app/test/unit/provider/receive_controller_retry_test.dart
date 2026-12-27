import 'dart:io';
import 'dart:typed_data';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/receiving_file.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/receive_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _state;
  _StubSettingsService(this._state);
  @override
  SettingsState init() => _state;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['127.0.0.1'], initialized: true);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAvatarService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  @override
  List<FavoriteDevice> init() => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemPersistenceService implements PersistenceService {
  List<ReceiveHistoryEntry> saved = [];
  void Function()? onIsSaveToHistory;
  @override
  bool isSaveToHistory() {
    onIsSaveToHistory?.call();
    return false;
  }

  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => saved;
  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    saved = entries;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _senderDevice = Device(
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

class _TestHarness {
  final Directory tempDir;
  final SimpleServer server;
  final int port;
  final RefenaContainer container;
  final ReceiveController receiveController;
  final _MemPersistenceService persistence;
  final ServerState? Function() getServerState;

  _TestHarness({
    required this.tempDir,
    required this.server,
    required this.port,
    required this.container,
    required this.receiveController,
    required this.persistence,
    required this.getServerState,
  });

  Future<void> dispose() async {
    await server.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<_TestHarness> _createHarness({
  required String sessionId,
  required Map<String, ReceivingFile> files,
  SessionStatus initialStatus = SessionStatus.sending,
  int? startTime,
}) async {
  final tempDir = await Directory.systemTemp.createTemp('recv_retry_test_');
  final rawServer = await HttpServer.bind('127.0.0.1', 0);
  final router = SimpleServerRouteBuilder();
  final memPersistence = _MemPersistenceService();

  final settings = SettingsState(
    showToken: 'tok',
    alias: 'Receiver',
    theme: ThemeMode.system,
    colorMode: ColorMode.system,
    locale: null,
    port: rawServer.port,
    networkWhitelist: null,
    networkBlacklist: null,
    networkExcludeVpnInterfaces: true,
    multicastGroup: defaultMulticastGroup,
    destination: tempDir.path,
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
  );

  final container = RefenaContainer(
    overrides: [
      persistenceProvider.overrideWithValue(memPersistence),
      settingsProvider.overrideWithNotifier((_) => _StubSettingsService(settings)),
      deviceInfoProvider.overrideWithBuilder(
        (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
      ),
      localIpProvider.overrideWithNotifier((_) => _StubLocalIpService()),
      avatarLocalProvider.overrideWithNotifier((_) => _StubAvatarService()),
      favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
      receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(memPersistence)),
    ],
  );

  late ServerState? serverState;
  final utils = ServerUtils(
    refFunc: () => container,
    getState: () => serverState!,
    getStateOrNull: () => serverState,
    setState: (b) => serverState = b(serverState),
  );
  final receiveController = ReceiveController(utils);
  receiveController.installRoutes(
    router: router,
    alias: 'Receiver',
    port: rawServer.port,
    https: false,
    fingerprint: 'recv-fp',
    showToken: 'tok',
  );
  final simple = SimpleServer.start(server: rawServer, routes: router);

  serverState = ServerState(
    httpServer: simple,
    alias: 'Receiver',
    port: rawServer.port,
    https: false,
    session: ReceiveSessionState(
      sessionId: sessionId,
      status: initialStatus,
      sender: _senderDevice,
      senderAlias: 'Sender',
      files: files,
      startTime: startTime,
      endTime: null,
      destinationDirectory: tempDir.path,
      cacheDirectory: tempDir.path,
      saveToGallery: false,
      createdDirectories: {},
      responseHandler: null,
    ),
    webSendState: null,
    pinAttempts: {},
  );

  return _TestHarness(
    tempDir: tempDir,
    server: simple,
    port: rawServer.port,
    container: container,
    receiveController: receiveController,
    persistence: memPersistence,
    getServerState: () => serverState,
  );
}

ReceivingFile _makeReceivingFile({
  required String id,
  required String fileName,
  required int size,
  required String token,
  FileStatus status = FileStatus.queue,
  String? errorMessage,
}) {
  return ReceivingFile(
    file: FileDto(
      id: id,
      fileName: fileName,
      size: size,
      fileType: FileType.other,
      hash: null,
      preview: null,
      metadata: null,
    ),
    status: status,
    token: token,
    desiredName: fileName,
    path: null,
    savedToGallery: false,
    errorMessage: errorMessage,
  );
}

Future<int> _postUpload({
  required int port,
  required String sessionId,
  required String fileId,
  required String token,
  required Uint8List bytes,
  bool chunked = false,
}) async {
  final cli = HttpClient();
  try {
    final req = await cli.postUrl(
      Uri.parse('http://127.0.0.1:$port/api/localsend/v2/upload?sessionId=$sessionId&fileId=$fileId&token=$token'),
    );
    if (chunked) {
      req.headers.chunkedTransferEncoding = true;
    } else {
      req.contentLength = bytes.length;
    }
    req.add(bytes);
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  } finally {
    cli.close(force: true);
  }
}

void main() {
  group('ReceiveController failed file retry', () {
    test('failed upload sets FileStatus.failed + finishedWithErrors (500), and subsequent retry succeeds (200) with full file and SessionStatus.finished', () async {
      const expectedSize = 4096;
      final fullPayload = Uint8List.fromList(List.generate(expectedSize, (i) => (i * 7 + 3) & 0xFF));
      final partialPayload = Uint8List(1024);

      final harness = await _createHarness(
        sessionId: 'sess-retry',
        files: {
          'f1': _makeReceivingFile(
            id: 'f1',
            fileName: 'retry_target.bin',
            size: expectedSize,
            token: 'tok-1',
          ),
        },
      );
      addTearDown(harness.dispose);

      // 1) Initial failing upload (truncated chunked stream -> 500)
      final failStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-retry',
        fileId: 'f1',
        token: 'tok-1',
        bytes: partialPayload,
        chunked: true,
      );
      expect(failStatus, 500);

      final failedEntry = harness.getServerState()!.session!.files['f1']!;
      expect(failedEntry.status, FileStatus.failed);
      expect(failedEntry.errorMessage, isNotNull);
      expect(harness.getServerState()!.session!.status, SessionStatus.finishedWithErrors);

      // 2) Subsequent retry with full valid content succeeds (200)
      final retryStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-retry',
        fileId: 'f1',
        token: 'tok-1',
        bytes: fullPayload,
      );
      expect(retryStatus, 200);

      final retriedEntry = harness.getServerState()!.session!.files['f1']!;
      expect(retriedEntry.status, FileStatus.finished);
      expect(retriedEntry.errorMessage, isNull);
      expect(retriedEntry.path, isNotNull);
      expect(harness.getServerState()!.session!.status, SessionStatus.finished);

      final writtenFile = File(retriedEntry.path!);
      expect(await writtenFile.exists(), isTrue);
      expect(await writtenFile.readAsBytes(), fullPayload);

      expect(
        harness.container.read(progressProvider).getTotalTransferredBytes(
              sessionId: 'sess-retry',
              files: [retriedEntry.file],
            ),
        expectedSize,
      );
    });

    test('uploading a FileStatus.finished or FileStatus.sending file still returns HTTP 409', () async {
      final harness = await _createHarness(
        sessionId: 'sess-409',
        files: {
          'f_done': _makeReceivingFile(
            id: 'f_done',
            fileName: 'done.bin',
            size: 128,
            token: 'tok-done',
            status: FileStatus.finished,
          ),
          'f_sending': _makeReceivingFile(
            id: 'f_sending',
            fileName: 'sending.bin',
            size: 128,
            token: 'tok-sending',
            status: FileStatus.sending,
          ),
          'f_queue': _makeReceivingFile(
            id: 'f_queue',
            fileName: 'queue.bin',
            size: 128,
            token: 'tok-queue',
            status: FileStatus.queue,
          ),
        },
      );
      addTearDown(harness.dispose);

      final payload = Uint8List(128)..fillRange(0, 128, 0x5A);

      final doneStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-409',
        fileId: 'f_done',
        token: 'tok-done',
        bytes: payload,
      );
      expect(doneStatus, 409);

      final sendingStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-409',
        fileId: 'f_sending',
        token: 'tok-sending',
        bytes: payload,
      );
      expect(sendingStatus, 409);
      expect(harness.getServerState()!.session!.files['f_done']!.status, FileStatus.finished);
      expect(harness.getServerState()!.session!.files['f_sending']!.status, FileStatus.sending);
    });

    test('retrying a tiny (<= 256 KiB) failed file in a >16-file session succeeds and transitions cleanly', () async {
      const tinySize = 1024;
      const totalFiles = 20;
      final retryPayload = Uint8List.fromList(List.generate(tinySize, (i) => (i + 17) & 0xFF));

      final files = <String, ReceivingFile>{
        't0': _makeReceivingFile(
          id: 't0',
          fileName: 'tiny_0.bin',
          size: tinySize,
          token: 'tok-0',
          status: FileStatus.queue,
        ),
        for (var i = 1; i < totalFiles; i++)
          't$i': _makeReceivingFile(
            id: 't$i',
            fileName: 'tiny_$i.bin',
            size: tinySize,
            token: 'tok-$i',
            status: FileStatus.finished,
          ),
      };

      final harness = await _createHarness(
        sessionId: 'sess-tiny-retry',
        files: files,
        startTime: DateTime.now().millisecondsSinceEpoch,
      );
      addTearDown(harness.dispose);

      // Fail tiny file t0 in >16-file batch (truncated chunked upload -> 500)
      final failStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-tiny-retry',
        fileId: 't0',
        token: 'tok-0',
        bytes: Uint8List(256),
        chunked: true,
      );
      expect(failStatus, 500);
      expect(harness.getServerState()!.session!.files['t0']!.status, FileStatus.failed);
      expect(harness.getServerState()!.session!.files['t0']!.errorMessage, isNotNull);
      expect(harness.getServerState()!.session!.status, SessionStatus.finishedWithErrors);

      // Retry t0 with full valid payload -> 200 and session transitions to finished
      final retryStatus = await _postUpload(
        port: harness.port,
        sessionId: 'sess-tiny-retry',
        fileId: 't0',
        token: 'tok-0',
        bytes: retryPayload,
      );
      expect(retryStatus, 200);

      final retried = harness.getServerState()!.session!.files['t0']!;
      expect(retried.status, FileStatus.finished);
      expect(retried.errorMessage, isNull);
      expect(retried.path, isNotNull);
      expect(harness.getServerState()!.session!.status, SessionStatus.finished);

      final savedFile = File(retried.path!);
      expect(await savedFile.exists(), isTrue);
      expect(await savedFile.readAsBytes(), retryPayload);
    });

    test('returns HTTP 200 when session is closed concurrently (e.g. quickSave) after fileSavedOk becomes true', () async {
      final payload = Uint8List.fromList(List.generate(512, (i) => i & 0xFF));
      final harness = await _createHarness(
        sessionId: 'sess-quicksave-race',
        files: {
          'f1': _makeReceivingFile(
            id: 'f1',
            fileName: 'concurrent_a.bin',
            size: payload.length,
            token: 'tok-1',
          ),
          'f2': _makeReceivingFile(
            id: 'f2',
            fileName: 'concurrent_b.bin',
            size: payload.length,
            token: 'tok-2',
            status: FileStatus.finished,
          ),
        },
      );
      addTearDown(harness.dispose);

      // Simulate a concurrent quickSave closeSession() running while _uploadHandler awaits AddHistoryEntryAction
      // after fileSavedOk has already been set to true.
      harness.persistence.onIsSaveToHistory = () {
        harness.persistence.onIsSaveToHistory = null;
        harness.receiveController.closeSession();
      };

      final status = await _postUpload(
        port: harness.port,
        sessionId: 'sess-quicksave-race',
        fileId: 'f1',
        token: 'tok-1',
        bytes: payload,
      );
      expect(status, 200);
      expect(harness.getServerState()!.session, isNull);
    });
  });
}
