import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/app_update/app_update_installer.dart';
import 'package:localsend_app/features/app_update/app_update_service.dart';
import 'package:localsend_app/features/app_update/github_release_client.dart';
import 'package:localsend_app/features/app_update/github_release_models.dart';
import 'package:localsend_app/features/app_update/release_notes_plain_text.dart';
import 'package:localsend_app/features/app_update/version_compare.dart';
import 'package:localsend_app/features/app_update/windows_updater_scripts.dart';
import 'package:path/path.dart' as p;

void main() {
  group('isReusableDownloadedPackage', () {
    test('missing or empty files are not reusable', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(exists: false, length: 0, expectedSize: 10),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(exists: true, length: 0, expectedSize: 10),
        isFalse,
      );
    });

    test('known size must match exactly', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(exists: true, length: 9, expectedSize: 10),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(exists: true, length: 10, expectedSize: 10),
        isTrue,
      );
    });

    test('unknown size treats a non-empty file as reusable', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(exists: true, length: 1024, expectedSize: 0),
        isTrue,
      );
    });
  });

  group('localDownloadFileName', () {
    test('isolates same apk name by release version', () {
      const asset = GithubReleaseAsset(
        name: 'app-release.apk',
        browserDownloadUrl: 'https://example.com/app-release.apk',
        size: 0,
        updatedAt: null,
      );
      const release140 = GithubReleaseInfo(
        tagName: 'v1.17.0',
        name: '1.17.0',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: null,
        assets: [],
      );
      const release141 = GithubReleaseInfo(
        tagName: 'v1.17.1',
        name: '1.17.1',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: null,
        assets: [],
      );
      expect(
        AppUpdateService.localDownloadFileName(release140, asset),
        isNot(AppUpdateService.localDownloadFileName(release141, asset)),
      );
      expect(AppUpdateService.localDownloadFileName(release141, asset), contains('1.17.1'));
    });
  });

  group('VersionCompare', () {
    test('parses prefixes and build numbers', () {
      expect(VersionCompare.parse('v1.2.3'), [1, 2, 3]);
      expect(VersionCompare.parse('1.2.3+10'), [1, 2, 3]);
      expect(VersionCompare.parse('2.0.0-beta'), [2, 0, 0]);
    });

    test('compares versions', () {
      expect(VersionCompare.isNewer('1.0.1', '1.0.0'), isTrue);
      expect(VersionCompare.isNewer('1.0.0', '1.0.0'), isFalse);
      expect(VersionCompare.compare('v2.0.0', '1.9.9'), greaterThan(0));
    });
  });

  group('pickAssetForPlatform', () {
    final assets = [
      const GithubReleaseAsset(
        name: 'LocalSend-1.17.0-android-arm64v8.apk',
        browserDownloadUrl: 'https://example.com/a.apk',
        size: 1,
        updatedAt: null,
      ),
      const GithubReleaseAsset(
        name: 'LocalSend-1.17.0-windows-x86-64.zip',
        browserDownloadUrl: 'https://example.com/w.zip',
        size: 2,
        updatedAt: null,
      ),
    ];

    test('android picks apk', () {
      expect(pickAssetForPlatform(assets, android: true, windows: false)?.name, contains('android'));
    });

    test('windows picks zip', () {
      expect(pickAssetForPlatform(assets, android: false, windows: true)?.name, contains('windows'));
    });

    test('picks PulseDrop branded assets too', () {
      final pulseAssets = [
        const GithubReleaseAsset(
          name: 'PulseDrop-1.18.0-android-arm64v8.apk',
          browserDownloadUrl: 'https://example.com/pd.apk',
          size: 1,
          updatedAt: null,
        ),
        const GithubReleaseAsset(
          name: 'PulseDrop-1.18.0-windows-x86-64.zip',
          browserDownloadUrl: 'https://example.com/pd.zip',
          size: 2,
          updatedAt: null,
        ),
      ];
      expect(pickAssetForPlatform(pulseAssets, android: true, windows: false)?.name, 'PulseDrop-1.18.0-android-arm64v8.apk');
      expect(pickAssetForPlatform(pulseAssets, android: false, windows: true)?.name, 'PulseDrop-1.18.0-windows-x86-64.zip');
    });
  });

  test('releaseNotesToPlainText strips html', () {
    expect(releaseNotesToPlainText('<p>Hello<br/>World</p>'), 'Hello\nWorld');
  });

  test('parseReleasesAtom reads tag and title', () {
    const atom = '''
<feed>
  <entry>
    <title>v1.17.1</title>
    <link rel="alternate" href="https://github.com/MikeKen-Ken/localsend/releases/tag/v1.17.1"/>
    <published>2026-09-18T00:00:00Z</published>
    <content type="html">Notes</content>
  </entry>
</feed>
''';
    final releases = parseReleasesAtom(atom, owner: 'MikeKen-Ken', repo: 'localsend');
    expect(releases, hasLength(1));
    expect(releases.first.versionLabel, '1.17.1');
  });

  group('AppUpdateInstaller.resolveWindowsPayload', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('pulsedrop_payload_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('prefers pulsedrop.exe at root even when current exe is legacy localsend_app.exe', () async {
      await File(p.join(tempDir.path, 'pulsedrop.exe')).writeAsString('new');
      await File(p.join(tempDir.path, 'localsend_app.exe')).writeAsString('old');

      final payload = await AppUpdateInstaller.resolveWindowsPayload(
        tempDir,
        preferredExeName: 'localsend_app.exe',
      );
      expect(payload.rootDir.path, tempDir.path);
      expect(payload.exeName, 'pulsedrop.exe');

      final root = await AppUpdateInstaller.resolveWindowsPayloadRoot(
        tempDir,
        exeFileName: 'localsend_app.exe',
      );
      expect(root.path, tempDir.path);
    });

    test('resolves nested directory containing pulsedrop.exe', () async {
      final nested = Directory(p.join(tempDir.path, 'Release'));
      await nested.create(recursive: true);
      await File(p.join(nested.path, 'pulsedrop.exe')).writeAsString('new');

      final payload = await AppUpdateInstaller.resolveWindowsPayload(
        tempDir,
        preferredExeName: 'localsend_app.exe',
      );
      expect(payload.rootDir.path, nested.path);
      expect(payload.exeName, 'pulsedrop.exe');
    });

    test('falls back to legacy localsend_app.exe when pulsedrop.exe is absent', () async {
      final nested = Directory(p.join(tempDir.path, 'Legacy'));
      await nested.create(recursive: true);
      await File(p.join(nested.path, 'localsend_app.exe')).writeAsString('legacy');

      final payload = await AppUpdateInstaller.resolveWindowsPayload(
        tempDir,
        preferredExeName: 'localsend_app.exe',
      );
      expect(payload.rootDir.path, nested.path);
      expect(payload.exeName, 'localsend_app.exe');
    });
  });

  group('windows updater scripts', () {
    test('remain strict ASCII and reference PulseDrop names', () {
      expect(windowsUpdaterScript.codeUnits.every((c) => c < 128), isTrue);
      expect(windowsRelaunchScript.codeUnits.every((c) => c < 128), isTrue);
      expect(windowsUpdaterScript, contains('pulsedrop_updater_'));
      expect(windowsUpdaterScript, contains('[System.IO.Path]::GetFullPath'));
      expect(windowsRelaunchScript, contains('pulsedrop_relaunch_'));
      expect(windowsRelaunchScript, contains('Start-PulseDropApp'));
    });

    test('preserves existing settings.json instead of overwriting user config', () {
      expect(windowsUpdaterScript, contains(r"$rel -ieq 'settings.json' -and (Test-Path -LiteralPath $dest)"));
      expect(windowsUpdaterScript, contains('Preserving existing settings.json'));
    });

    test('migrates matching SendTo shortcuts upon exe rename', () {
      expect(windowsUpdaterScript, contains(r"Join-Path $env:APPDATA 'Microsoft\Windows\SendTo'"));
      expect(windowsUpdaterScript, contains('LocalSend.lnk'));
      expect(windowsUpdaterScript, contains('PulseDrop.lnk'));
      expect(windowsUpdaterScript, contains('WScript.Shell'));
      expect(windowsUpdaterScript, contains(r'$pulseSc.TargetPath = $ExePath'));
    });
  });
}
