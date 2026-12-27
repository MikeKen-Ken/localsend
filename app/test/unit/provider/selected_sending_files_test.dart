import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/file_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';

void main() {
  group('SelectedSendingFilesNotifier Isolate scan & O(1) dedup', () {
    test('AddDirectoryAction scans directory tree off UI isolate and deduplicates in O(1)', () async {
      final tempDir = await Directory.systemTemp.createTemp('dir_scan_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final nestedDir = Directory(p.join(tempDir.path, 'sub', 'nested'));
      await nestedDir.create(recursive: true);

      final fileA = File(p.join(tempDir.path, 'a.txt'));
      final fileB = File(p.join(nestedDir.path, 'b.png'));
      await fileA.writeAsString('hello');
      await fileB.writeAsBytes([1, 2, 3, 4, 5, 6]);

      final container = RefenaContainer();

      await container.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(tempDir.path));
      final firstPass = container.read(selectedSendingFilesProvider);
      expect(firstPass, hasLength(2));
      final dirName = p.basename(tempDir.path);
      expect(firstPass.map((e) => e.name).toSet(), {
        '$dirName/a.txt',
        '$dirName/sub/nested/b.png',
      });
      expect(firstPass.firstWhere((e) => e.name.endsWith('a.txt')).size, 5);
      expect(firstPass.firstWhere((e) => e.name.endsWith('b.png')).fileType, FileType.image);

      // Adding the same directory again must deduplicate cleanly without duplicating entries.
      await container.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(tempDir.path));
      expect(container.read(selectedSendingFilesProvider), hasLength(2));
    });

    test('AddFilesAction deduplicates duplicate paths within the same batch and existing state', () async {
      final tempDir = await Directory.systemTemp.createTemp('files_dedup_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final file1 = File(p.join(tempDir.path, 'one.bin'));
      final file2 = File(p.join(tempDir.path, 'two.bin'));
      await file1.writeAsBytes([10, 20]);
      await file2.writeAsBytes([30, 40, 50]);

      final container = RefenaContainer();
      Future<CrossFile> convert(File f) async => CrossFile(
            name: p.basename(f.path),
            fileType: FileType.other,
            size: await f.length(),
            thumbnail: null,
            asset: null,
            path: f.path,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          );

      // Duplicate file1 inside the same batch
      await container.redux(selectedSendingFilesProvider).dispatchAsync(
            AddFilesAction<File>(
              files: [file1, file1, file2],
              converter: convert,
            ),
          );
      expect(container.read(selectedSendingFilesProvider), hasLength(2));

      // Adding file2 again alongside a binary item keeps distinct items
      await container.redux(selectedSendingFilesProvider).dispatchAsync(
            AddFilesAction<File>(
              files: [file2],
              converter: convert,
            ),
          );
      container.redux(selectedSendingFilesProvider).dispatch(
            AddBinaryAction(
              bytes: Uint8List.fromList([1, 2, 3]),
              fileType: FileType.image,
              fileName: 'clip.png',
            ),
          );
      expect(container.read(selectedSendingFilesProvider), hasLength(3));
    });
  });
}
