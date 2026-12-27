import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/native/cmd_helper.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

String _decodeUtf16LeBase64(String base64Text) {
  final bytes = base64Decode(base64Text);
  final units = Uint16List(bytes.length ~/ 2);
  for (var i = 0; i < units.length; i++) {
    units[i] = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
  }
  return String.fromCharCodes(units);
}

void main() {
  group('WindowsFirewallHelper command & script builders', () {
    test('builds idempotent allow commands quoting executable paths with spaces', () {
      const exePath = r'C:\Program Files\PulseDrop\pulsedrop.exe';
      final cmds = WindowsFirewallHelper.buildAllowCommands(exePath);

      expect(cmds, hasLength(2));
      expect(cmds[0], contains('delete rule name="PulseDrop"'));
      expect(cmds[1], contains('add rule name="PulseDrop"'));
      expect(cmds[1], contains('dir=in'));
      expect(cmds[1], contains('action=allow'));
      expect(cmds[1], contains('program="$exePath"'));
      expect(cmds[1], contains('profile=any'));
    });

    test('builds remove commands targeting PulseDrop rule', () {
      final cmds = WindowsFirewallHelper.buildRemoveCommands();
      expect(cmds, ['netsh advfirewall firewall delete rule name="PulseDrop"']);
    });

    test('encodes PowerShell allow & query scripts losslessly in UTF-16LE for Chinese/non-ASCII paths', () {
      const chineseExePath = r"D:\下载测试\O'Connor\PulseDrop\pulsedrop.exe";
      final allowScript = WindowsFirewallHelper.buildAllowPowerShellScript(chineseExePath);
      final decodedAllow = _decodeUtf16LeBase64(encodePowerShellCommand(allowScript));
      expect(decodedAllow, contains(r"D:\下载测试\O''Connor\PulseDrop\pulsedrop.exe"));
      expect(decodedAllow, contains("New-NetFirewallRule -DisplayName 'PulseDrop'"));
      expect(decodedAllow, contains('Get-NetFirewallApplicationFilter'));

      final removeScript = WindowsFirewallHelper.buildRemovePowerShellScript(chineseExePath);
      final decodedRemove = _decodeUtf16LeBase64(encodePowerShellCommand(removeScript));
      expect(decodedRemove, contains(r"D:\下载测试\O''Connor\PulseDrop\pulsedrop.exe"));
      expect(decodedRemove, contains('Get-NetFirewallApplicationFilter'));

      final queryScript = WindowsFirewallHelper.buildQueryPowerShellScript(chineseExePath);
      final decodedQuery = _decodeUtf16LeBase64(encodePowerShellCommand(queryScript));
      expect(
        decodedQuery,
        contains("Get-NetFirewallRule -DisplayName @('PulseDrop', 'LocalSend', 'pulsedrop.exe', 'localsend_app.exe')"),
      );
      expect(decodedQuery, contains('[System.Text.Encoding]::UTF8'));
      expect(decodedQuery, contains('DisplayName = \$_.DisplayName'));
    });

    test('allow and remove scripts expand env vars and scope by exact parent directory', () {
      const exePath = r'C:\Apps\PulseDrop\pulsedrop.exe';
      final allowScript = WindowsFirewallHelper.buildAllowPowerShellScript(exePath);
      expect(allowScript, contains("DisplayName @('PulseDrop', 'LocalSend', 'pulsedrop.exe', 'localsend_app.exe')"));
      expect(allowScript, contains('[System.Environment]::ExpandEnvironmentVariables'));
      expect(allowScript, contains(r'$parentDir = Split-Path -Parent $expanded'));
      expect(allowScript, contains(r'$parentDir -ieq $targetDir'));
      expect(allowScript, contains("New-NetFirewallRule -DisplayName 'PulseDrop'"));

      final removeScript = WindowsFirewallHelper.buildRemovePowerShellScript(exePath);
      expect(removeScript, contains("DisplayName @('PulseDrop', 'LocalSend', 'pulsedrop.exe', 'localsend_app.exe')"));
      expect(removeScript, contains(r'$parentDir -ieq $targetDir'));
      expect(removeScript, contains('Remove-NetFirewallRule'));

      // Deduplicates when exe basename is already localsend_app.exe
      final legacyAllowScript = WindowsFirewallHelper.buildAllowPowerShellScript(r'C:\Apps\PulseDrop\localsend_app.exe');
      expect(legacyAllowScript, contains("DisplayName @('PulseDrop', 'LocalSend', 'localsend_app.exe')"));

      // Null/empty path fallback removes PulseDrop display name only
      expect(
        WindowsFirewallHelper.buildRemovePowerShellScript(),
        "Remove-NetFirewallRule -DisplayName 'PulseDrop' -ErrorAction SilentlyContinue",
      );
    });
  });

  group('WindowsFirewallHelper.parseFirewallQueryDetails', () {
    const exePath = r'C:\Program Files\PulseDrop\pulsedrop.exe';

    test('detects hasLegacyRuleInSameDir for other exe in exact same directory while isolating subdirs and other installs', () {
      const sameDirLegacyJson = '''
[
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"%ProgramFiles%\\\\PulseDrop\\\\localsend_app.exe"}
]
''';
      final legacyDetails = WindowsFirewallHelper.parseFirewallQueryDetails(
        sameDirLegacyJson,
        exePath,
        environment: const {'ProgramFiles': r'C:\Program Files'},
      );
      expect(legacyDetails.status, WindowsFirewallStatus.notConfigured);
      expect(legacyDetails.hasLegacyRuleInSameDir, isTrue);

      // Rules in separate directories or subdirectories must NOT trigger hasLegacyRuleInSameDir
      const isolatedDirsJson = '''
[
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\LocalSend\\\\localsend_app.exe"},
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\sub\\\\localsend_app.exe"},
  {"Enabled":"False","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\localsend_app.exe"},
  {"Enabled":"True","Direction":"Outbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\localsend_app.exe"}
]
''';
      final isolatedDetails = WindowsFirewallHelper.parseFirewallQueryDetails(isolatedDirsJson, exePath);
      expect(isolatedDetails.status, WindowsFirewallStatus.notConfigured);
      expect(isolatedDetails.hasLegacyRuleInSameDir, isFalse);

      // Exact match + same-dir legacy rule reports allowed + hasLegacyRuleInSameDir=true
      const mixedJson = '''
[
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"},
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\localsend_app.exe"}
]
''';
      final mixedDetails = WindowsFirewallHelper.parseFirewallQueryDetails(mixedJson, exePath);
      expect(mixedDetails.status, WindowsFirewallStatus.allowed);
      expect(mixedDetails.hasLegacyRuleInSameDir, isTrue);
    });
  });

  group('WindowsFirewallHelper.parseFirewallQueryJson', () {
    const exePath = r'C:\Program Files\PulseDrop\pulsedrop.exe';

    test('parses single JSON object returned by PowerShell ConvertTo-Json', () {
      const jsonOutput = '''
{"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(jsonOutput, exePath),
        WindowsFirewallStatus.allowed,
      );
    });

    test('parses JSON array, expands %ProgramFiles%, and ignores disabled/mismatched rules', () {
      const jsonArray = '''
[
  {"Enabled":"False","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"},
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"D:\\\\Other\\\\pulsedrop.exe"},
  {"Enabled":true,"Direction":1,"Action":2,"Program":"%ProgramFiles%\\\\PulseDrop\\\\pulsedrop.exe"}
]
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(
          jsonArray,
          exePath,
          environment: const {'ProgramFiles': r'C:\Program Files'},
        ),
        WindowsFirewallStatus.allowed,
      );
    });

    test('returns notConfigured for empty array, disabled rule, or different executable', () {
      expect(WindowsFirewallHelper.parseFirewallQueryJson('[]', exePath), WindowsFirewallStatus.notConfigured);
      expect(WindowsFirewallHelper.parseFirewallQueryJson('', exePath), WindowsFirewallStatus.notConfigured);

      const differentExe = '''
{"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Old\\\\localsend_app.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(differentExe, exePath),
        WindowsFirewallStatus.notConfigured,
      );

      const disabledRule = '''
{"Enabled":"False","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(disabledRule, exePath),
        WindowsFirewallStatus.notConfigured,
      );

      const explicitBlockOverridesAllow = '''
[
  {"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"},
  {"Enabled":"True","Direction":"Inbound","Action":"Block","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
]
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(explicitBlockOverridesAllow, exePath),
        WindowsFirewallStatus.notConfigured,
      );

      const privateOnly = '''
{"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Private","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(privateOnly, exePath),
        WindowsFirewallStatus.notConfigured,
      );

      const privateAndPublic = '''
{"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Private, Public","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(privateAndPublic, exePath),
        WindowsFirewallStatus.allowed,
      );

      const anyProfile = '''
{"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}
''';
      expect(
        WindowsFirewallHelper.parseFirewallQueryJson(anyProfile, exePath),
        WindowsFirewallStatus.allowed,
      );
    });
  });

  group('WindowsFirewallHelper & WindowsFirewallService lifecycle', () {
    test('returns unsupported on non-Windows platforms without invoking process', () async {
      var called = false;
      final helper = WindowsFirewallHelper(
        isWindows: false,
        executablePath: r'C:\App\pulsedrop.exe',
        runQuery: () async {
          called = true;
          return (exitCode: 0, stdout: '[]', stderr: '');
        },
        runElevated: (_) async => true,
      );

      final state = await helper.checkStatus();
      expect(state.status, WindowsFirewallStatus.unsupported);
      expect(called, false);
    });

    test('checkStatus returns unknown when PowerShell query fails', () async {
      final helper = WindowsFirewallHelper(
        isWindows: true,
        executablePath: r'C:\App\pulsedrop.exe',
        runQuery: () async => (exitCode: 1, stdout: '', stderr: 'access denied'),
        runElevated: (_) async => true,
      );

      final state = await helper.checkStatus();
      expect(state.status, WindowsFirewallStatus.unknown);
    });

    test('checkStatus populates hasLegacyRuleInSameDir with env expansion', () async {
      final helper = WindowsFirewallHelper(
        isWindows: true,
        executablePath: r'C:\Program Files\PulseDrop\pulsedrop.exe',
        environment: const {'ProgramFiles': r'C:\Program Files'},
        runQuery: () async => (
          exitCode: 0,
          stdout:
              '{"Enabled":"True","Direction":"Inbound","Action":"Allow","Profile":"Any","Program":"%ProgramFiles%\\\\PulseDrop\\\\localsend_app.exe"}',
          stderr: '',
        ),
        runElevated: (_) async => true,
      );

      final state = await helper.checkStatus();
      expect(state.status, WindowsFirewallStatus.notConfigured);
      expect(state.hasLegacyRuleInSameDir, isTrue);
    });

    test('allowApp and removeRules invoke PowerShell scripts and refresh status', () async {
      var currentStatusJson = '[]';
      final capturedScripts = <String>[];

      final helper = WindowsFirewallHelper(
        isWindows: true,
        executablePath: r'D:\下载\PulseDrop\pulsedrop.exe',
        runQuery: () async => (exitCode: 0, stdout: currentStatusJson, stderr: ''),
        runElevated: (script) async {
          capturedScripts.add(script);
          if (script.contains('New-NetFirewallRule')) {
            currentStatusJson =
                '{"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"D:\\\\下载\\\\PulseDrop\\\\pulsedrop.exe"}';
          } else if (script.contains('Remove-NetFirewallRule')) {
            currentStatusJson = '[]';
          }
          return true;
        },
      );

      final initial = await helper.checkStatus();
      expect(initial.status, WindowsFirewallStatus.notConfigured);

      final allowed = await helper.allowApp();
      expect(allowed.status, WindowsFirewallStatus.allowed);
      expect(capturedScripts.first, contains(r'D:\下载\PulseDrop\pulsedrop.exe'));

      final removed = await helper.removeRules();
      expect(removed.status, WindowsFirewallStatus.notConfigured);
      expect(capturedScripts.last, contains(r'D:\下载\PulseDrop\pulsedrop.exe'));
      expect(capturedScripts.last, contains('Remove-NetFirewallRule'));
    });

    test('WindowsFirewallService guards against concurrent re-entrant elevation calls', () async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        var elevatedCalls = 0;
        var allowed = false;
        final helper = WindowsFirewallHelper(
          isWindows: true,
          executablePath: r'C:\App\pulsedrop.exe',
          runQuery: () async => (
            exitCode: 0,
            stdout: allowed
                ? '{"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"C:\\\\App\\\\pulsedrop.exe"}'
                : '[]',
            stderr: '',
          ),
          runElevated: (script) async {
            elevatedCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 50));
            allowed = script.contains('New-NetFirewallRule');
            return true;
          },
        );

        final container = RefenaContainer(
          overrides: [
            windowsFirewallProvider.overrideWithNotifier((_) => WindowsFirewallService(helper: helper)),
          ],
        );
        addTearDown(container.disposeContainer);

        // Wait for initial microtask refresh to settle
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(container.read(windowsFirewallProvider).status, WindowsFirewallStatus.notConfigured);

        // Fire two concurrent allowApp() calls: second must be dropped by isBusy guard
        final future1 = container.notifier(windowsFirewallProvider).allowApp();
        final future2 = container.notifier(windowsFirewallProvider).allowApp();
        await Future.wait([future1, future2]);

        expect(elevatedCalls, 1);
        expect(container.read(windowsFirewallProvider).status, WindowsFirewallStatus.allowed);
        expect(container.read(windowsFirewallProvider).isBusy, false);
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
      }
    });
  });
}
