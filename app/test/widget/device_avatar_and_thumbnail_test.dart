import 'package:common/model/device.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/util/file_type_ext.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';

Device _makeDevice({required String fingerprint, String alias = 'MyDevice'}) {
  return Device(
    signalingId: null,
    ip: '192.168.1.50',
    version: '2.1',
    port: 53317,
    https: true,
    fingerprint: fingerprint,
    alias: alias,
    deviceModel: 'Desktop',
    deviceType: DeviceType.desktop,
    avatarUrl: null,
    download: true,
    discoveryMethods: const {},
  );
}

void main() {
  testWidgets('DeviceAvatar renders deterministic gradient badge and hero rings when no avatar bytes exist', (tester) async {
    final deviceA = _makeDevice(fingerprint: 'fp-alpha-123');
    final deviceA2 = _makeDevice(fingerprint: 'fp-alpha-123');

    List<Color>? extractGradientColors() {
      final boxes = tester.widgetList<DecoratedBox>(
        find.descendant(of: find.byType(DeviceAvatar), matching: find.byType(DecoratedBox)),
      );
      for (final box in boxes) {
        final dec = box.decoration;
        if (dec is BoxDecoration && dec.gradient is LinearGradient) {
          return (dec.gradient as LinearGradient).colors;
        }
      }
      return null;
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.dark, null),
        home: Scaffold(
          body: DeviceAvatar(device: deviceA, size: 64),
        ),
      ),
    );
    final colors1 = extractGradientColors();
    expect(colors1, isNotNull);
    expect(colors1, hasLength(2));

    await tester.pumpWidget(
      MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.dark, null),
        home: Scaffold(
          body: DeviceAvatar(device: deviceA2, size: 120, isHero: true),
        ),
      ),
    );
    final colors2 = extractGradientColors();
    expect(colors2, equals(colors1));

    // Hero adds two concentric ring containers
    final heroRings = tester.widgetList<Container>(
      find.descendant(of: find.byType(DeviceAvatar), matching: find.byType(Container)),
    );
    expect(heroRings.length, 2);
  });

  testWidgets('SmartFileThumbnail and FileTypeExt render rounded icons, semantic colors, and extension badges', (tester) async {
    expect(FileType.image.icon, Icons.image_rounded);
    expect(FileType.video.icon, Icons.movie_rounded);
    expect(FileType.pdf.icon, Icons.description_rounded);
    expect(FileType.text.icon, Icons.subject_rounded);
    expect(FileType.apk.icon, Icons.android_rounded);
    expect(FileType.other.icon, Icons.insert_drive_file_rounded);

    final archiveStyle = FileType.other.resolveSemanticStyle(fileName: 'bundle.zip');
    expect(archiveStyle.category, FileSemanticCategory.archive);
    expect(archiveStyle.icon, Icons.folder_zip_rounded);
    expect(archiveStyle.badgeLabel, 'ZIP');

    final audioStyle = FileType.other.resolveSemanticStyle(fileName: 'track.mp3');
    expect(audioStyle.category, FileSemanticCategory.audio);
    expect(audioStyle.icon, Icons.audio_file_rounded);
    expect(audioStyle.badgeLabel, 'MP3');

    const crossFile = CrossFile(
      name: 'spec_report.pdf',
      fileType: FileType.pdf,
      size: 1234,
      thumbnail: null,
      asset: null,
      path: null,
      bytes: null,
      lastModified: null,
      lastAccessed: null,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.light, null),
        home: Scaffold(
          body: Row(
            children: [
              SmartFileThumbnail.fromCrossFile(crossFile),
              const FilePathThumbnail(
                path: null,
                fileType: FileType.other,
                fileName: 'release.zip',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.description_rounded), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.byIcon(Icons.folder_zip_rounded), findsOneWidget);
    expect(find.text('ZIP'), findsOneWidget);
  });
}
