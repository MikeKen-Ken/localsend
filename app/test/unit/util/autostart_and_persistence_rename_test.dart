import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/util/native/autostart_helper.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Windows auto-start helpers', () {
    test('extracts executable path from quoted and unquoted values', () {
      expect(
        extractWindowsAutoStartExecutablePath(r'"C:\Program Files\PulseDrop\pulsedrop.exe" --hidden'),
        r'C:\Program Files\PulseDrop\pulsedrop.exe',
      );
      expect(
        extractWindowsAutoStartExecutablePath(r'"C:\Apps\PulseDrop\pulsedrop.exe"'),
        r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(
        extractWindowsAutoStartExecutablePath(r'C:\Apps\PulseDrop\pulsedrop.exe --hidden'),
        r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(
        extractWindowsAutoStartExecutablePath(r'C:\Apps\PulseDrop\pulsedrop.exe'),
        r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(extractWindowsAutoStartExecutablePath('   '), isNull);
      expect(extractWindowsAutoStartExecutablePath(null), isNull);
    });

    test('matches exact executable path case-insensitively', () {
      expect(
        windowsAutoStartMatchesExecutable(
          r'"c:\apps\pulsedrop\PulseDrop.exe" --hidden',
          r'C:\Apps\PulseDrop\pulsedrop.exe',
        ),
        isTrue,
      );
      expect(
        windowsAutoStartMatchesExecutable(
          r'"C:\Apps\PulseDrop\localsend_app.exe" --hidden',
          r'C:\Apps\PulseDrop\pulsedrop.exe',
        ),
        isFalse,
      );
    });

    test('scopes same-directory check to avoid touching separate LocalSend installs', () {
      expect(
        windowsAutoStartPointsIntoSameDir(
          r'"C:\Apps\PulseDrop\localsend_app.exe" --hidden',
          r'C:\Apps\PulseDrop\pulsedrop.exe',
        ),
        isTrue,
      );
      expect(
        windowsAutoStartPointsIntoSameDir(
          r'"C:\Program Files\LocalSend\localsend_app.exe"',
          r'C:\Apps\PulseDrop\pulsedrop.exe',
        ),
        isFalse,
      );
    });

    test('planWindowsAutoStartMigration handles manual exe upgrade and separate install isolation', () {
      // Primary Run\PulseDrop still points to localsend_app.exe in same dir -> rewrite preserving --hidden
      final upgradeSameKey = planWindowsAutoStartMigration(
        primaryValue: r'"C:\Apps\PulseDrop\localsend_app.exe" --hidden',
        legacyValue: r'"C:\Apps\PulseDrop\localsend_app.exe" --hidden',
        executablePath: r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(upgradeSameKey.shouldWritePrimary, isTrue);
      expect(upgradeSameKey.startHidden, isTrue);
      expect(upgradeSameKey.shouldDeleteLegacy, isTrue);

      // Legacy Run\LocalSend points into same dir when primary is absent -> migrate & delete legacy
      final migrateLegacy = planWindowsAutoStartMigration(
        primaryValue: null,
        legacyValue: r'"C:\Apps\PulseDrop\localsend_app.exe"',
        executablePath: r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(migrateLegacy.shouldWritePrimary, isTrue);
      expect(migrateLegacy.startHidden, isFalse);
      expect(migrateLegacy.shouldDeleteLegacy, isTrue);

      // Separate LocalSend install must NEVER be deleted
      final separateInstall = planWindowsAutoStartMigration(
        primaryValue: r'"C:\Apps\PulseDrop\pulsedrop.exe" --hidden',
        legacyValue: r'"C:\Program Files\LocalSend\localsend_app.exe" --hidden',
        executablePath: r'C:\Apps\PulseDrop\pulsedrop.exe',
      );
      expect(separateInstall.shouldWritePrimary, isFalse);
      expect(separateInstall.shouldDeleteLegacy, isFalse);
    });
  });

  group('resolveWindowsBaseDirFromEnv & resolveWindowsSettingsPaths', () {
    test('falls back to support dir when APPDATA is missing or blank', () async {
      expect(
        resolveWindowsBaseDirFromEnv(appDataEnv: r'C:\Users\A\AppData\Roaming', fallbackSupportDir: r'C:\Fallback'),
        r'C:\Users\A\AppData\Roaming',
      );
      expect(
        resolveWindowsBaseDirFromEnv(appDataEnv: null, fallbackSupportDir: r'C:\Fallback'),
        r'C:\Fallback',
      );
      expect(
        resolveWindowsBaseDirFromEnv(appDataEnv: '   ', fallbackSupportDir: r'C:\Fallback'),
        r'C:\Fallback',
      );

      final fallbackPaths = await resolveWindowsSettingsPaths(
        environment: const {},
        supportDirLoader: () async => Directory(r'C:\Support\PulseDrop'),
      );
      expect(fallbackPaths.pulseDropFilePath, r'C:\Support\PulseDrop\settings.json');
      expect(fallbackPaths.legacyLocalSendFilePath, r'C:\Support\PulseDrop\LocalSend\settings.json');
      expect(fallbackPaths.legacyV1FilePath, r'C:\Support\PulseDrop\shared_preferences.json');
      expect(fallbackPaths.pulseDropFilePath, isNot(contains('null')));
    });
  });

  group('resolveWindowsSettingsFile', () {
    late Directory tempDir;
    late String pulseDropPath;
    late String legacyLocalSendPath;
    late String legacyV1Path;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('pulsedrop_settings_test_');
      pulseDropPath = p.join(tempDir.path, 'PulseDrop', 'settings.json');
      legacyLocalSendPath = p.join(tempDir.path, 'LocalSend', 'settings.json');
      legacyV1Path = p.join(tempDir.path, 'org.localsend', 'localsend_app', 'shared_preferences.json');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('uses existing PulseDrop settings directly', () async {
      final pulseFile = File(pulseDropPath)..createSync(recursive: true);
      pulseFile.writeAsStringSync('{"flutter.ls_alias":"New"}');
      final legacyFile = File(legacyLocalSendPath)..createSync(recursive: true);
      legacyFile.writeAsStringSync('{"flutter.ls_alias":"Old"}');

      final resolved = resolveWindowsSettingsFile(
        pulseDropFilePath: pulseDropPath,
        legacyLocalSendFilePath: legacyLocalSendPath,
        legacyV1FilePath: legacyV1Path,
      );

      expect(resolved.filePath, pulseDropPath);
      expect(resolved.usingLegacyV1, isFalse);
      expect(pulseFile.readAsStringSync(), '{"flutter.ls_alias":"New"}');
    });

    test('copies legacy LocalSend settings without deleting source and strips ls_show_token', () {
      final legacyFile = File(legacyLocalSendPath)..createSync(recursive: true);
      final payload = jsonEncode({
        'flutter.ls_alias': 'Migrated',
        'flutter.ls_show_token': 'legacy-show-token',
        'ls_show_token': 'legacy-raw-token',
      });
      legacyFile.writeAsStringSync(payload);

      final resolved = resolveWindowsSettingsFile(
        pulseDropFilePath: pulseDropPath,
        legacyLocalSendFilePath: legacyLocalSendPath,
        legacyV1FilePath: legacyV1Path,
      );

      expect(resolved.filePath, pulseDropPath);
      expect(resolved.usingLegacyV1, isFalse);
      expect(File(pulseDropPath).existsSync(), isTrue);

      final migratedMap = jsonDecode(File(pulseDropPath).readAsStringSync()) as Map<String, dynamic>;
      expect(migratedMap['flutter.ls_alias'], 'Migrated');
      expect(migratedMap.containsKey('flutter.ls_show_token'), isFalse);
      expect(migratedMap.containsKey('ls_show_token'), isFalse);

      // Original LocalSend settings file and its token remain intact
      expect(legacyFile.existsSync(), isTrue);
      final sourceMap = jsonDecode(legacyFile.readAsStringSync()) as Map<String, dynamic>;
      expect(sourceMap['flutter.ls_show_token'], 'legacy-show-token');
    });

    test('falls back to legacy v1 file with migration flag', () {
      final v1File = File(legacyV1Path)..createSync(recursive: true);
      v1File.writeAsStringSync('{}');

      final resolved = resolveWindowsSettingsFile(
        pulseDropFilePath: pulseDropPath,
        legacyLocalSendFilePath: legacyLocalSendPath,
        legacyV1FilePath: legacyV1Path,
      );

      expect(resolved.filePath, legacyV1Path);
      expect(resolved.usingLegacyV1, isTrue);
    });

    test('returns PulseDrop path on fresh install', () {
      final resolved = resolveWindowsSettingsFile(
        pulseDropFilePath: pulseDropPath,
        legacyLocalSendFilePath: legacyLocalSendPath,
        legacyV1FilePath: legacyV1Path,
      );

      expect(resolved.filePath, pulseDropPath);
      expect(resolved.usingLegacyV1, isFalse);
    });
  });
}
