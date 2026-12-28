import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/file_type.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/util/web_receive_client.dart';
import 'package:path/path.dart' as p;

void main() {
  test('prepareUpload returns canceled immediately when abort callback is invoked', () async {
    final requestReceived = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final serverSub = server.listen((request) async {
      await request.drain<void>();
      if (!requestReceived.isCompleted) {
        requestReceived.complete();
      }
      // Intentionally hold response open to simulate waiting for receiver confirmation.
    });
    addTearDown(() async {
      await serverSub.cancel();
      await server.close(force: true);
    });

    final client = WebReceiveClient();
    void Function()? abortPrepare;
    final prepareFuture = client.prepareUpload(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      token: 'tok',
      senderName: 'Tester',
      messageText: 'hello',
      onAbortReady: (abort) => abortPrepare = abort,
    );

    await requestReceived.future;
    expect(abortPrepare, isNotNull);
    abortPrepare!();

    final result = await prepareFuture.timeout(const Duration(seconds: 3));
    expect(result.statusCode, 0);
    expect(result.reason, 'canceled');
  });

  test('uploadFileChunked queries /upload-status, handles 409 resync, pauses cleanly, and finishes with sha256', () async {
    final tempDir = await Directory.systemTemp.createTemp('web_recv_chunked_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final payload = Uint8List.fromList(List.generate(250000, (i) => (i * 19 + 5) & 0xFF));
    final expectedSha = sha256.convert(payload).toString();
    final diskFile = File(p.join(tempDir.path, 'large_demo.bin'));
    await diskFile.writeAsBytes(payload, flush: true);

    final receivedBuffer = BytesBuilder(copy: true);
    var forceFirstChunk409 = true;
    String? finishedSha256;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final serverSub = server.listen((request) async {
      final path = request.uri.path;
      if (path == webReceiveUploadStatusRoute) {
        await request.drain<void>();
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'receivedBytes': receivedBuffer.length}));
        await request.response.close();
        return;
      }
      if (path == webReceiveUploadChunkRoute) {
        final offset = int.parse(request.uri.queryParameters['offset'] ?? '0');
        final chunkBytes = await request.fold<List<int>>(<int>[], (acc, b) => acc..addAll(b));
        if (forceFirstChunk409) {
          forceFirstChunk409 = false;
          request.response
            ..statusCode = 409
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'receivedBytes': receivedBuffer.length, 'message': 'resync'}));
          await request.response.close();
          return;
        }
        if (offset != receivedBuffer.length) {
          request.response
            ..statusCode = 409
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'receivedBytes': receivedBuffer.length}));
          await request.response.close();
          return;
        }
        receivedBuffer.add(chunkBytes);
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'receivedBytes': receivedBuffer.length}));
        await request.response.close();
        return;
      }
      if (path == webReceiveUploadFinishRoute) {
        final body = await utf8.decoder.bind(request).join();
        final json = jsonDecode(body) as Map<String, dynamic>;
        finishedSha256 = json['sha256'] as String?;
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ok', 'sha256': finishedSha256}));
        await request.response.close();
        return;
      }
      request.response.statusCode = 404;
      await request.response.close();
    });
    addTearDown(() async {
      await serverSub.cancel();
      await server.close(force: true);
    });

    final client = WebReceiveClient();
    final crossFile = CrossFile(
      name: 'large_demo.bin',
      fileType: FileType.other,
      size: payload.length,
      thumbnail: null,
      asset: null,
      path: diskFile.path,
      bytes: null,
      lastModified: null,
      lastAccessed: null,
    );

    // 1) Pause after first chunk (chunkSize = 100 KB)
    var pauseNow = false;
    final pausedFinished = await client.uploadFileChunked(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      token: 'tok',
      sessionId: 's1',
      fileId: 'f1',
      fileToken: 'ft1',
      file: crossFile,
      chunkSize: 100000,
      isPaused: () => pauseNow,
      onProgress: (sent) {
        if (!forceFirstChunk409 && receivedBuffer.length >= 100000 && sent >= 100000) {
          pauseNow = true;
        }
      },
    );
    expect(pausedFinished, isFalse);
    expect(receivedBuffer.length, 100000);

    // 2) Resume from 100000 via /upload-status and finish
    final completed = await client.uploadFileChunked(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      token: 'tok',
      sessionId: 's1',
      fileId: 'f1',
      fileToken: 'ft1',
      file: crossFile,
      chunkSize: 100000,
    );
    expect(completed, isTrue);
    expect(receivedBuffer.takeBytes(), payload);
    expect(finishedSha256, expectedSha);
  });
}
