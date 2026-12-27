part of 'persistence_provider.dart';

const _latestVersion = 2;

Future<void> _runMigrations(
  int from, {
  String? pulseDropFilePath,
  String? legacyV1FilePath,
}) async {
  switch (from) {
    case 1:
      await _migrate2(
        pulseDropFilePath: pulseDropFilePath,
        legacyV1FilePath: legacyV1FilePath,
      );
      await SharedPreferencesStorePlatform.instance.setValue('Int', 'flutter.$_version', 2);
      break;
  }
}

Future<void> _migrate2({
  String? pulseDropFilePath,
  String? legacyV1FilePath,
}) async {
  _logger.info('Migrating to version 2');
  if (SharedPreferencesStorePlatform.instance is! SharedPreferencesPortable) {
    await enableContextMenu();

    if (defaultTargetPlatform == TargetPlatform.windows && pulseDropFilePath != null && legacyV1FilePath != null) {
      final legacyFile = File(legacyV1FilePath);
      if (legacyFile.existsSync()) {
        _copySanitizedWindowsSettings(legacyFile, pulseDropFilePath);
        if (p.windows.basename(legacyFile.parent.parent.path).toLowerCase() == 'org.localsend') {
          try {
            legacyFile.parent.parent.deleteSync(recursive: true);
          } catch (e) {
            _logger.warning('Failed to delete legacy folder: $e');
          }
        }
      }
      SharedPreferencesStorePlatform.instance = SharedPreferencesFile(filePath: pulseDropFilePath);
    }
  }
}
