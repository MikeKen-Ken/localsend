import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/cmd_helper.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('ContextMenuHelper');

const _windowsFileName = 'PulseDrop';
const _windowsLegacyFileName = 'LocalSend';

String _escapePsSingleQuoted(String value) => value.replaceAll("'", "''");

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
}) async {
  if (platform != TargetPlatform.windows) {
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

    final created = await writeFn(pulsePath, executablePath);

    final legacyPath = _resolveSendToShortcutPath(_windowsLegacyFileName, environment: environment);
    if (legacyPath != null && await existsFn(legacyPath)) {
      final legacyTarget = await readFn(legacyPath);
      if (sendToTargetPointsIntoSameDir(legacyTarget, executablePath)) {
        try {
          await deleteFn(legacyPath);
        } catch (_) {}
      }
    }
    return created;
  } catch (e) {
    _logger.severe('Failed to enable context menu: $e');
    return false;
  }
}

Future<bool> enableContextMenu() {
  return enableContextMenuWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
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
}) async {
  try {
    if (platform != TargetPlatform.windows) {
      return false;
    }

    final readFn = readShortcutTarget ?? _readShortcutTargetPath;
    final existsFn = fileExists ?? ((path) => File(path).exists());
    final deleteFn = deleteFile ?? ((path) => File(path).delete());

    final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
    if (pulsePath != null && await existsFn(pulsePath)) {
      final pulseTarget = await readFn(pulsePath);
      final isBrokenOrEmpty = pulseTarget == null || pulseTarget.trim().isEmpty;
      if (isBrokenOrEmpty || sendToTargetPointsIntoSameDir(pulseTarget, executablePath)) {
        await deleteFn(pulsePath);
      }
    }

    final legacyPath = _resolveSendToShortcutPath(_windowsLegacyFileName, environment: environment);
    if (legacyPath != null && await existsFn(legacyPath)) {
      final legacyTarget = await readFn(legacyPath);
      if (legacyTarget != null && sendToTargetPointsIntoSameDir(legacyTarget, executablePath)) {
        await deleteFn(legacyPath);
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
  );
}

@visibleForTesting
Future<bool> isContextMenuEnabledWithDeps({
  required TargetPlatform platform,
  Map<String, String>? environment,
  Future<bool> Function(String path)? fileExists,
}) async {
  if (platform != TargetPlatform.windows) {
    return false;
  }
  final pulsePath = _resolveSendToShortcutPath(_windowsFileName, environment: environment);
  if (pulsePath == null) {
    return false;
  }
  final existsFn = fileExists ?? ((path) => File(path).exists());
  return await existsFn(pulsePath);
}

Future<bool> isContextMenuEnabled() {
  return isContextMenuEnabledWithDeps(
    platform: defaultTargetPlatform,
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
}) async {
  if (platform != TargetPlatform.windows) {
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

    if (await existsFn(pulsePath)) {
      final target = await readFn(pulsePath);
      if (sendToTargetPointsIntoSameDir(target, executablePath) &&
          !_sendToTargetMatchesExecutable(target, executablePath)) {
        await writeFn(pulsePath, executablePath);
      }
    } else if (legacyPath != null && await existsFn(legacyPath)) {
      final target = await readFn(legacyPath);
      if (sendToTargetPointsIntoSameDir(target, executablePath)) {
        await writeFn(pulsePath, executablePath);
        try {
          await deleteFn(legacyPath);
        } catch (e) {
          _logger.fine('Could not delete legacy SendTo shortcut during migration: $e');
        }
      }
    }
  } catch (e) {
    _logger.warning('Failed to migrate SendTo context menu shortcut: $e');
  }
}

Future<void> migrateContextMenuShortcutIfNeeded() {
  return migrateContextMenuShortcutWithDeps(
    platform: defaultTargetPlatform,
    executablePath: Platform.resolvedExecutable,
  );
}
