import 'dart:convert';
import 'dart:io';

import 'package:localsend_app/util/native/cmd_helper.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('WindowsFirewall');

const kWindowsFirewallRuleName = 'PulseDrop';

enum WindowsFirewallStatus {
  allowed,
  notConfigured,
  unsupported,
  unknown,
}

class WindowsFirewallState {
  final WindowsFirewallStatus status;
  final String? executablePath;
  final String? detail;
  final bool isBusy;
  final bool hasLegacyRuleInSameDir;

  const WindowsFirewallState({
    required this.status,
    this.executablePath,
    this.detail,
    this.isBusy = false,
    this.hasLegacyRuleInSameDir = false,
  });

  WindowsFirewallState copyWith({
    WindowsFirewallStatus? status,
    String? executablePath,
    String? detail,
    bool? isBusy,
    bool? hasLegacyRuleInSameDir,
  }) {
    return WindowsFirewallState(
      status: status ?? this.status,
      executablePath: executablePath ?? this.executablePath,
      detail: detail ?? this.detail,
      isBusy: isBusy ?? this.isBusy,
      hasLegacyRuleInSameDir: hasLegacyRuleInSameDir ?? this.hasLegacyRuleInSameDir,
    );
  }
}

typedef FirewallQueryRunner = Future<({int exitCode, String stdout, String stderr})> Function();
typedef FirewallElevatedRunner = Future<bool> Function(String script);

final _winEnvVarRegex = RegExp(r'%([^%]+)%');

/// Deep module managing language-independent Windows Firewall checks and
/// reversible per-executable allow rules (covering main + dynamic HTTP ports).
class WindowsFirewallHelper {
  final bool _isWindows;
  final String _executablePath;
  final FirewallQueryRunner _runQuery;
  final FirewallElevatedRunner _runElevated;
  final Map<String, String> _environment;

  WindowsFirewallHelper({
    bool? isWindows,
    String? executablePath,
    FirewallQueryRunner? runQuery,
    FirewallElevatedRunner? runElevated,
    Map<String, String>? environment,
  })  : _isWindows = isWindows ?? Platform.isWindows,
        _executablePath = executablePath ?? Platform.resolvedExecutable,
        _runQuery = runQuery ?? (() => _defaultQueryRunner(executablePath ?? Platform.resolvedExecutable)),
        _runElevated = runElevated ?? runWindowsPowerShellElevated,
        _environment = environment ?? Platform.environment;

  String get executablePath => _executablePath;

  static String _escapePowerShellSingleQuoted(String value) => value.replaceAll("'", "''");

  static List<String> _buildFirewallDisplayNames(String executablePath) {
    final exeBaseName = p.windows.basename(executablePath.trim());
    final seenLower = <String>{};
    final names = <String>[];
    for (final candidate in <String>[
      kWindowsFirewallRuleName,
      'LocalSend',
      if (exeBaseName.isNotEmpty) exeBaseName,
      'localsend_app.exe',
    ]) {
      if (seenLower.add(candidate.toLowerCase())) {
        names.add(candidate);
      }
    }
    return names;
  }

  static String buildQueryPowerShellScript(String executablePath) {
    final nameLiterals = _buildFirewallDisplayNames(executablePath).map((n) => "'${_escapePowerShellSingleQuoted(n)}'").join(', ');

    return '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
\$rules = @(Get-NetFirewallRule -DisplayName @($nameLiterals) -ErrorAction SilentlyContinue | ForEach-Object {
  \$f = \$_ | Get-NetFirewallApplicationFilter
  [PSCustomObject]@{
    DisplayName = \$_.DisplayName
    Enabled = \$_.Enabled.ToString()
    Direction = \$_.Direction.ToString()
    Action = \$_.Action.ToString()
    Profile = \$_.Profile.ToString()
    Program = \$f.Program
  }
})
if (\$rules.Count -eq 0) { '[]' } else { \$rules | ConvertTo-Json -Compress }
''';
  }

  static Future<({int exitCode, String stdout, String stderr})> _defaultQueryRunner(String executablePath) async {
    final encoded = encodePowerShellCommand(buildQueryPowerShellScript(executablePath));
    final result = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-EncodedCommand',
        encoded,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    return (
      exitCode: result.exitCode,
      stdout: result.stdout.toString(),
      stderr: result.stderr.toString(),
    );
  }

  /// Human-readable equivalent `netsh` commands displayed in the Troubleshoot preview.
  static List<String> buildAllowCommands(String executablePath) {
    final cleanPath = executablePath.trim();
    return [
      'netsh advfirewall firewall delete rule name="$kWindowsFirewallRuleName" >nul 2>&1',
      'netsh advfirewall firewall add rule name="$kWindowsFirewallRuleName" dir=in action=allow program="$cleanPath" enable=yes profile=any',
    ];
  }

  /// Human-readable equivalent `netsh` remove command.
  static List<String> buildRemoveCommands() {
    return [
      'netsh advfirewall firewall delete rule name="$kWindowsFirewallRuleName"',
    ];
  }

  /// Builds Unicode-safe PowerShell script for elevated rule creation (scoped by executable path).
  static String buildAllowPowerShellScript(String executablePath) {
    final cleanPath = p.windows.normalize(executablePath.trim().replaceAll('/', '\\'));
    final cleanDir = p.windows.dirname(cleanPath);
    final escapedPath = _escapePowerShellSingleQuoted(cleanPath);
    final escapedDir = _escapePowerShellSingleQuoted(cleanDir);
    final nameLiterals = _buildFirewallDisplayNames(cleanPath).map((n) => "'${_escapePowerShellSingleQuoted(n)}'").join(', ');
    return '''
\$targetPath = '$escapedPath'
\$targetDir = '$escapedDir'
Get-NetFirewallRule -DisplayName @($nameLiterals) -ErrorAction SilentlyContinue | Where-Object {
  \$prog = (\$_ | Get-NetFirewallApplicationFilter).Program
  if ([string]::IsNullOrWhiteSpace(\$prog)) { return \$false }
  \$expanded = [System.Environment]::ExpandEnvironmentVariables(\$prog).Replace('/', '\\').Trim()
  \$parentDir = Split-Path -Parent \$expanded
  \$expanded -ieq \$targetPath -or (-not [string]::IsNullOrWhiteSpace(\$parentDir) -and \$parentDir -ieq \$targetDir)
} | Remove-NetFirewallRule -ErrorAction SilentlyContinue
New-NetFirewallRule -DisplayName '$kWindowsFirewallRuleName' -Direction Inbound -Action Allow -Program \$targetPath -Profile Any -Enabled True | Out-Null
''';
  }

  /// Builds Unicode-safe PowerShell script for reversible rule removal (scoped by executable path when given).
  static String buildRemovePowerShellScript([String? executablePath]) {
    final raw = executablePath?.trim();
    if (raw != null && raw.isNotEmpty) {
      final cleanPath = p.windows.normalize(raw.replaceAll('/', '\\'));
      final cleanDir = p.windows.dirname(cleanPath);
      final escapedPath = _escapePowerShellSingleQuoted(cleanPath);
      final escapedDir = _escapePowerShellSingleQuoted(cleanDir);
      final nameLiterals = _buildFirewallDisplayNames(cleanPath).map((n) => "'${_escapePowerShellSingleQuoted(n)}'").join(', ');
      return '''
\$targetPath = '$escapedPath'
\$targetDir = '$escapedDir'
Get-NetFirewallRule -DisplayName @($nameLiterals) -ErrorAction SilentlyContinue | Where-Object {
  \$prog = (\$_ | Get-NetFirewallApplicationFilter).Program
  if ([string]::IsNullOrWhiteSpace(\$prog)) { return \$false }
  \$expanded = [System.Environment]::ExpandEnvironmentVariables(\$prog).Replace('/', '\\').Trim()
  \$parentDir = Split-Path -Parent \$expanded
  \$expanded -ieq \$targetPath -or (-not [string]::IsNullOrWhiteSpace(\$parentDir) -and \$parentDir -ieq \$targetDir)
} | Remove-NetFirewallRule -ErrorAction SilentlyContinue
''';
    }
    return "Remove-NetFirewallRule -DisplayName '$kWindowsFirewallRuleName' -ErrorAction SilentlyContinue";
  }

  /// Parses PowerShell `Get-NetFirewallRule` JSON output regardless of OS UI locale.
  ///
  /// Handles single JSON object vs JSON array and expands Windows `%ENV_VAR%` tokens
  /// in rule `Program` paths before comparing against [executablePath].
  static WindowsFirewallStatus parseFirewallQueryJson(
    String rawJson,
    String executablePath, {
    Map<String, String>? environment,
  }) {
    return parseFirewallQueryDetails(
      rawJson,
      executablePath,
      environment: environment,
    ).status;
  }

  /// Parses PowerShell `Get-NetFirewallRule` JSON output and also reports whether
  /// any enabled inbound rule exists for a different executable in the exact same directory.
  static ({WindowsFirewallStatus status, bool hasLegacyRuleInSameDir}) parseFirewallQueryDetails(
    String rawJson,
    String executablePath, {
    Map<String, String>? environment,
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      return (status: WindowsFirewallStatus.notConfigured, hasLegacyRuleInSameDir: false);
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return (status: WindowsFirewallStatus.unknown, hasLegacyRuleInSameDir: false);
    }

    final List<dynamic> entries;
    if (decoded is List) {
      entries = decoded;
    } else if (decoded is Map) {
      entries = [decoded];
    } else {
      return (status: WindowsFirewallStatus.notConfigured, hasLegacyRuleInSameDir: false);
    }

    final env = environment ?? const <String, String>{};
    final expectedPath = _normalizeExecutablePath(executablePath, env);
    final expectedDir = p.windows.dirname(expectedPath);
    var hasMatchingAllow = false;
    var hasBlockingRule = false;
    var hasLegacyRuleInSameDir = false;

    for (final entry in entries) {
      if (entry is! Map) {
        continue;
      }
      if (!_isTrue(entry['Enabled']) || !_isInbound(entry['Direction'])) {
        continue;
      }
      final rawProgram = entry['Program']?.toString();
      if (rawProgram == null || rawProgram.trim().isEmpty) {
        continue;
      }
      final normProgram = _normalizeExecutablePath(rawProgram, env);
      if (normProgram == expectedPath) {
        if (_isBlock(entry['Action'])) {
          if (!entry.containsKey('Profile') || entry['Profile'] == null || _coversPrivateAndPublic(entry['Profile'])) {
            // Explicit Windows Firewall Block overrides Allow rules.
            hasBlockingRule = true;
          }
          continue;
        }
        if (_isAllow(entry['Action'])) {
          if (!entry.containsKey('Profile') || entry['Profile'] == null || _coversPrivateAndPublic(entry['Profile'])) {
            hasMatchingAllow = true;
          }
        }
      } else if (p.windows.dirname(normProgram) == expectedDir) {
        hasLegacyRuleInSameDir = true;
      }
    }

    final status = (hasMatchingAllow && !hasBlockingRule) ? WindowsFirewallStatus.allowed : WindowsFirewallStatus.notConfigured;
    return (status: status, hasLegacyRuleInSameDir: hasLegacyRuleInSameDir);
  }

  static String _expandEnvVars(String input, Map<String, String> env) {
    if (!input.contains('%') || env.isEmpty) {
      return input;
    }
    final upperMap = <String, String>{
      for (final e in env.entries) e.key.toUpperCase(): e.value,
    };
    return input.replaceAllMapped(_winEnvVarRegex, (m) {
      final key = m.group(1)!.toUpperCase();
      return upperMap[key] ?? m.group(0)!;
    });
  }

  static String _normalizeExecutablePath(String rawPath, Map<String, String> env) {
    final expanded = _expandEnvVars(rawPath.trim(), env);
    return p.windows.normalize(expanded.replaceAll('/', '\\')).toLowerCase();
  }

  static bool _isTrue(dynamic value) {
    if (value is bool) return value;
    if (value is int) return value == 1;
    final s = value?.toString().trim().toLowerCase();
    return s == 'true' || s == '1';
  }

  static bool _isInbound(dynamic value) {
    if (value is int) return value == 1;
    final s = value?.toString().trim().toLowerCase();
    return s == 'inbound' || s == '1';
  }

  static bool _isAllow(dynamic value) {
    if (value is int) return value == 2;
    final s = value?.toString().trim().toLowerCase();
    return s == 'allow' || s == '2';
  }

  static bool _isBlock(dynamic value) {
    if (value is int) return value == 4;
    final s = value?.toString().trim().toLowerCase();
    return s == 'block' || s == '4';
  }

  static bool _coversPrivateAndPublic(dynamic value) {
    if (value is int) {
      // Windows NET_FW_PROFILE2 bitmask: Domain=1, Private=2, Public=4, All=0x7FFFFFFF (0/Any also allowed).
      return value == 0 || (value & 6) == 6;
    }
    final normalized = value.toString().trim().toLowerCase();
    if (normalized.isEmpty || normalized == 'any' || normalized == '0') {
      return true;
    }
    final tokens = normalized.split(RegExp(r'[\s,|]+')).where((e) => e.isNotEmpty).toSet();
    if (tokens.contains('any')) {
      return true;
    }
    return tokens.contains('private') && tokens.contains('public');
  }

  Future<WindowsFirewallState> checkStatus() async {
    if (!_isWindows) {
      return const WindowsFirewallState(status: WindowsFirewallStatus.unsupported);
    }

    try {
      final result = await _runQuery();
      if (result.exitCode != 0) {
        _logger.warning('Firewall status query failed (${result.exitCode}): ${result.stderr}');
        return WindowsFirewallState(
          status: WindowsFirewallStatus.unknown,
          executablePath: _executablePath,
          detail: result.stderr.trim().isEmpty ? null : result.stderr.trim(),
        );
      }

      final details = parseFirewallQueryDetails(
        result.stdout,
        _executablePath,
        environment: _environment,
      );
      return WindowsFirewallState(
        status: details.status,
        executablePath: _executablePath,
        hasLegacyRuleInSameDir: details.hasLegacyRuleInSameDir,
      );
    } catch (e) {
      _logger.warning('Firewall status query error', e);
      return WindowsFirewallState(
        status: WindowsFirewallStatus.unknown,
        executablePath: _executablePath,
        detail: e.toString(),
      );
    }
  }

  Future<WindowsFirewallState> allowApp() async {
    if (!_isWindows) {
      return const WindowsFirewallState(status: WindowsFirewallStatus.unsupported);
    }
    final ok = await _runElevated(buildAllowPowerShellScript(_executablePath));
    final refreshed = await checkStatus();
    if (!ok && refreshed.status != WindowsFirewallStatus.allowed) {
      return refreshed.copyWith(detail: refreshed.detail ?? 'Elevation canceled or failed');
    }
    return refreshed;
  }

  Future<WindowsFirewallState> removeRules() async {
    if (!_isWindows) {
      return const WindowsFirewallState(status: WindowsFirewallStatus.unsupported);
    }
    final ok = await _runElevated(buildRemovePowerShellScript(_executablePath));
    final refreshed = await checkStatus();
    if (!ok && refreshed.status == WindowsFirewallStatus.allowed) {
      return refreshed.copyWith(detail: refreshed.detail ?? 'Elevation canceled or failed');
    }
    return refreshed;
  }
}
