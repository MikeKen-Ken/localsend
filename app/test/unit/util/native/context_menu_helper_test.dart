import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/context_menu_helper.dart';

void main() {
  const env = {'APPDATA': r'C:\Users\Tester\AppData\Roaming'};
  const pulseShortcut = r'C:\Users\Tester\AppData\Roaming\Microsoft\Windows\SendTo\PulseDrop.lnk';
  const legacyShortcut = r'C:\Users\Tester\AppData\Roaming\Microsoft\Windows\SendTo\LocalSend.lnk';
  const pulseExe = r'C:\Apps\PulseDrop\pulsedrop.exe';
  const sameDirLegacyExe = r'C:\Apps\PulseDrop\localsend_app.exe';
  const otherDirLegacyExe = r'C:\Program Files\LocalSend\localsend_app.exe';

  group('resolveSendToShortcutPath & sendToTargetPointsIntoSameDir', () {
    test('resolves SendTo shortcut path and handles missing/blank APPDATA', () {
      expect(resolveSendToShortcutPath('PulseDrop', environment: env), pulseShortcut);
      expect(resolveSendToShortcutPath('LocalSend', environment: env), legacyShortcut);
      expect(resolveSendToShortcutPath('PulseDrop', environment: const {}), isNull);
      expect(resolveSendToShortcutPath('PulseDrop', environment: const {'APPDATA': '   '}), isNull);
    });

    test('scopes same-directory target check case-insensitively and ignores subdirs/other dirs', () {
      expect(sendToTargetPointsIntoSameDir(r'c:\apps\pulsedrop\localsend_app.exe', pulseExe), isTrue);
      expect(sendToTargetPointsIntoSameDir(r'C:/Apps/PulseDrop/pulsedrop.exe', pulseExe), isTrue);
      expect(sendToTargetPointsIntoSameDir(otherDirLegacyExe, pulseExe), isFalse);
      expect(sendToTargetPointsIntoSameDir(r'C:\Apps\PulseDrop\sub\localsend_app.exe', pulseExe), isFalse);
      expect(sendToTargetPointsIntoSameDir(null, pulseExe), isFalse);
      expect(sendToTargetPointsIntoSameDir('  ', pulseExe), isFalse);
    });
  });

  group('migrateContextMenuShortcutWithDeps', () {
    test('retargets existing same-dir PulseDrop.lnk to current executable', () async {
      final written = <String, String>{};
      final deleted = <String>[];

      await migrateContextMenuShortcutWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == pulseShortcut,
        readShortcutTarget: (path) async => path == pulseShortcut ? sameDirLegacyExe : null,
        writeShortcut: (path, target) async {
          written[path] = target;
          return true;
        },
        deleteFile: (path) async => deleted.add(path),
      );

      expect(written, {pulseShortcut: pulseExe});
      expect(deleted, isEmpty);
    });

    test('migrates same-dir LocalSend.lnk to PulseDrop.lnk and deletes legacy shortcut', () async {
      final written = <String, String>{};
      final deleted = <String>[];

      await migrateContextMenuShortcutWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == legacyShortcut,
        readShortcutTarget: (path) async => path == legacyShortcut ? sameDirLegacyExe : null,
        writeShortcut: (path, target) async {
          written[path] = target;
          return true;
        },
        deleteFile: (path) async => deleted.add(path),
      );

      expect(written, {pulseShortcut: pulseExe});
      expect(deleted, [legacyShortcut]);
    });

    test('preserves LocalSend.lnk pointing to another directory or unreadable target', () async {
      for (final target in [otherDirLegacyExe, null, '']) {
        final written = <String, String>{};
        final deleted = <String>[];

        await migrateContextMenuShortcutWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: env,
          fileExists: (path) async => path == legacyShortcut,
          readShortcutTarget: (_) async => target,
          writeShortcut: (path, t) async {
            written[path] = t;
            return true;
          },
          deleteFile: (path) async => deleted.add(path),
        );

        expect(written, isEmpty);
        expect(deleted, isEmpty);
      }
    });
  });

  group('enableContextMenuWithDeps / disableContextMenuWithDeps / isContextMenuEnabledWithDeps', () {
    test('enableContextMenuWithDeps deletes only same-dir LocalSend.lnk and returns false when APPDATA is missing', () async {
      expect(
        await enableContextMenuWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: const {},
        ),
        isFalse,
      );

      final deletedSameDir = <String>[];
      final okSameDir = await enableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        writeShortcut: (_, __) async => true,
        fileExists: (path) async => path == legacyShortcut,
        readShortcutTarget: (_) async => sameDirLegacyExe,
        deleteFile: (path) async => deletedSameDir.add(path),
      );
      expect(okSameDir, isTrue);
      expect(deletedSameDir, [legacyShortcut]);

      for (final target in [otherDirLegacyExe, null, '']) {
        final deletedOther = <String>[];
        final okOther = await enableContextMenuWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: env,
          writeShortcut: (_, __) async => true,
          fileExists: (path) async => path == legacyShortcut,
          readShortcutTarget: (_) async => target,
          deleteFile: (path) async => deletedOther.add(path),
        );
        expect(okOther, isTrue);
        expect(deletedOther, isEmpty);
      }
    });

    test('disableContextMenuWithDeps never deletes LocalSend.lnk when target read fails, is empty, or points elsewhere', () async {
      for (final legacyTarget in [otherDirLegacyExe, null, '']) {
        final deleted = <String>[];
        final ok = await disableContextMenuWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: env,
          fileExists: (path) async => path == pulseShortcut || path == legacyShortcut,
          readShortcutTarget: (path) async => path == pulseShortcut ? pulseExe : legacyTarget,
          deleteFile: (path) async => deleted.add(path),
        );
        expect(ok, isTrue);
        expect(deleted, [pulseShortcut]);
      }

      // When LocalSend.lnk IS in the same dir, it is cleaned up alongside PulseDrop.lnk
      final deletedBoth = <String>[];
      final okBoth = await disableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == pulseShortcut || path == legacyShortcut,
        readShortcutTarget: (path) async => path == pulseShortcut ? pulseExe : sameDirLegacyExe,
        deleteFile: (path) async => deletedBoth.add(path),
      );
      expect(okBoth, isTrue);
      expect(deletedBoth, [pulseShortcut, legacyShortcut]);
    });

    test('isContextMenuEnabledWithDeps handles missing APPDATA and non-Windows platforms', () async {
      expect(
        await isContextMenuEnabledWithDeps(
          platform: TargetPlatform.linux,
          environment: env,
          fileExists: (_) async => true,
        ),
        isFalse,
      );
      expect(
        await isContextMenuEnabledWithDeps(
          platform: TargetPlatform.windows,
          environment: const {},
          fileExists: (_) async => true,
        ),
        isFalse,
      );
      expect(
        await isContextMenuEnabledWithDeps(
          platform: TargetPlatform.windows,
          environment: env,
          fileExists: (path) async => path == pulseShortcut,
        ),
        isTrue,
      );
    });
  });

  group('HKCU primary context menu & command-injection guard', () {
    test('sanitizeWindowsExecutablePath rejects empty, quotes, CR/LF, and null bytes', () {
      expect(sanitizeWindowsExecutablePath(''), isNull);
      expect(sanitizeWindowsExecutablePath('   '), isNull);
      expect(sanitizeWindowsExecutablePath(r'C:\Apps\PulseDrop\pulsedrop.exe" /c calc'), isNull);
      expect(sanitizeWindowsExecutablePath('C:\\Apps\\PulseDrop\\pulsedrop.exe\ncalc'), isNull);
      expect(sanitizeWindowsExecutablePath('C:\\Apps\\PulseDrop\\pulsedrop.exe\rcalc'), isNull);
      expect(sanitizeWindowsExecutablePath('C:\\Apps\\PulseDrop\\pulsedrop.exe\x00calc'), isNull);

      expect(sanitizeWindowsExecutablePath('C:/Apps/PulseDrop/pulsedrop.exe'), pulseExe);
      expect(buildRegistryCommandValue(pulseExe), '"$pulseExe" "%1"');
      expect(extractExecutableFromRegistryCommand('"$pulseExe" "%1"'), pulseExe);
      expect(extractExecutableFromRegistryCommand('"$pulseExe'), isNull);
    });

    test('enableContextMenuWithDeps registers both HKCU file and directory keys alongside SendTo', () async {
      final regWrites = <String, String>{};
      final shortcutWrites = <String, String>{};

      final ok = await enableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: 'C:/Apps/PulseDrop/pulsedrop.exe',
        environment: env,
        writeShortcut: (path, target) async {
          shortcutWrites[path] = target;
          return true;
        },
        fileExists: (_) async => false,
        writeRegistryEntry: (keyPath, exe) async {
          regWrites[keyPath] = exe;
          return true;
        },
      );

      expect(ok, isTrue);
      expect(shortcutWrites, {pulseShortcut: pulseExe});
      expect(regWrites, {
        hkcuFileShellKey: pulseExe,
        hkcuDirectoryShellKey: pulseExe,
      });

      final rejected = await enableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: r'C:\Bad"Path\pulsedrop.exe',
        environment: env,
        writeShortcut: (_, __) async => true,
        writeRegistryEntry: (_, __) async => true,
      );
      expect(rejected, isFalse);
    });

    test('disableContextMenuWithDeps deletes HKCU keys only for same-dir or broken entries', () async {
      final deletedTrees = <String>[];
      final deletedFiles = <String>[];

      final okSameDir = await disableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == pulseShortcut,
        readShortcutTarget: (_) async => pulseExe,
        deleteFile: (path) async => deletedFiles.add(path),
        readRegistryCommand: (key) async => key == hkcuFileShellKey ? '"$pulseExe" "%1"' : '',
        deleteRegistryTree: (key) async => deletedTrees.add(key),
      );
      expect(okSameDir, isTrue);
      expect(deletedFiles, [pulseShortcut]);
      expect(deletedTrees, [hkcuFileShellKey, hkcuDirectoryShellKey]);

      final preservedTrees = <String>[];
      final okOtherDir = await disableContextMenuWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (_) async => false,
        readRegistryCommand: (_) async => '"$otherDirLegacyExe" "%1"',
        deleteRegistryTree: (key) async => preservedTrees.add(key),
      );
      expect(okOtherDir, isTrue);
      expect(preservedTrees, isEmpty);
    });

    test('isContextMenuEnabledWithDeps detects HKCU registration even without SendTo shortcut', () async {
      expect(
        await isContextMenuEnabledWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: env,
          fileExists: (_) async => false,
          readRegistryCommand: (key) async => key == hkcuFileShellKey ? '"$pulseExe" "%1"' : null,
        ),
        isTrue,
      );

      expect(
        await isContextMenuEnabledWithDeps(
          platform: TargetPlatform.windows,
          executablePath: pulseExe,
          environment: env,
          fileExists: (_) async => false,
          readRegistryCommand: (_) async => '"$otherDirLegacyExe" "%1"',
        ),
        isFalse,
      );
    });

    test('migrateContextMenuShortcutWithDeps retargets HKCU legacy exe and backfills HKCU when SendTo exists', () async {
      final retargeted = <String, String>{};
      await migrateContextMenuShortcutWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == pulseShortcut,
        readShortcutTarget: (_) async => pulseExe,
        readRegistryCommand: (_) async => '"$sameDirLegacyExe" "%1"',
        writeRegistryEntry: (key, exe) async {
          retargeted[key] = exe;
          return true;
        },
      );
      expect(retargeted, {
        hkcuFileShellKey: pulseExe,
        hkcuDirectoryShellKey: pulseExe,
      });

      final backfilled = <String, String>{};
      await migrateContextMenuShortcutWithDeps(
        platform: TargetPlatform.windows,
        executablePath: pulseExe,
        environment: env,
        fileExists: (path) async => path == pulseShortcut,
        readShortcutTarget: (_) async => pulseExe,
        readRegistryCommand: (_) async => null,
        writeRegistryEntry: (key, exe) async {
          backfilled[key] = exe;
          return true;
        },
      );
      expect(backfilled, {
        hkcuFileShellKey: pulseExe,
        hkcuDirectoryShellKey: pulseExe,
      });
    });
  });
}
