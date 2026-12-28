import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:path/path.dart' as p;

void main() {
  group('ChunkedUploadStore', () {
    late Directory tempDir;
    late ChunkedUploadStore store;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('chunked_upload_store_test_');
      store = ChunkedUploadStore();
    });

    tearDown(() async {
      await store.cleanupAll();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('supports resumable chunk appends, queries receivedBytes, and atomically finalizes with SHA-256', () async {
      final fullPayload = Uint8List.fromList(
        List<int>.generate(250 * 1024 + 13, (i) => (i * 13 + 5) & 0xFF),
      );
      final expectedHash = sha256.convert(fullPayload).toString();

      final session = await store.initUpload(
        uploadId: 'u1',
        destinationDirectory: tempDir.path,
        fileName: 'video.mp4',
        expectedSize: fullPayload.length,
      );
      expect(session.receivedBytes, 0);
      expect(File(session.partPath).existsSync(), isTrue);

      // Chunk 1 & 2
      final r1 = await store.appendChunk(
        uploadId: 'u1',
        offset: 0,
        bytes: Uint8List.sublistView(fullPayload, 0, 100000),
      );
      expect(r1, 100000);

      final r2 = await store.appendChunk(
        uploadId: 'u1',
        offset: 100000,
        bytes: Uint8List.sublistView(fullPayload, 100000, 180000),
      );
      expect(r2, 180000);

      // Query status after simulated disconnect
      expect(store.getStatus('u1')?.receivedBytes, 180000);

      // Resume final chunk
      final r3 = await store.appendChunk(
        uploadId: 'u1',
        offset: 180000,
        bytes: Uint8List.sublistView(fullPayload, 180000),
      );
      expect(r3, fullPayload.length);

      final result = await store.finalize(
        uploadId: 'u1',
        expectedSha256: expectedHash,
        createdDirectories: {},
      );

      expect(result.sha256, expectedHash);
      expect(result.size, fullPayload.length);
      expect(File(session.partPath).existsSync(), isFalse);
      expect(await File(result.finalPath).readAsBytes(), fullPayload);
    });

    test('rejects mismatched offset with ChunkedUploadOffsetException and rejects overflow', () async {
      await store.initUpload(
        uploadId: 'u2',
        destinationDirectory: tempDir.path,
        fileName: 'data.bin',
        expectedSize: 10,
      );
      await store.appendChunk(uploadId: 'u2', offset: 0, bytes: Uint8List.fromList([1, 2, 3, 4]));

      await expectLater(
        store.appendChunk(uploadId: 'u2', offset: 2, bytes: Uint8List.fromList([5, 6])),
        throwsA(isA<ChunkedUploadOffsetException>().having((e) => e.expectedOffset, 'expectedOffset', 4)),
      );

      await expectLater(
        store.appendChunk(uploadId: 'u2', offset: 4, bytes: Uint8List.fromList([5, 6, 7, 8, 9, 10, 11])),
        throwsA(isA<ChunkedUploadSizeException>()),
      );
    });

    test('deletes .part and throws on SHA-256 mismatch at finalize', () async {
      final payload = Uint8List.fromList(utf8.encode('hello integrity'));
      final session = await store.initUpload(
        uploadId: 'u3',
        destinationDirectory: tempDir.path,
        fileName: 'bad.txt',
        expectedSize: payload.length,
      );
      await store.appendChunk(uploadId: 'u3', offset: 0, bytes: payload);

      await expectLater(
        store.finalize(
          uploadId: 'u3',
          expectedSha256: '0000000000000000000000000000000000000000000000000000000000000000',
          createdDirectories: {},
        ),
        throwsA(isA<ChunkedUploadIntegrityException>()),
      );

      expect(File(session.partPath).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'bad.txt')).existsSync(), isFalse);
    });

    test('supports out-of-order range writes, interval merging, gap rejection, and SHA-256 recompute on finalize', () async {
      final fullPayload = Uint8List.fromList(
        List<int>.generate(900 * 1024 + 77, (i) => (i * 29 + 11) & 0xFF),
      );
      final expectedHash = sha256.convert(fullPayload).toString();
      final committedDeltas = <int>[];

      final session = await store.initUpload(
        uploadId: 'ooo_1',
        destinationDirectory: tempDir.path,
        fileName: 'albums/2026/concert.bin',
        expectedSize: fullPayload.length,
      );
      expect(session.receivedRanges, isEmpty);
      expect(session.totalReceivedBytes, 0);

      // Write chunk 2 (last) first, then chunk 0, leaving a gap at chunk 1.
      const c1Start = 300 * 1024;
      const c2Start = 600 * 1024;
      final t2 = await store.appendChunk(
        uploadId: 'ooo_1',
        offset: c2Start,
        bytes: Uint8List.sublistView(fullPayload, c2Start),
        allowOutOfOrder: true,
        onBytesCommitted: committedDeltas.add,
      );
      expect(t2, fullPayload.length - c2Start);
      var snap = store.getStatus('ooo_1')!;
      expect(snap.receivedBytes, 0); // contiguous prefix still 0
      expect(snap.totalReceivedBytes, fullPayload.length - c2Start);
      expect(snap.receivedRanges, [(start: c2Start, end: fullPayload.length)]);

      final t0 = await store.appendChunk(
        uploadId: 'ooo_1',
        offset: 0,
        bytes: Uint8List.sublistView(fullPayload, 0, c1Start),
        allowOutOfOrder: true,
        onBytesCommitted: committedDeltas.add,
      );
      expect(t0, c1Start + (fullPayload.length - c2Start));
      snap = store.getStatus('ooo_1')!;
      expect(snap.receivedBytes, c1Start);
      expect(snap.receivedRanges, [
        (start: 0, end: c1Start),
        (start: c2Start, end: fullPayload.length),
      ]);

      // Overlapping re-send of part of chunk 0 must NOT double-count committed bytes.
      await store.appendChunk(
        uploadId: 'ooo_1',
        offset: 1024,
        bytes: Uint8List.sublistView(fullPayload, 1024, 2048),
        allowOutOfOrder: true,
        onBytesCommitted: committedDeltas.add,
      );
      expect(committedDeltas.fold<int>(0, (a, b) => a + b), c1Start + (fullPayload.length - c2Start));

      // Fill the middle gap concurrently using appendChunkStream(allowOutOfOrder: true)
      final tFinal = await store.appendChunkStream(
        uploadId: 'ooo_1',
        offset: c1Start,
        stream: Stream.fromIterable([
          Uint8List.sublistView(fullPayload, c1Start, c1Start + 150 * 1024),
          Uint8List.sublistView(fullPayload, c1Start + 150 * 1024, c2Start),
        ]),
        maxChunkBytes: 512 * 1024,
        allowOutOfOrder: true,
        onBytesCommitted: committedDeltas.add,
      );
      expect(tFinal, fullPayload.length);
      expect(committedDeltas.fold<int>(0, (a, b) => a + b), fullPayload.length);

      snap = store.getStatus('ooo_1')!;
      expect(snap.receivedBytes, fullPayload.length);
      expect(snap.totalReceivedBytes, fullPayload.length);
      expect(snap.receivedRanges, [(start: 0, end: fullPayload.length)]);

      final result = await store.finalize(
        uploadId: 'ooo_1',
        expectedSha256: expectedHash,
        createdDirectories: {},
      );
      expect(result.sha256, expectedHash);
      expect(result.finalPath, p.join(tempDir.path, 'albums', '2026', 'concert.bin'));
      expect(await File(result.finalPath).readAsBytes(), fullPayload);
    });

    test('concurrent 3-way appendChunkStream writes serialize safely onto single staging handle', () async {
      final fullPayload = Uint8List.fromList(
        List<int>.generate(1536 * 1024 + 99, (i) => (i * 17 + 3) & 0xFF),
      );
      final expectedHash = sha256.convert(fullPayload).toString();
      const chunkLen = 512 * 1024;
      var committedSum = 0;

      await store.initUpload(
        uploadId: 'ooo_parallel_3',
        destinationDirectory: tempDir.path,
        fileName: 'parallel.bin',
        expectedSize: fullPayload.length,
      );

      final offsets = [2 * chunkLen, 0, chunkLen, 3 * chunkLen];
      await Future.wait(offsets.map((off) {
        final end = (off + chunkLen) > fullPayload.length ? fullPayload.length : (off + chunkLen);
        final slice = Uint8List.sublistView(fullPayload, off, end);
        final mid = slice.length ~/ 2;
        return store.appendChunkStream(
          uploadId: 'ooo_parallel_3',
          offset: off,
          stream: Stream.fromIterable([
            Uint8List.sublistView(slice, 0, mid),
            Uint8List.sublistView(slice, mid),
          ]),
          maxChunkBytes: chunkLen,
          allowOutOfOrder: true,
          onBytesCommitted: (n) => committedSum += n,
        );
      }));

      expect(committedSum, fullPayload.length);
      final snap = store.getStatus('ooo_parallel_3')!;
      expect(snap.receivedBytes, fullPayload.length);
      expect(snap.receivedRanges, [(start: 0, end: fullPayload.length)]);

      final finalized = await store.finalize(
        uploadId: 'ooo_parallel_3',
        expectedSha256: expectedHash,
        createdDirectories: {},
      );
      expect(finalized.sha256, expectedHash);
      expect(await File(finalized.finalPath).readAsBytes(), fullPayload);
    });

    test('abort and cleanupAll remove partial files cleanly', () async {
      final s1 = await store.initUpload(
        uploadId: 'ua',
        destinationDirectory: tempDir.path,
        fileName: 'a.bin',
        expectedSize: 100,
      );
      final s2 = await store.initUpload(
        uploadId: 'ub',
        destinationDirectory: tempDir.path,
        fileName: 'b.bin',
        expectedSize: 100,
      );
      await store.appendChunk(uploadId: 'ua', offset: 0, bytes: Uint8List(10));
      await store.appendChunk(uploadId: 'ub', offset: 0, bytes: Uint8List(20));

      await store.abort('ua');
      expect(File(s1.partPath).existsSync(), isFalse);
      expect(File(s2.partPath).existsSync(), isTrue);

      await store.cleanupAll();
      expect(File(s2.partPath).existsSync(), isFalse);
    });

    test('concurrent finalizes with identical filename never overwrite each other (TOCTOU reservation)', () async {
      const count = 6;
      final futures = List.generate(count, (idx) async {
        final uploadId = 'concurrent_$idx';
        final payload = Uint8List.fromList(List.filled(64, idx + 1));
        await store.initUpload(
          uploadId: uploadId,
          destinationDirectory: tempDir.path,
          fileName: 'same_name.bin',
          expectedSize: payload.length,
        );
        await store.appendChunk(uploadId: uploadId, offset: 0, bytes: payload);
        return store.finalize(uploadId: uploadId, createdDirectories: {});
      });

      final results = await Future.wait(futures);
      final paths = results.map((r) => r.finalPath).toSet();
      expect(paths, hasLength(count));
      for (var i = 0; i < count; i++) {
        expect(await File(results[i].finalPath).readAsBytes(), List.filled(64, i + 1));
      }
    });

    test('repeated high-concurrency identical filename finalizes never collide (TOCTOU stress)', () async {
      const rounds = 5;
      const count = 16;
      for (var round = 0; round < rounds; round++) {
        final roundDir = await Directory.systemTemp.createTemp('chunked_toctou_stress_${round}_');
        addTearDown(() async {
          if (await roundDir.exists()) {
            await roundDir.delete(recursive: true);
          }
        });
        final futures = List.generate(count, (idx) async {
          final uploadId = 'stress_${round}_$idx';
          final payload = Uint8List.fromList([round, idx, ...List.filled(62, (round * 31 + idx) & 0xFF)]);
          await store.initUpload(
            uploadId: uploadId,
            destinationDirectory: roundDir.path,
            fileName: 'same_name.bin',
            expectedSize: payload.length,
          );
          await store.appendChunk(uploadId: uploadId, offset: 0, bytes: payload);
          return store.finalize(uploadId: uploadId, createdDirectories: {});
        });
        final results = await Future.wait(futures);
        final paths = results.map((r) => r.finalPath).toSet();
        expect(paths, hasLength(count));
        for (var i = 0; i < count; i++) {
          final expected = [round, i, ...List.filled(62, (round * 31 + i) & 0xFF)];
          expect(await File(results[i].finalPath).readAsBytes(), expected);
        }
      }
    });

    test('coalesces concurrent initUpload calls, cleans up stale .part files, and stages content:// in cache dir', () async {
      // 1. Concurrent initUpload on same uploadId coalesces onto the same staging file
      final initFutures = List.generate(
        5,
        (_) => store.initUpload(
          uploadId: 'dup_init_id',
          destinationDirectory: tempDir.path,
          fileName: 'dup.bin',
          expectedSize: 16,
        ),
      );
      final snaps = await Future.wait(initFutures);
      final uniquePaths = snaps.map((s) => s.partPath).toSet();
      expect(uniquePaths, hasLength(1));

      await store.appendChunk(
        uploadId: 'dup_init_id',
        offset: 0,
        bytes: Uint8List.fromList(List.filled(8, 0x7A)),
      );
      // Re-invoking initUpload after chunk 0 must NOT truncate the existing 8 bytes
      final reInit = await store.initUpload(
        uploadId: 'dup_init_id',
        destinationDirectory: tempDir.path,
        fileName: 'dup.bin',
        expectedSize: 16,
      );
      expect(reInit.receivedBytes, 8);
      expect(await File(reInit.partPath).length(), 8);

      // 2. cleanupStale removes expired idle entries and deletes .part file
      final removedCount = await store.cleanupStale(
        const Duration(minutes: 30),
        DateTime.now().add(const Duration(minutes: 31)),
      );
      expect(removedCount, 1);
      expect(File(reInit.partPath).existsSync(), isFalse);

      // 3. content:// destination stages in cache directory rather than opening content:// directly
      final cacheDir = await Directory.systemTemp.createTemp('chunked_cache_dir_');
      addTearDown(() async {
        if (await cacheDir.exists()) {
          await cacheDir.delete(recursive: true);
        }
      });
      final safStore = ChunkedUploadStore(cacheDirectoryProvider: () async => cacheDir.path);
      addTearDown(safStore.cleanupAll);

      final safSnap = await safStore.initUpload(
        uploadId: 'saf_upload_1',
        destinationDirectory: 'content://com.android.externalstorage.documents/tree/primary%3ADownload',
        fileName: 'photo.jpg',
        expectedSize: 100,
        saveToGallery: false,
      );
      expect(safSnap.partPath.startsWith(cacheDir.path), isTrue);
      expect(File(safSnap.partPath).existsSync(), isTrue);
    });

    test('abort racing with initUpload prevents late .part resurrection', () async {
      final initFuture = store
          .initUpload(
            uploadId: 'race_abort_init',
            destinationDirectory: tempDir.path,
            fileName: 'race.bin',
            expectedSize: 128,
          )
          .then<Object?>((snap) => snap)
          .catchError((Object err) => err);
      await store.abort('race_abort_init');
      final outcome = await initFuture;
      if (outcome is ChunkedUploadSessionSnapshot) {
        expect(store.getStatus('race_abort_init'), isNull);
      } else {
        expect(outcome, isA<ChunkedUploadNotFoundException>());
      }
      expect(store.getStatus('race_abort_init'), isNull);
      final leftover = await tempDir.list().where((e) => e.path.endsWith('.pulsedrop.part')).toList();
      expect(leftover, isEmpty);
    });

    test('appendChunkStream truncates on overflow and recomputes valid SHA-256 on retry', () async {
      final first = Uint8List.fromList(List<int>.generate(1024, (i) => i & 0xFF));
      final second = Uint8List.fromList(List<int>.generate(2048, (i) => (i * 7 + 3) & 0xFF));
      final full = Uint8List.fromList([...first, ...second]);
      final expectedHash = sha256.convert(full).toString();

      final snap = await store.initUpload(
        uploadId: 'stream_rollback',
        destinationDirectory: tempDir.path,
        fileName: 'stream.bin',
        expectedSize: full.length,
      );

      final r1 = await store.appendChunkStream(
        uploadId: 'stream_rollback',
        offset: 0,
        stream: Stream.fromIterable([first.sublist(0, 400), first.sublist(400)]),
        maxChunkBytes: 4096,
      );
      expect(r1, first.length);

      // Exceed maxChunkBytes mid-stream -> must truncate back to first.length
      await expectLater(
        store.appendChunkStream(
          uploadId: 'stream_rollback',
          offset: first.length,
          stream: Stream.fromIterable([Uint8List(900), Uint8List(900)]),
          maxChunkBytes: 1500,
        ),
        throwsA(isA<ChunkedUploadChunkTooLargeException>()),
      );
      expect(store.getStatus('stream_rollback')?.receivedBytes, first.length);
      expect(await File(snap.partPath).length(), first.length);

      // Retry valid second chunk and verify finalize recomputes correct SHA-256 from disk
      final r2 = await store.appendChunkStream(
        uploadId: 'stream_rollback',
        offset: first.length,
        stream: Stream.fromIterable([second.sublist(0, 1000), second.sublist(1000)]),
        maxChunkBytes: 4096,
      );
      expect(r2, full.length);

      final finalized = await store.finalize(
        uploadId: 'stream_rollback',
        expectedSha256: expectedHash,
        createdDirectories: {},
      );
      expect(finalized.sha256, expectedHash);
      expect(await File(finalized.finalPath).readAsBytes(), full);
    });

    test('truncates ultra-long unicode filenames safely to avoid ENAMETOOLONG on staging part files', () async {
      final longName = '${'超长文件名测试_' * 25}archive.tar.gz';
      final safeBase = ChunkedUploadStore.sanitizePartBaseName(longName);
      expect(utf8.encode(safeBase).length, lessThanOrEqualTo(120));
      expect(safeBase, endsWith('.gz'));

      final payload = Uint8List.fromList(utf8.encode('unicode long filename ok'));
      final snap = await store.initUpload(
        uploadId: 'long_unicode_id',
        destinationDirectory: tempDir.path,
        fileName: longName,
        expectedSize: payload.length,
      );
      expect(utf8.encode(p.basename(snap.partPath)).length, lessThan(200));
      await store.appendChunk(uploadId: 'long_unicode_id', offset: 0, bytes: payload);
      await store.abort('long_unicode_id');
      expect(File(snap.partPath).existsSync(), isFalse);
    });
  });
}
