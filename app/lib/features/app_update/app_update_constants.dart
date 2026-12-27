/// GitHub Release 更新源与本地偏好键。
class AppUpdateConstants {
  AppUpdateConstants._();

  static const owner = 'MikeKen-Ken';
  static const repo = 'localsend';
  static const userAgent = 'PulseDrop-Updater';

  static const prefsLastAssetUpdatedAt = 'app_update_last_asset_updated_at';
  static const prefsLastReleasePublishedAt = 'app_update_last_release_published_at';
  static const prefsLastReleaseVersion = 'app_update_last_release_version';
  static const prefsSkippedVersion = 'app_update_skipped_version';

  static const prefsPendingVersion = 'app_update_pending_version';
  static const prefsPendingFromVersion = 'app_update_pending_from_version';
  static const prefsPendingFromBuild = 'app_update_pending_from_build';
  static const prefsPendingAssetUpdatedAt = 'app_update_pending_asset_updated_at';
  static const prefsPendingReleasePublishedAt = 'app_update_pending_release_published_at';
  static const prefsPendingReceiptPath = 'app_update_pending_receipt_path';

  static const sha256SumsAssetName = 'SHA256SUMS.txt';
  static const androidAssetHint = 'android';
  static const windowsAssetHint = 'windows';
}
