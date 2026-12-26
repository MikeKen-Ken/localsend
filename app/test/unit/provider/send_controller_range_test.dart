import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:common/api_route_builder.dart';
import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/send_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';

import '../../mocks.mocks.dart';

class _TestSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _initial;

  _TestSettingsService(this._initial);

  @override
  SettingsState init() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['127.0.0.1'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RangeTestHarness {
  final Directory tempDir;
  final RefenaContainer container;
  final SimpleServer simpleServer;
  final int port;
  final SendController sendController;
  ServerState? serverState;

  _RangeTestHarness._({
    required this.tempDir,
    required this.container,
    required this.simpleServer,
    required this.port,
    required this.sendController,
    required this.serverState,
  });

  static Future<_RangeTestHarness> start() async {
    final tempDir = await Directory.systemTemp.createTemp('localsend_range_test_');
    final mockPersistence = MockPersistenceService();
    when(mockPersistence.isSaveToHistory()).thenReturn(true);
    when(mockPersistence.getReceiveHistory()).thenReturn([]);

    final settingsState = SettingsState(
      showToken: 'show-token',
      alias: 'RangeHost',
      theme: ThemeMode.system,
      colorMode: ColorMode.system,
      locale: null,
      port: 0,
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
      enableAnimations: true,
      deviceType: DeviceType.desktop,
      deviceModel: 'Windows',
      avatarUrl: null,
      shareViaLinkAutoAccept: true,
      discoveryTimeout: 500,
      advancedSettings: false,
    );

    final container = RefenaContainer(
      overrides: [
        settingsProvider.overrideWithNotifier((_) => _TestSettingsService(settingsState)),
        deviceInfoProvider.overrideWithBuilder(
          (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
        ),
        localIpProvider.overrideWithNotifier((_) => _TestLocalIpService()),
        avatarLocalProvider.overrideWithNotifier((_) => _TestAvatarLocalService()),
        receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(mockPersistence)),
      ],
    );

    late _RangeTestHarness harness;
    late final ServerUtils serverUtils;
    serverUtils = ServerUtils(
      refFunc: () => container,
      getState: () => harness.serverState!,
      getStateOrNull: () => harness.serverState,
      setState: (builder) => harness.serverState = builder(harness.serverState),
    );

    final sendController = SendController(serverUtils);
    final router = SimpleServerRouteBuilder();
    sendController.installRoutes(
      router: router,
      alias: 'RangeHost',
      fingerprint: 'range-fp',
    );

    final httpServer = await HttpServer.bind('127.0.0.1', 0);
    final simpleServer = SimpleServer.start(server: httpServer, routes: router);

    harness = _RangeTestHarness._(
      tempDir: tempDir,
      container: container,
      simpleServer: simpleServer,
      port: httpServer.port,
      sendController: sendController,
      serverState: ServerState(
        httpServer: simpleServer,
        alias: 'RangeHost',
        port: httpServer.port,
        https: false,
        session: null,
        webSendState: null,
        webReceiveState: null,
        pinAttempts: const {},
      ),
    );

    return harness;
  }

  Future<void> dispose() async {
    await sendController.clearWebSend();
    await simpleServer.close();
    container.disposeContainer();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  }
}

Future<({int statusCode, HttpHeaders headers, List<int> body})> _sendRequest({
  required String method,
  required Uri uri,
  List<String>? rangeHeaders,
  String? ifRange,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    if (rangeHeaders != null) {
      for (final h in rangeHeaders) {
        req.headers.add(HttpHeaders.rangeHeader, h);
      }
    }
    if (ifRange != null) {
      req.headers.set(HttpHeaders.ifRangeHeader, ifRange);
    }
    final res = await req.close();
    final bytes = <int>[];
    await for (final chunk in res) {
      bytes.addAll(chunk);
    }
    return (
      statusCode: res.statusCode,
      headers: res.headers,
      body: bytes,
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  setUpAll(() {
    MapperContainer.globals.use(const FileDtoMapper());
  });

  group('SendController HTTP Range & HEAD', () {
    test('serves HEAD, 200, 206 partial slices, clamped end, and 416 for disk files', () async {
      final harness = await _RangeTestHarness.start();
      addTearDown(harness.dispose);

      // 2.5 MiB deterministic payload so _openLargeChunkFileStream crosses multiple 1 MiB reads
      final totalBytes = 2 * 1024 * 1024 + 512 * 1024 + 37;
      final payload = List<int>.generate(totalBytes, (i) => (i * 31 + 7) & 0xFF);
      final file = File('${harness.tempDir.path}${Platform.pathSeparator}sample.bin');
      await file.writeAsBytes(payload);

      await harness.sendController.initializeWebSend(
        files: [
          CrossFile(
            name: 'sample.bin',
            fileType: FileType.other,
            size: totalBytes,
            thumbnail: null,
            asset: null,
            path: file.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        quickShare: false,
      );

      final prepareUri = Uri.http('127.0.0.1:${harness.port}', ApiRoute.prepareDownload.v2);
      final prepareRes = await _sendRequest(method: 'POST', uri: prepareUri);
      expect(prepareRes.statusCode, HttpStatus.ok);
      final prepareJson = jsonDecode(utf8.decode(prepareRes.body)) as Map<String, dynamic>;
      final sessionId = prepareJson['sessionId'] as String;
      final fileId = (prepareJson['files'] as Map<String, dynamic>).keys.single;

      final downloadUri = Uri.http(
        '127.0.0.1:${harness.port}',
        ApiRoute.download.v2,
        {'sessionId': sessionId, 'fileId': fileId},
      );

      // HEAD request returns metadata without body and does not add history
      final headRes = await _sendRequest(method: 'HEAD', uri: downloadUri);
      expect(headRes.statusCode, HttpStatus.ok);
      expect(headRes.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(headRes.headers.value(HttpHeaders.contentLengthHeader), '$totalBytes');
      expect(headRes.body, isEmpty);
      expect(harness.container.read(receiveHistoryProvider), isEmpty);

      // HEAD + valid Range returns 206 metadata with empty body
      const splitOffset = 1024 * 1024 + 123;
      final headRangeRes = await _sendRequest(
        method: 'HEAD',
        uri: downloadUri,
        rangeHeaders: ['bytes=0-${splitOffset - 1}'],
      );
      expect(headRangeRes.statusCode, HttpStatus.partialContent);
      expect(headRangeRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes 0-${splitOffset - 1}/$totalBytes');
      expect(headRangeRes.headers.value(HttpHeaders.contentLengthHeader), '$splitOffset');
      expect(headRangeRes.body, isEmpty);

      // HEAD + out-of-bounds Range returns 416 with empty body
      final headOobRes = await _sendRequest(
        method: 'HEAD',
        uri: downloadUri,
        rangeHeaders: ['bytes=$totalBytes-'],
      );
      expect(headOobRes.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      expect(headOobRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes */$totalBytes');
      expect(headOobRes.body, isEmpty);

      // Split into two 206 requests and reassemble exact file content
      final part1 = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=0-${splitOffset - 1}'],
      );
      expect(part1.statusCode, HttpStatus.partialContent);
      expect(part1.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(part1.headers.value(HttpHeaders.contentRangeHeader), 'bytes 0-${splitOffset - 1}/$totalBytes');
      expect(part1.headers.value(HttpHeaders.contentLengthHeader), '$splitOffset');
      expect(part1.body, payload.sublist(0, splitOffset));

      final part2 = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=$splitOffset-${totalBytes + 9999}'],
      );
      expect(part2.statusCode, HttpStatus.partialContent);
      expect(part2.headers.value(HttpHeaders.contentRangeHeader), 'bytes $splitOffset-${totalBytes - 1}/$totalBytes');
      expect(part2.headers.value(HttpHeaders.contentLengthHeader), '${totalBytes - splitOffset}');
      expect(part2.body, payload.sublist(splitOffset));
      expect([...part1.body, ...part2.body], payload);

      // Suffix range
      final suffixRes = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=-64'],
      );
      expect(suffixRes.statusCode, HttpStatus.partialContent);
      expect(suffixRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes ${totalBytes - 64}-${totalBytes - 1}/$totalBytes');
      expect(suffixRes.body, payload.sublist(totalBytes - 64));

      // Out-of-bounds range returns 416
      final oobRes = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=$totalBytes-'],
      );
      expect(oobRes.statusCode, HttpStatus.requestedRangeNotSatisfiable);
      expect(oobRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes */$totalBytes');

      // Duplicate Range headers safely fall back to 200 without throwing 500
      final multiRangeHeadersRes = await _sendRequest(
        method: 'HEAD',
        uri: downloadUri,
        rangeHeaders: ['bytes=0-10', 'bytes=20-30'],
      );
      expect(multiRangeHeadersRes.statusCode, HttpStatus.ok);
      expect(multiRangeHeadersRes.headers.value(HttpHeaders.contentLengthHeader), '$totalBytes');

      // Only start==0 GET download wrote history entry (HEAD, part2, suffix, 416 did not)
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(harness.container.read(receiveHistoryProvider), hasLength(1));
    });

    test('serves HEAD and 206 partial content for inline byte payloads', () async {
      final harness = await _RangeTestHarness.start();
      addTearDown(harness.dispose);

      final inlineBytes = utf8.encode('0123456789ABCDEF');
      await harness.sendController.initializeWebSend(
        files: [
          CrossFile(
            name: 'clip.txt',
            fileType: FileType.text,
            size: inlineBytes.length,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: inlineBytes,
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        quickShare: false,
      );

      final prepareUri = Uri.http('127.0.0.1:${harness.port}', ApiRoute.prepareDownload.v2);
      final prepareRes = await _sendRequest(method: 'POST', uri: prepareUri);
      final prepareJson = jsonDecode(utf8.decode(prepareRes.body)) as Map<String, dynamic>;
      final sessionId = prepareJson['sessionId'] as String;
      final fileId = (prepareJson['files'] as Map<String, dynamic>).keys.single;

      final downloadUri = Uri.http(
        '127.0.0.1:${harness.port}',
        ApiRoute.download.v2,
        {'sessionId': sessionId, 'fileId': fileId},
      );

      final headRes = await _sendRequest(method: 'HEAD', uri: downloadUri);
      expect(headRes.statusCode, HttpStatus.ok);
      expect(headRes.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(headRes.headers.value(HttpHeaders.contentLengthHeader), '${inlineBytes.length}');
      expect(headRes.body, isEmpty);

      final rangeRes = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=10-15'],
      );
      expect(rangeRes.statusCode, HttpStatus.partialContent);
      expect(rangeRes.headers.value(HttpHeaders.contentRangeHeader), 'bytes 10-15/${inlineBytes.length}');
      expect(utf8.decode(rangeRes.body), 'ABCDEF');

      final fullRes = await _sendRequest(method: 'GET', uri: downloadUri);
      expect(fullRes.statusCode, HttpStatus.ok);
      expect(fullRes.body, inlineBytes);
    });

    test('increments downloadCounts and streams multi-file ZIP archive via download-zip', () async {
      final harness = await _RangeTestHarness.start();
      addTearDown(harness.dispose);

      final diskPayload = List<int>.generate(4096, (i) => (i * 11) & 0xFF);
      final diskFile = File('${harness.tempDir.path}${Platform.pathSeparator}doc.bin');
      await diskFile.writeAsBytes(diskPayload);
      final inlineBytes = utf8.encode('readme-inline');

      await harness.sendController.initializeWebSend(
        files: [
          CrossFile(
            name: 'folder/doc.bin',
            fileType: FileType.other,
            size: diskPayload.length,
            thumbnail: null,
            asset: null,
            path: diskFile.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
          CrossFile(
            name: 'note.txt',
            fileType: FileType.text,
            size: inlineBytes.length,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: inlineBytes,
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        quickShare: false,
      );

      final prepareUri = Uri.http('127.0.0.1:${harness.port}', ApiRoute.prepareDownload.v2);
      final prepareRes = await _sendRequest(method: 'POST', uri: prepareUri);
      final prepareJson = jsonDecode(utf8.decode(prepareRes.body)) as Map<String, dynamic>;
      final sessionId = prepareJson['sessionId'] as String;
      final fileIds = (prepareJson['files'] as Map<String, dynamic>).keys.toList();

      // Single download increments downloadCounts for that file
      final singleRes = await _sendRequest(
        method: 'GET',
        uri: Uri.http(
          '127.0.0.1:${harness.port}',
          ApiRoute.download.v2,
          {'sessionId': sessionId, 'fileId': fileIds.first},
        ),
      );
      expect(singleRes.statusCode, HttpStatus.ok);
      expect(harness.serverState!.webSendState!.downloadCounts[fileIds.first], 1);

      // ZIP download packages all shared files and increments all counts
      final zipRes = await _sendRequest(
        method: 'GET',
        uri: Uri.http(
          '127.0.0.1:${harness.port}',
          webShareDownloadZipRoute,
          {'sessionId': sessionId},
        ),
      );
      expect(zipRes.statusCode, HttpStatus.ok);
      expect(zipRes.headers.value('content-type'), 'application/zip');

      final decoded = ZipDecoder().decodeBytes(zipRes.body);
      final entries = {for (final f in decoded.files) f.name: f};
      expect(entries['folder/doc.bin']!.content, diskPayload);
      expect(entries['note.txt']!.content, inlineBytes);
      expect(harness.serverState!.webSendState!.downloadCounts[fileIds.first], 2);
      expect(harness.serverState!.webSendState!.downloadCounts[fileIds.last], 1);
    });

    test('emits weak ETag, falls back to 200 on mismatched If-Range, and deduplicates repeated bytes=0-X probes', () async {
      final harness = await _RangeTestHarness.start();
      addTearDown(harness.dispose);

      final payload = List<int>.generate(2048, (i) => (i * 13 + 3) & 0xFF);
      final file = File('${harness.tempDir.path}${Platform.pathSeparator}video.mp4');
      await file.writeAsBytes(payload);

      await harness.sendController.initializeWebSend(
        files: [
          CrossFile(
            name: 'video.mp4',
            fileType: FileType.video,
            size: payload.length,
            thumbnail: null,
            asset: null,
            path: file.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
        ],
        quickShare: false,
      );

      final prepareRes = await _sendRequest(
        method: 'POST',
        uri: Uri.http('127.0.0.1:${harness.port}', ApiRoute.prepareDownload.v2),
      );
      final prepareJson = jsonDecode(utf8.decode(prepareRes.body)) as Map<String, dynamic>;
      final sessionId = prepareJson['sessionId'] as String;
      final fileId = (prepareJson['files'] as Map<String, dynamic>).keys.single;
      final downloadUri = Uri.http(
        '127.0.0.1:${harness.port}',
        ApiRoute.download.v2,
        {'sessionId': sessionId, 'fileId': fileId},
      );

      // Two consecutive start=0 range probes count only once
      final probe1 = await _sendRequest(method: 'GET', uri: downloadUri, rangeHeaders: ['bytes=0-127']);
      expect(probe1.statusCode, HttpStatus.partialContent);
      final etag = probe1.headers.value(HttpHeaders.etagHeader);
      expect(etag, startsWith('W/"'));
      final probe2 = await _sendRequest(method: 'GET', uri: downloadUri, rangeHeaders: ['bytes=0-255']);
      expect(probe2.statusCode, HttpStatus.partialContent);
      expect(harness.serverState!.webSendState!.downloadCounts[fileId], 1);

      // Mismatched If-Range ignores Range and returns full 200 OK
      final mismatchRes = await _sendRequest(
        method: 'GET',
        uri: downloadUri,
        rangeHeaders: ['bytes=0-63'],
        ifRange: 'W/"stale-etag"',
      );
      expect(mismatchRes.statusCode, HttpStatus.ok);
      expect(mismatchRes.body, payload);
      expect(harness.serverState!.webSendState!.downloadCounts[fileId], 2);
    });

    test('auto-cleans expired quick share when idle and defers cleanup while a session is active', () async {
      final harness = await _RangeTestHarness.start();
      addTearDown(harness.dispose);

      final sampleFile = CrossFile(
        name: 'quick.txt',
        fileType: FileType.text,
        size: 5,
        thumbnail: null,
        asset: null,
        path: null,
        bytes: utf8.encode('hello'),
        lastModified: null,
        lastAccessed: null,
      );

      // Idle quick share clears itself right after expiry.
      await harness.sendController.initializeWebSend(
        files: [sampleFile],
        quickShare: true,
        expiry: const Duration(milliseconds: 60),
      );
      expect(harness.serverState!.webSendState, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(harness.serverState!.webSendState, isNull);

      // Quick share with an accepted download session defers cleanup past expiry.
      await harness.sendController.initializeWebSend(
        files: [sampleFile],
        quickShare: true,
        expiry: const Duration(milliseconds: 60),
      );
      final token = harness.serverState!.webSendState!.shareToken!;
      final prep = await _sendRequest(
        method: 'POST',
        uri: Uri.http('127.0.0.1:${harness.port}', ApiRoute.prepareDownload.v2, {'token': token}),
      );
      expect(prep.statusCode, HttpStatus.ok);
      expect(harness.serverState!.webSendState!.sessions, isNotEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 160));
      expect(harness.serverState!.webSendState, isNotNull, reason: 'Active download session must defer expiry cleanup');

      await harness.sendController.clearWebSend();
      expect(harness.serverState!.webSendState, isNull);
    });
  });
}
