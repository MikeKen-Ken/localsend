import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/web_share_client.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:path/path.dart' as p;

void main() {
  group('WebShareClient Range 206 resume & 200 fallback', () {
    test('resumes partial .pulsedrop.part download via HTTP 206 Range + If-Range and verifies SHA-256', () async {
      final destDir = await Directory.systemTemp.createTemp('web_share_range_206_');
      addTearDown(() async {
        if (await destDir.exists()) {
          await destDir.delete(recursive: true);
        }
      });

      final payload = Uint8List.fromList(List.generate(120 * 1024, (i) => (i * 23 + 9) & 0xFF));
      final expectedSha = sha256.convert(payload).toString();
      const etag = 'W/"f1-120k"';
      final observedRanges = <String?>[];
      final observedIfRanges = <String?>[];

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requestIndex = 0;
      final serverSub = server.listen((request) async {
        requestIndex++;
        final range = request.headers.value(HttpHeaders.rangeHeader);
        final ifRange = request.headers.value(HttpHeaders.ifRangeHeader);
        observedRanges.add(range);
        observedIfRanges.add(ifRange);

        if (requestIndex == 1) {
          // Stream first 40 KiB, then pause triggers client abort / partial file preservation.
          request.response
            ..statusCode = HttpStatus.ok
            ..headers.set(HttpHeaders.etagHeader, etag)
            ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
            ..headers.contentLength = payload.length
            ..add(payload.sublist(0, 40 * 1024));
          await request.response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 120));
          try {
            request.response.add(payload.sublist(40 * 1024));
            await request.response.close();
          } catch (_) {}
          return;
        }

        // Second request must send Range: bytes=40960- and If-Range: W/"f1-120k"
        final start = int.parse(range!.replaceFirst('bytes=', '').replaceFirst('-', ''));
        final slice = payload.sublist(start);
        request.response
          ..statusCode = HttpStatus.partialContent
          ..headers.set(HttpHeaders.etagHeader, etag)
          ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${payload.length - 1}/${payload.length}')
          ..headers.contentLength = slice.length
          ..add(slice);
        await request.response.close();
      });
      addTearDown(() async {
        await serverSub.cancel();
        await server.close(force: true);
      });

      final client = WebShareClient();
      final url = WebShareUrl(scheme: 'http', host: '127.0.0.1', port: server.port);

      var pauseNow = false;
      final firstResult = await client.downloadFileResumable(
        url: url,
        sessionId: 'ws-1',
        fileId: 'f1',
        destinationDirectory: destDir.path,
        fileName: 'video.bin',
        isImage: false,
        expectedSize: payload.length,
        expectedSha256: expectedSha,
        createdDirectories: {},
        androidSdkInt: null,
        forceRangeResume: true,
        isPaused: () => pauseNow,
        onProgress: (saved) {
          if (saved >= 40 * 1024) {
            pauseNow = true;
          }
        },
      );

      expect(firstResult.paused, isTrue);
      expect(firstResult.finalPath, isNull);
      final partFiles = destDir.listSync().whereType<File>().where((f) => f.path.endsWith('.pulsedrop.part')).toList();
      expect(partFiles, hasLength(1));
      expect(await partFiles.single.length(), 40 * 1024);

      final secondResult = await client.downloadFileResumable(
        url: url,
        sessionId: 'ws-1',
        fileId: 'f1',
        destinationDirectory: destDir.path,
        fileName: 'video.bin',
        isImage: false,
        expectedSize: payload.length,
        expectedSha256: expectedSha,
        createdDirectories: {},
        androidSdkInt: null,
        forceRangeResume: true,
        onProgress: (_) {},
      );

      expect(secondResult.paused, isFalse);
      expect(secondResult.finalPath, p.join(destDir.path, 'video.bin'));
      expect(await File(secondResult.finalPath!).readAsBytes(), payload);
      expect(observedRanges, [null, 'bytes=40960-']);
      expect(observedIfRanges, [null, etag]);
    });

    test('falls back cleanly to 200 OK full rewrite when server ignores Range', () async {
      final destDir = await Directory.systemTemp.createTemp('web_share_range_200_');
      addTearDown(() async {
        if (await destDir.exists()) {
          await destDir.delete(recursive: true);
        }
      });

      final payload = Uint8List.fromList(utf8.encode('full-payload-after-200-fallback'));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final serverSub = server.listen((request) async {
        // Always reply with 200 OK ignoring Range header
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentLength = payload.length
          ..add(payload);
        await request.response.close();
      });
      addTearDown(() async {
        await serverSub.cancel();
        await server.close(force: true);
      });

      // Seed a stale .pulsedrop.part file matching the deterministic naming
      final client = WebShareClient();
      final url = WebShareUrl(scheme: 'http', host: '127.0.0.1', port: server.port);
      final result = await client.downloadFileResumable(
        url: url,
        sessionId: 'ws-2',
        fileId: 'f2',
        destinationDirectory: destDir.path,
        fileName: 'fallback.txt',
        isImage: false,
        expectedSize: payload.length,
        expectedSha256: sha256.convert(payload).toString(),
        createdDirectories: {},
        androidSdkInt: null,
        forceRangeResume: true,
        onProgress: (_) {},
      );

      expect(result.paused, isFalse);
      expect(await File(result.finalPath!).readAsBytes(), payload);
    });
  });
}
