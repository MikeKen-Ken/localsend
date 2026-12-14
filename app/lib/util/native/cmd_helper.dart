import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

final _logger = Logger('CmdHelper');

/// Encodes a PowerShell script as UTF-16LE Base64 for `powershell.exe -EncodedCommand`.
///
/// This bypasses `cmd.exe` OEM codepage (e.g. CP936/GBK) mangling and nested-quote
/// issues when paths contain Chinese/non-ASCII characters, spaces, or `%`.
String encodePowerShellCommand(String script) {
  final units = script.codeUnits;
  final bytes = Uint8List(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    bytes[i * 2] = unit & 0xFF;
    bytes[i * 2 + 1] = (unit >> 8) & 0xFF;
  }
  return base64Encode(bytes);
}

/// Runs a PowerShell [script] silently in an elevated Windows process and waits for completion.
Future<bool> runWindowsPowerShellElevated(String script) async {
  if (!Platform.isWindows || script.trim().isEmpty) {
    return false;
  }

  try {
    final innerEncoded = encodePowerShellCommand(script);
    final launcherScript =
        "\$p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', '$innerEncoded') -Verb RunAs -Wait -PassThru -WindowStyle Hidden; if (\$null -eq \$p) { exit 1 }; exit \$p.ExitCode";
    final result = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encodePowerShellCommand(launcherScript),
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    return result.exitCode == 0;
  } catch (e) {
    _logger.warning('Could not run elevated PowerShell command', e);
    return false;
  }
}
