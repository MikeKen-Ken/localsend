import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/streaming_zip_writer.dart';

Future<Uint8List> _collectBytes(Stream<Uint8List> stream) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

void main() {
  group('streamZipArchive', () {
    test('packages inline bytes, disk files, nested Chinese paths, empty files, and duplicates decodably', () async {
      final tempDir = await Directory.systemTemp.createTemp('streaming_zip_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final largeSize = 2 * 1024 * 1024 + 54321;
      final largeBytes = Uint8List.fromList(
        List<int>.generate(largeSize, (i) => (i * 17 + 3) & 0xFF),
      );
      final diskFile = File('${tempDir.path}${Platform.pathSeparator}video_demo.bin');
      await diskFile.writeAsBytes(largeBytes);

      final entries = [
        StreamingZipEntry.bytes(
          archivePath: r'\资料\中文说明.txt',
          bytes: Uint8List.fromList(utf8.encode('你好 PulseDrop 🚀')),
        ),
        StreamingZipEntry.bytes(
          archivePath: '../escape/empty.txt',
          bytes: Uint8List(0),
        ),
        StreamingZipEntry.bytes(
          archivePath: 'dup.txt',
          bytes: Uint8List.fromList(utf8.encode('first')),
        ),
        StreamingZipEntry.bytes(
          archivePath: 'dup.txt',
          bytes: Uint8List.fromList(utf8.encode('second')),
        ),
        StreamingZipEntry.file(
          archivePath: 'media/video_demo.bin',
          filePath: diskFile.path,
          size: largeSize,
        ),
      ];

      final zipBytes = await _collectBytes(streamZipArchive(entries));
      final archive = ZipDecoder().decodeBytes(zipBytes);

      final byName = {for (final f in archive.files) f.name: f};
      expect(byName.keys, containsAll(['资料/中文说明.txt', 'escape/empty.txt', 'dup.txt', 'dup (2).txt', 'media/video_demo.bin']));
      expect(utf8.decode(byName['资料/中文说明.txt']!.content as List<int>), '你好 PulseDrop 🚀');
      expect(byName['escape/empty.txt']!.content, isEmpty);
      expect(utf8.decode(byName['dup.txt']!.content as List<int>), 'first');
      expect(utf8.decode(byName['dup (2).txt']!.content as List<int>), 'second');
      expect(byName['media/video_demo.bin']!.content, largeBytes);
    });

    test('emits valid ZIP64 headers and EOCD when entries exceed zip64Threshold', () async {
      final payloadA = Uint8List.fromList(List<int>.generate(120, (i) => i & 0xFF));
      final payloadB = Uint8List.fromList(List<int>.generate(96, (i) => (255 - i) & 0xFF));

      final zipBytes = await _collectBytes(
        streamZipArchive(
          [
            StreamingZipEntry.bytes(archivePath: 'a.bin', bytes: payloadA),
            StreamingZipEntry.bytes(archivePath: 'sub/b.bin', bytes: payloadB),
          ],
          zip64Threshold: 64,
        ),
      );

      // Verify ZIP64 EOCD signature (0x06064b50 -> 50 4b 06 06) and Locator (0x07064b50 -> 50 4b 06 07) exist
      bool hasSignature(List<int> sig) {
        for (var i = 0; i <= zipBytes.length - sig.length; i++) {
          if (zipBytes[i] == sig[0] &&
              zipBytes[i + 1] == sig[1] &&
              zipBytes[i + 2] == sig[2] &&
              zipBytes[i + 3] == sig[3]) {
            return true;
          }
        }
        return false;
      }

      expect(hasSignature([0x50, 0x4b, 0x06, 0x06]), isTrue);
      expect(hasSignature([0x50, 0x4b, 0x06, 0x07]), isTrue);

      final archive = ZipDecoder().decodeBytes(zipBytes);
      final byName = {for (final f in archive.files) f.name: f};
      expect(byName['a.bin']!.content, payloadA);
      expect(byName['sub/b.bin']!.content, payloadB);
    });
  });
}
