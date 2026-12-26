import 'dart:convert';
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
import 'package:localsend_app/model/cross_file.dart';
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
import 'package:localsend_app/provider/network/server/controller/send_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/file_speed_helper.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/util/web_share_client.dart';
import 'package:localsend_app/util/web_share_url.dart';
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
  @override
  bool isSaveToHistory() => true;
  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => saved;
  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    saved = entries;
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingProgressNotifier extends ProgressNotifier {
  int notifications = 0;

  @override
  void notifyListeners() {
    notifications++;
    super.notifyListeners();
  }
}

void main() {
  group('getFileSpeed zero/negative deltaTime guard', () {
    test('does not throw division-by-zero when start == end on ultra-fast transfers', () {
      expect(() => getFileSpeed(start: 10000, end: 10000, bytes: 1048576), returnsNormally);
      expect(getFileSpeed(start: 10000, end: 10000, bytes: 1048576), greaterThan(0));
      expect(() => getFileSpeed(start: 10005, end: 10000, bytes: 1048576), returnsNormally);
    });
  });

  group('ProgressNotifier O(1) incremental byte accumulator', () {
    test('maintains exact O(1) total bytes across concurrent updates, overwrites, and session removal', () {
      final notifier = ProgressNotifier();
      final files = [
        const FileDto(id: 'f1', fileName: 'a.bin', size: 1000, fileType: FileType.other, hash: null, preview: null, metadata: null),
        const FileDto(id: 'f2', fileName: 'b.bin', size: 3000, fileType: FileType.other, hash: null, preview: null, metadata: null),
      ];

      notifier.setProgress(sessionId: 's1', fileId: 'f1', progress: 0.25, fileSize: 1000);
      expect(notifier.getTotalTransferredBytes(sessionId: 's1', files: files), 250);

      notifier.setProgress(sessionId: 's1', fileId: 'f2', progress: 0.5, fileSize: 3000);
      expect(notifier.getTotalTransferredBytes(sessionId: 's1', files: files), 1750);

      notifier.setProgress(sessionId: 's1', fileId: 'f1', progress: 1.0, fileSize: 1000);
      notifier.setProgress(sessionId: 's1', fileId: 'f2', progress: 1.0, fileSize: 3000);
      expect(notifier.getTotalTransferredBytes(sessionId: 's1', files: files), 4000);

      notifier.removeSession('s1');
      expect(notifier.getTotalTransferredBytes(sessionId: 's1', files: files), 0);

      // Fallback fold when fileSize is omitted + negative file.size guard
      final mixedFiles = [
        ...files,
        const FileDto(id: 'f_neg', fileName: 'stream.bin', size: -1, fileType: FileType.other, hash: null, preview: null, metadata: null),
      ];
      notifier.setProgress(sessionId: 's_fallback', fileId: 'f1', progress: 0.5);
      notifier.setProgress(sessionId: 's_fallback', fileId: 'f_neg', progress: 0.8);
      expect(notifier.getTotalTransferredBytes(sessionId: 's_fallback', files: mixedFiles), 500);
      notifier.dispose();
    });

    test('coalesces intermediate notifications to <=30 Hz while keeping endpoints immediate', () async {
      final notifier = _CountingProgressNotifier();
      addTearDown(notifier.dispose);

      // First intermediate tick emits immediately (leading edge)
      notifier.setProgress(sessionId: 'batch', fileId: 'f1', progress: 0.1, fileSize: 1000);
      expect(notifier.notifications, 1);

      // Burst of 10 rapid intermediate ticks within <33ms is coalesced into 1 trailing notification
      for (var i = 2; i <= 11; i++) {
        notifier.setProgress(sessionId: 'batch', fileId: 'f1', progress: i * 0.05, fileSize: 1000);
      }
      expect(notifier.notifications, 1);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(notifier.notifications, 2);

      // Endpoint 1.0 flushes immediately
      notifier.setProgress(sessionId: 'batch', fileId: 'f1', progress: 1.0, fileSize: 1000);
      expect(notifier.notifications, 3);
    });
  });

  group('WebShareClient downloadStream Content-Length integrity', () {
    test('throws HttpException when remote sender drops TCP connection mid-download', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((socket) async {
        // Read request headers then send truncated HTTP response (claims 10000 bytes, sends 512, closes)
        socket.listen((_) {}, onDone: () {});
        await Future<void>.delayed(const Duration(milliseconds: 20));
        socket.add(
          utf8.encode(
            'HTTP/1.1 200 OK\r\n'
            'Content-Type: application/octet-stream\r\n'
            'Content-Length: 10000\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        socket.add(Uint8List(512));
        await socket.flush();
        await socket.close();
      });

      try {
        final client = WebShareClient();
        final url = WebShareUrl(
          scheme: 'http',
          host: '127.0.0.1',
          port: server.port,
          token: 'tok',
        );

        await expectLater(
          () => client.downloadStream(url, sessionId: 's1', fileId: 'f1').drain<void>(),
          throwsA(isA<HttpException>()),
        );
      } finally {
        await server.close();
      }
    });
  });

  group('ReceiveController concurrent uploads, Content-Length mismatch & failed progress rollback', () {
    test('handles concurrent uploads without lost-update race, rejects Content-Length mismatch (400), and rolls back failed progress bytes', () async {
      final tempDir = await Directory.systemTemp.createTemp('recv_ctrl_test_');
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

      const senderDevice = Device(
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

      final filesMap = <String, ReceivingFile>{
        for (var i = 0; i < 6; i++)
          'f$i': ReceivingFile(
            file: FileDto(
              id: 'f$i',
              fileName: 'concurrent_$i.bin',
              size: 4096,
              fileType: FileType.other,
              hash: null,
              preview: null,
              metadata: null,
            ),
            status: FileStatus.queue,
            token: 'tok-$i',
            desiredName: 'concurrent_$i.bin',
            path: null,
            savedToGallery: false,
            errorMessage: null,
          ),
        'f_bad': const ReceivingFile(
          file: FileDto(
            id: 'f_bad',
            fileName: 'truncated.bin',
            size: 500 * 1024, // 500 KiB (>256 KiB streaming path)
            fileType: FileType.other,
            hash: null,
            preview: null,
            metadata: null,
          ),
          status: FileStatus.queue,
          token: 'tok-bad',
          desiredName: 'truncated.bin',
          path: null,
          savedToGallery: false,
          errorMessage: null,
        ),
      };

      serverState = ServerState(
        httpServer: simple,
        alias: 'Receiver',
        port: rawServer.port,
        https: false,
        session: ReceiveSessionState(
          sessionId: 'sess-1',
          status: SessionStatus.sending,
          sender: senderDevice,
          senderAlias: 'Sender',
          files: filesMap,
          startTime: null,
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

      try {
        // 1) Content-Length mismatch must return 400
        final cliMismatch = HttpClient();
        final reqMismatch = await cliMismatch.postUrl(
          Uri.parse('http://127.0.0.1:${rawServer.port}/api/localsend/v2/upload?sessionId=sess-1&fileId=f0&token=tok-0'),
        );
        reqMismatch.contentLength = 100; // Declared is 4096!
        reqMismatch.add(Uint8List(100));
        final resMismatch = await reqMismatch.close();
        await resMismatch.drain<void>();
        expect(resMismatch.statusCode, 400);
        cliMismatch.close(force: true);

        // 2) Upload 6 valid files concurrently
        await Future.wait(
          List.generate(6, (i) async {
            final cli = HttpClient();
            try {
              final req = await cli.postUrl(
                Uri.parse('http://127.0.0.1:${rawServer.port}/api/localsend/v2/upload?sessionId=sess-1&fileId=f$i&token=tok-$i'),
              );
              req.contentLength = 4096;
              req.add(Uint8List(4096)..fillRange(0, 4096, i + 1));
              final res = await req.close();
              await res.drain<void>();
              expect(res.statusCode, 200);
            } finally {
              cli.close(force: true);
            }
          }),
        );

        for (var i = 0; i < 6; i++) {
          expect(serverState!.session!.files['f$i']!.status, FileStatus.finished);
        }

        // 3) Upload truncated chunked stream for f_bad (sends 200 KiB over >120ms so progress ticks, then closes early without full 500 KiB)
        final cliTrunc = HttpClient();
        final reqTrunc = await cliTrunc.postUrl(
          Uri.parse('http://127.0.0.1:${rawServer.port}/api/localsend/v2/upload?sessionId=sess-1&fileId=f_bad&token=tok-bad'),
        );
        reqTrunc.headers.chunkedTransferEncoding = true;
        reqTrunc.add(Uint8List(100 * 1024));
        await reqTrunc.flush();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        reqTrunc.add(Uint8List(100 * 1024));
        final resTrunc = await reqTrunc.close();
        await resTrunc.drain<void>();
        expect(resTrunc.statusCode, 500);
        cliTrunc.close(force: true);

        expect(serverState!.session!.files['f_bad']!.status, FileStatus.failed);
        expect(serverState!.session!.status, SessionStatus.finishedWithErrors);

        // Progress total bytes must reflect ONLY the 6 finished 4096B files (24576B), with f_bad rolled back to 0!
        final allDtos = filesMap.values.map((e) => e.file).toList();
        expect(
          container.read(progressProvider).getTotalTransferredBytes(sessionId: 'sess-1', files: allDtos),
          6 * 4096,
          reason: 'Failed partial file bytes must be rolled back to 0 in ProgressNotifier',
        );
      } finally {
        await container.redux(receiveHistoryProvider).dispatchAsync(FlushReceiveHistoryAction());
        await simple.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('rejects concurrent duplicate upload for same tiny fileId in large batch (>16 files) with 409', () async {
      final tempDir = await Directory.systemTemp.createTemp('recv_ctrl_dedup_');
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

      const senderDevice = Device(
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

      final filesMap = <String, ReceivingFile>{
        for (var i = 0; i < 20; i++)
          't$i': ReceivingFile(
            file: FileDto(
              id: 't$i',
              fileName: 'tiny_$i.bin',
              size: 1024,
              fileType: FileType.other,
              hash: null,
              preview: null,
              metadata: null,
            ),
            status: FileStatus.queue,
            token: 'tok-$i',
            desiredName: 'tiny_$i.bin',
            path: null,
            savedToGallery: false,
            errorMessage: null,
          ),
      };

      serverState = ServerState(
        httpServer: simple,
        alias: 'Receiver',
        port: rawServer.port,
        https: false,
        session: ReceiveSessionState(
          sessionId: 'sess-tiny',
          status: SessionStatus.sending,
          sender: senderDevice,
          senderAlias: 'Sender',
          files: filesMap,
          startTime: DateTime.now().millisecondsSinceEpoch,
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

      try {
        // Hold first request open while sending a duplicate for the exact same tiny fileId
        final cli1 = HttpClient();
        final cli2 = HttpClient();
        final req1 = await cli1.postUrl(
          Uri.parse('http://127.0.0.1:${rawServer.port}/api/localsend/v2/upload?sessionId=sess-tiny&fileId=t0&token=tok-0'),
        );
        req1.contentLength = 1024;
        req1.add(Uint8List(512)..fillRange(0, 512, 0xAA));
        await req1.flush();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final req2 = await cli2.postUrl(
          Uri.parse('http://127.0.0.1:${rawServer.port}/api/localsend/v2/upload?sessionId=sess-tiny&fileId=t0&token=tok-0'),
        );
        req2.contentLength = 1024;
        req2.add(Uint8List(1024)..fillRange(0, 1024, 0xBB));
        final res2 = await req2.close();
        await res2.drain<void>();
        expect(res2.statusCode, 409);

        req1.add(Uint8List(512)..fillRange(0, 512, 0xAA));
        final res1 = await req1.close();
        await res1.drain<void>();
        expect(res1.statusCode, 200);

        cli1.close(force: true);
        cli2.close(force: true);

        final saved = await tempDir.list().toList();
        expect(saved, hasLength(1));
        expect(await File(saved.single.path).readAsBytes(), List.filled(1024, 0xAA));
      } finally {
        await simple.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('SendController multi-file preview isolation', () {
    test('does not leak first text file preview onto subsequent binary files', () async {
      final rawServer = await HttpServer.bind('127.0.0.1', 0);
      final router = SimpleServerRouteBuilder();
      final simple = SimpleServer.start(server: rawServer, routes: router);

      try {
        final settings = SettingsState(
          showToken: 'tok',
          alias: 'Sender',
          theme: ThemeMode.system,
          colorMode: ColorMode.system,
          locale: null,
          port: rawServer.port,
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
          sendMode: SendMode.link,
          saveWindowPlacement: false,
          enableAnimations: false,
          deviceType: DeviceType.desktop,
          deviceModel: 'PC',
          avatarUrl: null,
          shareViaLinkAutoAccept: true,
          discoveryTimeout: 500,
          advancedSettings: false,
        );

        final container = RefenaContainer(
          overrides: [
            settingsProvider.overrideWithNotifier((_) => _StubSettingsService(settings)),
            deviceInfoProvider.overrideWithBuilder(
              (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
            ),
            localIpProvider.overrideWithNotifier((_) => _StubLocalIpService()),
            avatarLocalProvider.overrideWithNotifier((_) => _StubAvatarService()),
          ],
        );

        ServerState? serverState = ServerState(
          httpServer: simple,
          alias: 'Sender',
          port: rawServer.port,
          https: false,
          session: null,
          webSendState: null,
          pinAttempts: {},
        );

        final utils = ServerUtils(
          refFunc: () => container,
          getState: () => serverState!,
          getStateOrNull: () => serverState,
          setState: (b) => serverState = b(serverState),
        );

        final sendController = SendController(utils);
        final textBytes = Uint8List.fromList(utf8.encode('secret note'));
        final imageBytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);

        await sendController.initializeWebSend(
          files: [
            CrossFile(
              name: 'note.txt',
              fileType: FileType.text,
              size: textBytes.length,
              thumbnail: null,
              asset: null,
              path: null,
              bytes: textBytes,
              lastModified: null,
              lastAccessed: null,
            ),
            CrossFile(
              name: 'photo.png',
              fileType: FileType.image,
              size: imageBytes.length,
              thumbnail: null,
              asset: null,
              path: null,
              bytes: imageBytes,
              lastModified: null,
              lastAccessed: null,
            ),
          ],
        );

        final webFiles = serverState!.webSendState!.files.values.toList();
        final imageEntry = webFiles.firstWhere((f) => f.file.fileName == 'photo.png');
        expect(imageEntry.file.preview, isNull, reason: 'Binary file received leaked preview text from first file!');
      } finally {
        await simple.close();
      }
    });

    test('ProgressNotifier treats negative fileSize as untracked instead of subtracting bytes', () {
      final notifier = _CountingProgressNotifier();
      addTearDown(notifier.dispose);

      notifier.setProgress(sessionId: 's1', fileId: 'f1', progress: 0.5, fileSize: 100);
      notifier.setProgress(sessionId: 's1', fileId: 'f2', progress: 0.5, fileSize: -1);

      final files = [
        const FileDto(id: 'f1', fileName: 'a.bin', size: 100, fileType: FileType.other, hash: null, preview: null, metadata: null),
        const FileDto(id: 'f2', fileName: 'b.bin', size: -1, fileType: FileType.other, hash: null, preview: null, metadata: null),
      ];
      expect(notifier.getTotalTransferredBytes(sessionId: 's1', files: files), 50);
    });
  });
}
