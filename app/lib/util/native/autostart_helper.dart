import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/macos_channel.dart';
import 'package:logging/logging.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:win32_registry/win32_registry.dart';

const startHiddenFlag = '--hidden';

final _logger = Logger('AutoStartHelper');

Future<bool> enableAutoStart({required bool startHidden}) async {
  try {
    final packageInfo = await PackageInfo.fromPlatform();
    switch (defaultTargetPlatform) {
      case TargetPlatform.linux:
        String contents =
            '''
[Desktop Entry]
Type=Application
Name=${packageInfo.appName}
Comment=${packageInfo.appName} startup script
Exec=${Platform.resolvedExecutable}${startHidden ? ' $startHiddenFlag' : ''}
StartupNotify=false
Terminal=false
''';
        final file = File(_getLinuxFilePath(packageInfo.packageName));
        if (!file.parent.existsSync()) {
          file.parent.createSync(recursive: true);
        }
        file.writeAsStringSync(contents);
        return true;
      case TargetPlatform.macOS:
        await setLaunchAtLogin(true);
        await setLaunchAtLoginMinimized(startHidden);
        return true;
      case TargetPlatform.windows:
        final key = _getWindowsRegistryKey();
        try {
          key.createValue(
            RegistryValue(
              _windowsRegistryKeyValue,
              RegistryValueType.string,
              '"${Platform.resolvedExecutable}"${startHidden ? ' $startHiddenFlag' : ''}',
            ),
          );
          try {
            final legacyValue = key.getValueAsString(_windowsLegacyRegistryKeyValue);
            if (windowsAutoStartPointsIntoSameDir(legacyValue, Platform.resolvedExecutable)) {
              key.deleteValue(_windowsLegacyRegistryKeyValue);
            }
          } catch (e) {
            _logger.fine('Could not clean legacy auto start key', e);
          }
        } finally {
          key.close();
        }
        return true;
      default:
        return false;
    }
  } catch (e) {
    _logger.warning('Could enable auto start', e);
    return false;
  }
}

Future<bool> disableAutoStart() async {
  try {
    final packageInfo = await PackageInfo.fromPlatform();
    switch (defaultTargetPlatform) {
      case TargetPlatform.linux:
        File(_getLinuxFilePath(packageInfo.packageName)).deleteSync();
        break;
      case TargetPlatform.macOS:
        await setLaunchAtLogin(false);
        break;
      case TargetPlatform.windows:
        final key = _getWindowsRegistryKey();
        try {
          try {
            final primaryValue = key.getValueAsString(_windowsRegistryKeyValue);
            if (windowsAutoStartPointsIntoSameDir(primaryValue, Platform.resolvedExecutable)) {
              key.deleteValue(_windowsRegistryKeyValue);
            }
          } catch (_) {}
          try {
            final legacyValue = key.getValueAsString(_windowsLegacyRegistryKeyValue);
            if (windowsAutoStartPointsIntoSameDir(legacyValue, Platform.resolvedExecutable)) {
              key.deleteValue(_windowsLegacyRegistryKeyValue);
            }
          } catch (_) {}
        } finally {
          key.close();
        }
        break;
      default:
        break;
    }
    return true;
  } catch (e) {
    _logger.warning('Could disable auto start', e);
    return false;
  }
}

Future<bool> isAutoStartEnabled() async {
  final packageInfo = await PackageInfo.fromPlatform();
  switch (defaultTargetPlatform) {
    case TargetPlatform.linux:
      return File(_getLinuxFilePath(packageInfo.packageName)).existsSync();
    case TargetPlatform.macOS:
      return await getLaunchAtLogin();
    case TargetPlatform.windows:
      final key = _getWindowsRegistryKey();
      try {
        return _isMatchingOrSameDirLegacyAutoStart(key.getValueAsString(_windowsRegistryKeyValue), Platform.resolvedExecutable) ||
            _isMatchingOrSameDirLegacyAutoStart(key.getValueAsString(_windowsLegacyRegistryKeyValue), Platform.resolvedExecutable);
      } finally {
        key.close();
      }
    default:
      return false;
  }
}

Future<bool> isAutoStartHidden() async {
  final packageInfo = await PackageInfo.fromPlatform();
  switch (defaultTargetPlatform) {
    case TargetPlatform.linux:
      final file = File(_getLinuxFilePath(packageInfo.packageName));
      if (!file.existsSync()) {
        return false;
      }
      return file.readAsStringSync().contains(startHiddenFlag);
    case TargetPlatform.macOS:
      return await getLaunchAtLoginMinimized();
    case TargetPlatform.windows:
      final key = _getWindowsRegistryKey();
      try {
        final primaryValue = key.getValueAsString(_windowsRegistryKeyValue);
        if (_isMatchingOrSameDirLegacyAutoStart(primaryValue, Platform.resolvedExecutable)) {
          return primaryValue!.contains(startHiddenFlag);
        }
        final legacyValue = key.getValueAsString(_windowsLegacyRegistryKeyValue);
        if (_isMatchingOrSameDirLegacyAutoStart(legacyValue, Platform.resolvedExecutable)) {
          return legacyValue!.contains(startHiddenFlag);
        }
        return false;
      } finally {
        key.close();
      }
    default:
      return false;
  }
}

Future<void> migrateAutoStartIfNeeded() async {
  if (defaultTargetPlatform != TargetPlatform.windows) {
    return;
  }
  try {
    final key = _getWindowsRegistryKey();
    try {
      final primaryValue = key.getValueAsString(_windowsRegistryKeyValue);
      final legacyValue = key.getValueAsString(_windowsLegacyRegistryKeyValue);
      final plan = planWindowsAutoStartMigration(
        primaryValue: primaryValue,
        legacyValue: legacyValue,
        executablePath: Platform.resolvedExecutable,
      );
      if (plan.shouldWritePrimary) {
        key.createValue(
          RegistryValue(
            _windowsRegistryKeyValue,
            RegistryValueType.string,
            '"${Platform.resolvedExecutable}"${plan.startHidden ? ' $startHiddenFlag' : ''}',
          ),
        );
      }
      if (plan.shouldDeleteLegacy) {
        try {
          key.deleteValue(_windowsLegacyRegistryKeyValue);
        } catch (e) {
          _logger.fine('Could not delete legacy auto start key during migration', e);
        }
      }
    } finally {
      key.close();
    }
  } catch (e) {
    _logger.warning('Could not migrate auto start', e);
  }
}

bool _isMatchingOrSameDirLegacyAutoStart(String? rawValue, String executablePath) {
  if (windowsAutoStartMatchesExecutable(rawValue, executablePath)) {
    return true;
  }
  if (!windowsAutoStartPointsIntoSameDir(rawValue, executablePath)) {
    return false;
  }
  final extracted = extractWindowsAutoStartExecutablePath(rawValue);
  if (extracted == null) {
    return false;
  }
  final base = p.windows.basename(extracted).toLowerCase();
  return base == 'localsend_app.exe' || base == 'pulsedrop.exe';
}

@visibleForTesting
({bool shouldWritePrimary, bool startHidden, bool shouldDeleteLegacy}) planWindowsAutoStartMigration({
  String? primaryValue,
  String? legacyValue,
  required String executablePath,
}) {
  final primarySameDir = windowsAutoStartPointsIntoSameDir(primaryValue, executablePath);
  final primaryMatchesExact = windowsAutoStartMatchesExecutable(primaryValue, executablePath);
  final legacySameDir = windowsAutoStartPointsIntoSameDir(legacyValue, executablePath);

  if (primarySameDir && !primaryMatchesExact) {
    return (
      shouldWritePrimary: true,
      startHidden: primaryValue!.contains(startHiddenFlag),
      shouldDeleteLegacy: legacySameDir,
    );
  }

  if (!primarySameDir && legacySameDir) {
    return (
      shouldWritePrimary: true,
      startHidden: legacyValue!.contains(startHiddenFlag),
      shouldDeleteLegacy: true,
    );
  }

  return (
    shouldWritePrimary: false,
    startHidden: false,
    shouldDeleteLegacy: legacySameDir,
  );
}

const _windowsRegistryKeyValue = 'PulseDrop';
const _windowsLegacyRegistryKeyValue = 'LocalSend';

@visibleForTesting
String? extractWindowsAutoStartExecutablePath(String? rawValue) {
  if (rawValue == null) {
    return null;
  }
  final trimmed = rawValue.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final String candidate;
  if (trimmed.startsWith('"')) {
    final endQuote = trimmed.indexOf('"', 1);
    if (endQuote > 1) {
      candidate = trimmed.substring(1, endQuote).trim();
    } else {
      candidate = trimmed.substring(1).trim();
    }
  } else {
    final flagIndex = trimmed.indexOf(' --');
    if (flagIndex >= 0) {
      candidate = trimmed.substring(0, flagIndex).trim();
    } else {
      final whitespaceMatch = RegExp(r'\s').firstMatch(trimmed);
      candidate = whitespaceMatch == null ? trimmed : trimmed.substring(0, whitespaceMatch.start).trim();
    }
  }
  if (candidate.isEmpty) {
    return null;
  }
  return p.windows.normalize(candidate);
}

@visibleForTesting
bool windowsAutoStartMatchesExecutable(String? rawValue, String executablePath) {
  final extracted = extractWindowsAutoStartExecutablePath(rawValue);
  final expected = executablePath.trim();
  if (extracted == null || expected.isEmpty) {
    return false;
  }
  return extracted.toLowerCase() == p.windows.normalize(expected).toLowerCase();
}

@visibleForTesting
bool windowsAutoStartPointsIntoSameDir(String? rawValue, String executablePath) {
  final extracted = extractWindowsAutoStartExecutablePath(rawValue);
  final expected = executablePath.trim();
  if (extracted == null || expected.isEmpty) {
    return false;
  }
  final extractedDir = p.windows.dirname(extracted).toLowerCase();
  final expectedDir = p.windows.dirname(p.windows.normalize(expected)).toLowerCase();
  return extractedDir == expectedDir;
}

RegistryKey _getWindowsRegistryKey() {
  return Registry.openPath(
    RegistryHive.currentUser,
    path: r'Software\Microsoft\Windows\CurrentVersion\Run',
    desiredAccessRights: AccessRights.allAccess,
  );
}

String _getLinuxFilePath(String appName) {
  return '${Platform.environment['HOME']}/.config/autostart/$appName.desktop';
}
