import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/cmd_helper.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:win32_registry/win32_registry.dart';

final _logger = Logger('ContextMenuHelper');

const _windowsFileName = 'PulseDrop';
const _windowsLegacyFileName = 'LocalSend';
const _hkcuMenuLabel = 'Send with PulseDrop';

const hkcuFileShellKey = r'Software\Classes\*\shell\PulseDrop';
const hkcuDirectoryShellKey = r'Software\Classes\Directory\shell\PulseDrop';
const List<String> hkcuShellKeys = [
  hkcuFileShellKey,
  hkcuDirectoryShellKey,
];

typedef WriteRegistryEntryFn = Future<bool> Function(String shellKeyPath, String executablePath);
typedef ReadRegistryCommandFn = Future<String?> Function(String shellKeyPath);
typedef DeleteRegistryTreeFn = Future<void> Function(String shellKeyPath);

String _escapePsSingleQuoted(String value) => value.replaceAll("'", "''");

/// Validates and normalizes [executablePath] for safe Windows Registry and shortcut usage.
///
/// Rejects empty strings, control characters (`\x00`, `\r`, `\n`), and embedded double quotes
/// to prevent command-line argument injection when interpolated into `"<exe>" "%1"`.
@visibleForTesting
String? sanitizeWindowsExecutablePath(String executablePath) {
  final trimmed = executablePath.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  for (var i = 0; i < trimmed.length; i++) {
    final code = trimmed.codeUnitAt(i);
    if (code == 0 || code == 10 || code == 13 || code == 34) {
      return null;
    }
  }
  final normalized = p.windows.normalize(trimmed.replaceAll('/', '\\'));
  if (normalized.isEmpty) {
    return null;
  }
  return normalized;
}

/// Builds the HKCU `...\command` default value (`"<normalizedExe>" "%1"`).
@visibleForTesting
String? buildRegistryCommandValue(String executablePath) {
  final normalized = sanitizeWindowsExecutablePath(executablePath);
  if (normalized == null) {
    return null;
  }
  return '"$normalized" "%1"';
}

/// Extracts the target executable path from a HKCU `...\command` default value.
@visibleForTesting
String? extractExecutableFromRegistryCommand(String? rawCommand) {
  if (rawCommand == null) {
    return null;
  }
  final trimmed = rawCommand.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final String candidate;
  if (trimmed.startsWith('"')) {
    final endQuote = trimmed.indexOf('"', 1);
    if (endQuote <= 1) {
      return null;
    }
    candidate = trimmed.substring(1, endQuote).trim();
  } else {
    final whitespaceMatch = RegExp(r'\s').firstMatch(trimmed);
    candidate = whitespaceMatch == null ? trimmed : trimmed.substring(0, whitespaceMatch.start).trim();
  }
  return sanitizeWindowsExecutablePath(candidate);
}

@visibleForTesting
String? resolveSendToShortcutPath(
  String appName, {
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  final appData = env['APPDATA']?.trim();
  if (appData == null || appData.isEmpty) {
    return null;
  }
  return p.windows.join(appData, 'Microsoft', 'Windows', 'SendTo', '$appName.lnk');
}

String? _resolveSendToShortcutPath(
  String appName, {
  Map<String, String>? environment,
}) =>
    resolveSendToShortcutPath(appName, environment: environment);

@visibleForTesting
bool sendToTargetPointsIntoSameDir(String? targetPath, String executablePath) {
  final target = targetPath?.trim();
  final exe = executablePath.trim();
  if (target == null || target.isEmpty || exe.isEmpty) {
    return false;
  }
  final normalizedTarget = p.windows.normalize(target.replaceAll('/', '\\'));
  final normalizedExe = p.windows.normalize(exe.replaceAll('/', '\\'));
  return p.windows.dirname(normalizedTarget).toLowerCase() == p.windows.dirname(normalizedExe).toLowerCase();
}

bool _sendToTargetMatchesExecutable(String? targetPath, String executablePath) {
  final target = targetPath?.trim();
  final exe = executablePath.trim();
  if (target == null || target.isEmpty || exe.isEmpty) {
    return false;
  }
  final normalizedTarget = p.windows.normalize(target.replaceAll('/', '\\'));
  final normalizedExe = p.windows.normalize(exe.replaceAll('/', '\\'));
  return normalizedTarget.toLowerCase() == normalizedExe.toLowerCase();
}

Future<bool> _writeRegistryEntry(String shellKeyPath, String executablePath) async {
  final normalized = sanitizeWindowsExecutablePath(executablePath);
  if (normalized == null) {
    return false;
  }
  final root = Registry.currentUser;
  RegistryKey? shellKey;
  RegistryKey? commandKey;
  try {
    shellKey = root.createKey(shellKeyPath);
    shellKey.createValue(const RegistryValue('', RegistryValueType.string, _hkcuMenuLabel));
    shellKey.createValue(RegistryValue('Icon', RegistryValueType.string, '"$normalized",0'));
    shellKey.createValue(const RegistryValue('MultiSelectModel', RegistryValueType.string, 'Player'));
    commandKey = shellKey.createKey('command');
    commandKey.createValue(RegistryValue('', RegistryValueType.string, '"$normalized" "%1"'));
    return true;
  } catch (e) {
    _logger.warning('Failed to write HKCU context menu registry key $shellKeyPath', e);
    return false;
  } finally {
    commandKey?.close();
    shellKey?.close();
    root.close();
  }
}

/// Returns `null` when [shellKeyPath] does not exist, `''` when [shellKeyPath] exists
/// without a readable `command` default value, or the raw command string otherwise.
Future<String?> _readRegistryCommand(String shellKeyPath) async {
  RegistryKey? shellKey;
  RegistryKey? commandKey;
  try {
    try {
      shellKey = Registry.openPath(
        RegistryHive.currentUser,
        path: shellKeyPath,
        desiredAccessRights: AccessRights.readOnly,
      );
    } catch (_) {
      return null;
    }

    try {
      commandKey = Registry.openPath(
        RegistryHive.currentUser,
        path: '$shellKeyPath\\command',
        desiredAccessRights: AccessRights.readOnly,
      );
    } catch (_) {
      return '';
    }

    return commandKey.getValueAsString('') ?? '';
  } catch (e) {
    _logger.warning('Failed to read HKCU context menu registry key $shellKeyPath', e);
    return null;
  } finally {
    commandKey?.close();
    shellKey?.close();
  }
}

Future<void> _deleteRegistryTree(String shellKeyPath) async {
  final lastSep = shellKeyPath.lastIndexOf('\\');
  if (lastSep <= 0 || lastSep >= shellKeyPath.length - 1) {
    return;
  }
  final parentPath = shellKeyPath.substring(0, lastSep);
  final leafName = shellKeyPath.substring(lastSep + 1);
  RegistryKey? parentKey;
  try {
    parentKey = Registry.openPath(
      RegistryHive.currentUser,
      path: parentPath,
      desiredAccessRights: AccessRights.allAccess,
    );
    parentKey.deleteKey(leafName, recursive: true);
  } catch (e) {
    _logger.fine('Could not delete HKCU context menu key $shellKeyPath: $e');
  } finally {
    parentKey?.close();
  }
}

Future<String?> _readShortcutTargetPath(String shortcutPath) async {
  try {
    final escaped = _escapePsSingleQuoted(shortcutPath);
    final script = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
\$ShortcutFile = '$escaped'
if (-not (Test-Path -LiteralPath \$ShortcutFile)) { exit 0 }
\$WScriptShell = New-Object -ComObject WScript.Shell
\$Shortcut = \$WScriptShell.CreateShortcut(\$ShortcutFile)
if (\$null -ne \$Shortcut.TargetPath) {
  [Console]::Out.Write(\$Shortcut.TargetPath)
}
''';
    final encoded = encodePowerShellCommand(script);
    final result = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      _logger.warning('Failed to read shortcut target for $shortcutPath: ${result.stderr}');
      return null;
    }
    return result.stdout.toString().trim();
  } catch (e) {
    _logger.warning('Error reading shortcut target for $shortcutPath: $e');
    return null;
  }
}

Future<bool> _writeShortcutTargetPath(String shortcutPath, String targetExecutablePath) async {
  final escapedTarget = _escapePsSingleQuoted(targetExecutablePath);
  final escapedShortcut = _escapePsSingleQuoted(shortcutPath);
  final script = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
\$TargetPath = '$escapedTarget'
\$ShortcutFile = '$escapedShortcut'
\$WScriptShell = New-Object -ComObject WScript.Shell
\$Shortcut = \$WScriptShell.CreateShortcut(\$ShortcutFile)
\$Shortcut.TargetPath = \$TargetPath
\$Shortcut.Save()
''';
  final encoded = encodePowerShellCommand(script);
  final result = await Process.run(
    'powershell.exe',
    ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0 || result.stderr.toString().trim().isNotEmpty) {
    throw Exception('Failed to create shortcut: ${result.stderr}');
  }
  return await File(shortcutPath).exists();
}

@visibleForTesting
Future<bool> enableContextMenuWithDeps({
  required TargetPlatform platform,
  required String executablePath,
  Map<String, String>? environment,
  Future<bool> Function(String shortcutPath, String targetPath)? writeShortcut,
  Future<String?> Function(String shortcutPath)? readShortcutTarget,
  Future<bool> Function(String path)? fileExists,
  Future<void> Function(String path)? deleteFile,
  WriteRegistryEntryFn? writeRegistryEntry,
}) async {
  if (platform != TargetPlatform.windows) {
    return false;
  }

  final normalizedExe = sanitizeWindowsExecutablePath(executablePath);
  if (normalizedExe == null) {
    _logger.warning('Invalid executablePath rejected for context menu registration');
    return false;
  }

  final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
  if (pulsePath == null) {
    _logger.warning('APPDATA environment variable is missing; cannot enable context menu');
    return false;
  }

  try {
    final writeFn = writeShortcut ?? _writeShortcutTargetPath;
    final readFn = readShortcutTarget ?? _readShortcutTargetPath;
    final existsFn = fileExists ?? ((path) => File(path).exists());
    final deleteFn = deleteFile ?? ((path) => File(path).delete());

    final created = await writeFn(pulsePath, normalizedExe);

    final legacyPath = _resolveSendToShortcutPath(_windowsLegacyFileName, environment: environment);
    if (legacyPath != null && await existsFn(legacyPath)) {
      final legacyTarget = await readFn(legacyPath);
      if (sendToTargetPointsIntoSameDir(legacyTarget, normalizedExe)) {
        try {
          await deleteFn(legacyPath);
        } catch (_) {}
      }
    }

    var registryOk = true;
    if (writeRegistryEntry != null) {
      for (final shellKey in hkcuShellKeys) {
        final ok = await writeRegistryEntry(shellKey, normalizedExe);
        if (!ok) {
          registryOk = false;
        }
      }
    }

    return created && registryOk;
  } catch (e) {
    _logger.severe('Failed to enable context menu: $e');
    return false;
  }
}

Future<bool> enableContextMenu() {
  return enableContextMenuWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
    writeRegistryEntry: _writeRegistryEntry,
  );
}

@visibleForTesting
Future<bool> disableContextMenuWithDeps({
  required TargetPlatform platform,
  required String executablePath,
  Map<String, String>? environment,
  Future<String?> Function(String shortcutPath)? readShortcutTarget,
  Future<bool> Function(String path)? fileExists,
  Future<void> Function(String path)? deleteFile,
  ReadRegistryCommandFn? readRegistryCommand,
  DeleteRegistryTreeFn? deleteRegistryTree,
}) async {
  try {
    if (platform != TargetPlatform.windows) {
      return false;
    }

    final normalizedExe = sanitizeWindowsExecutablePath(executablePath);
    if (normalizedExe == null) {
      _logger.warning('Invalid executablePath rejected for context menu removal');
      return false;
    }

    final readFn = readShortcutTarget ?? _readShortcutTargetPath;
    final existsFn = fileExists ?? ((path) => File(path).exists());
    final deleteFn = deleteFile ?? ((path) => File(path).delete());

    final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
    if (pulsePath != null && await existsFn(pulsePath)) {
      final pulseTarget = await readFn(pulsePath);
      final isBrokenOrEmpty = pulseTarget == null || pulseTarget.trim().isEmpty;
      if (isBrokenOrEmpty || sendToTargetPointsIntoSameDir(pulseTarget, normalizedExe)) {
        await deleteFn(pulsePath);
      }
    }

    final legacyPath = _resolveSendToShortcutPath(_windowsLegacyFileName, environment: environment);
    if (legacyPath != null && await existsFn(legacyPath)) {
      final legacyTarget = await readFn(legacyPath);
      if (legacyTarget != null && sendToTargetPointsIntoSameDir(legacyTarget, normalizedExe)) {
        await deleteFn(legacyPath);
      }
    }

    if (readRegistryCommand != null && deleteRegistryTree != null) {
      for (final shellKey in hkcuShellKeys) {
        final rawCmd = await readRegistryCommand(shellKey);
        if (rawCmd == null) {
          continue;
        }
        final cmdExe = extractExecutableFromRegistryCommand(rawCmd);
        final isBrokenOrEmpty = cmdExe == null || cmdExe.isEmpty;
        if (isBrokenOrEmpty || sendToTargetPointsIntoSameDir(cmdExe, normalizedExe)) {
          await deleteRegistryTree(shellKey);
        }
      }
    }

    return true;
  } catch (e) {
    _logger.warning('Failed to disable context menu: $e');
    return false;
  }
}

Future<bool> disableContextMenu() {
  return disableContextMenuWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
    readRegistryCommand: _readRegistryCommand,
    deleteRegistryTree: _deleteRegistryTree,
  );
}

@visibleForTesting
Future<bool> isContextMenuEnabledWithDeps({
  required TargetPlatform platform,
  String? executablePath,
  Map<String, String>? environment,
  Future<bool> Function(String path)? fileExists,
  ReadRegistryCommandFn? readRegistryCommand,
}) async {
  if (platform != TargetPlatform.windows) {
    return false;
  }

  final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
  if (pulsePath != null) {
    final existsFn = fileExists ?? ((path) => File(path).exists());
    if (await existsFn(pulsePath)) {
      return true;
    }
  }

  final normalizedExe = executablePath == null ? null : sanitizeWindowsExecutablePath(executablePath);
  if (normalizedExe != null && readRegistryCommand != null) {
    final rawCmd = await readRegistryCommand(hkcuFileShellKey);
    if (rawCmd != null) {
      final cmdExe = extractExecutableFromRegistryCommand(rawCmd);
      if (sendToTargetPointsIntoSameDir(cmdExe, normalizedExe)) {
        return true;
      }
    }
  }

  return false;
}

Future<bool> isContextMenuEnabled() {
  return isContextMenuEnabledWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
    readRegistryCommand: _readRegistryCommand,
  );
}

@visibleForTesting
Future<void> migrateContextMenuShortcutWithDeps({
  required TargetPlatform platform,
  required String executablePath,
  Map<String, String>? environment,
  Future<String?> Function(String shortcutPath)? readShortcutTarget,
  Future<bool> Function(String shortcutPath, String targetPath)? writeShortcut,
  Future<bool> Function(String path)? fileExists,
  Future<void> Function(String path)? deleteFile,
  ReadRegistryCommandFn? readRegistryCommand,
  WriteRegistryEntryFn? writeRegistryEntry,
}) async {
  if (platform != TargetPlatform.windows) {
    return;
  }
  final normalizedExe = sanitizeWindowsExecutablePath(executablePath);
  if (normalizedExe == null) {
    return;
  }

  final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
  final legacyPath = _resolveSendToShortcutPath(_windowsLegacyFileName, environment: environment);
  if (pulsePath == null) {
    return;
  }

  try {
    final readFn = readShortcutTarget ?? _readShortcutTargetPath;
    final writeFn = writeShortcut ?? _writeShortcutTargetPath;
    final existsFn = fileExists ?? ((path) => File(path).exists());
    final deleteFn = deleteFile ?? ((path) => File(path).delete());

    var hasCurrentSendTo = false;
    if (await existsFn(pulsePath)) {
      final target = await readFn(pulsePath);
      if (sendToTargetPointsIntoSameDir(target, normalizedExe)) {
        hasCurrentSendTo = true;
        if (!_sendToTargetMatchesExecutable(target, normalizedExe)) {
          await writeFn(pulsePath, normalizedExe);
        }
      }
    } else if (legacyPath != null && await existsFn(legacyPath)) {
      final target = await readFn(legacyPath);
      if (sendToTargetPointsIntoSameDir(target, normalizedExe)) {
        hasCurrentSendTo = await writeFn(pulsePath, normalizedExe);
        try {
          await deleteFn(legacyPath);
        } catch (e) {
          _logger.fine('Could not delete legacy SendTo shortcut during migration: $e');
        }
      }
    }

    if (readRegistryCommand != null && writeRegistryEntry != null) {
      for (final shellKey in hkcuShellKeys) {
        final rawCmd = await readRegistryCommand(shellKey);
        if (rawCmd != null) {
          final cmdExe = extractExecutableFromRegistryCommand(rawCmd);
          if (sendToTargetPointsIntoSameDir(cmdExe, normalizedExe) &&
              !_sendToTargetMatchesExecutable(cmdExe, normalizedExe)) {
            await writeRegistryEntry(shellKey, normalizedExe);
          }
        } else if (hasCurrentSendTo) {
          await writeRegistryEntry(shellKey, normalizedExe);
        }
      }
    }
  } catch (e) {
    _logger.warning('Failed to migrate context menu integration: $e');
  }
}

Future<void> migrateContextMenuShortcutIfNeeded() {
  return migrateContextMenuShortcutWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
    readRegistryCommand: _readRegistryCommand,
    writeRegistryEntry: _writeRegistryEntry,
  );
}
