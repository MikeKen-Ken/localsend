import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:dart_mappable/dart_mappable.dart';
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
import 'package:localsend_app/util/security_helper.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';

Future<void> _noopInit() async {}

CustomHttpClient _createBenchTlsHttpClient(Duration timeout, StoredSecurityContext securityContext) {
  return _BenchTlsHttpClient(timeout: timeout, securityContext: securityContext);
}

/// Real TLS/HTTPS streaming client running inside child upload isolates.
/// Mirrors RhttpWrapper's exact per-chunk progress callback semantics and Keep-Alive pooling.
class _BenchTlsHttpClient implements CustomHttpClient {
  final HttpClient _client;

  _BenchTlsHttpClient({
    required Duration timeout,
    required StoredSecurityContext securityContext,
  }) : _client = HttpClient(
          context: SecurityContext()
            ..usePrivateKeyBytes(securityContext.privateKey.codeUnits)
            ..useCertificateChainBytes(securityContext.certificate.codeUnits),
        ) {
    _client.badCertificateCallback = (_, _, _) => true;
    _client.connectionTimeout = timeout;
    _client.idleTimeout = const Duration(seconds: 30);
    _client.maxConnectionsPerHost = 16;
  }

  @override
  Future<String> get({
    required String uri,
    required Map<String, String> query,
  }) async {
    final parsed = Uri.parse(uri).replace(queryParameters: query.isEmpty ? null : query);
    final req = await _client.getUrl(parsed);
    final res = await req.close();
    return utf8.decodeStream(res);
  }

  @override
  Future<String> post({
    required String uri,
    Map<String, String> query = const {},
    required Map<String, dynamic> json,
  }) async {
    final parsed = Uri.parse(uri).replace(queryParameters: query.isEmpty ? null : query);
    final req = await _client.postUrl(parsed);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(json));
    final res = await req.close();
    return utf8.decodeStream(res);
  }

  @override
  Future<void> postStream({
    required String uri,
    required Map<String, String> query,
    required Map<String, String> headers,
    required Stream<List<int>> stream,
    required void Function(double) onSendProgress,
    required CustomCancelToken cancelToken,
  }) async {
    final parsed = Uri.parse(uri).replace(queryParameters: query.isEmpty ? null : query);
    final req = await _client.postUrl(parsed);
    headers.forEach((k, v) {
      if (k.toLowerCase() == 'content-length') {
        req.contentLength = int.parse(v);
      } else {
        req.headers.set(k, v);
      }
    });

    final total = req.contentLength;
    var aborted = false;
    cancelToken.setCancel(() {
      aborted = true;
      req.abort();
    });

    var sent = 0;
    final transformed = stream.map<List<int>>((chunk) {
      if (aborted) {
        throw StateError('Transfer canceled');
      }
      sent += chunk.length;
      if (total > 0) {
        onSendProgress(sent / total);
      }
      return chunk;
    });

    await req.addStream(transformed);
    final res = await req.close();
    await res.drain<void>();
    if (res.statusCode != 200) {
      throw HttpException('Upload failed with status ${res.statusCode}', uri: parsed);
    }
  }
}

class _BenchSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _initial;
  _BenchSettingsService(this._initial);

  @override
  SettingsState init() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BenchLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['127.0.0.1'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BenchAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _BenchFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  @override
  List<FavoriteDevice> init() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Real file-backed persistence service reproducing SharedPreferences JSON disk writes on desktop/mobile.
class _DiskBackedPersistenceService implements PersistenceService {
  final File _prefsFile;
  List<ReceiveHistoryEntry> _history = [];
  int diskWriteCount = 0;

  _DiskBackedPersistenceService(this._prefsFile);

  @override
  bool isSaveToHistory() => true;

  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => _history;

  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    _history = entries;
    diskWriteCount++;
    final payload = jsonEncode({
      'flutter.ls_receive_history': jsonEncode(entries.map((e) => e.toJson()).toList()),
      'padding_other_prefs': List.filled(32, 'setting_value_simulation').join(','),
    });
    await _prefsFile.writeAsString(payload, flush: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SettingsState _buildSettings(String destination) {
  return SettingsState(
    showToken: 'bench-show-token',
    alias: 'BenchReceiver',
    theme: ThemeMode.system,
    colorMode: ColorMode.system,
    locale: null,
    port: defaultPort,
    networkWhitelist: null,
    networkBlacklist: null,
    networkExcludeVpnInterfaces: false,
    multicastGroup: defaultMulticastGroup,
    destination: destination,
    saveToGallery: false,
    saveToHistory: true,
    quickSave: false,
    quickSaveFromFavorites: false,
    receivePin: null,
    minimizeToTray: false,
    https: true,
    sendMode: SendMode.single,
    saveWindowPlacement: false,
    enableAnimations: false,
    deviceType: DeviceType.desktop,
    deviceModel: 'BenchHost',
    avatarUrl: null,
    shareViaLinkAutoAccept: false,
    discoveryTimeout: 500,
    advancedSettings: false,
  );
}

StoredSecurityContext _createTestSecurityContext() {
  const modulus =
      '17655370025740741038113156454854199388193503449104440877037318492305460691763108986359629213738068251658702764711191809795804339624629386590749322066892437190139062703234048708020881575102122778994526543290880868262952627726488977960776519938694907994518427540419624537894956809241753063372413058294447378662255052300193831939738828105579615087656442141880311261067266950751778487270744852541404898857201772242498437323791185553734672978477936608290952211534467577849886694581791190994405933665028620559373744808123499229584489594678456882464781972729864955090923226165749030219906764402228914184366893373631422503021';
  const privateExponent =
      '14421008176265737041842552728760854897987189421761902811979258986703749275840685218255600827633436556136869519473805770330945910011841184271318521744401163544644005150782334580299156378790480712915696482733480991790654395453357362699213084041660086971551428119477591606848878236042545176547425781216107887562053872086603693550866169434312772263069345523523039280590638079481520003143359443743141464111595442124530326974852967024986370324441963907065113439224776888067662971143404975436160178871895218249902778285379960904695389191962540588337134680308483675532942364276364403564632886857709821444086544738315317174145';
  const privateP =
      '178524065934350447993678840182944627942309006340524319909851831752106332954026000610471033106817833873729348468467401050633468292518369706764968836071362023882930741070266054692417392199462715540565991951570137107225695543150432250384310373010291328019775467135529294964213555809388513634733256540639643918349';
  const privateQ =
      '98896302486373120089171491460892017227056533661820429564718404666288200233919205658787592871460875274200632466484814562010402123837563042503616158962868253836369412258319855713924996179145010239261725685588005640861685432715579085801665010203646507394652948031357507454692937609788924433344012456182622364129';
  const publicExponent = '65537';

  final keyPair = AsymmetricKeyPair(
    RSAPublicKey(BigInt.parse(modulus), BigInt.parse(publicExponent)),
    RSAPrivateKey(
      BigInt.parse(modulus),
      BigInt.parse(privateExponent),
      BigInt.parse(privateP),
      BigInt.parse(privateQ),
    ),
  );
  return generateSecurityContext(keyPair);
}

const bool _fullBenchmark = bool.fromEnvironment('FULL_BENCH', defaultValue: false);
const int _largeBenchMiB = _fullBenchmark ? 256 : 32;
const int _smallBenchCount = _fullBenchmark ? 1000 : 200;
const int _multiPartMiB = _fullBenchmark ? 64 : 8;

void main() {
  Logger.root.level = Level.WARNING;
  MapperContainer.globals.use(const FileDtoMapper());

  group('End-to-End HTTPS File Transfer Benchmark', () {
    late Directory tempRoot;
    late Directory srcDir;
    late Directory dstDir;
    late StoredSecurityContext securityContext;
    late _DiskBackedPersistenceService persistence;
    late RefenaContainer container;
    late HttpServer httpsServer;
    late SimpleServer simpleServer;
    late ServerState? serverState;
    late ReceiveController receiveController;
    late Device targetDevice;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('pulsedrop_bench_');
      srcDir = await Directory(p.join(tempRoot.path, 'src')).create();
      dstDir = await Directory(p.join(tempRoot.path, 'dst')).create();
      securityContext = _createTestSecurityContext();
      persistence = _DiskBackedPersistenceService(File(p.join(tempRoot.path, 'shared_preferences.json')));

      final deviceInfo = DeviceInfoResult(
        deviceType: DeviceType.desktop,
        deviceModel: 'BenchHost',
        androidSdkInt: null,
      );

      container = RefenaContainer(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier((ref) => _BenchSettingsService(_buildSettings(dstDir.path))),
          deviceInfoProvider.overrideWithBuilder((ref) => deviceInfo),
          localIpProvider.overrideWithNotifier((ref) => _BenchLocalIpService()),
          avatarLocalProvider.overrideWithNotifier((ref) => _BenchAvatarLocalService()),
          favoritesProvider.overrideWithNotifier((ref) => _BenchFavoritesService()),
          receiveHistoryProvider.overrideWithNotifier((ref) => ReceiveHistoryService(persistence)),
          parentIsolateProvider.overrideWithNotifier(
            (ref) => IsolateController(
              initialState: ParentIsolateState.initial(
                SyncState(
                  init: _noopInit,
                  rootIsolateToken: Object(),
                  httpClientFactory: _createBenchTlsHttpClient,
                  securityContext: securityContext,
                  deviceInfo: deviceInfo,
                  alias: 'BenchSender',
                  avatarUrl: null,
                  port: 0,
                  networkWhitelist: null,
                  networkBlacklist: null,
                  networkExcludeVpnInterfaces: false,
                  protocol: ProtocolType.https,
                  multicastGroup: defaultMulticastGroup,
                  discoveryTimeout: 500,
                  serverRunning: false,
                  download: false,
                ),
              ),
            ),
          ),
        ],
      );

      await container.redux(parentIsolateProvider).dispatchAsync(
            IsolateSetupAction(uriContentStreamResolver: null),
          );

      final router = SimpleServerRouteBuilder();
      final utils = ServerUtils(
        refFunc: () => container,
        getState: () => serverState!,
        getStateOrNull: () => serverState,
        setState: (builder) {
          serverState = builder(serverState);
        },
      );
      receiveController = ReceiveController(utils);

      httpsServer = await HttpServer.bindSecure(
        '127.0.0.1',
        0,
        SecurityContext()
          ..usePrivateKeyBytes(securityContext.privateKey.codeUnits)
          ..useCertificateChainBytes(securityContext.certificate.codeUnits),
      );
      final port = httpsServer.port;

      receiveController.installRoutes(
        router: router,
        alias: 'BenchReceiver',
        port: port,
        https: true,
        fingerprint: securityContext.certificateHash,
        showToken: 'bench-show-token',
      );
      simpleServer = SimpleServer.start(server: httpsServer, routes: router);

      serverState = ServerState(
        httpServer: simpleServer,
        alias: 'BenchReceiver',
        port: port,
        https: true,
        session: null,
        webSendState: null,
        pinAttempts: {},
      );

      targetDevice = Device(
        signalingId: null,
        ip: '127.0.0.1',
        version: protocolVersion,
        port: port,
        https: true,
        fingerprint: securityContext.certificateHash,
        alias: 'BenchReceiver',
        deviceModel: 'BenchHost',
        deviceType: DeviceType.desktop,
        download: false,
        avatarUrl: null,
        discoveryMethods: const {},
      );
    });

    tearDown(() async {
      await container.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction());
      container.redux(parentIsolateProvider).dispatch(IsolateDisposeAction());
      await simpleServer.close();
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    Future<PrepareUploadResponseDto> prepareAndAutoAccept(Map<String, FileDto> filesMap) async {
      const sessionId = 'bench-remote-session';
      final tokens = <String, String>{
        for (final id in filesMap.keys) id: 'tok-$id',
      };
      serverState = serverState!.copyWith(
        session: ReceiveSessionState(
          sessionId: sessionId,
          status: SessionStatus.sending,
          sender: targetDevice.copyWith(fingerprint: 'sender-fp'),
          senderAlias: 'BenchSender',
          files: {
            for (final entry in filesMap.entries)
              entry.key: ReceivingFile(
                file: entry.value,
                status: FileStatus.queue,
                token: tokens[entry.key],
                desiredName: entry.value.fileName,
                path: null,
                savedToGallery: false,
                errorMessage: null,
              ),
          },
          startTime: null,
          endTime: null,
          destinationDirectory: dstDir.path,
          cacheDirectory: tempRoot.path,
          saveToGallery: false,
          createdDirectories: {},
          responseHandler: null,
        ),
      );
      return PrepareUploadResponseDto(
        sessionId: sessionId,
        files: tokens,
      );
    }

    test('Scenario A: single large file ($_largeBenchMiB MiB) streaming HTTPS throughput & peak RSS delta', () async {
      const fileSize = _largeBenchMiB * 1024 * 1024;
      final srcFile = File(p.join(srcDir.path, 'large_payload.bin'));
      final sink = srcFile.openWrite();
      final block = Uint8List(1024 * 1024);
      final rng = Random(42);
      for (var i = 0; i < block.length; i++) {
        block[i] = rng.nextInt(256);
      }
      for (var i = 0; i < _largeBenchMiB; i++) {
        sink.add(block);
      }
      await sink.flush();
      await sink.close();

      const fileId = 'large-file-1';
      final fileDto = FileDto(
        id: fileId,
        fileName: 'large_payload.bin',
        size: fileSize,
        fileType: FileType.other,
        hash: null,
        preview: null,
        metadata: null,
      );

      final prepared = await prepareAndAutoAccept({fileId: fileDto});
      final remoteSessionId = prepared.sessionId;
      final token = prepared.files[fileId]!;

      var progressNotifications = 0;
      var simulatedUiFoldOps = 0;
      final uiWatcher = ViewProvider<int>((ref) {
        final p = ref.watch(progressProvider);
        progressNotifications++;
        simulatedUiFoldOps++;
        return p.getTotalTransferredBytes(
          sessionId: 'send-sess',
          files: [fileDto],
        );
      });
      container.read(uiWatcher);

      final rssBefore = ProcessInfo.currentRss;
      var peakRss = rssBefore;
      final rssTimer = Timer.periodic(const Duration(milliseconds: 15), (_) {
        final rss = ProcessInfo.currentRss;
        if (rss > peakRss) {
          peakRss = rss;
        }
      });

      final sw = Stopwatch()..start();
      final taskResult = container.redux(parentIsolateProvider).dispatchTakeResult(
            IsolateHttpUploadAction(
              isolateIndex: 0,
              remoteSessionId: remoteSessionId,
              remoteFileToken: token,
              fileId: fileId,
              filePath: srcFile.path,
              fileBytes: null,
              mime: 'application/octet-stream',
              fileSize: fileSize,
              device: targetDevice,
            ),
          );

      await for (final progress in taskResult.progress) {
        container.notifier(progressProvider).setProgress(
              sessionId: 'send-sess',
              fileId: fileId,
              progress: progress,
              fileSize: fileSize,
            );
        final rss = ProcessInfo.currentRss;
        if (rss > peakRss) {
          peakRss = rss;
        }
      }
      container.notifier(progressProvider).setProgress(
            sessionId: 'send-sess',
            fileId: fileId,
            progress: 1.0,
            fileSize: fileSize,
          );
      sw.stop();
      rssTimer.cancel();
      container.dispose(uiWatcher);

      final dstFile = File(p.join(dstDir.path, 'large_payload.bin'));
      expect(await dstFile.exists(), isTrue);
      expect(await dstFile.length(), fileSize);

      final elapsedSec = sw.elapsedMicroseconds / 1e6;
      final mbPerSec = (fileSize / (1024 * 1024)) / elapsedSec;
      final rssDeltaMb = max(0, peakRss - rssBefore) / (1024 * 1024);

      // ignore: avoid_print
      print(
        '[BENCHMARK][LARGE_${_largeBenchMiB}MB] '
        'elapsed=${sw.elapsedMilliseconds}ms | '
        'throughput=${mbPerSec.toStringAsFixed(1)} MiB/s | '
        'rssDelta=${rssDeltaMb.toStringAsFixed(1)} MiB | '
        'progressEvents=$progressNotifications (foldOps=$simulatedUiFoldOps)',
      );
    });

    test('Scenario B: $_smallBenchCount small files (16 KiB each, nested dirs) concurrent HTTPS transfer', () async {
      const fileCount = _smallBenchCount;
      const smallSize = 16 * 1024; // 16 KiB
      final payload = Uint8List.fromList(List.generate(smallSize, (i) => i & 0xFF));

      final filesList = <(String id, String relName, String srcPath, FileDto dto)>[];
      for (var i = 0; i < fileCount; i++) {
        final subDirName = 'module_${i ~/ 50}/sub_${(i % 50) ~/ 10}';
        final localDir = Directory(p.join(srcDir.path, subDirName));
        if (!localDir.existsSync()) {
          localDir.createSync(recursive: true);
        }
        final relName = '$subDirName/item_$i.dat';
        final fullPath = p.join(srcDir.path, relName);
        File(fullPath).writeAsBytesSync(payload);
        final id = 'file-$i';
        filesList.add((
          id,
          relName,
          fullPath,
          FileDto(
            id: id,
            fileName: relName,
            size: smallSize,
            fileType: FileType.other,
            hash: null,
            preview: null,
            metadata: null,
          ),
        ));
      }

      final filesMap = {for (final f in filesList) f.$1: f.$4};
      final prepared = await prepareAndAutoAccept(filesMap);
      final remoteSessionId = prepared.sessionId;

      final dtoList = filesList.map((f) => f.$4).toList(growable: false);
      var progressNotifications = 0;
      var simulatedUiFoldIterations = 0;
      final uiWatcher = ViewProvider<int>((ref) {
        final p = ref.watch(progressProvider);
        progressNotifications++;
        // ProgressPage.build() now resolves in O(1) via getTotalTransferredBytes
        simulatedUiFoldIterations++;
        return p.getTotalTransferredBytes(
          sessionId: 'small-send-sess',
          files: dtoList,
        );
      });
      container.read(uiWatcher);

      final rssBefore = ProcessInfo.currentRss;
      var peakRss = rssBefore;

      final sw = Stopwatch()..start();
      final queue = Queue<(String, String, String, FileDto)>()..addAll(filesList);
      final isolateCount = container.read(parentIsolateProvider).uploadIsolateCount;
      // Mirrors SendNotifier._sendLoop concurrency scheduling (isolateCount * 4)
      final workerCount = isolateCount * 4;

      final futures = List.generate(workerCount, (workerIndex) async {
        final isolateIndex = workerIndex % isolateCount;
        while (queue.isNotEmpty) {
          final item = queue.removeFirst();
          final token = prepared.files[item.$1]!;
          final taskResult = container.redux(parentIsolateProvider).dispatchTakeResult(
                IsolateHttpUploadAction(
                  isolateIndex: isolateIndex,
                  remoteSessionId: remoteSessionId,
                  remoteFileToken: token,
                  fileId: item.$1,
                  filePath: item.$3,
                  fileBytes: null,
                  mime: 'application/octet-stream',
                  fileSize: item.$4.size,
                  device: targetDevice,
                ),
              );

          await for (final progress in taskResult.progress) {
            container.notifier(progressProvider).setProgress(
                  sessionId: 'small-send-sess',
                  fileId: item.$1,
                  progress: progress,
                  fileSize: item.$4.size,
                );
          }
          container.notifier(progressProvider).setProgress(
                sessionId: 'small-send-sess',
                fileId: item.$1,
                progress: 1.0,
                fileSize: item.$4.size,
              );
        }
      });

      await Future.wait(futures);
      sw.stop();
      final rssAfter = ProcessInfo.currentRss;
      if (rssAfter > peakRss) {
        peakRss = rssAfter;
      }
      container.dispose(uiWatcher);

      final finishedCount =
          serverState!.session!.files.values.where((f) => f.status == FileStatus.finished).length;

      final elapsedSec = sw.elapsedMicroseconds / 1e6;
      final filesPerSec = fileCount / elapsedSec;
      final rssDeltaMb = max(0, peakRss - rssBefore) / (1024 * 1024);

      // ignore: avoid_print
      print(
        '[BENCHMARK][SMALL_${_smallBenchCount}_FILES] '
        'elapsed=${sw.elapsedMilliseconds}ms | '
        'rate=${filesPerSec.toStringAsFixed(1)} files/s | '
        'sessionStatus=${serverState?.session?.status} | '
        'finishedFiles=$finishedCount/$fileCount | '
        'historyDiskWrites=${persistence.diskWriteCount} | '
        'progressEvents=$progressNotifications | '
        'uiFoldOps=$simulatedUiFoldIterations | '
        'rssDelta=${rssDeltaMb.toStringAsFixed(1)} MiB',
      );

      expect(finishedCount, fileCount);
      expect(serverState?.session?.status, SessionStatus.finished);
    });

    test('Scenario C: 4 x $_multiPartMiB MiB concurrent multi-file HTTPS & $_largeBenchMiB MiB Plain HTTP streaming throughput', () async {
      const partCount = 4;
      const partSize = _multiPartMiB * 1024 * 1024;
      final block = Uint8List(1024 * 1024)..fillRange(0, 1024 * 1024, 0x5A);

      final partFiles = <(String id, String path, FileDto dto)>[];
      for (var i = 0; i < partCount; i++) {
        final f = File(p.join(srcDir.path, 'video_clip_$i.mp4'));
        final raf = await f.open(mode: FileMode.write);
        for (var m = 0; m < _multiPartMiB; m++) {
          await raf.writeFrom(block);
        }
        await raf.close();
        final id = 'clip-$i';
        partFiles.add((
          id,
          f.path,
          FileDto(
            id: id,
            fileName: 'video_clip_$i.mp4',
            size: partSize,
            fileType: FileType.video,
            hash: null,
            preview: null,
            metadata: null,
          ),
        ));
      }

      // 1) Multi-file HTTPS (4 concurrent isolates)
      final preparedHttps = await prepareAndAutoAccept({for (final f in partFiles) f.$1: f.$3});
      final swHttps = Stopwatch()..start();
      await Future.wait(
        List.generate(partCount, (index) async {
          final item = partFiles[index];
          final res = container.redux(parentIsolateProvider).dispatchTakeResult(
                IsolateHttpUploadAction(
                  isolateIndex: index % container.read(parentIsolateProvider).uploadIsolateCount,
                  remoteSessionId: preparedHttps.sessionId,
                  remoteFileToken: preparedHttps.files[item.$1]!,
                  fileId: item.$1,
                  filePath: item.$2,
                  fileBytes: null,
                  mime: 'video/mp4',
                  fileSize: partSize,
                  device: targetDevice,
                ),
              );
          await res.progress.drain<void>();
        }),
      );
      swHttps.stop();
      expect(serverState?.session?.status, SessionStatus.finished);
      final httpsRate = (partCount * _multiPartMiB) / (swHttps.elapsedMicroseconds / 1e6);

      // 2) Single large file over Plain HTTP (companion Web Receive / LAN HTTP mode, bypassing Dart _SecureFilterImpl 8KB ring)
      final plainRouter = SimpleServerRouteBuilder();
      final plainRaw = await HttpServer.bind('127.0.0.1', 0);
      receiveController.installRoutes(
        router: plainRouter,
        alias: 'BenchReceiverPlain',
        port: plainRaw.port,
        https: false,
        fingerprint: securityContext.certificateHash,
        showToken: 'bench-show-token',
      );
      final plainServer = SimpleServer.start(server: plainRaw, routes: plainRouter);
      try {
        const plainSize = _largeBenchMiB * 1024 * 1024;
        final bigFile = File(p.join(srcDir.path, 'plain_payload.bin'));
        final raf = await bigFile.open(mode: FileMode.write);
        for (var m = 0; m < _largeBenchMiB; m++) {
          await raf.writeFrom(block);
        }
        await raf.close();

        final plainDevice = targetDevice.copyWith(port: plainRaw.port, https: false);
        final preparedPlain = await prepareAndAutoAccept({
          'plain-1': const FileDto(
            id: 'plain-1',
            fileName: 'plain_payload.bin',
            size: plainSize,
            fileType: FileType.other,
            hash: null,
            preview: null,
            metadata: null,
          ),
        });

        final rssBefore = ProcessInfo.currentRss;
        var peakRss = rssBefore;
        final swPlain = Stopwatch()..start();
        final res = container.redux(parentIsolateProvider).dispatchTakeResult(
              IsolateHttpUploadAction(
                isolateIndex: 0,
                remoteSessionId: preparedPlain.sessionId,
                remoteFileToken: preparedPlain.files['plain-1']!,
                fileId: 'plain-1',
                filePath: bigFile.path,
                fileBytes: null,
                mime: 'application/octet-stream',
                fileSize: plainSize,
                device: plainDevice,
              ),
            );
        await for (final _ in res.progress) {
          final r = ProcessInfo.currentRss;
          if (r > peakRss) peakRss = r;
        }
        swPlain.stop();
        final plainRate = _largeBenchMiB / (swPlain.elapsedMicroseconds / 1e6);
        final plainRssDelta = max(0, peakRss - rssBefore) / (1024 * 1024);

        // ignore: avoid_print
        print(
          '[BENCHMARK][MULTI_HTTPS_4x${_multiPartMiB}MB] elapsed=${swHttps.elapsedMilliseconds}ms | throughput=${httpsRate.toStringAsFixed(1)} MiB/s',
        );
        // ignore: avoid_print
        print(
          '[BENCHMARK][PLAIN_HTTP_${_largeBenchMiB}MB] elapsed=${swPlain.elapsedMilliseconds}ms | throughput=${plainRate.toStringAsFixed(1)} MiB/s | rssDelta=${plainRssDelta.toStringAsFixed(1)} MiB',
        );
      } finally {
        await plainServer.close();
      }
    });
  });
}
