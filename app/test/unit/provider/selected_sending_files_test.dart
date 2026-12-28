import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/file_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/send_ignore.dart';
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

    test('SendIgnore filters default/custom patterns and .sendignore rules while AddDirectoryAction captures empty directories', () async {
      final tempDir = await Directory.systemTemp.createTemp('ignore_empty_dir_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      // Default ignored artifacts
      await Directory(p.join(tempDir.path, 'node_modules', 'pkg')).create(recursive: true);
      await File(p.join(tempDir.path, 'node_modules', 'pkg', 'index.js')).writeAsString('ignored');
      await File(p.join(tempDir.path, '.DS_Store')).writeAsString('junk');
      await File(p.join(tempDir.path, 'Thumbs.db')).writeAsString('junk');

      // Custom .sendignore rule
      await File(p.join(tempDir.path, '.sendignore')).writeAsString('# comment\n*.tmp\n/build/\n');
      await File(p.join(tempDir.path, 'scratch.tmp')).writeAsString('ignored');
      await Directory(p.join(tempDir.path, 'build')).create(recursive: true);
      await File(p.join(tempDir.path, 'build', 'app.exe')).writeAsString('ignored');

      // Valid file + genuinely empty directory + directory whose only file was ignored
      await File(p.join(tempDir.path, 'keep.txt')).writeAsString('hello');
      await Directory(p.join(tempDir.path, 'empty_leaf')).create(recursive: true);
      await Directory(p.join(tempDir.path, 'only_ignored')).create(recursive: true);
      await File(p.join(tempDir.path, 'only_ignored', '.DS_Store')).writeAsString('junk');

      final container = RefenaContainer();
      await container.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(tempDir.path));

      final dirName = p.basename(tempDir.path);
      final files = container.read(selectedSendingFilesProvider);
      expect(files.map((e) => e.name).toList(), ['$dirName/keep.txt']);

      final emptyDirs = container.read(selectedEmptyDirectoriesProvider);
      expect(emptyDirs, containsAll(['$dirName/empty_leaf', '$dirName/only_ignored']));
      expect(emptyDirs.any((d) => d.contains('node_modules') || d.contains('build')), isFalse);

      container.redux(selectedSendingFilesProvider).dispatch(ClearSelectionAction());
      expect(container.read(selectedSendingFilesProvider), isEmpty);
      expect(container.read(selectedEmptyDirectoriesProvider), isEmpty);

      // Direct SendIgnore unit checks
      final ignore = SendIgnore(initialPatterns: kDefaultIgnorePatterns);
      expect(ignore.isIgnoreFile('.sendignore'), isTrue);
      expect(ignore.isIgnored('sub/.DS_Store'), isTrue);
      expect(ignore.isIgnored('frontend/node_modules/a.js'), isTrue);
      expect(ignore.isIgnored('src/main.dart'), isFalse);
      ignore.loadIgnoreContent(parentPath: 'docs', ignoreContents: ['!keep.log', '*.log']);
      ignore.loadIgnoreContent(parentPath: 'docs', ignoreContents: ['*.log', '!important.log']);
      expect(ignore.isIgnored('docs/debug.log'), isTrue);
      expect(ignore.isIgnored('docs/important.log'), isFalse);
    });
  });
}
