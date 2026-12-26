import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/native/cmd_helper.dart';
import 'package:logging/logging.dart';

final _logger = Logger('ContextMenuHelper');

String _escapePsSingleQuoted(String value) => value.replaceAll("'", "''");

Future<bool> enableContextMenu() async {
  if (defaultTargetPlatform != TargetPlatform.windows) {
    return false;
  }

  try {
    final targetPath = _escapePsSingleQuoted(Platform.resolvedExecutable);
    final shortcutFile = _escapePsSingleQuoted(_getWindowsFilePath(_windowsFileName));
    final String script = '''
\$TargetPath = '$targetPath'
\$ShortcutFile = '$shortcutFile'
\$WScriptShell = New-Object -ComObject WScript.Shell
\$Shortcut = \$WScriptShell.CreateShortcut(\$ShortcutFile)
\$Shortcut.TargetPath = \$TargetPath
\$Shortcut.Save()
''';
    final encoded = encodePowerShellCommand(script);
    final result = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded],
    );
    if (result.exitCode != 0 || (result.stderr != null && result.stderr!.toString().trim().isNotEmpty)) {
      throw Exception('Failed to create shortcut: ${result.stderr}');
    }
    final legacyFile = File(_getWindowsFilePath('LocalSend'));
    if (await legacyFile.exists()) {
      try {
        await legacyFile.delete();
      } catch (_) {}
    }
    return await File(_getWindowsFilePath(_windowsFileName)).exists();
  } catch (e) {
    _logger.severe('Failed to enable context menu: $e');
    return false;
  }
}

Future<bool> disableContextMenu() async {
  try {
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        for (final name in [_windowsFileName, 'LocalSend']) {
          final file = File(_getWindowsFilePath(name));
          if (await file.exists()) {
            await file.delete();
          }
        }
        return true;
      default:
        return false;
    }
  } catch (e) {
    return false;
  }
}

Future<bool> isContextMenuEnabled() async {
  switch (defaultTargetPlatform) {
    case TargetPlatform.windows:
      return await File(_getWindowsFilePath(_windowsFileName)).exists();
    default:
      return false;
  }
}

const _windowsFileName = 'PulseDrop';

String _getWindowsFilePath(String appName) {
  final appData = Platform.environment['APPDATA'];
  return '$appData/Microsoft/Windows/SendTo/$appName.lnk';
}
