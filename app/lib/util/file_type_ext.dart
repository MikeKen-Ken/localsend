import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/util/file_path_helper.dart';

enum FileSemanticCategory {
  image,
  video,
  pdf,
  text,
  apk,
  archive,
  audio,
  other,
}

@immutable
class FileSemanticStyle {
  final FileSemanticCategory category;
  final IconData icon;
  final Color background;
  final Color foreground;
  final String? badgeLabel;

  const FileSemanticStyle({
    required this.category,
    required this.icon,
    required this.background,
    required this.foreground,
    this.badgeLabel,
  });
}

const _archiveExtensions = <String>{
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'bz2',
  'xz',
  'tgz',
  'zst',
};

const _audioExtensions = <String>{
  'mp3',
  'flac',
  'wav',
  'aac',
  'ogg',
  'm4a',
  'opus',
  'wma',
  'aiff',
};

extension FileTypeExt on FileType {
  IconData get icon {
    return switch (this) {
      FileType.image => Icons.image_rounded,
      FileType.video => Icons.movie_rounded,
      FileType.pdf => Icons.description_rounded,
      FileType.text => Icons.subject_rounded,
      FileType.apk => Icons.android_rounded,
      FileType.other => Icons.insert_drive_file_rounded,
    };
  }

  FileSemanticCategory semanticCategory({String? fileName}) {
    final ext = fileName?.fileName.extension ?? '';
    if (ext.isNotEmpty) {
      if (_archiveExtensions.contains(ext)) {
        return FileSemanticCategory.archive;
      }
      if (_audioExtensions.contains(ext)) {
        return FileSemanticCategory.audio;
      }
    }
    return switch (this) {
      FileType.image => FileSemanticCategory.image,
      FileType.video => FileSemanticCategory.video,
      FileType.pdf => FileSemanticCategory.pdf,
      FileType.text => FileSemanticCategory.text,
      FileType.apk => FileSemanticCategory.apk,
      FileType.other => FileSemanticCategory.other,
    };
  }

  FileSemanticStyle resolveSemanticStyle({
    String? fileName,
    Brightness brightness = Brightness.light,
  }) {
    final category = semanticCategory(fileName: fileName);
    final isDark = brightness == Brightness.dark;
    final rawExt = fileName?.fileName.extension ?? '';
    final cleanExt = rawExt.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final String? badgeLabel = cleanExt.isNotEmpty
        ? (cleanExt.length <= 5 ? cleanExt : cleanExt.substring(0, 5))
        : switch (category) {
            FileSemanticCategory.pdf => 'PDF',
            FileSemanticCategory.apk => 'APK',
            FileSemanticCategory.text => 'TXT',
            FileSemanticCategory.archive => 'ZIP',
            FileSemanticCategory.audio => 'AUD',
            _ => null,
          };

    return switch (category) {
      FileSemanticCategory.image => FileSemanticStyle(
          category: category,
          icon: Icons.image_rounded,
          background: isDark ? const Color(0xFF0C2A42) : const Color(0xFFE0F2FE),
          foreground: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.video => FileSemanticStyle(
          category: category,
          icon: Icons.movie_rounded,
          background: isDark ? const Color(0xFF231942) : const Color(0xFFEDE9FE),
          foreground: isDark ? const Color(0xFFA78BFA) : const Color(0xFF6D28D9),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.pdf => FileSemanticStyle(
          category: category,
          icon: Icons.description_rounded,
          background: isDark ? const Color(0xFF38161B) : const Color(0xFFFEE2E2),
          foreground: isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.text => FileSemanticStyle(
          category: category,
          icon: Icons.subject_rounded,
          background: isDark ? const Color(0xFF13264A) : const Color(0xFFDBEAFE),
          foreground: isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.apk => FileSemanticStyle(
          category: category,
          icon: Icons.android_rounded,
          background: isDark ? const Color(0xFF113222) : const Color(0xFFDCFCE7),
          foreground: isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.archive => FileSemanticStyle(
          category: category,
          icon: Icons.folder_zip_rounded,
          background: isDark ? const Color(0xFF36270E) : const Color(0xFFFEF3C7),
          foreground: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.audio => FileSemanticStyle(
          category: category,
          icon: Icons.audio_file_rounded,
          background: isDark ? const Color(0xFF0E303D) : const Color(0xFFCFFAFE),
          foreground: isDark ? const Color(0xFF22D3EE) : const Color(0xFF0E7490),
          badgeLabel: badgeLabel,
        ),
      FileSemanticCategory.other => FileSemanticStyle(
          category: category,
          icon: Icons.insert_drive_file_rounded,
          background: isDark ? const Color(0xFF162646) : const Color(0xFFE2E8F0),
          foreground: isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
          badgeLabel: badgeLabel,
        ),
    };
  }
}
