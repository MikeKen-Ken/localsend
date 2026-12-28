import 'dart:convert';
import 'dart:io';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';

File _resolveI18nFile(String fileName) {
  final direct = File('assets/i18n/$fileName');
  if (direct.existsSync()) return direct;
  final fromRepoRoot = File('app/assets/i18n/$fileName');
  if (fromRepoRoot.existsSync()) return fromRepoRoot;
  fail('Could not locate i18n file: $fileName');
}

Map<String, dynamic> _readJsonMap(String fileName) {
  final raw = _resolveI18nFile(fileName).readAsStringSync();
  return jsonDecode(raw) as Map<String, dynamic>;
}

dynamic _lookupPath(Map<String, dynamic> root, String dotPath) {
  dynamic current = root;
  for (final segment in dotPath.split('.')) {
    if (current is! Map<String, dynamic> || !current.containsKey(segment)) {
      return null;
    }
    current = current[segment];
  }
  return current;
}

Set<String> _collectLeafKeys(Map<String, dynamic> map, [String prefix = '']) {
  final result = <String>{};
  for (final entry in map.entries) {
    if (entry.key.startsWith('@')) continue;
    final key = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
    final value = entry.value;
    if (value is Map<String, dynamic>) {
      result.addAll(_collectLeafKeys(value, key));
    } else {
      result.add(key);
    }
  }
  return result;
}

void main() {
  group('i18n', () {
    test('Should compile', () {
      // The following test will fail if the i18n file is either not compiled
      // or there are compile-time errors.
      expect(AppLocale.en.translations.general.accept, 'Accept');
    });

    test('All locales should be supported by Flutter', () {
      for (final locale in AppLocale.values) {
        expect(kMaterialSupportedLanguages, contains(locale.languageCode));
      }
    });

    test('Wave 2 keys exist with non-empty values in en and zh-CN', () {
      for (final locale in [AppLocale.en, AppLocale.zhCn]) {
        final t = locale.translations;
        final values = <String>[
          t.general.undo,
          t.webCodePage.workspaceModeSubtitle,
          t.web.waiting,
          t.web.enterPin,
          t.web.invalidPin,
          t.web.tooManyAttempts,
          t.web.rejected,
          t.web.files,
          t.web.fileName,
          t.web.size,
          t.web.filesFrom(alias: 'Device'),
          t.web.usesStatusLimited(remaining: 2, total: 3),
          t.web.usesStatusUnlimited,
          t.web.downloadAllZip,
          t.web.pinSubmit,
          t.web.copied,
          t.web.previewTitle,
          t.web.downloadedBadge,
          t.web.error403Title,
          t.web.error403Hint,
          t.dialogs.qr.securitySection,
          t.dialogs.qr.useLimitLabel,
          t.webWorkspacePage.statusBarRunning(n: 2),
          t.webWorkspacePage.pastedToShare,
          t.webWorkspacePage.pastedToClipboard,
          t.webWorkspacePage.retryFailed,
          t.webWorkspacePage.reconnect,
          t.webWorkspacePage.webUi.brand,
          t.webWorkspacePage.webUi.connecting,
          t.webWorkspacePage.webUi.connected,
          t.webWorkspacePage.webUi.reconnecting,
          t.webWorkspacePage.webUi.closed,
          t.webWorkspacePage.webUi.expired,
          t.webWorkspacePage.webUi.invalid,
          t.webWorkspacePage.webUi.pinTitle,
          t.webWorkspacePage.webUi.pinPlaceholder,
          t.webWorkspacePage.webUi.unlock,
          t.webWorkspacePage.webUi.wrongPin,
          t.webWorkspacePage.webUi.tooManyPin,
          t.webWorkspacePage.webUi.uploadTitle,
          t.webWorkspacePage.webUi.devicePlaceholder,
          t.webWorkspacePage.webUi.dropHint,
          t.webWorkspacePage.webUi.pickMedia,
          t.webWorkspacePage.webUi.pickFiles,
          t.webWorkspacePage.webUi.cancel,
          t.webWorkspacePage.webUi.clear,
          t.webWorkspacePage.webUi.sendFiles,
          t.webWorkspacePage.webUi.queued,
          t.webWorkspacePage.webUi.sending,
          t.webWorkspacePage.webUi.finished,
          t.webWorkspacePage.webUi.failed,
          t.webWorkspacePage.webUi.uploadOk,
          t.webWorkspacePage.webUi.uploadCanceled,
          t.webWorkspacePage.webUi.waitingApproval,
          t.webWorkspacePage.webUi.uploadDeclined,
          t.webWorkspacePage.webUi.sharedTitle,
          t.webWorkspacePage.webUi.downloadZip,
          t.webWorkspacePage.webUi.download,
          t.webWorkspacePage.webUi.downloadedCount(n: 3),
          t.webWorkspacePage.webUi.noShared,
          t.webWorkspacePage.webUi.clipTitle,
          t.webWorkspacePage.webUi.clipAutoOn,
          t.webWorkspacePage.webUi.clipPlaceholder,
          t.webWorkspacePage.webUi.clipSend,
          t.webWorkspacePage.webUi.clipEmpty,
          t.webWorkspacePage.webUi.fromHost,
          t.webWorkspacePage.webUi.fromPhone,
          t.webWorkspacePage.webUi.copy,
          t.webWorkspacePage.webUi.copied,
          t.webWorkspacePage.webUi.open,
          t.webWorkspacePage.webUi.expiresIn(time: '05:00'),
          t.webWorkspacePage.webUi.noExpiry,
          t.webWorkspacePage.webUi.retryFailed,
          t.webWorkspacePage.webUi.reconnect,
          t.webWorkspacePage.webUi.tabUpload,
          t.webWorkspacePage.webUi.tabShared,
          t.webWorkspacePage.webUi.tabClipboard,
          t.webWorkspacePage.webUi.pasteHint,
          t.sendTab.title,
          t.sendTab.selection.title,
          t.sendTab.selection.files(files: 2),
          t.sendTab.selection.size(size: '1 MB'),
          t.sendTab.picker.file,
          t.sendTab.picker.folder,
          t.sendTab.picker.media,
          t.sendTab.picker.text,
          t.sendTab.picker.app,
          t.sendTab.picker.clipboard,
          t.sendTab.shareIntentInfo,
          t.sendTab.nearbyDevices,
          t.sendTab.thisDevice,
          t.sendTab.scan,
          t.sendTab.manualSending,
          t.sendTab.sendMode,
          t.sendTab.sendModes.single,
          t.sendTab.sendModes.multiple,
          t.sendTab.sendModes.link,
          t.sendTab.sendModeHelp,
          t.sendTab.help,
          t.sendTab.placeItems,
          t.sendTab.dropZoneTitle,
          t.sendTab.dropZoneHint,
          t.sendTab.scanningHint,
          t.sendTab.emptyHintFirewall,
          t.sendTab.emptyHintVpnFilter,
          t.sendTab.emptyHintShortCode,
          t.sendTab.emptyHintWorkspace,
          t.sendTab.quickPasteSend,
          t.sendTab.clipboardQueuedToast,
          t.dialogs.noFiles.sendToTitle(alias: 'Phone'),
          t.receiveTab.secondaryReceiveViaLink,
          t.receiveHistoryPage.title,
          t.receiveHistoryPage.openFolder,
          t.receiveHistoryPage.deleteHistory,
          t.receiveHistoryPage.empty,
          t.receiveHistoryPage.sentTo(alias: 'Phone'),
          t.receiveHistoryPage.sha256Copied,
          t.receiveHistoryPage.searchHint,
          t.receiveHistoryPage.filterAll,
          t.receiveHistoryPage.filterReceived,
          t.receiveHistoryPage.filterSent,
          t.receiveHistoryPage.filterImages,
          t.receiveHistoryPage.filterVideos,
          t.receiveHistoryPage.filterText,
          t.receiveHistoryPage.filterFiles,
          t.receiveHistoryPage.today,
          t.receiveHistoryPage.yesterday,
          t.receiveHistoryPage.resend,
          t.receiveHistoryPage.addedToSendQueue,
          t.receiveHistoryPage.entryActions.open,
          t.receiveHistoryPage.entryActions.showInFolder,
          t.receiveHistoryPage.entryActions.info,
          t.receiveHistoryPage.entryActions.deleteFromHistory,
          t.receivePage.subTitle(n: 1),
          t.receivePage.subTitle(n: 2),
          t.receivePage.subTitleMessage,
          t.receivePage.subTitleLink,
          t.receivePage.canceled,
          t.receivePage.totalSize(size: '10 MB'),
          t.receivePage.moreFiles(n: 4),
          t.receivePage.saveTo(path: '/Downloads'),
          t.troubleshootPage.healthCheck.title,
          t.troubleshootPage.healthCheck.lanInterfaces(count: 2),
          t.troubleshootPage.healthCheck.portProtocol(port: 53317, protocol: 'HTTPS'),
          t.troubleshootPage.healthCheck.vpnFilterOn,
          t.troubleshootPage.healthCheck.vpnFilterOff,
          t.apkPickerPage.title,
          t.apkPickerPage.excludeSystemApps,
          t.apkPickerPage.excludeAppsWithoutLaunchIntent,
          t.apkPickerPage.apps(n: 5),
          t.apkPickerPage.selectMultiple,
          t.apkPickerPage.addSelected(n: 3),
          t.apkPickerPage.searchHint,
        ];

        for (final value in values) {
          expect(value.trim(), isNotEmpty, reason: 'Empty value in ${locale.name}');
        }
      }
    });

    test('Wave 3 keys exist with non-empty values in en and zh-CN', () {
      for (final locale in [AppLocale.en, AppLocale.zhCn]) {
        final t = locale.translations;
        final values = <String>[
          t.general.pause,
          t.general.resume,
          t.progressPage.paused,
          t.progressPage.instantSkipped,
          t.progressPage.emptyDirectoriesCount(n: 2),
          t.settingsTab.general.showInContextMenu,
          t.settingsTab.receive.conflictStrategy,
          t.settingsTab.receive.conflictOptions.rename,
          t.settingsTab.receive.conflictOptions.overwrite,
          t.settingsTab.receive.conflictOptions.skipIfSha256Match,
          t.settingsTab.send.ignoreRulesTitle,
          t.settingsTab.send.ignoreRulesHint,
          t.settingsTab.send.ignoreRulesReset,
          t.tray.quickSaveLabel(mode: t.receiveTab.quickSave.off),
          t.tray.webWorkspaceOpen,
          t.tray.webWorkspaceStart,
          t.tray.sendClipboardTo,
          t.tray.noFavorites,
          t.tray.openReceiveFolder,
          t.webWorkspacePage.expiryLabel,
          t.webWorkspacePage.expiry30m,
          t.webWorkspacePage.expiry2h,
          t.webWorkspacePage.expiryManual,
          t.webWorkspacePage.permissionLabel,
          t.webWorkspacePage.permBidirectional,
          t.webWorkspacePage.permReadOnly,
          t.webWorkspacePage.permUploadOnly,
          t.webWorkspacePage.connectedClientsTitle(n: 1),
          t.webWorkspacePage.kickClient,
          t.webWorkspacePage.kickedToast,
          t.webWorkspacePage.webUi.pickFolder,
          t.webWorkspacePage.webUi.pause,
          t.webWorkspacePage.webUi.resume,
          t.webWorkspacePage.webUi.paused,
          t.webWorkspacePage.webUi.preview,
          t.webWorkspacePage.webUi.downloadFolderZip,
          t.webWorkspacePage.webUi.previewUnsupported,
          t.webWorkspacePage.webUi.previewTooLarge,
          t.webWorkspacePage.webUi.kicked,
          t.webWorkspacePage.webUi.permReadOnlyHint,
          t.webWorkspacePage.webUi.permUploadOnlyHint,
        ];

        for (final value in values) {
          expect(value.trim(), isNotEmpty, reason: 'Empty Wave 3 value in ${locale.name}');
        }
      }
    });

    test('en.json and zh-CN.json have zero Wave 2 key mismatch', () {
      final en = _readJsonMap('en.json');
      final zh = _readJsonMap('zh-CN.json');

      const wave2Sections = <String>[
        'webCodePage',
        'web',
        'dialogs.qr',
        'webWorkspacePage',
        'webWorkspacePage.webUi',
        'sendTab',
        'dialogs.noFiles',
        'receiveTab',
        'receiveHistoryPage',
        'receivePage',
        'troubleshootPage.healthCheck',
        'apkPickerPage',
      ];

      for (final section in wave2Sections) {
        final enNode = _lookupPath(en, section);
        final zhNode = _lookupPath(zh, section);
        expect(enNode, isA<Map<String, dynamic>>(), reason: 'Missing $section in en.json');
        expect(zhNode, isA<Map<String, dynamic>>(), reason: 'Missing $section in zh-CN.json');

        final enKeys = _collectLeafKeys(enNode as Map<String, dynamic>);
        final zhKeys = _collectLeafKeys(zhNode as Map<String, dynamic>);
        expect(enKeys.difference(zhKeys), isEmpty, reason: 'Missing in zh-CN.json under $section');
        expect(zhKeys.difference(enKeys), isEmpty, reason: 'Extra in zh-CN.json under $section');

        for (final key in enKeys) {
          final enVal = _lookupPath(enNode, key);
          final zhVal = _lookupPath(zhNode, key);
          expect(enVal, isA<String>(), reason: 'Expected String for $section.$key in en.json');
          expect(zhVal, isA<String>(), reason: 'Expected String for $section.$key in zh-CN.json');
          expect((enVal as String).trim(), isNotEmpty, reason: 'Empty $section.$key in en.json');
          expect((zhVal as String).trim(), isNotEmpty, reason: 'Empty $section.$key in zh-CN.json');
        }
      }

      const singleKeys = <String>[
        'general.undo',
        'webCodePage.workspaceModeSubtitle',
        'web.pinSubmit',
        'web.copied',
        'web.previewTitle',
        'web.downloadedBadge',
        'web.error403Title',
        'web.error403Hint',
        'dialogs.qr.securitySection',
        'dialogs.qr.useLimitLabel',
        'webWorkspacePage.statusBarRunning',
        'webWorkspacePage.pastedToShare',
        'webWorkspacePage.pastedToClipboard',
        'webWorkspacePage.retryFailed',
        'webWorkspacePage.reconnect',
        'sendTab.emptyHintFirewall',
        'sendTab.emptyHintVpnFilter',
        'sendTab.emptyHintShortCode',
        'sendTab.emptyHintWorkspace',
        'sendTab.quickPasteSend',
        'sendTab.clipboardQueuedToast',
        'dialogs.noFiles.sendToTitle',
        'receiveTab.secondaryReceiveViaLink',
        'receiveHistoryPage.searchHint',
        'receiveHistoryPage.filterAll',
        'receiveHistoryPage.filterReceived',
        'receiveHistoryPage.filterSent',
        'receiveHistoryPage.filterImages',
        'receiveHistoryPage.filterVideos',
        'receiveHistoryPage.filterText',
        'receiveHistoryPage.filterFiles',
        'receiveHistoryPage.today',
        'receiveHistoryPage.yesterday',
        'receiveHistoryPage.resend',
        'receiveHistoryPage.addedToSendQueue',
        'receivePage.totalSize',
        'receivePage.moreFiles',
        'receivePage.saveTo',
        'troubleshootPage.healthCheck.title',
        'troubleshootPage.healthCheck.lanInterfaces',
        'troubleshootPage.healthCheck.portProtocol',
        'troubleshootPage.healthCheck.vpnFilterOn',
        'troubleshootPage.healthCheck.vpnFilterOff',
        'apkPickerPage.selectMultiple',
        'apkPickerPage.addSelected',
        'apkPickerPage.searchHint',
        'general.pause',
        'general.resume',
        'progressPage.paused',
        'progressPage.instantSkipped',
        'progressPage.emptyDirectoriesCount',
        'settingsTab.general.showInContextMenu',
        'settingsTab.receive.conflictStrategy',
        'settingsTab.receive.conflictOptions.rename',
        'settingsTab.receive.conflictOptions.overwrite',
        'settingsTab.receive.conflictOptions.skipIfSha256Match',
        'settingsTab.send.ignoreRulesTitle',
        'settingsTab.send.ignoreRulesHint',
        'settingsTab.send.ignoreRulesReset',
        'tray.quickSaveLabel',
        'tray.webWorkspaceOpen',
        'tray.webWorkspaceStart',
        'tray.sendClipboardTo',
        'tray.noFavorites',
        'tray.openReceiveFolder',
        'webWorkspacePage.expiryLabel',
        'webWorkspacePage.expiry30m',
        'webWorkspacePage.expiry2h',
        'webWorkspacePage.expiryManual',
        'webWorkspacePage.permissionLabel',
        'webWorkspacePage.permBidirectional',
        'webWorkspacePage.permReadOnly',
        'webWorkspacePage.permUploadOnly',
        'webWorkspacePage.connectedClientsTitle',
        'webWorkspacePage.kickClient',
        'webWorkspacePage.kickedToast',
        'webWorkspacePage.webUi.pickFolder',
        'webWorkspacePage.webUi.pause',
        'webWorkspacePage.webUi.resume',
        'webWorkspacePage.webUi.paused',
        'webWorkspacePage.webUi.preview',
        'webWorkspacePage.webUi.downloadFolderZip',
        'webWorkspacePage.webUi.previewUnsupported',
        'webWorkspacePage.webUi.previewTooLarge',
        'webWorkspacePage.webUi.kicked',
        'webWorkspacePage.webUi.permReadOnlyHint',
        'webWorkspacePage.webUi.permUploadOnlyHint',
      ];

      for (final dotPath in singleKeys) {
        final enVal = _lookupPath(en, dotPath);
        final zhVal = _lookupPath(zh, dotPath);
        expect(enVal, isA<String>(), reason: 'Missing $dotPath in en.json');
        expect(zhVal, isA<String>(), reason: 'Missing $dotPath in zh-CN.json');
        expect((enVal as String).trim(), isNotEmpty, reason: 'Empty $dotPath in en.json');
        expect((zhVal as String).trim(), isNotEmpty, reason: 'Empty $dotPath in zh-CN.json');
      }
    });
  });
}
