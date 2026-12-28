import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:common/src/isolate/child/upload_isolate.dart';
import 'package:common/src/isolate/dto/isolate_task.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/dto/send_to_isolate_data.dart';
import 'package:common/src/util/isolate_helper.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/controller/receive_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/rust/api/http.dart' as rust_http;
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/send_ignore.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';
import 'package:rhttp/rhttp.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  @override
  bool isSaveToHistory() => false;
  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => saved;
  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    saved = entries;
  }

  @override
  List<FavoriteDevice> getFavorites() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReceiveHarness {
  final Directory tempDir;
  final SimpleServer server;
  final int port;
  final RefenaContainer container;
  final ReceiveController controller;
  final ChunkedUploadStore chunkedStore;
  final ServerState? Function() getServerState;

  _ReceiveHarness({
    required this.tempDir,
    required this.server,
    required this.port,
    required this.container,
    required this.controller,
    required this.chunkedStore,
    required this.getServerState,
  });

  Future<void> dispose() async {
    await chunkedStore.cleanupAll();
    await server.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<_ReceiveHarness> _startReceiveHarness({
  bool https = false,
  bool quickSave = true,
  FileConflictStrategy conflictStrategy = FileConflictStrategy.rename,
  ReceiveSessionState? initialSession,
}) async {
  final tempDir = await Directory.systemTemp.createTemp('app_chunked_resume_');
  final rawServer = await HttpServer.bind('127.0.0.1', 0);
  final router = SimpleServerRouteBuilder();
  final persistence = _MemPersistenceService();
  final chunkedStore = ChunkedUploadStore(cacheDirectoryProvider: () async => tempDir.path);

  final settings = SettingsState(
    showToken: 'tok',
    alias: 'PulseReceiver',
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
    quickSave: quickSave,
    quickSaveFromFavorites: false,
    receivePin: null,
    minimizeToTray: false,
    https: https,
    sendMode: SendMode.single,
    saveWindowPlacement: false,
    enableAnimations: false,
    deviceType: DeviceType.desktop,
    deviceModel: 'PC',
    avatarUrl: null,
    shareViaLinkAutoAccept: false,
    discoveryTimeout: 500,
    advancedSettings: false,
    conflictStrategy: conflictStrategy,
  );

  final container = RefenaContainer(
    overrides: [
      persistenceProvider.overrideWithValue(persistence),
      settingsProvider.overrideWithNotifier((_) => _StubSettingsService(settings)),
      deviceInfoProvider.overrideWithBuilder(
        (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
      ),
      localIpProvider.overrideWithNotifier((_) => _StubLocalIpService()),
      avatarLocalProvider.overrideWithNotifier((_) => _StubAvatarService()),
      favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
      receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
    ],
  );

  late ServerState? serverState;
  final utils = ServerUtils(
    refFunc: () => container,
    getState: () => serverState!,
    getStateOrNull: () => serverState,
    setState: (b) => serverState = b(serverState),
  );
  final controller = ReceiveController(
    utils,
    chunkedStore: chunkedStore,
    cacheDirectoryProvider: () async => tempDir.path,
  );
  controller.installRoutes(
    router: router,
    alias: 'PulseReceiver',
    port: rawServer.port,
    https: https,
    fingerprint: 'recv-fp',
    showToken: 'tok',
  );
  final simple = SimpleServer.start(server: rawServer, routes: router);

  serverState = ServerState(
    httpServer: simple,
    alias: 'PulseReceiver',
    port: rawServer.port,
    https: https,
    session: initialSession,
    webSendState: null,
    pinAttempts: {},
  );

  return _ReceiveHarness(
    tempDir: tempDir,
    server: simple,
    port: rawServer.port,
    container: container,
    controller: controller,
    chunkedStore: chunkedStore,
    getServerState: () => serverState,
  );
}

Future<({int statusCode, String body})> _httpJson({
  required String method,
  required int port,
  required String path,
  Map<String, String>? query,
  Object? jsonBody,
}) async {
  final client = HttpClient();
  try {
    final uri = Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);
    final req = await client.openUrl(method, uri);
    if (jsonBody != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(jsonBody));
    }
    final res = await req.close();
    final body = await utf8.decoder.bind(res).join();
    return (statusCode: res.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}

Future<({int statusCode, String body})> _httpBytes({
  required int port,
  required String path,
  Map<String, String>? query,
  required Uint8List bytes,
}) async {
  final client = HttpClient();
  try {
    final uri = Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path, queryParameters: query);
    final req = await client.postUrl(uri);
    req.headers.contentType = ContentType.binary;
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    final body = await utf8.decoder.bind(res).join();
    return (statusCode: res.statusCode, body: body);
  } finally {
    client.close(force: true);
  }
}

class _FakeRsHttpClient implements rust_http.RsHttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChunkedClient extends AppChunkedTransferClient {
  final PulseDropCapabilities? probedCaps;
  final Completer<void>? chunkGate;
  bool pausedCalled = false;
  bool cancelTokenWasIdleWhenPauseCalled = false;
  CancelToken? _activeCancelToken;
  int uploadCalls = 0;

  _FakeChunkedClient({
    required this.probedCaps,
    this.chunkGate,
  }) : super(clientProvider: () => null);

  @override
  Future<PulseDropCapabilities?> probeCapabilities(
    Device target, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async =>
      probedCaps;

  @override
  Future<AppPrepareUploadResult> prepareUpload({
    required Device target,
    required PrepareUploadRequestDto payload,
    String? pin,
    CancelToken? cancelToken,
  }) async {
    final activeFiles = <String, String>{
      for (final id in payload.files.keys) id: 'tok-$id',
    };
    return AppPrepareUploadResult(
      statusCode: 200,
      response: PrepareUploadResponseDto(
        sessionId: 'remote-sess-1',
        files: activeFiles,
        pulsedrop: PulseDropPrepareResponse(
          chunkedUpload: probedCaps?.chunkedUpload ?? false,
          chunkSize: kDefaultWebUploadChunkSize,
          skippedFileIds: const [],
          conflictStrategy: 'skipIfSha256Match',
        ),
      ),
    );
  }

  @override
  Future<void> uploadChunkedFile({
    required Device target,
    required String remoteSessionId,
    required String fileId,
    required String token,
    required String? filePath,
    required List<int>? fileBytes,
    required int fileSize,
    int chunkSize = kDefaultWebUploadChunkSize,
    String? expectedSha256,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    uploadCalls++;
    _activeCancelToken = cancelToken;
    onProgress(0.5);
    if (chunkGate != null && !chunkGate!.isCompleted) {
      await chunkGate!.future;
      if (cancelToken != null && cancelToken.state != CancelState.idle) {
        throw const AppTransferCanceledException();
      }
    }
    onProgress(1.0);
  }

  @override
  Future<void> pauseSession({
    required Device target,
    required String remoteSessionId,
  }) async {
    cancelTokenWasIdleWhenPauseCalled = _activeCancelToken?.state == CancelState.idle;
    pausedCalled = true;
  }
}

const _senderInfo = InfoRegisterDto(
  alias: 'SenderPC',
  version: protocolVersion,
  deviceModel: 'PC',
  avatarUrl: null,
  deviceType: DeviceType.desktop,
  fingerprint: 'sender-fp',
  port: 53317,
  protocol: ProtocolType.http,
  download: false,
);

void main() {
  MapperContainer.globals.use(const FileDtoMapper());

  group('App-to-App R1 protocol, chunked resume, pause, conflict & empty dirs', () {
    test('/info advertises PulseDropCapabilities and guardHttps enforces 426 on new routes', () async {
      final httpHarness = await _startReceiveHarness(https: false);
      addTearDown(httpHarness.dispose);

      final infoRes = await _httpJson(
        method: 'GET',
        port: httpHarness.port,
        path: '/api/localsend/v2/info',
      );
      expect(infoRes.statusCode, 200);
      final infoDto = InfoDto.fromJson(jsonDecode(infoRes.body) as Map<String, dynamic>);
      expect(infoDto.capabilities?.chunkedUpload, isTrue);
      expect(infoDto.capabilities?.sha256Skip, isTrue);
      expect(infoDto.capabilities?.emptyDirs, isTrue);
      expect(infoDto.capabilities?.chunkSize, kDefaultWebUploadChunkSize);

      final httpsHarness = await _startReceiveHarness(https: true);
      addTearDown(httpsHarness.dispose);

      for (final endpoint in [
        ('GET', '/api/localsend/v2/upload-status', null),
        ('POST', '/api/localsend/v2/upload-chunk', null),
        ('POST', '/api/localsend/v2/upload-finish', <String, dynamic>{}),
        ('POST', '/api/localsend/v2/pause', null),
      ]) {
        final res = await _httpJson(
          method: endpoint.$1,
          port: httpsHarness.port,
          path: endpoint.$2,
          jsonBody: endpoint.$3,
        );
        expect(res.statusCode, 426, reason: '${endpoint.$1} ${endpoint.$2} must enforce HTTPS 426');
      }
    });

    test('>16 MiB chunked upload + POST /pause + resume preserves .pulsedrop.part and verifies SHA-256', () async {
      final harness = await _startReceiveHarness(https: false, quickSave: false);
      addTearDown(harness.dispose);

      // 17 MiB deterministic payload (8M + 8M + 1M)
      const totalSize = 17 * 1024 * 1024;
      final payload = Uint8List(totalSize);
      for (var i = 0; i < totalSize; i++) {
        payload[i] = (i * 13 + 7) & 0xFF;
      }
      final expectedSha = sha256.convert(payload).toString();

      final prepDto = PrepareUploadRequestDto(
        info: _senderInfo,
        files: {
          'big1': FileDto(
            id: 'big1',
            fileName: 'big_archive.bin',
            size: totalSize,
            fileType: FileType.other,
            hash: expectedSha,
            preview: null,
            metadata: null,
          ),
        },
        pulsedrop: const PulseDropPrepareRequest(
          chunkedUpload: true,
          conflictCheck: true,
          emptyDirectories: ['EmptyFolder/Nested', '../evil_escape', r'win\bad'],
        ),
      );

      // Accept manually via controller stream after prepare-upload arrives
      final prepFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: prepDto.toJson(),
      );

      // Wait until waiting session appears
      var prepDone = false;
      unawaited(prepFuture.whenComplete(() => prepDone = true));
      while (harness.getServerState()?.session == null && !prepDone) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'big1': 'big_archive.bin'});

      final prepRes = await prepFuture;
      expect(prepRes.statusCode, 200);
      final prepResp = PrepareUploadResponseDto.fromJson(jsonDecode(prepRes.body) as Map<String, dynamic>);
      expect(prepResp.pulsedrop?.chunkedUpload, isTrue);
      final fileToken = prepResp.files['big1']!;

      // Validated empty directory created safely; traversal paths rejected
      expect(Directory(p.join(harness.tempDir.path, 'EmptyFolder', 'Nested')).existsSync(), isTrue);
      expect(Directory(p.join(harness.tempDir.path, '..', 'evil_escape')).existsSync(), isFalse);

      // Chunk 1: 8 MiB
      final chunk1 = Uint8List.sublistView(payload, 0, kDefaultWebUploadChunkSize);
      final c1Res = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload-chunk',
        query: {'sessionId': prepResp.sessionId, 'fileId': 'big1', 'token': fileToken, 'offset': '0'},
        bytes: chunk1,
      );
      expect(c1Res.statusCode, 200);
      expect((jsonDecode(c1Res.body) as Map)['receivedBytes'], kDefaultWebUploadChunkSize);

      // Pause session -> preserves .part file and transitions to SessionStatus.paused
      final pauseRes = await _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/pause',
        query: {'sessionId': prepResp.sessionId},
      );
      expect(pauseRes.statusCode, 200);
      expect(harness.getServerState()?.session?.status, SessionStatus.paused);
      expect(harness.getServerState()?.session?.files['big1']?.status, FileStatus.queue);
      expect(harness.chunkedStore.getStatus('${prepResp.sessionId}_big1')?.receivedBytes, kDefaultWebUploadChunkSize);

      // Resume: probe /upload-status -> returns 8 MiB and transitions back to sending
      final statusRes = await _httpJson(
        method: 'GET',
        port: harness.port,
        path: '/api/localsend/v2/upload-status',
        query: {'sessionId': prepResp.sessionId, 'fileId': 'big1', 'token': fileToken},
      );
      expect(statusRes.statusCode, 200);
      expect((jsonDecode(statusRes.body) as Map)['receivedBytes'], kDefaultWebUploadChunkSize);
      expect(harness.getServerState()?.session?.status, SessionStatus.sending);

      // Chunk 2: 8 MiB
      final chunk2 = Uint8List.sublistView(payload, kDefaultWebUploadChunkSize, 2 * kDefaultWebUploadChunkSize);
      final c2Res = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload-chunk',
        query: {
          'sessionId': prepResp.sessionId,
          'fileId': 'big1',
          'token': fileToken,
          'offset': '$kDefaultWebUploadChunkSize',
        },
        bytes: chunk2,
      );
      expect(c2Res.statusCode, 200);

      // Chunk 3: 1 MiB
      final chunk3 = Uint8List.sublistView(payload, 2 * kDefaultWebUploadChunkSize);
      final c3Res = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload-chunk',
        query: {
          'sessionId': prepResp.sessionId,
          'fileId': 'big1',
          'token': fileToken,
          'offset': '${2 * kDefaultWebUploadChunkSize}',
        },
        bytes: chunk3,
      );
      expect(c3Res.statusCode, 200);

      // Finish with {} + application/json
      final finishRes = await _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/upload-finish',
        query: {'sessionId': prepResp.sessionId, 'fileId': 'big1', 'token': fileToken},
        jsonBody: <String, dynamic>{},
      );
      expect(finishRes.statusCode, 200);
      expect((jsonDecode(finishRes.body) as Map)['sha256'], expectedSha);

      expect(harness.getServerState()?.session?.status, SessionStatus.finished);
      final savedFile = File(p.join(harness.tempDir.path, 'big_archive.bin'));
      expect(await savedFile.exists(), isTrue);
      expect(await savedFile.length(), totalSize);
      expect(sha256.convert(await savedFile.readAsBytes()).toString(), expectedSha);
    });

    test('FileConflictStrategy.skipIfSha256Match skips matching files cleanly without 409 deadlock and transfers mismatches', () async {
      final harness = await _startReceiveHarness(
        https: false,
        quickSave: false,
        conflictStrategy: FileConflictStrategy.skipIfSha256Match,
      );
      addTearDown(harness.dispose);

      final existingContent = Uint8List.fromList(utf8.encode('already-present-content'));
      final existingHash = sha256.convert(existingContent).toString();
      await File(p.join(harness.tempDir.path, 'same.txt')).writeAsBytes(existingContent);

      // 1) All-files-skipped request -> must return 200 with skippedFileIds and transition to finished (no 409 deadlock)
      final prepAllSkippedFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: PrepareUploadRequestDto(
          info: _senderInfo,
          files: {
            'f_same': FileDto(
              id: 'f_same',
              fileName: 'same.txt',
              size: existingContent.length,
              fileType: FileType.text,
              hash: existingHash,
              preview: null,
              metadata: null,
            ),
          },
          pulsedrop: const PulseDropPrepareRequest(chunkedUpload: true, conflictCheck: true),
        ).toJson(),
      );

      while (harness.getServerState()?.session == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'f_same': 'same.txt'});

      final prepRes = await prepAllSkippedFuture;
      expect(prepRes.statusCode, 200);
      final prepResp = PrepareUploadResponseDto.fromJson(jsonDecode(prepRes.body) as Map<String, dynamic>);
      expect(prepResp.files, isEmpty);
      expect(prepResp.pulsedrop?.skippedFileIds, ['f_same']);
      expect(harness.getServerState()?.session?.status, SessionStatus.finished);
      expect(harness.getServerState()?.session?.files['f_same']?.instantSkipped, isTrue);

      // Close finished session, then verify mismatched SHA-256 transfers normally
      harness.controller.closeSession();
      final newBytes = Uint8List.fromList(utf8.encode('updated-content-diff-len'));
      final prepMismatchFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: PrepareUploadRequestDto(
          info: _senderInfo,
          files: {
            'f_diff': FileDto(
              id: 'f_diff',
              fileName: 'same.txt',
              size: newBytes.length,
              fileType: FileType.text,
              hash: sha256.convert(newBytes).toString(),
              preview: null,
              metadata: null,
            ),
          },
          pulsedrop: const PulseDropPrepareRequest(chunkedUpload: true, conflictCheck: true),
        ).toJson(),
      );

      while (harness.getServerState()?.session == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'f_diff': 'same.txt'});
      final mismatchResp = PrepareUploadResponseDto.fromJson(jsonDecode((await prepMismatchFuture).body) as Map<String, dynamic>);
      expect(mismatchResp.files.containsKey('f_diff'), isTrue);
      expect(mismatchResp.pulsedrop?.skippedFileIds, isEmpty);
    });

    test('FileConflictStrategy.overwrite uses atomic staging-first and preserves existing file on SHA-256 failure', () async {
      final harness = await _startReceiveHarness(
        https: false,
        quickSave: false,
        conflictStrategy: FileConflictStrategy.overwrite,
      );
      addTearDown(harness.dispose);

      final targetFile = File(p.join(harness.tempDir.path, 'config.json'));
      await targetFile.writeAsString('{"version":1}');

      // 1) Failing upload (SHA-256 mismatch) must leave original config.json untouched
      final badPayload = Uint8List.fromList(utf8.encode('{"version":999}'));
      final prepBadFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: PrepareUploadRequestDto(
          info: _senderInfo,
          files: {
            'f_bad': FileDto(
              id: 'f_bad',
              fileName: 'config.json',
              size: badPayload.length,
              fileType: FileType.text,
              hash: '0000000000000000000000000000000000000000000000000000000000000000',
              preview: null,
              metadata: null,
            ),
          },
        ).toJson(),
      );
      while (harness.getServerState()?.session == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'f_bad': 'config.json'});
      final badResp = PrepareUploadResponseDto.fromJson(jsonDecode((await prepBadFuture).body) as Map<String, dynamic>);

      final failUpload = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload',
        query: {'sessionId': badResp.sessionId, 'fileId': 'f_bad', 'token': badResp.files['f_bad']!},
        bytes: badPayload,
      );
      expect(failUpload.statusCode, 500);
      expect(await targetFile.readAsString(), '{"version":1}');
      expect(harness.tempDir.listSync().where((e) => e.path.endsWith('.pulsedrop.part')), isEmpty);

      // 2) Valid upload atomically replaces config.json
      harness.controller.closeSession();
      final goodPayload = Uint8List.fromList(utf8.encode('{"version":2}'));
      final prepGoodFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: PrepareUploadRequestDto(
          info: _senderInfo,
          files: {
            'f_good': FileDto(
              id: 'f_good',
              fileName: 'config.json',
              size: goodPayload.length,
              fileType: FileType.text,
              hash: sha256.convert(goodPayload).toString(),
              preview: null,
              metadata: null,
            ),
          },
        ).toJson(),
      );
      while (harness.getServerState()?.session == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'f_good': 'config.json'});
      final goodResp = PrepareUploadResponseDto.fromJson(jsonDecode((await prepGoodFuture).body) as Map<String, dynamic>);

      final okUpload = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload',
        query: {'sessionId': goodResp.sessionId, 'fileId': 'f_good', 'token': goodResp.files['f_good']!},
        bytes: goodPayload,
      );
      expect(okUpload.statusCode, 200);
      expect(await targetFile.readAsString(), '{"version":2}');
    });

    test('vanilla LocalSend v2 prepare-upload omits pulsedrop and succeeds via single-stream POST /upload', () async {
      final harness = await _startReceiveHarness(https: false, quickSave: false);
      addTearDown(harness.dispose);

      final payload = Uint8List.fromList(utf8.encode('vanilla-compat-payload'));
      final prepFuture = _httpJson(
        method: 'POST',
        port: harness.port,
        path: '/api/localsend/v2/prepare-upload',
        jsonBody: PrepareUploadRequestDto(
          info: _senderInfo,
          files: {
            'v1': FileDto(
              id: 'v1',
              fileName: 'vanilla.txt',
              size: payload.length,
              fileType: FileType.text,
              hash: null,
              preview: null,
              metadata: null,
            ),
          },
        ).toJson(),
      );
      while (harness.getServerState()?.session == null) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      harness.controller.acceptFileRequest({'v1': 'vanilla.txt'});
      final prepRes = await prepFuture;
      expect(prepRes.statusCode, 200);
      final rawMap = jsonDecode(prepRes.body) as Map<String, dynamic>;
      expect(rawMap.containsKey('pulsedrop'), isFalse);

      final uploadRes = await _httpBytes(
        port: harness.port,
        path: '/api/localsend/v2/upload',
        query: {
          'sessionId': rawMap['sessionId'] as String,
          'fileId': 'v1',
          'token': (rawMap['files'] as Map)['v1'] as String,
        },
        bytes: payload,
      );
      expect(uploadRes.statusCode, 200);
      expect(await File(p.join(harness.tempDir.path, 'vanilla.txt')).readAsBytes(), payload);
    });

    test('PersistenceService safely reads and writes ls_conflict_strategy and ls_send_ignore_patterns', () async {
      SharedPreferences.setMockInitialValues({
        'ls_conflict_strategy': 'unknown_corrupt_value',
        'ls_send_ignore_patterns': 12345, // wrong type to test fallback safety
      });
      final prefs = await SharedPreferences.getInstance();
      final persistence = PersistenceService.forTest(prefs);
      expect(persistence.getConflictStrategy(), FileConflictStrategy.rename);
      expect(persistence.getSendIgnorePatterns(), kDefaultIgnorePatterns);

      await persistence.setConflictStrategy(FileConflictStrategy.skipIfSha256Match);
      await persistence.setSendIgnorePatterns([' *.log ', '', '.git']);
      expect(persistence.getConflictStrategy(), FileConflictStrategy.skipIfSha256Match);
      expect(persistence.getSendIgnorePatterns(), ['*.log', '.git']);
    });

    test('SendNotifier probes capabilities into nearbyDevicesProvider, handles all-files-skipped without 204 close, and supports pauseSession/resumeSession', () async {
      final persistence = _MemPersistenceService();
      final targetDevice = Device(
        signalingId: null,
        ip: '10.0.0.44',
        version: protocolVersion,
        port: 53317,
        https: false,
        fingerprint: 'target-fp',
        alias: 'Target',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {const MulticastDiscovery()},
      );
      const originDevice = Device(
        signalingId: null,
        ip: '10.0.0.10',
        version: protocolVersion,
        port: 53317,
        https: false,
        fingerprint: 'origin-fp',
        alias: 'Origin',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {},
      );
      const caps = PulseDropCapabilities(
        protocol: 1,
        chunkedUpload: true,
        chunkSize: kDefaultWebUploadChunkSize,
        sha256Skip: true,
        emptyDirs: true,
      );
      final gate = Completer<void>();
      final fakeClient = _FakeChunkedClient(probedCaps: caps, chunkGate: gate);

      final container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(
              const SettingsState(
                showToken: 'tok',
                alias: 'Origin',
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
                saveToHistory: false,
                quickSave: false,
                quickSaveFromFavorites: false,
                receivePin: null,
                minimizeToTray: false,
                https: false,
                sendMode: SendMode.multiple,
                saveWindowPlacement: false,
                enableAnimations: false,
                deviceType: DeviceType.desktop,
                deviceModel: 'PC',
                avatarUrl: null,
                shareViaLinkAutoAccept: false,
                discoveryTimeout: 500,
                advancedSettings: false,
              ),
            ),
          ),
          deviceInfoProvider.overrideWithBuilder(
            (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
          ),
          deviceFullInfoProvider.overrideWithBuilder((_) => originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: _FakeRsHttpClient())),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
          sendProvider.overrideWithNotifier((_) => SendNotifier(chunkedClient: fakeClient)),
          parentIsolateProvider.overrideWithNotifier(
            (_) => IsolateController(
              initialState: ParentIsolateState.initial(
                SyncState(
                  init: () async {},
                  rootIsolateToken: Object(),
                  httpClientFactory: (_, __) => throw UnimplementedError(),
                  securityContext: const StoredSecurityContext(
                    privateKey: '',
                    publicKey: '',
                    certificate: '',
                    certificateHash: 'origin-fp',
                  ),
                  deviceInfo: DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
                  alias: 'Origin',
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
                ),
              ),
            ),
          ),
        ],
      );

      // Register target device so capability caching can update it
      await container.redux(nearbyDevicesProvider).dispatchAsync(RegisterDeviceAction(targetDevice));

      final bigBytes = Uint8List(kAppChunkedResumeThresholdBytes + 1024);
      final sendFuture = container.notifier(sendProvider).startSessionWithEmptyDirs(
            target: targetDevice,
            files: [
              CrossFile(
                name: 'huge.bin',
                fileType: FileType.other,
                size: bigBytes.length,
                thumbnail: null,
                asset: null,
                path: null,
                bytes: bigBytes,
                lastModified: null,
                lastAccessed: null,
              ),
            ],
            emptyDirectories: ['Folder/EmptySub'],
            background: true,
          );

      // Wait until chunk upload starts
      while (fakeClient.uploadCalls == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final sessionId = container.read(sendProvider).keys.single;
      expect(container.read(nearbyDevicesProvider).devices['10.0.0.44']?.capabilities?.chunkedUpload, isTrue);

      // Pause mid-flight
      final pauseFuture = container.notifier(sendProvider).pauseSession(sessionId);
      if (!gate.isCompleted) {
        gate.complete();
      }
      await pauseFuture;
      await sendFuture;

      expect(fakeClient.pausedCalled, isTrue);
      expect(
        fakeClient.cancelTokenWasIdleWhenPauseCalled,
        isTrue,
        reason: 'Must notify receiver POST /pause BEFORE aborting active chunk stream so quickSave does not close session and delete .pulsedrop.part',
      );
      expect(container.read(sendProvider)[sessionId]?.status, SessionStatus.paused);

      // Resume to completion
      await container.notifier(sendProvider).resumeSession(sessionId);
      expect(container.read(sendProvider)[sessionId]?.status, SessionStatus.finished);
      expect(fakeClient.uploadCalls, 2);
    });

    test('SendNotifier keeps session finished with instantSkipped when all files match SHA-256 on receiver', () async {
      final persistence = _MemPersistenceService();
      const targetDevice = Device(
        signalingId: null,
        ip: '10.0.0.45',
        version: protocolVersion,
        port: 53317,
        https: false,
        fingerprint: 'target-fp-2',
        alias: 'Target2',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {},
        capabilities: PulseDropCapabilities(
          protocol: 1,
          chunkedUpload: true,
          chunkSize: kDefaultWebUploadChunkSize,
          sha256Skip: true,
          emptyDirs: true,
        ),
      );
      const originDevice = Device(
        signalingId: null,
        ip: '10.0.0.10',
        version: protocolVersion,
        port: 53317,
        https: false,
        fingerprint: 'origin-fp',
        alias: 'Origin',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {},
      );
      // Mark every file ID in prepareUpload as skipped by reading payload inside custom subclass
      final skipAllClient = _SkipAllChunkedClient();

      final container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(
              const SettingsState(
                showToken: 'tok',
                alias: 'Origin',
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
                sendMode: SendMode.multiple,
                saveWindowPlacement: false,
                enableAnimations: false,
                deviceType: DeviceType.desktop,
                deviceModel: 'PC',
                avatarUrl: null,
                shareViaLinkAutoAccept: false,
                discoveryTimeout: 500,
                advancedSettings: false,
              ),
            ),
          ),
          deviceInfoProvider.overrideWithBuilder(
            (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
          ),
          deviceFullInfoProvider.overrideWithBuilder((_) => originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: _FakeRsHttpClient())),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(persistence)),
          sendProvider.overrideWithNotifier((_) => SendNotifier(chunkedClient: skipAllClient)),
        ],
      );

      final fileBytes = Uint8List(kAppSha256PrehashMinBytes);
      await container.notifier(sendProvider).startSessionWithEmptyDirs(
            target: targetDevice,
            files: [
              CrossFile(
                name: 'existing.bin',
                fileType: FileType.other,
                size: fileBytes.length,
                thumbnail: null,
                asset: null,
                path: null,
                bytes: fileBytes,
                lastModified: null,
                lastAccessed: null,
              ),
            ],
            emptyDirectories: ['Sub/EmptyDir'],
            background: true,
          );

      final sessions = container.read(sendProvider);
      expect(sessions, hasLength(1), reason: 'Session must stay alive to show instantSkipped / emptyDirs');
      final session = sessions.values.single;
      expect(session.status, SessionStatus.finished);
      expect(session.files.values.single.status, FileStatus.skipped);
      expect(session.files.values.single.instantSkipped, isTrue);
      expect(session.emptyDirectories, ['Sub/EmptyDir']);
    });

    test('end-to-end SendNotifier.pauseSession + resumeSession against real ReceiveController(quickSave: true) preserves .part and resumes both >16 MiB chunked and <=16 MiB single-stream uploads without 409', () async {
      final recvHarness = await _startReceiveHarness(https: false, quickSave: true);
      addTearDown(recvHarness.dispose);

      // Wait briefly before flushing quickSave close so we can inspect files cleanly; files stay on disk regardless.
      const bigSize = 17 * 1024 * 1024;
      final bigBytes = Uint8List(bigSize);
      for (var i = 0; i < bigSize; i++) {
        bigBytes[i] = (i * 11 + 3) & 0xFF;
      }
      final bigSha = sha256.convert(bigBytes).toString();
      final smallBytes = Uint8List.fromList(utf8.encode('small-file-resumed-after-pause'));
      final smallSha = sha256.convert(smallBytes).toString();

      final senderPersistence = _MemPersistenceService();
      final firstChunkUploaded = Completer<void>();
      final holdAfterChunk1 = Completer<void>();
      final smallUploadStarted = Completer<void>();
      final releaseSmallUpload = Completer<void>();

      final realHttpClient = _IoHttpAppChunkedClient(
        onChunkUploaded: (fileId, receivedBytes) {
          if (fileId.isNotEmpty && receivedBytes == kDefaultWebUploadChunkSize && !firstChunkUploaded.isCompleted) {
            firstChunkUploaded.complete();
          }
        },
        waitBeforeNextChunk: (offset) async {
          if (offset == kDefaultWebUploadChunkSize && !holdAfterChunk1.isCompleted) {
            await holdAfterChunk1.future;
          }
        },
      );

      final connector = _RealHttpUploadIsolateConnector(
        onUpload: (taskId, task, controller) async {
          // Hold small file before sending so it is in-flight/queued when pauseSession fires,
          // then on resume it executes a real POST /api/localsend/v2/upload while receiver is in SessionStatus.paused!
          if (!smallUploadStarted.isCompleted) {
            smallUploadStarted.complete();
            await releaseSmallUpload.future;
            // Simulate uploadIsolate cancellation error when pauseSession cancels running requests
            controller.add(IsolateTaskStreamResult<double>.error(id: taskId, error: 'paused'));
            return;
          }
          final status = await _httpBytes(
            port: task.device.port,
            path: '/api/localsend/v2/upload',
            query: {
              'sessionId': task.remoteSessionId!,
              'fileId': task.fileId,
              'token': task.remoteFileToken,
            },
            bytes: Uint8List.fromList(task.fileBytes!),
          );
          if (status.statusCode != 200) {
            controller.add(IsolateTaskStreamResult<double>.error(id: taskId, error: 'HTTP ${status.statusCode}: ${status.body}'));
            return;
          }
          controller.add(IsolateTaskStreamResult<double>.event(id: taskId, data: 1.0));
          controller.add(IsolateTaskStreamResult<double>.done(id: taskId));
        },
      );
      addTearDown(connector.dispose);

      const originDevice = Device(
        signalingId: null,
        ip: '127.0.0.1',
        version: protocolVersion,
        port: 53317,
        https: false,
        fingerprint: 'origin-e2e-fp',
        alias: 'OriginE2E',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {},
      );
      final targetDevice = Device(
        signalingId: null,
        ip: '127.0.0.1',
        version: protocolVersion,
        port: recvHarness.port,
        https: false,
        fingerprint: 'recv-fp',
        alias: 'PulseReceiver',
        deviceModel: 'PC',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: {},
      );

      final senderContainer = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(senderPersistence),
          settingsProvider.overrideWithNotifier(
            (_) => _StubSettingsService(
              const SettingsState(
                showToken: 'tok',
                alias: 'OriginE2E',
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
                saveToHistory: false,
                quickSave: false,
                quickSaveFromFavorites: false,
                receivePin: null,
                minimizeToTray: false,
                https: false,
                sendMode: SendMode.multiple,
                saveWindowPlacement: false,
                enableAnimations: false,
                deviceType: DeviceType.desktop,
                deviceModel: 'PC',
                avatarUrl: null,
                shareViaLinkAutoAccept: false,
                discoveryTimeout: 500,
                advancedSettings: false,
              ),
            ),
          ),
          deviceInfoProvider.overrideWithBuilder(
            (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
          ),
          deviceFullInfoProvider.overrideWithBuilder((_) => originDevice),
          httpProvider.overrideWithBuilder((_) => HttpClientCollection(v2: _FakeRsHttpClient())),
          receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(senderPersistence)),
          sendProvider.overrideWithNotifier((_) => SendNotifier(chunkedClient: realHttpClient)),
          parentIsolateProvider.overrideWithNotifier(
            (_) => IsolateController(
              initialState: ParentIsolateState(
                syncState: SyncState(
                  init: () async {},
                  rootIsolateToken: Object(),
                  httpClientFactory: (_, __) => throw UnimplementedError(),
                  securityContext: const StoredSecurityContext(
                    privateKey: '',
                    publicKey: '',
                    certificate: '',
                    certificateHash: 'origin-e2e-fp',
                  ),
                  deviceInfo: DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
                  alias: 'OriginE2E',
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
                ),
                httpScanDiscovery: null,
                multicastDiscovery: null,
                httpUpload: List.generate(maxUploadIsolateCount, (_) => connector),
              ),
            ),
          ),
        ],
      );

      final sendFuture = senderContainer.notifier(sendProvider).startSession(
            target: targetDevice,
            files: [
              CrossFile(
                name: 'big.bin',
                fileType: FileType.other,
                size: bigBytes.length,
                thumbnail: null,
                asset: null,
                path: null,
                bytes: bigBytes,
                lastModified: null,
                lastAccessed: null,
              ),
              CrossFile(
                name: 'small.txt',
                fileType: FileType.text,
                size: smallBytes.length,
                thumbnail: null,
                asset: null,
                path: null,
                bytes: smallBytes,
                lastModified: null,
                lastAccessed: null,
              ),
            ],
            background: true,
          );

      await Future.wait([
        firstChunkUploaded.future,
        smallUploadStarted.future,
      ]).timeout(const Duration(seconds: 5));

      final sendSessionId = senderContainer.read(sendProvider).keys.single;
      final pauseFuture = senderContainer.notifier(sendProvider).pauseSession(sendSessionId);
      // Wait for POST /pause to reach receiver while active requests are still open, then release gates.
      while (recvHarness.getServerState()?.session?.status != SessionStatus.paused) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      if (!holdAfterChunk1.isCompleted) {
        holdAfterChunk1.complete();
      }
      if (!releaseSmallUpload.isCompleted) {
        releaseSmallUpload.complete();
      }
      await pauseFuture;
      await sendFuture;

      // Receiver must still have active paused session (quickSave did NOT close!) with 8 MiB .part preserved.
      final recvSessionAfterPause = recvHarness.getServerState()?.session;
      expect(recvSessionAfterPause, isNotNull);
      expect(recvSessionAfterPause!.status, SessionStatus.paused);
      final bigPartEntry = recvHarness.chunkedStore.getStatus('${recvSessionAfterPause.sessionId}_${recvSessionAfterPause.files.keys.first}');
      expect(bigPartEntry?.receivedBytes, kDefaultWebUploadChunkSize);

      // Resume -> small.txt uses POST /upload while receiver is paused (no 409!), big.bin resumes from 8 MiB via /upload-status!
      await senderContainer.notifier(sendProvider).resumeSession(sendSessionId);

      final finalSendState = senderContainer.read(sendProvider)[sendSessionId]!;
      expect(finalSendState.status, SessionStatus.finished);
      expect(finalSendState.failedCount, 0);
      expect(finalSendState.finishedCount, 2);

      final savedBig = File(p.join(recvHarness.tempDir.path, 'big.bin'));
      final savedSmall = File(p.join(recvHarness.tempDir.path, 'small.txt'));
      expect(await savedBig.exists(), isTrue);
      expect(await savedSmall.exists(), isTrue);
      expect(sha256.convert(await savedBig.readAsBytes()).toString(), bigSha);
      expect(sha256.convert(await savedSmall.readAsBytes()).toString(), smallSha);
    });
  });
}

class _IoHttpAppChunkedClient extends AppChunkedTransferClient {
  final void Function(String fileId, int receivedBytes)? onChunkUploaded;
  final Future<void> Function(int offset)? waitBeforeNextChunk;

  _IoHttpAppChunkedClient({
    this.onChunkUploaded,
    this.waitBeforeNextChunk,
  }) : super(clientProvider: () => null);

  @override
  Future<PulseDropCapabilities?> probeCapabilities(
    Device target, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final res = await _httpJson(
      method: 'GET',
      port: target.port,
      path: '/api/localsend/v2/info',
    );
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final raw = json['pulsedrop'];
    return raw is Map ? PulseDropCapabilities.fromJson(Map<String, dynamic>.from(raw)) : null;
  }

  @override
  Future<AppPrepareUploadResult> prepareUpload({
    required Device target,
    required PrepareUploadRequestDto payload,
    String? pin,
    CancelToken? cancelToken,
  }) async {
    final res = await _httpJson(
      method: 'POST',
      port: target.port,
      path: '/api/localsend/v2/prepare-upload',
      query: pin != null ? {'pin': pin} : null,
      jsonBody: payload.toJson(),
    );
    return AppPrepareUploadResult(
      statusCode: res.statusCode,
      response: PrepareUploadResponseDto.fromJson(jsonDecode(res.body) as Map<String, dynamic>),
    );
  }

  @override
  Future<int> getUploadStatus({
    required Device target,
    required String remoteSessionId,
    required String fileId,
    required String token,
    CancelToken? cancelToken,
  }) async {
    final res = await _httpJson(
      method: 'GET',
      port: target.port,
      path: '/api/localsend/v2/upload-status',
      query: {'sessionId': remoteSessionId, 'fileId': fileId, 'token': token},
    );
    return (jsonDecode(res.body) as Map<String, dynamic>)['receivedBytes'] as int;
  }

  @override
  Future<void> uploadChunkedFile({
    required Device target,
    required String remoteSessionId,
    required String fileId,
    required String token,
    required String? filePath,
    required List<int>? fileBytes,
    required int fileSize,
    int chunkSize = kDefaultWebUploadChunkSize,
    String? expectedSha256,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    var offset = await getUploadStatus(
      target: target,
      remoteSessionId: remoteSessionId,
      fileId: fileId,
      token: token,
    );
    final raw = fileBytes is Uint8List ? fileBytes : Uint8List.fromList(fileBytes!);
    while (offset < fileSize) {
      await waitBeforeNextChunk?.call(offset);
      if (cancelToken != null && cancelToken.state != CancelState.idle) {
        throw const AppTransferCanceledException();
      }
      final end = min(offset + chunkSize, fileSize);
      final slice = Uint8List.sublistView(raw, offset, end);
      final res = await _httpBytes(
        port: target.port,
        path: '/api/localsend/v2/upload-chunk',
        query: {'sessionId': remoteSessionId, 'fileId': fileId, 'token': token, 'offset': '$offset'},
        bytes: slice,
      );
      if (res.statusCode != 200) {
        throw HttpException('Chunk failed ${res.statusCode}: ${res.body}');
      }
      offset = (jsonDecode(res.body) as Map<String, dynamic>)['receivedBytes'] as int;
      onChunkUploaded?.call(fileId, offset);
      onProgress((offset / fileSize).clamp(0.0, 1.0));
    }
    if (cancelToken != null && cancelToken.state != CancelState.idle) {
      throw const AppTransferCanceledException();
    }
    final finishRes = await _httpJson(
      method: 'POST',
      port: target.port,
      path: '/api/localsend/v2/upload-finish',
      query: {'sessionId': remoteSessionId, 'fileId': fileId, 'token': token},
      jsonBody: expectedSha256 != null ? {'sha256': expectedSha256} : <String, dynamic>{},
    );
    if (finishRes.statusCode != 200) {
      throw HttpException('Finish failed ${finishRes.statusCode}: ${finishRes.body}');
    }
    onProgress(1.0);
  }

  @override
  Future<void> pauseSession({
    required Device target,
    required String remoteSessionId,
  }) async {
    await _httpJson(
      method: 'POST',
      port: target.port,
      path: '/api/localsend/v2/pause',
      query: {'sessionId': remoteSessionId},
    );
  }
}

class _RealHttpUploadIsolateConnector implements IsolateConnector<IsolateTaskStreamResult<double>, SendToIsolateData<IsolateTask<BaseHttpUploadTask>>> {
  final StreamController<IsolateTaskStreamResult<double>> _controller = StreamController<IsolateTaskStreamResult<double>>.broadcast();
  final Future<void> Function(int taskId, HttpUploadTask task, StreamController<IsolateTaskStreamResult<double>> controller) onUpload;

  _RealHttpUploadIsolateConnector({required this.onUpload});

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

class _SkipAllChunkedClient extends AppChunkedTransferClient {
  _SkipAllChunkedClient() : super(clientProvider: () => null);

  @override
  Future<AppPrepareUploadResult> prepareUpload({
    required Device target,
    required PrepareUploadRequestDto payload,
    String? pin,
    CancelToken? cancelToken,
  }) async {
    return AppPrepareUploadResult(
      statusCode: 200,
      response: PrepareUploadResponseDto(
        sessionId: 'remote-skip-all',
        files: const {},
        pulsedrop: PulseDropPrepareResponse(
          chunkedUpload: true,
          chunkSize: kDefaultWebUploadChunkSize,
          skippedFileIds: payload.files.keys.toList(),
          conflictStrategy: 'skipIfSha256Match',
        ),
      ),
    );
  }
}
