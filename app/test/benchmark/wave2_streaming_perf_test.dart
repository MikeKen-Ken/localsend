import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/streaming_zip_writer.dart';

void main() {
  test('Wave 2 streaming ZIP & 8 MB chunked upload throughput benchmark (32 MiB)', () async {
    final tempDir = await Directory.systemTemp.createTemp('wave2_perf_bench_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    const totalBytes = 32 * 1024 * 1024;
    const chunkBytes = 8 * 1024 * 1024;

    // Prepare 2 x 16 MiB disk files for ZIP benchmark
    final file1 = File('${tempDir.path}${Platform.pathSeparator}part_a.bin');
    final file2 = File('${tempDir.path}${Platform.pathSeparator}part_b.bin');
    final block = Uint8List.fromList(List<int>.generate(chunkBytes, (i) => (i * 13 + 7) & 0xFF));
    await file1.writeAsBytes([...block, ...block], flush: true);
    await file2.writeAsBytes([...block, ...block], flush: true);

    // 1. Streaming ZIP (STORE) benchmark: 32 MiB
    final zipWatch = Stopwatch()..start();
    var zipOutBytes = 0;
    await for (final chunk in streamZipArchive([
      StreamingZipEntry.file(archivePath: 'media/part_a.bin', filePath: file1.path, size: 2 * chunkBytes),
      StreamingZipEntry.file(archivePath: 'media/part_b.bin', filePath: file2.path, size: 2 * chunkBytes),
    ])) {
      zipOutBytes += chunk.length;
    }
    zipWatch.stop();
    final zipMs = zipWatch.elapsedMilliseconds.clamp(1, 1 << 30);
    final zipThroughput = (zipOutBytes / (1024 * 1024)) / (zipMs / 1000.0);
    // ignore: avoid_print
    print('[PERF] Streaming ZIP (32 MiB STORE): ${zipOutBytes}B in ${zipMs}ms => ${zipThroughput.toStringAsFixed(1)} MiB/s');
    expect(zipOutBytes, greaterThan(totalBytes));

    // 2. 8 MB ChunkedUploadStore + SHA-256 + atomic finalize benchmark: 32 MiB
    final store = ChunkedUploadStore();
    final fullPayload = Uint8List(totalBytes);
    for (var i = 0; i < 4; i++) {
      fullPayload.setRange(i * chunkBytes, (i + 1) * chunkBytes, block);
    }
    final expectedSha = sha256.convert(fullPayload).toString();

    final chunkWatch = Stopwatch()..start();
    await store.initUpload(
      uploadId: 'bench-32m',
      destinationDirectory: tempDir.path,
      fileName: '4k_clip.mp4',
      expectedSize: totalBytes,
    );
    for (var offset = 0; offset < totalBytes; offset += chunkBytes) {
      await store.appendChunk(
        uploadId: 'bench-32m',
        offset: offset,
        bytes: Uint8List.sublistView(fullPayload, offset, offset + chunkBytes),
      );
    }
    final finalized = await store.finalize(
      uploadId: 'bench-32m',
      expectedSha256: expectedSha,
      createdDirectories: {},
    );
    chunkWatch.stop();

    final chunkMs = chunkWatch.elapsedMilliseconds.clamp(1, 1 << 30);
    final chunkThroughput = (totalBytes / (1024 * 1024)) / (chunkMs / 1000.0);
    // ignore: avoid_print
    print('[PERF] 8MB Chunked Upload + SHA-256 + Rename (32 MiB): ${chunkMs}ms => ${chunkThroughput.toStringAsFixed(1)} MiB/s');

    expect(finalized.sha256, expectedSha);
    expect(finalized.size, totalBytes);
    expect(
      tempDir.listSync().whereType<File>().any((f) => f.path.endsWith('.pulsedrop.part')),
      isFalse,
    );
  });
}
