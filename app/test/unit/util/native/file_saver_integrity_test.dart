import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:path/path.dart' as p;

Stream<Uint8List> _chunkedPayloadStream(int markerByte, int chunkCount, int chunkSize) async* {
  for (var i = 0; i < chunkCount; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    final chunk = Uint8List(chunkSize);
    chunk.fillRange(0, chunkSize, (markerByte + i) & 0xFF);
    yield chunk;
  }
}

void main() {
  group('FileSaver storage consistency & concurrency invariants', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('file_saver_integrity_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('concurrent uploads with identical or colliding legalized names must never overwrite each other (TOCTOU)', () async {
      const concurrency = 8;
      const chunkCount = 16;
      const chunkSize = 8192;
      const expectedLength = chunkCount * chunkSize;
      final createdDirs = <String>{};

      final futures = List.generate(concurrency, (index) {
        return saveFile(
          destinationDirectory: tempDir.path,
          fileName: 'nested/dir/shared_report.bin',
          saveToGallery: false,
          isImage: false,
          expectedSize: expectedLength,
          stream: _chunkedPayloadStream(index * 17 + 1, chunkCount, chunkSize),
          onProgress: (_) {},
          createdDirectories: createdDirs,
        );
      });

      final results = await Future.wait(futures);
      final savedPaths = results.map((r) => r.$2).whereType<String>().toSet();

      // Must produce 8 distinct files on disk without path collision
      expect(savedPaths.length, concurrency, reason: 'Concurrent same-name uploads collided onto the same path!');

      for (var index = 0; index < concurrency; index++) {
        final path = results[index].$2!;
        final bytes = await File(path).readAsBytes();
        expect(bytes.length, expectedLength, reason: 'Corrupted length in file $path');
        for (var c = 0; c < chunkCount; c++) {
          final expectedByte = ((index * 17 + 1) + c) & 0xFF;
          expect(
            bytes[c * chunkSize],
            expectedByte,
            reason: 'Interleaved/corrupted bytes detected in concurrent file $path at chunk $c',
          );
        }
      }
    });

    test('aborts and deletes truncated partial file when stream closes before expectedSize', () async {
      const declaredSize = 512 * 1024;
      const actualSent = 128 * 1024;
      final truncatedStream = Stream<Uint8List>.fromIterable([
        Uint8List(64 * 1024)..fillRange(0, 64 * 1024, 0xAA),
        Uint8List(64 * 1024)..fillRange(0, 64 * 1024, 0xBB),
      ]);

      await expectLater(
        () => saveFile(
          destinationDirectory: tempDir.path,
          fileName: 'truncated_video.mp4',
          saveToGallery: false,
          isImage: false,
          expectedSize: declaredSize,
          stream: truncatedStream,
          onProgress: (_) {},
          createdDirectories: {},
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(actualSent, lessThan(declaredSize));
      final leftoverFiles = tempDir.listSync(recursive: true).whereType<File>().toList();
      expect(leftoverFiles, isEmpty, reason: 'Truncated partial file must be cleaned up on failure');
    });

    test('aborts immediately and cleans up when incoming stream exceeds expectedSize (disk exhaustion guard)', () async {
      const declaredSize = 32 * 1024;
      var extraChunksPulled = 0;
      Stream<Uint8List> oversizedStream() async* {
        for (var i = 0; i < 10; i++) {
          extraChunksPulled++;
          yield Uint8List(16 * 1024)..fillRange(0, 16 * 1024, i);
        }
      }

      await expectLater(
        () => saveFile(
          destinationDirectory: tempDir.path,
          fileName: 'oversized_bomb.bin',
          saveToGallery: false,
          isImage: false,
          expectedSize: declaredSize,
          stream: oversizedStream(),
          onProgress: (_) {},
          createdDirectories: {},
        ),
        throwsA(isA<FileSystemException>()),
      );

      // Should stop right at chunk #3 (48 KiB > 32 KiB), never draining all 10 chunks
      expect(extraChunksPulled, lessThanOrEqualTo(3));
      final leftoverFiles = tempDir.listSync(recursive: true).whereType<File>().toList();
      expect(leftoverFiles, isEmpty, reason: 'Oversized partial file must be deleted immediately');
    });

    test('moveFileSafe falls back to streaming copy + delete when rename fails across volumes (EXDEV)', () async {
      final srcFile = File(p.join(tempDir.path, 'cache_source.mkv'));
      final payload = Uint8List.fromList(List.generate(300 * 1024, (i) => (i * 31) & 0xFF));
      await srcFile.writeAsBytes(payload, flush: true);

      final dstFile = File(p.join(tempDir.path, 'final_dest.mkv'));
      await moveFileSafe(
        srcFile.path,
        dstFile.path,
        renameOverride: (source, target) async {
          throw FileSystemException(
            'Cannot rename file across different drives (simulated EXDEV)',
            source.path,
            const OSError('Cross-device link', 18),
          );
        },
      );

      expect(await srcFile.exists(), isFalse, reason: 'Source cache file must be removed after fallback copy');
      expect(await dstFile.exists(), isTrue, reason: 'Destination file must exist after cross-volume fallback');
      expect(await dstFile.readAsBytes(), payload, reason: 'Destination bytes must match source 100%');
    });

    test('saves 0-byte empty file cleanly with expectedSize == 0 and preserves existing file if moveFileSafe fails', () async {
      final (_, emptySavedPath) = await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'empty_marker.txt',
        saveToGallery: false,
        isImage: false,
        expectedSize: 0,
        stream: const Stream<Uint8List>.empty(),
        onProgress: (_) {},
        createdDirectories: {},
      );
      expect(emptySavedPath, isNotNull);
      expect(await File(emptySavedPath!).length(), 0);

      // Verify moveFileSafe does not clobber an existing target file if source read fails
      final existingTarget = File(p.join(tempDir.path, 'precious_existing.bin'));
      await existingTarget.writeAsBytes([1, 2, 3, 4], flush: true);
      await expectLater(
        () => moveFileSafe(
          p.join(tempDir.path, 'non_existent_source.bin'),
          existingTarget.path,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await existingTarget.exists(), isTrue);
      expect(await existingTarget.readAsBytes(), [1, 2, 3, 4]);
    });

    test('rejects path traversal attempts cleanly', () async {
      await expectLater(
        () => digestFilePathAndPrepareDirectory(
          parentDirectory: tempDir.path,
          fileName: '../../outside_evil.bin',
          createdDirectories: {},
        ),
        throwsA(anything),
      );
    });

    test('computes side-channel SHA-256, verifies expectedSha256 match, and deletes mismatched file', () async {
      final largePayload = Uint8List.fromList(List<int>.generate(400 * 1024 + 7, (i) => (i * 29 + 11) & 0xFF));
      final expectedHash = sha256.convert(largePayload).toString();

      String? reportedHash;
      final (_, okPath) = await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'verified.bin',
        saveToGallery: false,
        isImage: false,
        expectedSize: largePayload.length,
        expectedSha256: expectedHash.toUpperCase(),
        onSha256Computed: (h) => reportedHash = h,
        stream: Stream.fromIterable([
          Uint8List.sublistView(largePayload, 0, 200 * 1024),
          Uint8List.sublistView(largePayload, 200 * 1024),
        ]),
        onProgress: (_) {},
        createdDirectories: {},
      );
      expect(reportedHash, expectedHash);
      expect(File(okPath!).existsSync(), isTrue);

      // Small-file atomic path also computes and verifies SHA-256
      final smallPayload = Uint8List.fromList([10, 20, 30, 40]);
      final smallHash = sha256.convert(smallPayload).toString();
      String? smallReported;
      await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'small_ok.bin',
        saveToGallery: false,
        isImage: false,
        expectedSize: smallPayload.length,
        onSha256Computed: (h) => smallReported = h,
        stream: Stream.value(smallPayload),
        onProgress: (_) {},
        createdDirectories: {},
      );
      expect(smallReported, smallHash);

      // Mismatch deletes partial/target file and throws
      await expectLater(
        () => saveFile(
          destinationDirectory: tempDir.path,
          fileName: 'corrupted.bin',
          saveToGallery: false,
          isImage: false,
          expectedSize: largePayload.length,
          expectedSha256: 'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
          stream: Stream.value(largePayload),
          onProgress: (_) {},
          createdDirectories: {},
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(p.join(tempDir.path, 'corrupted.bin')).existsSync(), isFalse);
    });

    test('deleteDocumentUri invokes org.localsend.localsend_app/localsend MethodChannel cleanly', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('org.localsend.localsend_app/localsend');
      final recorded = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          recorded.add(call);
          return call.method == 'deleteDocumentUri';
        },
      );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
      );

      final deleted = await android_channel.deleteDocumentUri(uri: 'content://example/doc/42');
      expect(deleted, isTrue);
      expect(recorded.single.method, 'deleteDocumentUri');
      expect(recorded.single.arguments, {'uri': 'content://example/doc/42'});
    });

    test('self-heals createdDirectories cache and missing target parent for small, streaming, and moveFileSafe writes', () async {
      final createdDirs = <String>{};
      final subDir = Directory(p.join(tempDir.path, 'ephemeral'));

      // Prime cache with a small file write, then delete directory externally.
      await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'ephemeral/seed.txt',
        saveToGallery: false,
        isImage: false,
        expectedSize: 4,
        stream: Stream.value(Uint8List.fromList([1, 2, 3, 4])),
        onProgress: (_) {},
        createdDirectories: createdDirs,
      );
      await subDir.delete(recursive: true);
      expect(subDir.existsSync(), isFalse);

      // Small-file atomic path recreates missing directory.
      final (_, smallHealedPath) = await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'ephemeral/small_healed.bin',
        saveToGallery: false,
        isImage: false,
        expectedSize: 5,
        stream: Stream.value(Uint8List.fromList([5, 6, 7, 8, 9])),
        onProgress: (_) {},
        createdDirectories: createdDirs,
      );
      expect(File(smallHealedPath!).readAsBytesSync(), [5, 6, 7, 8, 9]);

      // Streaming path (> 256 KiB) also recreates missing directory.
      await subDir.delete(recursive: true);
      final largeBytes = Uint8List(300 * 1024)..fillRange(0, 300 * 1024, 0x42);
      final (_, streamHealedPath) = await saveFile(
        destinationDirectory: tempDir.path,
        fileName: 'ephemeral/stream_healed.bin',
        saveToGallery: false,
        isImage: false,
        expectedSize: largeBytes.length,
        stream: Stream.value(largeBytes),
        onProgress: (_) {},
        createdDirectories: createdDirs,
      );
      expect(File(streamHealedPath!).lengthSync(), largeBytes.length);

      // moveFileSafe recreates missing target parent directory cleanly.
      final src = File(p.join(tempDir.path, 'move_src.bin'));
      await src.writeAsBytes([9, 8, 7]);
      final missingParentTarget = p.join(tempDir.path, 'deleted_dir', 'moved.bin');
      await moveFileSafe(src.path, missingParentTarget);
      expect(File(missingParentTarget).readAsBytesSync(), [9, 8, 7]);
    });
  });
}
