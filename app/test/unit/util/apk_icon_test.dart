import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/apk_icon.dart';

Uint8List _samplePng() => base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

File _writeApkFile(Directory dir, String name, Uint8List iconBytes, {int? extraPaddingBytes}) {
  final archive = Archive()
    ..addFile(ArchiveFile('res/mipmap-mdpi/ic_launcher.png', 3, Uint8List.fromList([1, 2, 3])))
    ..addFile(ArchiveFile('res/mipmap-xxhdpi/ic_launcher.png', iconBytes.length, iconBytes));
  if (extraPaddingBytes != null && extraPaddingBytes > 0) {
    final pad = Uint8List(extraPaddingBytes);
    archive.addFile(ArchiveFile('assets/payload.bin', pad.length, pad));
  }
  final zip = ZipEncoder().encode(archive);
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(zip, flush: true);
  return file;
}

void main() {
  setUp(() {
    debugResetApkIconCache();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('pickBestApkIconPath prefers denser mipmap launcher PNG', () {
    expect(
      pickBestApkIconPath([
        'res/mipmap-mdpi/ic_launcher.png',
        'res/mipmap-xxhdpi/ic_launcher.png',
        'res/drawable-hdpi/ic_launcher.png',
        'AndroidManifest.xml',
      ]),
      'res/mipmap-xxhdpi/ic_launcher.png',
    );
  });

  test('pickBestApkIconPath prefers ic_launcher over foreground', () {
    expect(
      pickBestApkIconPath([
        'res/mipmap-xxhdpi/ic_launcher_foreground.png',
        'res/mipmap-xxhdpi/ic_launcher.png',
      ]),
      'res/mipmap-xxhdpi/ic_launcher.png',
    );
  });

  test('extractApkIconFromArchiveBytes reads the chosen PNG', () {
    final png = _samplePng();
    final decoy = Uint8List.fromList([1, 2, 3]);
    final archive = Archive()
      ..addFile(ArchiveFile('res/mipmap-mdpi/ic_launcher.png', decoy.length, decoy))
      ..addFile(ArchiveFile('res/mipmap-xxhdpi/ic_launcher.png', png.length, png));
    final zip = ZipEncoder().encode(archive);

    expect(extractApkIconFromArchiveBytes(zip), png);
  });

  test('extractApkIconBytes extracts icon from real APK file via Isolate.run + InputFileStream', () async {
    final tempDir = Directory.systemTemp.createTempSync('apk_icon_isolate_test_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final png = _samplePng();
    final apk = _writeApkFile(tempDir, 'sample.apk', png, extraPaddingBytes: 64 * 1024);

    final extracted = await extractApkIconBytes(apk.path);
    expect(extracted, png);
    expect(debugApkIconCacheCount, 1);
    expect(debugApkIconCacheBytes, png.lengthInBytes);
    expect(debugHasCachedApkIcon(apk.path), isTrue);
  });

  test('extractApkIconBytes enforces 64-entry LRU bound and touches on hit', () async {
    final tempDir = Directory.systemTemp.createTempSync('apk_icon_lru_count_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final png = _samplePng();
    final files = <File>[];
    for (var i = 0; i < 65; i++) {
      files.add(_writeApkFile(tempDir, 'app_$i.apk', png));
    }

    for (var i = 0; i < 64; i++) {
      expect(await extractApkIconBytes(files[i].path), png);
    }
    expect(debugApkIconCacheCount, 64);

    // Touch app_0 so app_1 becomes the least recently used entry.
    expect(await extractApkIconBytes(files[0].path), png);
    expect(await extractApkIconBytes(files[64].path), png);

    expect(debugApkIconCacheCount, 64);
    expect(debugHasCachedApkIcon(files[0].path), isTrue);
    expect(debugHasCachedApkIcon(files[1].path), isFalse);
    expect(debugHasCachedApkIcon(files[64].path), isTrue);
  });

  test('extractApkIconBytes enforces 8 MiB LRU byte budget', () async {
    final tempDir = Directory.systemTemp.createTempSync('apk_icon_lru_bytes_');
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final largeIcon = Uint8List(3 * 1024 * 1024);
    for (var i = 0; i < largeIcon.length; i++) {
      largeIcon[i] = i & 0xff;
    }

    final f0 = _writeApkFile(tempDir, 'big_0.apk', largeIcon);
    final f1 = _writeApkFile(tempDir, 'big_1.apk', largeIcon);
    final f2 = _writeApkFile(tempDir, 'big_2.apk', largeIcon);

    expect(await extractApkIconBytes(f0.path), largeIcon);
    expect(await extractApkIconBytes(f1.path), largeIcon);
    expect(debugApkIconCacheCount, 2);
    expect(debugApkIconCacheBytes, 6 * 1024 * 1024);

    // Adding a third 3 MiB icon (9 MiB > 8 MiB) must evict big_0.
    expect(await extractApkIconBytes(f2.path), largeIcon);
    expect(debugApkIconCacheBytes, lessThanOrEqualTo(8 * 1024 * 1024));
    expect(debugApkIconCacheCount, 2);
    expect(debugHasCachedApkIcon(f0.path), isFalse);
    expect(debugHasCachedApkIcon(f1.path), isTrue);
    expect(debugHasCachedApkIcon(f2.path), isTrue);
  });
}
