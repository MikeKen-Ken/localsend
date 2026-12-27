import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/features/app_update/app_update_constants.dart';
import 'package:localsend_app/features/app_update/app_update_installer.dart';
import 'package:localsend_app/features/app_update/github_release_client.dart';
import 'package:localsend_app/features/app_update/github_release_models.dart';
import 'package:localsend_app/features/app_update/version_compare.dart';
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppUpdateService {
  AppUpdateService({
    GithubReleaseClient? client,
    AppUpdateInstaller? installer,
    Future<PackageInfo> Function()? packageInfoLoader,
    Future<SharedPreferences> Function()? prefsLoader,
    Future<Directory> Function()? tempDirProvider,
    bool? isAndroidOverride,
    bool? isWindowsOverride,
  }) : _client = client ?? GithubReleaseClient(),
       _installer = installer ?? AppUpdateInstaller(),
       _packageInfoLoader = packageInfoLoader ?? PackageInfo.fromPlatform,
       _prefsLoader = prefsLoader ?? SharedPreferences.getInstance,
       _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
       _isAndroidOverride = isAndroidOverride,
       _isWindowsOverride = isWindowsOverride;

  static bool _androidInstallLaunchedThisProcess = false;

  @visibleForTesting
  static void resetProcessFlagsForTest() {
    _androidInstallLaunchedThisProcess = false;
  }

  final GithubReleaseClient _client;
  final AppUpdateInstaller _installer;
  final Future<PackageInfo> Function() _packageInfoLoader;
  final Future<SharedPreferences> Function() _prefsLoader;
  final Future<Directory> Function() _tempDirProvider;
  final bool? _isAndroidOverride;
  final bool? _isWindowsOverride;

  bool get _isAndroid => _isAndroidOverride ?? (!kIsWeb && Platform.isAndroid);
  bool get _isWindows => _isWindowsOverride ?? (!kIsWeb && Platform.isWindows);

  bool get isSupported => _installer.isSupported;

  Future<void> reconcilePendingInstall() async {
    final prefs = await _prefsLoader();
    final pendingVersion = prefs.getString(AppUpdateConstants.prefsPendingVersion);
    if (pendingVersion == null || pendingVersion.isEmpty) {
      return;
    }

    final pendingFromVersion = prefs.getString(AppUpdateConstants.prefsPendingFromVersion) ?? '';
    final pendingFromBuild = prefs.getString(AppUpdateConstants.prefsPendingFromBuild) ?? '';
    final pendingAssetUpdatedAtRaw = prefs.getString(AppUpdateConstants.prefsPendingAssetUpdatedAt);
    final pendingPublishedAtRaw = prefs.getString(AppUpdateConstants.prefsPendingReleasePublishedAt);
    final pendingReceiptPath = prefs.getString(AppUpdateConstants.prefsPendingReceiptPath) ?? '';

    final info = await _packageInfoLoader();
    final currentVersion = info.version;
    final currentBuild = info.buildNumber;

    if (pendingReceiptPath.isNotEmpty) {
      final receiptFile = File(pendingReceiptPath);
      if (await receiptFile.exists()) {
        try {
          await receiptFile.delete();
        } catch (_) {}
        await _promotePendingInstall(
          pendingVersion: pendingVersion,
          assetUpdatedAtRaw: pendingAssetUpdatedAtRaw,
          publishedAtRaw: pendingPublishedAtRaw,
        );
        await _clearPendingInstall(prefs);
        return;
      }

      if (VersionCompare.compare(currentVersion, pendingVersion) == 0 &&
          VersionCompare.compare(pendingFromVersion, pendingVersion) != 0) {
        await _promotePendingInstall(
          pendingVersion: pendingVersion,
          assetUpdatedAtRaw: pendingAssetUpdatedAtRaw,
          publishedAtRaw: pendingPublishedAtRaw,
        );
        await _clearPendingInstall(prefs);
        return;
      }

      await _clearPendingInstall(prefs);
      return;
    }

    if (_androidInstallLaunchedThisProcess) {
      return;
    }

    final versionMatches = VersionCompare.compare(currentVersion, pendingVersion) == 0;
    final versionOrBuildChanged =
        VersionCompare.compare(pendingFromVersion, pendingVersion) != 0 || currentBuild != pendingFromBuild;
    if (versionMatches && versionOrBuildChanged) {
      await _promotePendingInstall(
        pendingVersion: pendingVersion,
        assetUpdatedAtRaw: pendingAssetUpdatedAtRaw,
        publishedAtRaw: pendingPublishedAtRaw,
      );
    }
    await _clearPendingInstall(prefs);
  }

  Future<void> _promotePendingInstall({
    required String pendingVersion,
    String? assetUpdatedAtRaw,
    String? publishedAtRaw,
  }) async {
    final assetUpdatedAt =
        assetUpdatedAtRaw != null && assetUpdatedAtRaw.isNotEmpty ? DateTime.tryParse(assetUpdatedAtRaw) : null;
    final publishedAt =
        publishedAtRaw != null && publishedAtRaw.isNotEmpty ? DateTime.tryParse(publishedAtRaw) : null;
    await markAssetInstalled(
      GithubReleaseAsset(
        name: '',
        browserDownloadUrl: '',
        size: 0,
        updatedAt: assetUpdatedAt,
      ),
      publishedAt: publishedAt,
      releaseVersion: pendingVersion,
    );
  }

  Future<void> _savePendingInstall({
    required String fromVersion,
    required String fromBuild,
    required String targetVersion,
    required GithubReleaseAsset asset,
    DateTime? publishedAt,
    String? receiptPath,
  }) async {
    final prefs = await _prefsLoader();
    await prefs.setString(AppUpdateConstants.prefsPendingVersion, targetVersion);
    await prefs.setString(AppUpdateConstants.prefsPendingFromVersion, fromVersion);
    await prefs.setString(AppUpdateConstants.prefsPendingFromBuild, fromBuild);
    final stamp = (asset.updatedAt ?? DateTime.now().toUtc()).toIso8601String();
    await prefs.setString(AppUpdateConstants.prefsPendingAssetUpdatedAt, stamp);
    final published = publishedAt ?? asset.updatedAt;
    if (published != null) {
      await prefs.setString(AppUpdateConstants.prefsPendingReleasePublishedAt, published.toUtc().toIso8601String());
    } else {
      await prefs.remove(AppUpdateConstants.prefsPendingReleasePublishedAt);
    }
    if (receiptPath != null && receiptPath.isNotEmpty) {
      await prefs.setString(AppUpdateConstants.prefsPendingReceiptPath, receiptPath);
    } else {
      await prefs.remove(AppUpdateConstants.prefsPendingReceiptPath);
    }
  }

  Future<void> _clearPendingInstall(SharedPreferences prefs) async {
    await prefs.remove(AppUpdateConstants.prefsPendingVersion);
    await prefs.remove(AppUpdateConstants.prefsPendingFromVersion);
    await prefs.remove(AppUpdateConstants.prefsPendingFromBuild);
    await prefs.remove(AppUpdateConstants.prefsPendingAssetUpdatedAt);
    await prefs.remove(AppUpdateConstants.prefsPendingReleasePublishedAt);
    await prefs.remove(AppUpdateConstants.prefsPendingReceiptPath);
  }

  Future<AppUpdateCheckResult> checkForUpdate() async {
    await reconcilePendingInstall();
    final info = await _packageInfoLoader();
    final currentVersion = info.version;
    final currentBuild = info.buildNumber;

    if (!isSupported) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        message: 'unsupported',
      );
    }

    final releases = await _client.fetchReleases();
    final published = releases.where((r) => !r.prerelease).toList();
    final pool = published.isNotEmpty ? published : releases;
    if (pool.isEmpty) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        message: 'empty',
      );
    }

    pool.sort((left, right) => VersionCompare.compare(right.versionLabel, left.versionLabel));
    final release = pool.first;
    final currentRelease = _findReleaseForVersion(pool, currentVersion);
    final asset = await _client.resolvePlatformAsset(
      release,
      android: _isAndroid,
      windows: _isWindows,
    );
    if (asset == null) {
      return AppUpdateCheckResult(
        currentVersion: currentVersion,
        currentBuild: currentBuild,
        release: release,
        message: 'no-asset',
      );
    }

    final newer = VersionCompare.isNewer(release.versionLabel, currentVersion);
    final rebuilt = await _isSameVersionNewerAsset(release.versionLabel, asset);
    final updateAvailable = newer || rebuilt;

    return AppUpdateCheckResult(
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      release: release,
      currentRelease: currentRelease,
      asset: asset,
      updateAvailable: updateAvailable,
      message: newer ? 'newer' : (rebuilt ? 'same-version' : 'current'),
    );
  }

  Future<bool> _isSameVersionNewerAsset(String remoteVersion, GithubReleaseAsset asset) async {
    if (VersionCompare.compare(remoteVersion, (await _packageInfoLoader()).version) != 0) {
      return false;
    }
    final updatedAt = asset.updatedAt;
    if (updatedAt == null) {
      return false;
    }
    final prefs = await _prefsLoader();
    final raw = prefs.getString(AppUpdateConstants.prefsLastAssetUpdatedAt);
    if (raw == null || raw.isEmpty) {
      return false;
    }
    final last = DateTime.tryParse(raw);
    if (last == null) {
      return false;
    }
    return updatedAt.isAfter(last);
  }

  Future<void> markAssetInstalled(
    GithubReleaseAsset asset, {
    DateTime? publishedAt,
    required String releaseVersion,
  }) async {
    final prefs = await _prefsLoader();
    final stamp = (asset.updatedAt ?? DateTime.now().toUtc()).toIso8601String();
    await prefs.setString(AppUpdateConstants.prefsLastAssetUpdatedAt, stamp);
    await prefs.setString(AppUpdateConstants.prefsLastReleaseVersion, releaseVersion);
    final published = publishedAt ?? asset.updatedAt;
    if (published != null) {
      await prefs.setString(AppUpdateConstants.prefsLastReleasePublishedAt, published.toUtc().toIso8601String());
    }
  }

  Future<DateTime?> installedReleasePublishedAt(String currentVersion) async {
    await reconcilePendingInstall();
    final prefs = await _prefsLoader();
    final storedVersion = prefs.getString(AppUpdateConstants.prefsLastReleaseVersion);
    if (storedVersion == null || storedVersion.isEmpty || VersionCompare.compare(storedVersion, currentVersion) != 0) {
      return null;
    }
    final raw = prefs.getString(AppUpdateConstants.prefsLastReleasePublishedAt);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw);
  }

  static GithubReleaseInfo? _findReleaseForVersion(List<GithubReleaseInfo> releases, String version) {
    for (final release in releases) {
      if (VersionCompare.compare(release.versionLabel, version) == 0) {
        return release;
      }
    }
    return null;
  }

  Future<void> skipVersion(String version) async {
    final prefs = await _prefsLoader();
    await prefs.setString(AppUpdateConstants.prefsSkippedVersion, version);
  }

  Future<String?> skippedVersion() async {
    final prefs = await _prefsLoader();
    return prefs.getString(AppUpdateConstants.prefsSkippedVersion);
  }

  Future<void> downloadAndInstall(
    AppUpdateCheckResult check, {
    void Function(double? progress)? onProgress,
  }) async {
    final release = check.release;
    final asset = check.asset;
    if (release == null || asset == null || !check.updateAvailable) {
      throw StateError('No installable update is available');
    }

    final expectedSha256 = await _client.fetchExpectedSha256(release, asset);

    final tempDir = await _tempDirProvider();
    final downloadPath = p.join(tempDir.path, localDownloadFileName(release, asset));
    final file = File(downloadPath);
    if (!await _ensureLocalPackage(file, asset, expectedSha256: expectedSha256)) {
      await _downloadToCompleteFile(
        file,
        asset,
        expectedSha256: expectedSha256,
        onProgress: onProgress,
      );
    } else {
      onProgress?.call(1.0);
    }

    final info = await _packageInfoLoader();

    if (_isAndroid) {
      await _installer.installAndroidApk(file);
      await _savePendingInstall(
        fromVersion: info.version,
        fromBuild: info.buildNumber,
        targetVersion: release.versionLabel,
        asset: asset,
        publishedAt: release.publishedAt,
      );
      _androidInstallLaunchedThisProcess = true;
      return;
    }

    if (_isWindows) {
      final extracted = await _installer.extractZip(file);
      final safeVersion = release.versionLabel.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final receiptPath = p.join(tempDir.path, 'pulsedrop_update_receipt_${safeVersion}_$pid.json');
      try {
        await _installer.applyWindowsZipUpdate(
          extracted,
          receiptPath: receiptPath,
          beforeExit: () async {
            await _savePendingInstall(
              fromVersion: info.version,
              fromBuild: info.buildNumber,
              targetVersion: release.versionLabel,
              asset: asset,
              publishedAt: release.publishedAt,
              receiptPath: receiptPath,
            );
            SharedPreferencesFile.flushCurrentSync();
          },
        );
      } catch (_) {
        final prefs = await _prefsLoader();
        await _clearPendingInstall(prefs);
        rethrow;
      }
    }
  }

  Future<bool> _ensureLocalPackage(
    File file,
    GithubReleaseAsset asset, {
    required String expectedSha256,
  }) async {
    if (!await file.exists()) {
      return false;
    }
    final length = await file.length();
    if (length <= 0 || (asset.size > 0 && length != asset.size)) {
      return false;
    }
    final actualSha256 = await computeFileSha256(file);
    return isReusableDownloadedPackage(
      exists: true,
      length: length,
      expectedSize: asset.size,
      actualSha256: actualSha256,
      expectedSha256: expectedSha256,
    );
  }

  Future<void> _downloadToCompleteFile(
    File file,
    GithubReleaseAsset asset, {
    required String expectedSha256,
    void Function(double? progress)? onProgress,
  }) async {
    if (await file.exists()) {
      await file.delete();
    }
    final partial = File('${file.path}.partial');
    if (await partial.exists()) {
      await partial.delete();
    }
    try {
      await _client.downloadAsset(asset, partial, onProgress: onProgress);
      final actualLength = await partial.length();
      if (actualLength <= 0) {
        throw StateError('Downloaded update package is empty');
      }
      if (asset.size > 0 && actualLength != asset.size) {
        throw StateError('Downloaded size mismatch for ${asset.name}: expected ${asset.size}, got $actualLength');
      }
      final actualSha256 = await computeFileSha256(partial);
      if (actualSha256.toLowerCase() != expectedSha256.toLowerCase()) {
        throw StateError('SHA-256 checksum mismatch for ${asset.name}');
      }
      await partial.rename(file.path);
    } catch (_) {
      if (await partial.exists()) {
        await partial.delete();
      }
      if (await file.exists()) {
        await file.delete();
      }
      rethrow;
    }
  }

  @visibleForTesting
  static String localDownloadFileName(GithubReleaseInfo release, GithubReleaseAsset asset) {
    final releaseKey = release.versionLabel.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final assetKey = asset.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return 'pulsedrop_download_${releaseKey}_$assetKey';
  }

  @visibleForTesting
  static bool isReusableDownloadedPackage({
    required bool exists,
    required int length,
    required int expectedSize,
    String? actualSha256,
    String? expectedSha256,
  }) {
    if (!exists || length <= 0) {
      return false;
    }
    if (expectedSize > 0 && length != expectedSize) {
      return false;
    }
    final normalizedExpected = expectedSha256?.trim().toLowerCase();
    final normalizedActual = actualSha256?.trim().toLowerCase();
    if (normalizedExpected == null || normalizedExpected.isEmpty) {
      return false;
    }
    if (normalizedActual == null || normalizedActual.isEmpty) {
      return false;
    }
    return normalizedActual == normalizedExpected;
  }

  void dispose() => _client.close();
}
