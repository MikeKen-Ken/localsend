import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/app_update/app_update_constants.dart';
import 'package:localsend_app/features/app_update/app_update_installer.dart';
import 'package:localsend_app/features/app_update/app_update_service.dart';
import 'package:localsend_app/features/app_update/github_release_client.dart';
import 'package:localsend_app/features/app_update/github_release_models.dart';
import 'package:localsend_app/features/app_update/release_notes_plain_text.dart';
import 'package:localsend_app/features/app_update/version_compare.dart';
import 'package:localsend_app/features/app_update/windows_updater_scripts.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAppUpdateInstaller extends AppUpdateInstaller {
  _FakeAppUpdateInstaller({
    this.onInstallAndroidApk,
    this.onApplyWindowsZipUpdate,
  });

  final Future<void> Function(File apkFile)? onInstallAndroidApk;
  final Future<void> Function(
    Directory extractedDir, {
    String? receiptPath,
    Future<void> Function()? beforeExit,
  })?
  onApplyWindowsZipUpdate;

  int androidInstallCalls = 0;
  int extractZipCalls = 0;
  int applyWindowsCalls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<void> installAndroidApk(File apkFile) async {
    androidInstallCalls++;
    if (onInstallAndroidApk != null) {
      await onInstallAndroidApk!(apkFile);
    }
  }

  @override
  Future<Directory> extractZip(File zipFile) async {
    extractZipCalls++;
    return zipFile.parent;
  }

  @override
  Future<void> applyWindowsZipUpdate(
    Directory extractedDir, {
    String? receiptPath,
    Future<void> Function()? beforeExit,
  }) async {
    applyWindowsCalls++;
    if (onApplyWindowsZipUpdate != null) {
      await onApplyWindowsZipUpdate!(
        extractedDir,
        receiptPath: receiptPath,
        beforeExit: beforeExit,
      );
    }
  }
}

Uint8List _buildZipBytes(List<ArchiveFile> files) {
  final archive = Archive();
  for (final file in files) {
    archive.add(file);
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

Uint8List _buildZipWithSymlinkEntry(String linkName, String target) {
  final targetBytes = utf8.encode(target);
  final file = ArchiveFile(linkName, targetBytes.length, targetBytes)..mode = 0xa1ff;
  final raw = _buildZipBytes([file]);
  // Patch central directory header PK\x01\x02 versionMadeBy OS byte from 0 (MSDOS) to 3 (Unix)
  // so ZipDecoder recognizes mode 0xa000 as a symlink.
  final patched = Uint8List.fromList(raw);
  for (var i = 0; i <= patched.length - 6; i++) {
    if (patched[i] == 0x50 && patched[i + 1] == 0x4b && patched[i + 2] == 0x01 && patched[i + 3] == 0x02) {
      patched[i + 5] = 0x03;
    }
  }
  return patched;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  const validHashA = 'a1b2c3d4e5f60718293a4b5c6d7e8f90112233445566778899aabbccddeeff00';
  const validHashB = '00ffeeddccbbaa9988776655443322110099887766554433221100ffeeddccbb';

  group('isReusableDownloadedPackage', () {
    test('missing or empty files are not reusable', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: false,
          length: 0,
          expectedSize: 10,
          actualSha256: validHashA,
          expectedSha256: validHashA,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 0,
          expectedSize: 10,
          actualSha256: validHashA,
          expectedSha256: validHashA,
        ),
        isFalse,
      );
    });

    test('known size must match exactly', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 9,
          expectedSize: 10,
          actualSha256: validHashA,
          expectedSha256: validHashA,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 10,
          expectedSize: 10,
          actualSha256: validHashA,
          expectedSha256: validHashA.toUpperCase(),
        ),
        isTrue,
      );
    });

    test('rejects expectedSize == 0 without verified matching sha256', () {
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 1024,
          expectedSize: 0,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 1024,
          expectedSize: 0,
          actualSha256: validHashA,
          expectedSha256: validHashB,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isReusableDownloadedPackage(
          exists: true,
          length: 1024,
          expectedSize: 0,
          actualSha256: validHashA,
          expectedSha256: validHashA,
        ),
        isTrue,
      );
    });
  });

  group('parseSha256Sums', () {
    test('parses standard, binary marker, relative paths, and ignores comments/malformed lines', () {
      final parsed = parseSha256Sums('''
# comment line

${validHashA.toUpperCase()}  PulseDrop-1.19.8-windows-x86-64.zip
$validHashB *./subdir/PulseDrop-1.19.8-android-arm64v8.apk
not-a-valid-line
1234  too-short.zip
''');
      expect(parsed, {
        'PulseDrop-1.19.8-windows-x86-64.zip': validHashA,
        'PulseDrop-1.19.8-android-arm64v8.apk': validHashB,
      });
    });
  });

  group('SHA-256 verification and fail-closed downloadAndInstall', () {
    late Directory tempDir;
    late HttpServer server;

    setUp(() async {
      AppUpdateService.resetProcessFlagsForTest();
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('pulsedrop_update_svc_test_');
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    tearDown(() async {
      await server.close(force: true);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      AppUpdateService.resetProcessFlagsForTest();
    });

    test('fails closed when SHA256SUMS.txt returns 404 and never calls installer', () async {
      final installer = _FakeAppUpdateInstaller();
      final client = GithubReleaseClient(
        httpGet: (uri) async {
          if (uri.path.endsWith(AppUpdateConstants.sha256SumsAssetName)) {
            return const ReleaseHttpResult(statusCode: 404, body: 'Not Found');
          }
          return const ReleaseHttpResult(statusCode: 404, body: '');
        },
      );
      final service = AppUpdateService(
        client: client,
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      const asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: 'http://127.0.0.1:1/test.apk',
        size: 4,
        updatedAt: null,
      );
      const release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: null,
        assets: [asset],
      );
      const check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await expectLater(service.downloadAndInstall(check), throwsStateError);
      expect(installer.androidInstallCalls, 0);
      service.dispose();
    });

    test('fails closed when SHA256SUMS.txt lacks matching asset entry', () async {
      final installer = _FakeAppUpdateInstaller();
      final client = GithubReleaseClient(
        httpGet: (uri) async {
          return const ReleaseHttpResult(
            statusCode: 200,
            body: '$validHashA  other-file.zip\n',
          );
        },
      );
      final service = AppUpdateService(
        client: client,
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      const asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: 'http://127.0.0.1:1/test.apk',
        size: 4,
        updatedAt: null,
      );
      const release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: null,
        assets: [asset],
      );
      const check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await expectLater(service.downloadAndInstall(check), throwsStateError);
      expect(installer.androidInstallCalls, 0);
      service.dispose();
    });

    test('deletes partial file and fails closed on SHA-256 mismatch', () async {
      final payload = utf8.encode('corrupted-apk-bytes');
      server.listen((req) async {
        if (req.uri.path == '/SHA256SUMS.txt') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('$validHashA  PulseDrop-1.19.9-android-arm64v8.apk\n');
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });

      final installer = _FakeAppUpdateInstaller();
      final client = GithubReleaseClient();
      final service = AppUpdateService(
        client: client,
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: '$baseUrl/PulseDrop-1.19.9-android-arm64v8.apk',
        size: payload.length,
        updatedAt: null,
      );
      final sumsAsset = GithubReleaseAsset(
        name: AppUpdateConstants.sha256SumsAssetName,
        browserDownloadUrl: '$baseUrl/SHA256SUMS.txt',
        size: 0,
        updatedAt: null,
      );
      final release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: null,
        assets: [asset, sumsAsset],
      );
      final check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await expectLater(service.downloadAndInstall(check), throwsStateError);
      expect(installer.androidInstallCalls, 0);
      final targetPath = p.join(tempDir.path, AppUpdateService.localDownloadFileName(release, asset));
      expect(File(targetPath).existsSync(), isFalse);
      expect(File('$targetPath.partial').existsSync(), isFalse);
      service.dispose();
    });

    test('verifies SHA-256 on download and reuses verified cache without redownload', () async {
      final payload = utf8.encode('valid-apk-payload');
      final expectedHash = sha256.convert(payload).toString().toLowerCase();
      var assetDownloadCount = 0;

      server.listen((req) async {
        if (req.uri.path == '/SHA256SUMS.txt') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('$expectedHash  PulseDrop-1.19.9-android-arm64v8.apk\n');
          await req.response.close();
          return;
        }
        assetDownloadCount++;
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });

      final installer = _FakeAppUpdateInstaller();
      final client = GithubReleaseClient();
      final service = AppUpdateService(
        client: client,
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: '$baseUrl/PulseDrop-1.19.9-android-arm64v8.apk',
        size: 0, // Even with size == 0 (Atom/jsDelivr), SHA-256 is verified
        updatedAt: DateTime.utc(2026, 12, 27),
      );
      final sumsAsset = GithubReleaseAsset(
        name: AppUpdateConstants.sha256SumsAssetName,
        browserDownloadUrl: '$baseUrl/SHA256SUMS.txt',
        size: 0,
        updatedAt: null,
      );
      final release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: DateTime.utc(2026, 12, 27),
        assets: [asset, sumsAsset],
      );
      final check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await service.downloadAndInstall(check);
      expect(assetDownloadCount, 1);
      expect(installer.androidInstallCalls, 1);

      // Second invocation reuses verified file without re-downloading
      await service.downloadAndInstall(check);
      expect(assetDownloadCount, 1);
      expect(installer.androidInstallCalls, 2);
      service.dispose();
    });
  });

  group('AppUpdateInstaller.extractZipSafe', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('pulsedrop_zip_safe_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('extracts valid nested ZIP cleanly', () async {
      final zipFile = File(p.join(tempDir.path, 'valid.zip'));
      final outDir = Directory(p.join(tempDir.path, 'out'));
      final bytes = _buildZipBytes([
        ArchiveFile.bytes('Release/pulsedrop.exe', utf8.encode('exe-data')),
        ArchiveFile.bytes('Release/data/flutter_assets/test.txt', utf8.encode('hello')),
      ]);
      await zipFile.writeAsBytes(bytes, flush: true);

      await AppUpdateInstaller.extractZipSafe(zipFile, outDir);

      expect(File(p.join(outDir.path, 'Release', 'pulsedrop.exe')).readAsStringSync(), 'exe-data');
      expect(File(p.join(outDir.path, 'Release', 'data', 'flutter_assets', 'test.txt')).readAsStringSync(), 'hello');
    });

    for (final unsafeName in ['../evil.txt', 'nested/../../evil.txt', '/abs.txt', r'C:\evil.txt']) {
      test('rejects unsafe path "$unsafeName" before writing any files to disk', () async {
        final zipFile = File(p.join(tempDir.path, 'unsafe.zip'));
        final outDir = Directory(p.join(tempDir.path, 'out'));
        final bytes = _buildZipBytes([
          ArchiveFile.bytes('good.txt', utf8.encode('should-not-be-written')),
          ArchiveFile.bytes(unsafeName, utf8.encode('evil')),
        ]);
        await zipFile.writeAsBytes(bytes, flush: true);

        await expectLater(
          AppUpdateInstaller.extractZipSafe(zipFile, outDir),
          throwsFormatException,
        );
        expect(outDir.existsSync(), isFalse);
        expect(File(p.join(tempDir.path, 'evil.txt')).existsSync(), isFalse);
      });
    }

    test('rejects symlink entry before writing any files to disk', () async {
      final zipFile = File(p.join(tempDir.path, 'symlink.zip'));
      final outDir = Directory(p.join(tempDir.path, 'out'));
      await zipFile.writeAsBytes(_buildZipWithSymlinkEntry('link.txt', '../secret.txt'), flush: true);

      await expectLater(
        AppUpdateInstaller.extractZipSafe(zipFile, outDir),
        throwsFormatException,
      );
      expect(outDir.existsSync(), isFalse);
    });
  });

  group('reconcilePendingInstall and deferred markAssetInstalled', () {
    late Directory tempDir;

    setUp(() async {
      AppUpdateService.resetProcessFlagsForTest();
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('pulsedrop_reconcile_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      AppUpdateService.resetProcessFlagsForTest();
    });

    test('Windows: promotes when receipt exists and deletes receipt', () async {
      final receiptFile = File(p.join(tempDir.path, 'receipt.json'));
      await receiptFile.writeAsString('ok', flush: true);
      final publishedAt = DateTime.utc(2026, 12, 27, 10, 0);
      final assetUpdatedAt = DateTime.utc(2026, 12, 27, 10, 5);

      SharedPreferences.setMockInitialValues({
        AppUpdateConstants.prefsPendingVersion: '1.19.9',
        AppUpdateConstants.prefsPendingFromVersion: '1.19.8',
        AppUpdateConstants.prefsPendingFromBuild: '1',
        AppUpdateConstants.prefsPendingAssetUpdatedAt: assetUpdatedAt.toIso8601String(),
        AppUpdateConstants.prefsPendingReleasePublishedAt: publishedAt.toIso8601String(),
        AppUpdateConstants.prefsPendingReceiptPath: receiptFile.path,
      });

      final service = AppUpdateService(
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.9',
          buildNumber: '2',
        ),
      );

      final installedAt = await service.installedReleasePublishedAt('1.19.9');
      expect(installedAt, publishedAt);
      expect(receiptFile.existsSync(), isFalse);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), '1.19.9');
      expect(prefs.getString(AppUpdateConstants.prefsLastAssetUpdatedAt), assetUpdatedAt.toIso8601String());
      service.dispose();
    });

    test('Windows: clears pending without marking installed when receipt is missing on same-version rebuild', () async {
      final missingReceipt = p.join(tempDir.path, 'missing_receipt.json');
      final oldStamp = DateTime.utc(2026, 12, 20, 8, 0).toIso8601String();
      final newStamp = DateTime.utc(2026, 12, 27, 12, 0).toIso8601String();

      SharedPreferences.setMockInitialValues({
        AppUpdateConstants.prefsLastAssetUpdatedAt: oldStamp,
        AppUpdateConstants.prefsLastReleaseVersion: '1.19.8',
        AppUpdateConstants.prefsPendingVersion: '1.19.8',
        AppUpdateConstants.prefsPendingFromVersion: '1.19.8',
        AppUpdateConstants.prefsPendingFromBuild: '1',
        AppUpdateConstants.prefsPendingAssetUpdatedAt: newStamp,
        AppUpdateConstants.prefsPendingReleasePublishedAt: newStamp,
        AppUpdateConstants.prefsPendingReceiptPath: missingReceipt,
      });

      final service = AppUpdateService(
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
      );

      await service.reconcilePendingInstall();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastAssetUpdatedAt), oldStamp);
      service.dispose();
    });

    test('Android: keeps pending in same process, promotes on version/build change, clears on cancel', () async {
      final payload = utf8.encode('android-apk');
      final hash = sha256.convert(payload).toString().toLowerCase();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/SHA256SUMS.txt') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('$hash  PulseDrop-1.19.9-android-arm64v8.apk\n');
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });

      final installer = _FakeAppUpdateInstaller();
      var currentVersion = '1.19.8';
      var currentBuild = '1';

      final service = AppUpdateService(
        client: GithubReleaseClient(),
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: currentVersion,
          buildNumber: currentBuild,
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final publishedAt = DateTime.utc(2026, 12, 27, 15, 0);
      final asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: '$baseUrl/PulseDrop-1.19.9-android-arm64v8.apk',
        size: payload.length,
        updatedAt: publishedAt,
      );
      final sumsAsset = GithubReleaseAsset(
        name: AppUpdateConstants.sha256SumsAssetName,
        browserDownloadUrl: '$baseUrl/SHA256SUMS.txt',
        size: 0,
        updatedAt: null,
      );
      final release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: publishedAt,
        assets: [asset, sumsAsset],
      );
      final check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await service.downloadAndInstall(check);
      expect(installer.androidInstallCalls, 1);

      // Not prematurely marked installed; pending is stored
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), '1.19.9');

      // Reconcile within same process preserves pending
      await service.reconcilePendingInstall();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), '1.19.9');
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);

      // Simulate fresh process where user canceled install (same version & same build)
      AppUpdateService.resetProcessFlagsForTest();
      await service.reconcilePendingInstall();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);

      // Now simulate successful upgrade after fresh process
      await service.downloadAndInstall(check);
      AppUpdateService.resetProcessFlagsForTest();
      currentVersion = '1.19.9';
      currentBuild = '2';
      expect(await service.installedReleasePublishedAt('1.19.9'), publishedAt);
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), '1.19.9');
      service.dispose();
    });

    test('Android: does not save pending prefs when installAndroidApk throws', () async {
      final payload = utf8.encode('android-apk');
      final hash = sha256.convert(payload).toString().toLowerCase();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/SHA256SUMS.txt') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('$hash  PulseDrop-1.19.9-android-arm64v8.apk\n');
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });

      final installer = _FakeAppUpdateInstaller(
        onInstallAndroidApk: (_) async => throw StateError('Allow unknown sources'),
      );
      final service = AppUpdateService(
        client: GithubReleaseClient(),
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: true,
        isWindowsOverride: false,
      );

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-android-arm64v8.apk',
        browserDownloadUrl: '$baseUrl/PulseDrop-1.19.9-android-arm64v8.apk',
        size: payload.length,
        updatedAt: DateTime.utc(2026, 12, 27),
      );
      final sumsAsset = GithubReleaseAsset(
        name: AppUpdateConstants.sha256SumsAssetName,
        browserDownloadUrl: '$baseUrl/SHA256SUMS.txt',
        size: 0,
        updatedAt: null,
      );
      final release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: DateTime.utc(2026, 12, 27),
        assets: [asset, sumsAsset],
      );
      final check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await expectLater(service.downloadAndInstall(check), throwsStateError);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);
      service.dispose();
    });

    test('Windows: beforeExit persists pending only after applyWindowsZipUpdate hands off, and clears on error', () async {
      final payload = utf8.encode('windows-zip');
      final hash = sha256.convert(payload).toString().toLowerCase();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/SHA256SUMS.txt') {
          req.response.statusCode = HttpStatus.ok;
          req.response.write('$hash  PulseDrop-1.19.9-windows-x86-64.zip\n');
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        req.response.add(payload);
        await req.response.close();
      });

      var shouldFailUac = true;
      final installer = _FakeAppUpdateInstaller(
        onApplyWindowsZipUpdate: (extractedDir, {receiptPath, beforeExit}) async {
          if (shouldFailUac) {
            throw StateError('Administrator permission is required');
          }
          await beforeExit?.call();
        },
      );

      final service = AppUpdateService(
        client: GithubReleaseClient(),
        installer: installer,
        packageInfoLoader: () async => PackageInfo(
          appName: 'PulseDrop',
          packageName: 'org.localsend',
          version: '1.19.8',
          buildNumber: '1',
        ),
        tempDirProvider: () async => tempDir,
        isAndroidOverride: false,
        isWindowsOverride: true,
      );

      final baseUrl = 'http://127.0.0.1:${server.port}';
      final asset = GithubReleaseAsset(
        name: 'PulseDrop-1.19.9-windows-x86-64.zip',
        browserDownloadUrl: '$baseUrl/PulseDrop-1.19.9-windows-x86-64.zip',
        size: payload.length,
        updatedAt: DateTime.utc(2026, 12, 27),
      );
      final sumsAsset = GithubReleaseAsset(
        name: AppUpdateConstants.sha256SumsAssetName,
        browserDownloadUrl: '$baseUrl/SHA256SUMS.txt',
        size: 0,
        updatedAt: null,
      );
      final release = GithubReleaseInfo(
        tagName: 'v1.19.9',
        name: '1.19.9',
        body: '',
        htmlUrl: '',
        draft: false,
        prerelease: false,
        publishedAt: DateTime.utc(2026, 12, 27),
        assets: [asset, sumsAsset],
      );
      final check = AppUpdateCheckResult(
        currentVersion: '1.19.8',
        currentBuild: '1',
        release: release,
        asset: asset,
        updateAvailable: true,
      );

      await expectLater(service.downloadAndInstall(check), throwsStateError);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), isNull);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);

      shouldFailUac = false;
      await service.downloadAndInstall(check);
      expect(prefs.getString(AppUpdateConstants.prefsPendingVersion), '1.19.9');
      expect(prefs.getString(AppUpdateConstants.prefsPendingReceiptPath), isNotEmpty);
      expect(prefs.getString(AppUpdateConstants.prefsLastReleaseVersion), isNull);
      service.dispose();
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

    test('removes cmd.exe /c start, uses Start-Process, explicit LogPath, and writes ReceiptPath after Copied', () {
      expect(windowsUpdaterScript.toLowerCase(), isNot(contains('cmd.exe')));
      expect(windowsRelaunchScript.toLowerCase(), isNot(contains('cmd.exe')));
      expect(windowsRelaunchScript, contains(r'Start-Process -FilePath $Exe -WorkingDirectory $d'));
      expect(windowsUpdaterScript, contains(r'[string]$LogPath'));
      expect(windowsUpdaterScript, contains(r'[string]$ReceiptPath'));
      expect(windowsRelaunchScript, contains(r'[string]$LogPath'));
      expect(windowsRelaunchScript, contains(r'[string]$UpdaterLogPath'));

      final copiedIndex = windowsUpdaterScript.indexOf(r'Write-Log "Copied $n files"');
      final receiptWriteIndex = windowsUpdaterScript.indexOf(r'Set-Content -LiteralPath $ReceiptPath');
      expect(copiedIndex, greaterThan(0));
      expect(receiptWriteIndex, greaterThan(copiedIndex));
    });
  });

  group('Windows writable check and UAC elevation argument quoting', () {
    test('isDirectoryWritable checks actual write probe and handles non-existent directories', () async {
      final tempDir = await Directory.systemTemp.createTemp('pulsedrop_writable_test_');
      try {
        expect(AppUpdateInstaller.isDirectoryWritable(tempDir.path), isTrue);
        expect(AppUpdateInstaller.isDirectoryWritable(p.join(tempDir.path, 'missing_dir')), isFalse);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('buildWindowsElevationArgumentList quotes paths with spaces and rejects illegal double quotes', () {
      final argList = AppUpdateInstaller.buildWindowsElevationArgumentList([
        '-File',
        r'C:\Users\Test User\Temp\pulsedrop_updater_1.ps1',
        '-InstallDir',
        r'C:\Program Files\PulseDrop',
      ]);
      expect(
        argList,
        '"-File" "C:\\Users\\Test User\\Temp\\pulsedrop_updater_1.ps1" "-InstallDir" "C:\\Program Files\\PulseDrop"',
      );

      expect(
        () => AppUpdateInstaller.buildWindowsElevationArgumentList(['bad"arg']),
        throwsArgumentError,
      );
      expect(
        () => AppUpdateInstaller.buildWindowsElevationArgumentList(['bad\narg']),
        throwsArgumentError,
      );
    });

    test('buildElevationBootstrapperScript sets ErrorActionPreference Stop and single-quoted ArgumentList', () {
      final script = AppUpdateInstaller.buildElevationBootstrapperScript([
        '-File',
        r"C:\Users\O'Connor\pulsedrop_updater_1.ps1",
        '-InstallDir',
        r'C:\Program Files\PulseDrop',
      ]);
      expect(script, contains(r"$ErrorActionPreference = 'Stop'"));
      expect(script, contains("Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList '"));
      expect(script, contains("O''Connor"));
    });
  });
}
