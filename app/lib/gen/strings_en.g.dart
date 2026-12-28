///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import

part of 'strings.g.dart';

// Path: <root>
typedef TranslationsEn = Translations; // ignore: unused_element

class Translations implements BaseTranslations<AppLocale, Translations> {
  /// Returns the current translations of the given [context].
  ///
  /// Usage:
  /// final t = Translations.of(context);
  static Translations of(BuildContext context) => InheritedLocaleData.of<AppLocale, Translations>(context).translations;

  /// You can call this constructor and build your own translation instance of this locale.
  /// Constructing via the enum [AppLocale.build] is preferred.
  Translations({
    Map<String, Node>? overrides,
    PluralResolver? cardinalResolver,
    PluralResolver? ordinalResolver,
    TranslationMetadata<AppLocale, Translations>? meta,
  }) : assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
       $meta =
           meta ??
           TranslationMetadata(
             locale: AppLocale.en,
             overrides: overrides ?? {},
             cardinalResolver: cardinalResolver,
             ordinalResolver: ordinalResolver,
           );

  /// Metadata for the translations of <en>.
  @override
  final TranslationMetadata<AppLocale, Translations> $meta;

  late final Translations _root = this; // ignore: unused_field

  Translations $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => Translations(meta: meta ?? this.$meta);

  // Translations

  /// en: 'English'
  String get locale => 'English';

  /// en: 'PulseDrop'
  String get appName => 'PulseDrop';

  late final TranslationsGeneralEn general = TranslationsGeneralEn.internal(_root);
  late final TranslationsReceiveTabEn receiveTab = TranslationsReceiveTabEn.internal(_root);
  late final TranslationsSendTabEn sendTab = TranslationsSendTabEn.internal(_root);
  late final TranslationsSettingsTabEn settingsTab = TranslationsSettingsTabEn.internal(_root);
  late final TranslationsTroubleshootPageEn troubleshootPage = TranslationsTroubleshootPageEn.internal(_root);
  late final TranslationsNetworkInterfacesPageEn networkInterfacesPage = TranslationsNetworkInterfacesPageEn.internal(_root);
  late final TranslationsReceiveHistoryPageEn receiveHistoryPage = TranslationsReceiveHistoryPageEn.internal(_root);
  late final TranslationsApkPickerPageEn apkPickerPage = TranslationsApkPickerPageEn.internal(_root);
  late final TranslationsSelectedFilesPageEn selectedFilesPage = TranslationsSelectedFilesPageEn.internal(_root);
  late final TranslationsReceivePageEn receivePage = TranslationsReceivePageEn.internal(_root);
  late final TranslationsReceiveOptionsPageEn receiveOptionsPage = TranslationsReceiveOptionsPageEn.internal(_root);
  late final TranslationsSendPageEn sendPage = TranslationsSendPageEn.internal(_root);
  late final TranslationsProgressPageEn progressPage = TranslationsProgressPageEn.internal(_root);
  late final TranslationsWebSharePageEn webSharePage = TranslationsWebSharePageEn.internal(_root);
  late final TranslationsWebWorkspacePageEn webWorkspacePage = TranslationsWebWorkspacePageEn.internal(_root);
  late final TranslationsWebReceivePageEn webReceivePage = TranslationsWebReceivePageEn.internal(_root);
  late final TranslationsWebCodePageEn webCodePage = TranslationsWebCodePageEn.internal(_root);
  late final TranslationsAboutPageEn aboutPage = TranslationsAboutPageEn.internal(_root);
  late final TranslationsDonationPageEn donationPage = TranslationsDonationPageEn.internal(_root);
  late final TranslationsChangelogPageEn changelogPage = TranslationsChangelogPageEn.internal(_root);
  late final TranslationsAppUpdatePageEn appUpdatePage = TranslationsAppUpdatePageEn.internal(_root);
  late final TranslationsAliasGeneratorEn aliasGenerator = TranslationsAliasGeneratorEn.internal(_root);
  late final TranslationsDialogsEn dialogs = TranslationsDialogsEn.internal(_root);
  late final TranslationsSanitizationEn sanitization = TranslationsSanitizationEn.internal(_root);
  late final TranslationsTrayEn tray = TranslationsTrayEn.internal(_root);
  late final TranslationsWebEn web = TranslationsWebEn.internal(_root);
  late final TranslationsAssetPickerEn assetPicker = TranslationsAssetPickerEn.internal(_root);
}

// Path: general
class TranslationsGeneralEn {
  TranslationsGeneralEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Accept'
  String get accept => 'Accept';

  /// en: 'Accepted'
  String get accepted => 'Accepted';

  /// en: 'Add'
  String get add => 'Add';

  /// en: 'Advanced'
  String get advanced => 'Advanced';

  /// en: 'Cancel'
  String get cancel => 'Cancel';

  /// en: 'Close'
  String get close => 'Close';

  /// en: 'Confirm'
  String get confirm => 'Confirm';

  /// en: 'Continue'
  String get continueStr => 'Continue';

  /// en: 'Copy'
  String get copy => 'Copy';

  /// en: 'Copied to Clipboard'
  String get copiedToClipboard => 'Copied to Clipboard';

  /// en: 'Decline'
  String get decline => 'Decline';

  /// en: 'Done'
  String get done => 'Done';

  /// en: 'Delete'
  String get delete => 'Delete';

  /// en: 'Edit'
  String get edit => 'Edit';

  /// en: 'Error'
  String get error => 'Error';

  /// en: 'Example'
  String get example => 'Example';

  /// en: 'Files'
  String get files => 'Files';

  /// en: 'Finished'
  String get finished => 'Finished';

  /// en: 'Hide'
  String get hide => 'Hide';

  /// en: 'Off'
  String get off => 'Off';

  /// en: 'Offline'
  String get offline => 'Offline';

  /// en: 'On'
  String get on => 'On';

  /// en: 'Online'
  String get online => 'Online';

  /// en: 'Open'
  String get open => 'Open';

  /// en: 'Pause'
  String get pause => 'Pause';

  /// en: 'Queue'
  String get queue => 'Queue';

  /// en: 'Quick Save'
  String get quickSave => 'Quick Save';

  /// en: 'Quick Save for "Favorites"'
  String get quickSaveFromFavorites => 'Quick Save for "Favorites"';

  /// en: 'Renamed'
  String get renamed => 'Renamed';

  /// en: 'Undo changes'
  String get reset => 'Undo changes';

  /// en: 'Resume'
  String get resume => 'Resume';

  /// en: 'Retry'
  String get retry => 'Retry';

  /// en: 'Restart'
  String get restart => 'Restart';

  /// en: 'Settings'
  String get settings => 'Settings';

  /// en: 'Skipped'
  String get skipped => 'Skipped';

  /// en: 'Start'
  String get start => 'Start';

  /// en: 'Stop'
  String get stop => 'Stop';

  /// en: 'Save'
  String get save => 'Save';

  /// en: 'Unchanged'
  String get unchanged => 'Unchanged';

  /// en: 'Unknown'
  String get unknown => 'Unknown';

  /// en: 'No items in Clipboard.'
  String get noItemInClipboard => 'No items in Clipboard.';

  /// en: 'Undo'
  String get undo => 'Undo';
}

// Path: receiveTab
class TranslationsReceiveTabEn {
  TranslationsReceiveTabEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Receive'
  String get title => 'Receive';

  /// en: 'Receive via link'
  String get receiveViaLink => 'Receive via link';

  /// en: 'One-way link receive (controlled)'
  String get secondaryReceiveViaLink => 'One-way link receive (controlled)';

  /// en: 'Web Workspace'
  String get webWorkspace => 'Web Workspace';

  /// en: 'Workspace Running'
  String get webWorkspaceRunning => 'Workspace Running';

  late final TranslationsReceiveTabInfoBoxEn infoBox = TranslationsReceiveTabInfoBoxEn.internal(_root);
  late final TranslationsReceiveTabQuickSaveEn quickSave = TranslationsReceiveTabQuickSaveEn.internal(_root);

  /// en: 'Edit profile'
  String get editProfile => 'Edit profile';
}

// Path: sendTab
class TranslationsSendTabEn {
  TranslationsSendTabEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Send'
  String get title => 'Send';

  late final TranslationsSendTabSelectionEn selection = TranslationsSendTabSelectionEn.internal(_root);
  late final TranslationsSendTabPickerEn picker = TranslationsSendTabPickerEn.internal(_root);

  /// en: 'You can also use the "Share" feature of your mobile device to select files more easily.'
  String get shareIntentInfo => 'You can also use the "Share" feature of your mobile device to select files more easily.';

  /// en: 'Nearby devices'
  String get nearbyDevices => 'Nearby devices';

  /// en: 'This Device'
  String get thisDevice => 'This Device';

  /// en: 'Search devices'
  String get scan => 'Search devices';

  /// en: 'Manual sending'
  String get manualSending => 'Manual sending';

  /// en: 'Send mode'
  String get sendMode => 'Send mode';

  late final TranslationsSendTabSendModesEn sendModes = TranslationsSendTabSendModesEn.internal(_root);

  /// en: 'Explanation'
  String get sendModeHelp => 'Explanation';

  /// en: 'Please ensure that the desired target is also on the same Wi-Fi network.'
  String get help => 'Please ensure that the desired target is also on the same Wi-Fi network.';

  /// en: 'Place items to share.'
  String get placeItems => 'Place items to share.';

  /// en: 'Drop files or folders here'
  String get dropZoneTitle => 'Drop files or folders here';

  /// en: 'Multi-file & folder supported · Release to queue'
  String get dropZoneHint => 'Multi-file & folder supported · Release to queue';

  /// en: 'Scanning your local network…'
  String get scanningHint => 'Scanning your local network…';

  /// en: 'Check firewall'
  String get emptyHintFirewall => 'Check firewall';

  /// en: 'VPN / virtual NICs'
  String get emptyHintVpnFilter => 'VPN / virtual NICs';

  /// en: '6-digit code'
  String get emptyHintShortCode => '6-digit code';

  /// en: 'Web Workspace'
  String get emptyHintWorkspace => 'Web Workspace';

  /// en: 'Paste & send'
  String get quickPasteSend => 'Paste & send';

  /// en: 'Text queued from clipboard'
  String get clipboardQueuedToast => 'Text queued from clipboard';
}

// Path: settingsTab
class TranslationsSettingsTabEn {
  TranslationsSettingsTabEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Settings'
  String get title => 'Settings';

  late final TranslationsSettingsTabGeneralEn general = TranslationsSettingsTabGeneralEn.internal(_root);
  late final TranslationsSettingsTabReceiveEn receive = TranslationsSettingsTabReceiveEn.internal(_root);
  late final TranslationsSettingsTabSendEn send = TranslationsSettingsTabSendEn.internal(_root);
  late final TranslationsSettingsTabNetworkEn network = TranslationsSettingsTabNetworkEn.internal(_root);
  late final TranslationsSettingsTabOtherEn other = TranslationsSettingsTabOtherEn.internal(_root);

  /// en: 'Advanced settings'
  String get advancedSettings => 'Advanced settings';
}

// Path: troubleshootPage
class TranslationsTroubleshootPageEn {
  TranslationsTroubleshootPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Troubleshoot'
  String get title => 'Troubleshoot';

  /// en: 'Does the app not work as expected? Here you can find some common solutions to problems.'
  String get subTitle => 'Does the app not work as expected? Here you can find some common solutions to problems.';

  /// en: 'Solution:'
  String get solution => 'Solution:';

  /// en: 'Fix automatically'
  String get fixButton => 'Fix automatically';

  late final TranslationsTroubleshootPageFirewallEn firewall = TranslationsTroubleshootPageFirewallEn.internal(_root);
  late final TranslationsTroubleshootPageNoDiscoveryEn noDiscovery = TranslationsTroubleshootPageNoDiscoveryEn.internal(_root);
  late final TranslationsTroubleshootPageNoConnectionEn noConnection = TranslationsTroubleshootPageNoConnectionEn.internal(_root);
  late final TranslationsTroubleshootPageHealthCheckEn healthCheck = TranslationsTroubleshootPageHealthCheckEn.internal(_root);
}

// Path: networkInterfacesPage
class TranslationsNetworkInterfacesPageEn {
  TranslationsNetworkInterfacesPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Network Interfaces'
  String get title => 'Network Interfaces';

  /// en: 'By default, PulseDrop uses all available network interfaces. You can exclude unwanted networks here. You need to restart the server to apply the changes.'
  String get info =>
      'By default, PulseDrop uses all available network interfaces. You can exclude unwanted networks here. You need to restart the server to apply the changes.';

  /// en: 'Preview'
  String get preview => 'Preview';

  /// en: 'Whitelist'
  String get whitelist => 'Whitelist';

  /// en: 'Blacklist'
  String get blacklist => 'Blacklist';

  /// en: 'Exclude common VPN / virtual interfaces'
  String get excludeVpnInterfaces => 'Exclude common VPN / virtual interfaces';

  /// en: 'Built-in filters: 198.18.0.0/15 (Clash / Mihomo fake-ip), 100.64.0.0/10 (Tailscale, etc.), 10.8.0.0/16 (OpenVPN), and WSL2 / Hyper-V / VMware / VirtualBox / Docker / Npcap virtual adapters'
  String get excludeVpnInterfacesHint =>
      'Built-in filters: 198.18.0.0/15 (Clash / Mihomo fake-ip), 100.64.0.0/10 (Tailscale, etc.), 10.8.0.0/16 (OpenVPN), and WSL2 / Hyper-V / VMware / VirtualBox / Docker / Npcap virtual adapters';
}

// Path: receiveHistoryPage
class TranslationsReceiveHistoryPageEn {
  TranslationsReceiveHistoryPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'History'
  String get title => 'History';

  /// en: 'Open folder'
  String get openFolder => 'Open folder';

  /// en: 'Delete history'
  String get deleteHistory => 'Delete history';

  /// en: 'The history is empty.'
  String get empty => 'The history is empty.';

  /// en: 'Sent to {alias}'
  String sentTo({required Object alias}) => 'Sent to ${alias}';

  /// en: 'SHA-256 copied to clipboard'
  String get sha256Copied => 'SHA-256 copied to clipboard';

  /// en: 'Search filename or device…'
  String get searchHint => 'Search filename or device…';

  /// en: 'All'
  String get filterAll => 'All';

  /// en: 'Received'
  String get filterReceived => 'Received';

  /// en: 'Sent'
  String get filterSent => 'Sent';

  /// en: 'Images'
  String get filterImages => 'Images';

  /// en: 'Videos'
  String get filterVideos => 'Videos';

  /// en: 'Text'
  String get filterText => 'Text';

  /// en: 'Files'
  String get filterFiles => 'Files';

  /// en: 'Today'
  String get today => 'Today';

  /// en: 'Yesterday'
  String get yesterday => 'Yesterday';

  /// en: 'Forward / Resend'
  String get resend => 'Forward / Resend';

  /// en: 'Added to Send queue'
  String get addedToSendQueue => 'Added to Send queue';

  late final TranslationsReceiveHistoryPageEntryActionsEn entryActions = TranslationsReceiveHistoryPageEntryActionsEn.internal(_root);
}

// Path: apkPickerPage
class TranslationsApkPickerPageEn {
  TranslationsApkPickerPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Apps (APK)'
  String get title => 'Apps (APK)';

  /// en: 'Exclude system apps'
  String get excludeSystemApps => 'Exclude system apps';

  /// en: 'Exclude non-launchable apps'
  String get excludeAppsWithoutLaunchIntent => 'Exclude non-launchable apps';

  /// en: '{n} Apps'
  String apps({required Object n}) => '${n} Apps';

  /// en: 'Select Multiple'
  String get selectMultiple => 'Select Multiple';

  /// en: 'Add {n} Apps'
  String addSelected({required Object n}) => 'Add ${n} Apps';

  /// en: 'Search apps…'
  String get searchHint => 'Search apps…';
}

// Path: selectedFilesPage
class TranslationsSelectedFilesPageEn {
  TranslationsSelectedFilesPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Delete all'
  String get deleteAll => 'Delete all';
}

// Path: receivePage
class TranslationsReceivePageEn {
  TranslationsReceivePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: '(one) {wants to send you a file} (other) {wants to send you {n} files}'
  String subTitle({required num n}) =>
      (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(n, one: 'wants to send you a file', other: 'wants to send you ${n} files');

  /// en: 'sent you a message:'
  String get subTitleMessage => 'sent you a message:';

  /// en: 'sent you a link:'
  String get subTitleLink => 'sent you a link:';

  /// en: 'The sender has canceled the request.'
  String get canceled => 'The sender has canceled the request.';

  /// en: 'Total size: {size}'
  String totalSize({required Object size}) => 'Total size: ${size}';

  /// en: '+{n} more files'
  String moreFiles({required Object n}) => '+${n} more files';

  /// en: 'Save to: {path}'
  String saveTo({required Object path}) => 'Save to: ${path}';
}

// Path: receiveOptionsPage
class TranslationsReceiveOptionsPageEn {
  TranslationsReceiveOptionsPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Options'
  String get title => 'Options';

  /// en: 'Save to folder'
  String get destination => _root.settingsTab.receive.destination;

  /// en: '(PulseDrop folder)'
  String get appDirectory => '(PulseDrop folder)';

  /// en: 'Save media to gallery'
  String get saveToGallery => _root.settingsTab.receive.saveToGallery;

  /// en: 'Turned off automatically because there are folders.'
  String get saveToGalleryOff => 'Turned off automatically because there are folders.';
}

// Path: sendPage
class TranslationsSendPageEn {
  TranslationsSendPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Waiting for response…'
  String get waiting => 'Waiting for response…';

  /// en: 'The recipient has rejected the request.'
  String get rejected => 'The recipient has rejected the request.';

  /// en: 'Too many attempts'
  String get tooManyAttempts => _root.web.tooManyAttempts;

  /// en: 'The recipient is busy with another request.'
  String get busy => 'The recipient is busy with another request.';
}

// Path: progressPage
class TranslationsProgressPageEn {
  TranslationsProgressPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Sending files'
  String get titleSending => 'Sending files';

  /// en: 'Receiving files'
  String get titleReceiving => 'Receiving files';

  /// en: 'Saved in Photos'
  String get savedToGallery => 'Saved in Photos';

  /// en: 'Paused'
  String get paused => 'Paused';

  /// en: 'Instant match (SHA-256)'
  String get instantSkipped => 'Instant match (SHA-256)';

  /// en: '+{n} empty folders'
  String emptyDirectoriesCount({required Object n}) => '+${n} empty folders';

  late final TranslationsProgressPageTotalEn total = TranslationsProgressPageTotalEn.internal(_root);

  /// en: 'Mini window'
  String get minimizeWindow => 'Mini window';

  /// en: 'Restore window'
  String get restoreWindow => 'Restore window';

  late final TranslationsProgressPageActionsEn actions = TranslationsProgressPageActionsEn.internal(_root);
  late final TranslationsProgressPageRemainingTimeEn remainingTime = TranslationsProgressPageRemainingTimeEn.internal(_root);
}

// Path: webSharePage
class TranslationsWebSharePageEn {
  TranslationsWebSharePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Share via link'
  String get title => 'Share via link';

  /// en: 'Starting server…'
  String get loading => 'Starting server…';

  /// en: 'Stopping server…'
  String get stopping => 'Stopping server…';

  /// en: 'An error occurred while starting the server.'
  String get error => 'An error occurred while starting the server.';

  /// en: '(one) {Open this link in your browser:} (other) {Open one of these links in your browser:}'
  String openLink({required num n}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(
    n,
    one: 'Open this link in your browser:',
    other: 'Open one of these links in your browser:',
  );

  /// en: 'Requests'
  String get requests => 'Requests';

  /// en: 'No requests yet.'
  String get noRequests => 'No requests yet.';

  /// en: 'Encryption'
  String get encryption => _root.settingsTab.network.encryption;

  /// en: 'Automatically accept requests'
  String get autoAccept => 'Automatically accept requests';

  /// en: 'Require PIN'
  String get requirePin => 'Require PIN';

  /// en: 'The PIN is "{pin}"'
  String pinHint({required Object pin}) => 'The PIN is "${pin}"';

  /// en: 'PulseDrop uses a self-signed certificate. You need to accept it in your browser.'
  String get encryptionHint => 'PulseDrop uses a self-signed certificate. You need to accept it in your browser.';

  /// en: 'Pending requests: {n}'
  String pendingRequests({required Object n}) => 'Pending requests: ${n}';

  /// en: 'Shared files'
  String get sharedFiles => 'Shared files';

  /// en: 'Downloaded {n}x'
  String downloadedCount({required Object n}) => 'Downloaded ${n}x';
}

// Path: webWorkspacePage
class TranslationsWebWorkspacePageEn {
  TranslationsWebWorkspacePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Web Workspace'
  String get title => 'Web Workspace';

  /// en: 'Starting Web Workspace…'
  String get loading => 'Starting Web Workspace…';

  /// en: 'Could not start Web Workspace.'
  String get error => 'Could not start Web Workspace.';

  /// en: 'Scan once with your phone camera to send/receive files and sync clipboard in both directions without installing an app.'
  String get hint => 'Scan once with your phone camera to send/receive files and sync clipboard in both directions without installing an app.';

  /// en: '{n} connected'
  String connectedCount({required Object n}) => '${n} connected';

  /// en: 'Reset link'
  String get resetLink => 'Reset link';

  /// en: 'Workspace link reset'
  String get linkResetToast => 'Workspace link reset';

  /// en: 'Stop Workspace'
  String get stopWorkspace => 'Stop Workspace';

  /// en: 'Keep running'
  String get keepRunning => 'Keep running';

  /// en: 'Stop & close'
  String get stopAndClose => 'Stop & close';

  /// en: 'Web Workspace is running'
  String get closeDialogTitle => 'Web Workspace is running';

  /// en: 'Keep the bidirectional session running in the background or stop and close it?'
  String get closeDialogContent => 'Keep the bidirectional session running in the background or stop and close it?';

  /// en: 'Share to phone'
  String get tabShare => 'Share to phone';

  /// en: 'Received'
  String get tabReceived => 'Received';

  /// en: 'Clipboard'
  String get tabClipboard => 'Clipboard';

  /// en: 'Add files'
  String get addFiles => 'Add files';

  /// en: 'Add folder'
  String get addFolder => 'Add folder';

  /// en: 'Paste (Ctrl+V)'
  String get pasteClipboard => 'Paste (Ctrl+V)';

  /// en: 'Clear'
  String get clearList => 'Clear';

  /// en: 'Drop files/folders here or press Ctrl+V to share screenshots & text'
  String get dropHint => 'Drop files/folders here or press Ctrl+V to share screenshots & text';

  /// en: 'No shared files yet.'
  String get noSharedFiles => 'No shared files yet.';

  /// en: 'No received files yet.'
  String get noReceivedFiles => 'No received files yet.';

  /// en: 'No clipboard messages yet.'
  String get noClipboardEntries => 'No clipboard messages yet.';

  /// en: 'Open folder'
  String get openReceiveFolder => 'Open folder';

  /// en: 'Auto-accept uploads'
  String get autoAcceptUploads => 'Auto-accept uploads';

  /// en: 'Auto-write phone text to PC clipboard'
  String get autoCopyClipboard => 'Auto-write phone text to PC clipboard';

  /// en: 'Push clipboard'
  String get pushCurrentClipboard => 'Push clipboard';

  /// en: 'Enter text or URL to send to phone…'
  String get clipboardPlaceholder => 'Enter text or URL to send to phone…';

  /// en: 'Send'
  String get sendClipboard => 'Send';

  /// en: 'From phone'
  String get fromPhone => 'From phone';

  /// en: 'From PC'
  String get fromHost => 'From PC';

  /// en: 'Open link'
  String get openLink => 'Open link';

  /// en: 'Require PIN'
  String get pinProtect => 'Require PIN';

  /// en: '↑ {up} ↓ {down}'
  String trafficStats({required Object up, required Object down}) => '↑ ${up}  ↓ ${down}';

  /// en: 'Workspace running · {n} connected'
  String statusBarRunning({required Object n}) => 'Workspace running · ${n} connected';

  /// en: 'Added clipboard content to shared queue'
  String get pastedToShare => 'Added clipboard content to shared queue';

  /// en: 'Pushed clipboard text to phone'
  String get pastedToClipboard => 'Pushed clipboard text to phone';

  /// en: 'Retry failed'
  String get retryFailed => 'Retry failed';

  /// en: 'Reconnect'
  String get reconnect => 'Reconnect';

  /// en: 'Session expiry'
  String get expiryLabel => 'Session expiry';

  /// en: '30 min'
  String get expiry30m => '30 min';

  /// en: '2 hours'
  String get expiry2h => '2 hours';

  /// en: 'Until closed'
  String get expiryManual => 'Until closed';

  /// en: 'Client permissions'
  String get permissionLabel => 'Client permissions';

  /// en: 'Bidirectional'
  String get permBidirectional => 'Bidirectional';

  /// en: 'Download only'
  String get permReadOnly => 'Download only';

  /// en: 'Upload only'
  String get permUploadOnly => 'Upload only';

  /// en: 'Connected devices ({n})'
  String connectedClientsTitle({required Object n}) => 'Connected devices (${n})';

  /// en: 'Disconnect'
  String get kickClient => 'Disconnect';

  /// en: 'Device disconnected'
  String get kickedToast => 'Device disconnected';

  late final TranslationsWebWorkspacePageWebUiEn webUi = TranslationsWebWorkspacePageWebUiEn.internal(_root);
}

// Path: webReceivePage
class TranslationsWebReceivePageEn {
  TranslationsWebReceivePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Receive via link'
  String get title => 'Receive via link';

  /// en: 'Preparing receive link…'
  String get loading => 'Preparing receive link…';

  /// en: 'Could not start link receiving.'
  String get error => 'Could not start link receiving.';

  /// en: 'Anyone on the same local network with this link can send files or text to you in their browser. Closing this page immediately invalidates the link.'
  String get hint =>
      'Anyone on the same local network with this link can send files or text to you in their browser. Closing this page immediately invalidates the link.';

  /// en: 'HTTPS is enabled and the companion HTTP port could not be opened. Browsers may warn about an untrusted certificate.'
  String get httpsWarning => 'HTTPS is enabled and the companion HTTP port could not be opened. Browsers may warn about an untrusted certificate.';

  /// en: 'Active'
  String get statusActive => 'Active';

  /// en: 'Expired'
  String get statusExpired => 'Expired';

  /// en: 'Limit reached'
  String get statusConsumed => 'Limit reached';

  /// en: 'Expires in {time}'
  String expiresIn({required Object time}) => 'Expires in ${time}';

  /// en: 'No expiry'
  String get noExpiry => 'No expiry';

  /// en: '{remaining}/{total} uploads left'
  String usesStatusLimited({required Object remaining, required Object total}) => '${remaining}/${total} uploads left';

  /// en: 'Uploads: unlimited'
  String get usesStatusUnlimited => 'Uploads: unlimited';

  /// en: 'Reset link'
  String get resetLink => 'Reset link';

  /// en: 'Previous link invalidated. New link generated.'
  String get linkResetToast => 'Previous link invalidated. New link generated.';

  /// en: 'Stop receiving'
  String get stopReceiving => 'Stop receiving';

  /// en: 'Security & Limits'
  String get securitySettings => 'Security & Limits';

  /// en: 'Allowed uploads'
  String get maxUsesLabel => 'Allowed uploads';

  /// en: 'Unlimited'
  String get maxUsesUnlimited => 'Unlimited';

  /// en: '{n}x'
  String maxUsesCount({required Object n}) => '${n}x';

  /// en: 'Link validity'
  String get expiryLabel => 'Link validity';

  /// en: '{n} min'
  String expiryMinutes({required Object n}) => '${n} min';

  /// en: 'Until closed'
  String get expiryUnlimited => 'Until closed';

  /// en: 'Automatically accept uploads'
  String get autoAccept => 'Automatically accept uploads';

  /// en: 'When disabled, every upload request requires manual confirmation on this device.'
  String get autoAcceptHint => 'When disabled, every upload request requires manual confirmation on this device.';

  /// en: 'Require PIN'
  String get requirePin => 'Require PIN';

  /// en: 'PIN: "{pin}" (not included in the link, share separately)'
  String pinHint({required Object pin}) => 'PIN: "${pin}" (not included in the link, share separately)';

  /// en: 'Incoming uploads'
  String get requests => 'Incoming uploads';

  /// en: 'No upload requests yet.'
  String get noRequests => 'No upload requests yet.';

  /// en: 'Active upload in progress'
  String get closeConfirmTitle => 'Active upload in progress';

  /// en: 'Closing this page will immediately abort ongoing transfers and invalidate the link. Continue?'
  String get closeConfirmContent => 'Closing this page will immediately abort ongoing transfers and invalidate the link. Continue?';

  /// en: 'Text message'
  String get textMessage => 'Text message';

  /// en: 'Waiting for confirmation'
  String get statusWaiting => 'Waiting for confirmation';

  /// en: 'Receiving…'
  String get statusSending => 'Receiving…';

  /// en: 'Completed'
  String get statusFinished => 'Completed';

  /// en: 'Completed with errors'
  String get statusFinishedWithErrors => 'Completed with errors';

  /// en: 'Declined'
  String get statusDeclined => 'Declined';

  /// en: 'Canceled'
  String get statusCanceled => 'Canceled';

  late final TranslationsWebReceivePageWebUploadEn webUpload = TranslationsWebReceivePageWebUploadEn.internal(_root);
}

// Path: webCodePage
class TranslationsWebCodePageEn {
  TranslationsWebCodePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'PulseDrop'
  String get title => 'PulseDrop';

  /// en: 'Download shared files'
  String get sendModeSubtitle => 'Download shared files';

  /// en: 'Upload files or text'
  String get receiveModeSubtitle => 'Upload files or text';

  /// en: 'Enter code to connect'
  String get bothModeSubtitle => 'Enter code to connect';

  /// en: 'Bidirectional file & clipboard workspace'
  String get workspaceModeSubtitle => 'Bidirectional file & clipboard workspace';

  /// en: 'Enter 6-digit access code'
  String get inputLabel => 'Enter 6-digit access code';

  /// en: 'Enter the 6-digit code shown on the host device.'
  String get inputHint => 'Enter the 6-digit code shown on the host device.';

  /// en: 'Continue'
  String get submitButton => 'Continue';

  /// en: 'Please enter all 6 digits.'
  String get incompleteCode => 'Please enter all 6 digits.';

  /// en: 'Incorrect code. {n} attempts remaining.'
  String invalidCode({required Object n}) => 'Incorrect code. ${n} attempts remaining.';

  /// en: 'Incorrect code. {n} attempt left before this device is blocked.'
  String invalidCodeFinalWarning({required Object n}) => 'Incorrect code. ${n} attempt left before this device is blocked.';

  /// en: 'Too many wrong attempts. Please wait {seconds}s.'
  String cooldown({required Object seconds}) => 'Too many wrong attempts. Please wait ${seconds}s.';

  /// en: 'This device has been blocked for this session. Scan the QR code or ask the host to rotate the code.'
  String get ipBlocked => 'This device has been blocked for this session. Scan the QR code or ask the host to rotate the code.';

  /// en: 'This share session has expired.'
  String get expiredError => 'This share session has expired.';

  /// en: 'This share session has reached its usage limit.'
  String get consumedError => 'This share session has reached its usage limit.';

  /// en: 'No active short-code session on this device.'
  String get inactiveError => 'No active short-code session on this device.';
}

// Path: aboutPage
class TranslationsAboutPageEn {
  TranslationsAboutPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'About PulseDrop'
  String get title => 'About PulseDrop';

  List<String> get description => [
    'PulseDrop is a free, open-source app that allows you to securely share files and messages with nearby devices over your local network without needing an internet connection.',
    'This app is available on Android, iOS, macOS, Windows and Linux. You can find all download options on the official homepage.',
  ];

  /// en: 'Author'
  String get author => 'Author';

  /// en: 'Contributors'
  String get contributors => 'Contributors';

  /// en: 'Packagers'
  String get packagers => 'Packagers';

  /// en: 'Translators'
  String get translators => 'Translators';
}

// Path: donationPage
class TranslationsDonationPageEn {
  TranslationsDonationPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Donate'
  String get title => 'Donate';

  /// en: 'PulseDrop is free, open-source and without any ads. If you like the app, you can support the development with a donation.'
  String get info => 'PulseDrop is free, open-source and without any ads. If you like the app, you can support the development with a donation.';

  /// en: 'Donate {amount}'
  String donate({required Object amount}) => 'Donate ${amount}';

  /// en: 'Thank you very much!'
  String get thanks => 'Thank you very much!';

  /// en: 'Restore purchase'
  String get restore => 'Restore purchase';
}

// Path: changelogPage
class TranslationsChangelogPageEn {
  TranslationsChangelogPageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Changelog'
  String get title => 'Changelog';
}

// Path: appUpdatePage
class TranslationsAppUpdatePageEn {
  TranslationsAppUpdatePageEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Check for updates'
  String get title => 'Check for updates';

  /// en: 'Software updates'
  String get softwareUpdates => 'Software updates';

  /// en: 'Download the latest installer from GitHub Releases'
  String get softwareUpdatesHint => 'Download the latest installer from GitHub Releases';

  /// en: 'Current version'
  String get currentVersion => 'Current version';

  /// en: 'Loading…'
  String get loading => 'Loading…';

  /// en: 'Released {date}'
  String released({required Object date}) => 'Released ${date}';

  /// en: 'Remote {version} ({tag})'
  String remote({required Object version, required Object tag}) => 'Remote ${version} (${tag})';

  /// en: 'Update available'
  String get updateAvailable => 'Update available';

  /// en: 'Same-version package refreshed'
  String get sameVersionRefresh => 'Same-version package refreshed';

  /// en: 'Up to date'
  String get upToDate => 'Up to date';

  /// en: 'Check again'
  String get checkAgain => 'Check again';

  /// en: 'Download and install'
  String get downloadAndInstall => 'Download and install';

  /// en: 'No update needed'
  String get noUpdateNeeded => 'No update needed';

  /// en: 'Release notes'
  String get releaseNotes => 'Release notes';

  /// en: 'Downloading {percent}%'
  String downloadProgress({required Object percent}) => 'Downloading ${percent}%';

  /// en: 'Download complete; extracting and installing… do not close the window'
  String get installing => 'Download complete; extracting and installing… do not close the window';

  /// en: 'Installer opened; follow the prompts to finish the update'
  String get installerOpened => 'Installer opened; follow the prompts to finish the update';

  /// en: 'New version available: {version}'
  String newVersionAvailable({required Object version}) => 'New version available: ${version}';

  /// en: 'Skip this version'
  String get skipVersion => 'Skip this version';

  /// en: 'Later'
  String get later => 'Later';

  /// en: 'Update now'
  String get updateNow => 'Update now';
}

// Path: aliasGenerator
class TranslationsAliasGeneratorEn {
  TranslationsAliasGeneratorEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations
  List<String> get adjectives => [
    'Adorable',
    'Beautiful',
    'Big',
    'Bright',
    'Clean',
    'Clever',
    'Cool',
    'Cute',
    'Cunning',
    'Determined',
    'Energetic',
    'Efficient',
    'Fantastic',
    'Fast',
    'Fine',
    'Fresh',
    'Good',
    'Gorgeous',
    'Great',
    'Handsome',
    'Hot',
    'Kind',
    'Lovely',
    'Mystic',
    'Neat',
    'Nice',
    'Patient',
    'Pretty',
    'Powerful',
    'Rich',
    'Secret',
    'Smart',
    'Solid',
    'Special',
    'Strategic',
    'Strong',
    'Tidy',
    'Wise',
  ];
  List<String> get fruits => [
    'Apple',
    'Avocado',
    'Banana',
    'Blackberry',
    'Blueberry',
    'Broccoli',
    'Carrot',
    'Cherry',
    'Coconut',
    'Grape',
    'Lemon',
    'Lettuce',
    'Mango',
    'Melon',
    'Mushroom',
    'Onion',
    'Orange',
    'Papaya',
    'Peach',
    'Pear',
    'Pineapple',
    'Potato',
    'Pumpkin',
    'Raspberry',
    'Strawberry',
    'Tomato',
  ];

  /// In some languages, the adjective must be last.
  ///
  /// en: '{adjective} {fruit}'
  String combination({required Object adjective, required Object fruit}) => '${adjective} ${fruit}';
}

// Path: dialogs
class TranslationsDialogsEn {
  TranslationsDialogsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations
  late final TranslationsDialogsAddFileEn addFile = TranslationsDialogsAddFileEn.internal(_root);
  late final TranslationsDialogsOpenFileEn openFile = TranslationsDialogsOpenFileEn.internal(_root);
  late final TranslationsDialogsAddressInputEn addressInput = TranslationsDialogsAddressInputEn.internal(_root);
  late final TranslationsDialogsCancelSessionEn cancelSession = TranslationsDialogsCancelSessionEn.internal(_root);
  late final TranslationsDialogsCannotOpenFileEn cannotOpenFile = TranslationsDialogsCannotOpenFileEn.internal(_root);
  late final TranslationsDialogsEncryptionDisabledNoticeEn encryptionDisabledNotice = TranslationsDialogsEncryptionDisabledNoticeEn.internal(_root);
  late final TranslationsDialogsErrorDialogEn errorDialog = TranslationsDialogsErrorDialogEn.internal(_root);
  late final TranslationsDialogsFavoriteDialogEn favoriteDialog = TranslationsDialogsFavoriteDialogEn.internal(_root);
  late final TranslationsDialogsFavoriteDeleteDialogEn favoriteDeleteDialog = TranslationsDialogsFavoriteDeleteDialogEn.internal(_root);
  late final TranslationsDialogsFavoriteEditDialogEn favoriteEditDialog = TranslationsDialogsFavoriteEditDialogEn.internal(_root);
  late final TranslationsDialogsFileInfoEn fileInfo = TranslationsDialogsFileInfoEn.internal(_root);
  late final TranslationsDialogsFileNameInputEn fileNameInput = TranslationsDialogsFileNameInputEn.internal(_root);
  late final TranslationsDialogsHistoryClearDialogEn historyClearDialog = TranslationsDialogsHistoryClearDialogEn.internal(_root);
  late final TranslationsDialogsLocalNetworkUnauthorizedEn localNetworkUnauthorized = TranslationsDialogsLocalNetworkUnauthorizedEn.internal(_root);
  late final TranslationsDialogsMessageInputEn messageInput = TranslationsDialogsMessageInputEn.internal(_root);
  late final TranslationsDialogsNoFilesEn noFiles = TranslationsDialogsNoFilesEn.internal(_root);
  late final TranslationsDialogsNoPermissionEn noPermission = TranslationsDialogsNoPermissionEn.internal(_root);
  late final TranslationsDialogsNotAvailableOnPlatformEn notAvailableOnPlatform = TranslationsDialogsNotAvailableOnPlatformEn.internal(_root);
  late final TranslationsDialogsQrEn qr = TranslationsDialogsQrEn.internal(_root);
  late final TranslationsDialogsQuickActionsEn quickActions = TranslationsDialogsQuickActionsEn.internal(_root);
  late final TranslationsDialogsQuickSaveNoticeEn quickSaveNotice = TranslationsDialogsQuickSaveNoticeEn.internal(_root);
  late final TranslationsDialogsQuickSaveFromFavoritesNoticeEn quickSaveFromFavoritesNotice =
      TranslationsDialogsQuickSaveFromFavoritesNoticeEn.internal(_root);
  late final TranslationsDialogsPinEn pin = TranslationsDialogsPinEn.internal(_root);
  late final TranslationsDialogsSendModeHelpEn sendModeHelp = TranslationsDialogsSendModeHelpEn.internal(_root);
  late final TranslationsDialogsZoomEn zoom = TranslationsDialogsZoomEn.internal(_root);
  late final TranslationsDialogsDeviceProfileEn deviceProfile = TranslationsDialogsDeviceProfileEn.internal(_root);
  late final TranslationsDialogsShortCodeConnectEn shortCodeConnect = TranslationsDialogsShortCodeConnectEn.internal(_root);
}

// Path: sanitization
class TranslationsSanitizationEn {
  TranslationsSanitizationEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Filename cannot be empty'
  String get empty => 'Filename cannot be empty';

  /// en: 'Filename contains invalid characters'
  String get invalid => 'Filename contains invalid characters';
}

// Path: tray
class TranslationsTrayEn {
  TranslationsTrayEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Open'
  String get open => _root.general.open;

  /// en: 'Quit PulseDrop'
  String get close => 'Quit PulseDrop';

  /// en: 'Exit'
  String get closeWindows => 'Exit';

  /// en: 'Quick Save: {mode}'
  String quickSaveLabel({required Object mode}) => 'Quick Save: ${mode}';

  /// en: 'Open Web Workspace'
  String get webWorkspaceOpen => 'Open Web Workspace';

  /// en: 'Start Web Workspace'
  String get webWorkspaceStart => 'Start Web Workspace';

  /// en: 'Send clipboard to'
  String get sendClipboardTo => 'Send clipboard to';

  /// en: 'No favorite devices'
  String get noFavorites => 'No favorite devices';

  /// en: 'Open receive folder'
  String get openReceiveFolder => 'Open receive folder';
}

// Path: web
class TranslationsWebEn {
  TranslationsWebEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Waiting for response…'
  String get waiting => _root.sendPage.waiting;

  /// en: 'Enter PIN'
  String get enterPin => 'Enter PIN';

  /// en: 'Invalid PIN'
  String get invalidPin => 'Invalid PIN';

  /// en: 'Too many attempts'
  String get tooManyAttempts => 'Too many attempts';

  /// en: 'Rejected'
  String get rejected => 'Rejected';

  /// en: 'Files'
  String get files => 'Files';

  /// en: 'File name'
  String get fileName => 'File name';

  /// en: 'Size'
  String get size => 'Size';

  /// en: 'Files from {alias}'
  String filesFrom({required Object alias}) => 'Files from ${alias}';

  /// en: '{remaining}/{total} scans remaining'
  String usesStatusLimited({required Object remaining, required Object total}) => '${remaining}/${total} scans remaining';

  /// en: 'Scans: unlimited'
  String get usesStatusUnlimited => 'Scans: unlimited';

  /// en: 'Download all (ZIP)'
  String get downloadAllZip => 'Download all (ZIP)';

  /// en: 'Unlock'
  String get pinSubmit => 'Unlock';

  /// en: 'Copied to clipboard'
  String get copied => 'Copied to clipboard';

  /// en: 'Text preview'
  String get previewTitle => 'Text preview';

  /// en: 'Downloaded'
  String get downloadedBadge => 'Downloaded';

  /// en: 'Access unavailable'
  String get error403Title => 'Access unavailable';

  /// en: 'This share link is invalid, expired, or has been closed by the host.'
  String get error403Hint => 'This share link is invalid, expired, or has been closed by the host.';
}

// Path: assetPicker
class TranslationsAssetPickerEn {
  TranslationsAssetPickerEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Confirm'
  String get confirm => 'Confirm';

  /// en: 'Cancel'
  String get cancel => 'Cancel';

  /// en: 'Edit'
  String get edit => 'Edit';

  /// en: 'GIF'
  String get gifIndicator => 'GIF';

  /// en: 'Load failed'
  String get loadFailed => 'Load failed';

  /// en: 'Origin'
  String get original => 'Origin';

  /// en: 'Preview'
  String get preview => 'Preview';

  /// en: 'Select'
  String get select => 'Select';

  /// en: 'Empty list'
  String get emptyList => 'Empty list';

  /// en: 'Unsupported file type.'
  String get unSupportedAssetType => 'Unsupported file type.';

  /// en: 'Unable to access all files on the device'
  String get unableToAccessAll => 'Unable to access all files on the device';

  /// en: 'Only view files and albums accessible to the app.'
  String get viewingLimitedAssetsTip => 'Only view files and albums accessible to the app.';

  /// en: 'Click to update accessible files'
  String get changeAccessibleLimitedAssets => 'Click to update accessible files';

  /// en: 'App can only access some files on the device. Go to system settings and allow the app to access all media on the device.'
  String get accessAllTip =>
      'App can only access some files on the device. Go to system settings and allow the app to access all media on the device.';

  /// en: 'Go to system settings'
  String get goToSystemSettings => 'Go to system settings';

  /// en: 'Continue with limited access'
  String get accessLimitedAssets => 'Continue with limited access';

  /// en: 'Accessible files'
  String get accessiblePathName => 'Accessible files';

  /// en: 'Audio'
  String get sTypeAudioLabel => 'Audio';

  /// en: 'Image'
  String get sTypeImageLabel => 'Image';

  /// en: 'Video'
  String get sTypeVideoLabel => 'Video';

  /// en: 'Other media'
  String get sTypeOtherLabel => 'Other media';

  /// en: 'play'
  String get sActionPlayHint => 'play';

  /// en: 'preview'
  String get sActionPreviewHint => 'preview';

  /// en: 'select'
  String get sActionSelectHint => 'select';

  /// en: 'change path'
  String get sActionSwitchPathLabel => 'change path';

  /// en: 'use camera'
  String get sActionUseCameraHint => 'use camera';

  /// en: 'duration'
  String get sNameDurationLabel => 'duration';

  /// en: 'count'
  String get sUnitAssetCountLabel => 'count';
}

// Path: receiveTab.infoBox
class TranslationsReceiveTabInfoBoxEn {
  TranslationsReceiveTabInfoBoxEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'IP:'
  String get ip => 'IP:';

  /// en: 'Port:'
  String get port => 'Port:';

  /// en: 'Device name:'
  String get alias => 'Device name:';
}

// Path: receiveTab.quickSave
class TranslationsReceiveTabQuickSaveEn {
  TranslationsReceiveTabQuickSaveEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Off'
  String get off => _root.general.off;

  /// en: 'Favorites'
  String get favorites => 'Favorites';

  /// en: 'On'
  String get on => _root.general.on;
}

// Path: sendTab.selection
class TranslationsSendTabSelectionEn {
  TranslationsSendTabSelectionEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Selection'
  String get title => 'Selection';

  /// en: 'Files: {files}'
  String files({required Object files}) => 'Files: ${files}';

  /// en: 'Size: {size}'
  String size({required Object size}) => 'Size: ${size}';
}

// Path: sendTab.picker
class TranslationsSendTabPickerEn {
  TranslationsSendTabPickerEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'File'
  String get file => 'File';

  /// en: 'Folder'
  String get folder => 'Folder';

  /// en: 'Media'
  String get media => 'Media';

  /// en: 'Text'
  String get text => 'Text';

  /// en: 'App'
  String get app => 'App';

  /// en: 'Paste'
  String get clipboard => 'Paste';
}

// Path: sendTab.sendModes
class TranslationsSendTabSendModesEn {
  TranslationsSendTabSendModesEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Single recipient'
  String get single => 'Single recipient';

  /// en: 'Multiple recipients'
  String get multiple => 'Multiple recipients';

  /// en: 'Share via link'
  String get link => 'Share via link';
}

// Path: settingsTab.general
class TranslationsSettingsTabGeneralEn {
  TranslationsSettingsTabGeneralEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'General'
  String get title => 'General';

  /// en: 'Theme'
  String get brightness => 'Theme';

  late final TranslationsSettingsTabGeneralBrightnessOptionsEn brightnessOptions = TranslationsSettingsTabGeneralBrightnessOptionsEn.internal(_root);

  /// en: 'Color'
  String get color => 'Color';

  late final TranslationsSettingsTabGeneralColorOptionsEn colorOptions = TranslationsSettingsTabGeneralColorOptionsEn.internal(_root);

  /// en: 'Language'
  String get language => 'Language';

  late final TranslationsSettingsTabGeneralLanguageOptionsEn languageOptions = TranslationsSettingsTabGeneralLanguageOptionsEn.internal(_root);

  /// en: 'Save window position after quit'
  String get saveWindowPlacement => 'Save window position after quit';

  /// en: 'Save window position after exit'
  String get saveWindowPlacementWindows => 'Save window position after exit';

  /// en: 'Minimize to the System Tray/Menu Bar when closing'
  String get minimizeToTray => 'Minimize to the System Tray/Menu Bar when closing';

  /// en: 'Autostart after login'
  String get launchAtStartup => 'Autostart after login';

  /// en: 'Autostart: Start hidden'
  String get launchMinimized => 'Autostart: Start hidden';

  /// en: 'Show PulseDrop in context menu'
  String get showInContextMenu => 'Show PulseDrop in context menu';

  /// en: 'Animations'
  String get animations => 'Animations';
}

// Path: settingsTab.receive
class TranslationsSettingsTabReceiveEn {
  TranslationsSettingsTabReceiveEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Receive'
  String get title => 'Receive';

  /// en: 'Quick Save'
  String get quickSave => _root.general.quickSave;

  /// en: 'Quick Save for "Favorites"'
  String get quickSaveFromFavorites => _root.general.quickSaveFromFavorites;

  /// en: 'Auto-copy text from favorites'
  String get autoCopyTextFromFavorites => 'Auto-copy text from favorites';

  /// en: 'Require PIN'
  String get requirePin => _root.webSharePage.requirePin;

  /// en: 'Save to folder'
  String get destination => 'Save to folder';

  /// en: '(Downloads)'
  String get downloads => '(Downloads)';

  /// en: 'Save media to gallery'
  String get saveToGallery => 'Save media to gallery';

  /// en: 'Save to history'
  String get saveToHistory => 'Save to history';

  /// en: 'Reset to default'
  String get resetDestination => 'Reset to default';

  /// en: 'File conflict handling'
  String get conflictStrategy => 'File conflict handling';

  late final TranslationsSettingsTabReceiveConflictOptionsEn conflictOptions = TranslationsSettingsTabReceiveConflictOptionsEn.internal(_root);
}

// Path: settingsTab.send
class TranslationsSettingsTabSendEn {
  TranslationsSettingsTabSendEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Send'
  String get title => 'Send';

  /// en: 'Automatically accept requests in "Share via link" mode'
  String get shareViaLinkAutoAccept => 'Automatically accept requests in "Share via link" mode';

  /// en: 'Folder ignore rules'
  String get ignoreRulesTitle => 'Folder ignore rules';

  /// en: 'Comma-separated patterns (e.g. .DS_Store, Thumbs.db, node_modules)'
  String get ignoreRulesHint => 'Comma-separated patterns (e.g. .DS_Store, Thumbs.db, node_modules)';

  /// en: 'Reset defaults'
  String get ignoreRulesReset => 'Reset defaults';
}

// Path: settingsTab.network
class TranslationsSettingsTabNetworkEn {
  TranslationsSettingsTabNetworkEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Network'
  String get title => 'Network';

  /// en: 'Restart the server to apply the settings!'
  String get needRestart => 'Restart the server to apply the settings!';

  /// en: 'Server'
  String get server => 'Server';

  /// en: 'Device name'
  String get alias => 'Device name';

  /// en: 'Avatar URL'
  String get avatarUrl => 'Avatar URL';

  late final TranslationsSettingsTabNetworkAvatarEn avatar = TranslationsSettingsTabNetworkAvatarEn.internal(_root);

  /// en: 'Device type'
  String get deviceType => 'Device type';

  /// en: 'Device model'
  String get deviceModel => 'Device model';

  /// en: 'Port'
  String get port => 'Port';

  /// en: 'Network'
  String get network => 'Network';

  late final TranslationsSettingsTabNetworkNetworkOptionsEn networkOptions = TranslationsSettingsTabNetworkNetworkOptionsEn.internal(_root);

  /// en: 'Discovery Timeout'
  String get discoveryTimeout => 'Discovery Timeout';

  /// en: 'Use system name'
  String get useSystemName => 'Use system name';

  /// en: 'Generate random alias'
  String get generateRandomAlias => 'Generate random alias';

  /// en: 'You might not be detected by other devices because you are using a custom port. (default: {defaultPort})'
  String portWarning({required Object defaultPort}) =>
      'You might not be detected by other devices because you are using a custom port. (default: ${defaultPort})';

  /// en: 'Encryption'
  String get encryption => 'Encryption';

  /// en: 'Multicast address'
  String get multicastGroup => 'Multicast address';

  /// en: 'You might not be detected by other devices because you are using a custom multicast address. (default: {defaultMulticast})'
  String multicastGroupWarning({required Object defaultMulticast}) =>
      'You might not be detected by other devices because you are using a custom multicast address. (default: ${defaultMulticast})';

  /// en: 'Experimental WebRTC signaling'
  String get experimentalWebrtc => 'Experimental WebRTC signaling';
}

// Path: settingsTab.other
class TranslationsSettingsTabOtherEn {
  TranslationsSettingsTabOtherEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Other'
  String get title => 'Other';

  /// en: 'Support PulseDrop'
  String get support => 'Support PulseDrop';

  /// en: 'Donate'
  String get donate => 'Donate';

  /// en: 'Privacy Policy'
  String get privacyPolicy => 'Privacy Policy';

  /// en: 'Terms of Use'
  String get termsOfUse => 'Terms of Use';

  /// en: 'Check for updates'
  String get checkForUpdates => 'Check for updates';
}

// Path: troubleshootPage.firewall
class TranslationsTroubleshootPageFirewallEn {
  TranslationsTroubleshootPageFirewallEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'This device can send files to other devices but other devices cannot send files to this device.'
  String get symptom => 'This device can send files to other devices but other devices cannot send files to this device.';

  /// en: 'This is most likely a firewall issue. You can solve this by allowing incoming connections (UDP and TCP) on port {port}.'
  String solution({required Object port}) =>
      'This is most likely a firewall issue. You can solve this by allowing incoming connections (UDP and TCP) on port ${port}.';

  /// en: 'Open Firewall'
  String get openFirewall => 'Open Firewall';

  /// en: 'Firewall allowed (all ports)'
  String get statusAllowed => 'Firewall allowed (all ports)';

  /// en: 'Firewall not allowed yet'
  String get statusNotConfigured => 'Firewall not allowed yet';

  /// en: 'Firewall status unavailable'
  String get statusUnknown => 'Firewall status unavailable';

  /// en: 'Allow app (all ports)'
  String get allowApp => 'Allow app (all ports)';

  /// en: 'Remove rule'
  String get removeRule => 'Remove rule';

  /// en: 'Re-check'
  String get refreshStatus => 'Re-check';

  /// en: 'Authorizes this PulseDrop executable so both the main port and temporary Web Share/Receive HTTP ports are reachable.'
  String get programRuleHint =>
      'Authorizes this PulseDrop executable so both the main port and temporary Web Share/Receive HTTP ports are reachable.';

  /// en: 'Firewall allowed'
  String get badgeAllowed => 'Firewall allowed';

  /// en: 'Firewall blocked?'
  String get badgeNotConfigured => 'Firewall blocked?';

  /// en: 'Windows Firewall Status'
  String get dialogTitle => 'Windows Firewall Status';

  /// en: 'Executable path'
  String get executableLabel => 'Executable path';
}

// Path: troubleshootPage.noDiscovery
class TranslationsTroubleshootPageNoDiscoveryEn {
  TranslationsTroubleshootPageNoDiscoveryEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'This device cannot discover other devices.'
  String get symptom => 'This device cannot discover other devices.';

  /// en: 'Please make sure that all devices are on the same Wi-Fi network and share the same configuration (port, multicast address, encryption). You can try to type the IP address of the target device manually. If this works, consider adding this device to the favorites so it can be automatically discovered in the future.'
  String get solution =>
      'Please make sure that all devices are on the same Wi-Fi network and share the same configuration (port, multicast address, encryption). You can try to type the IP address of the target device manually. If this works, consider adding this device to the favorites so it can be automatically discovered in the future.';
}

// Path: troubleshootPage.noConnection
class TranslationsTroubleshootPageNoConnectionEn {
  TranslationsTroubleshootPageNoConnectionEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Both devices cannot discover each other nor can they share files.'
  String get symptom => 'Both devices cannot discover each other nor can they share files.';

  /// en: 'Does the problem exist on both sides? If so, you need to make sure that both devices are on the same Wi-Fi network and share the same configuration (port, multicast address, encryption). The Wi-Fi network may not allow communication between participants due to Access Point (AP) Isolation. In this case, this option must be disabled on the router.'
  String get solution =>
      'Does the problem exist on both sides? If so, you need to make sure that both devices are on the same Wi-Fi network and share the same configuration (port, multicast address, encryption). The Wi-Fi network may not allow communication between participants due to Access Point (AP) Isolation. In this case, this option must be disabled on the router.';
}

// Path: troubleshootPage.healthCheck
class TranslationsTroubleshootPageHealthCheckEn {
  TranslationsTroubleshootPageHealthCheckEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Live Network Health'
  String get title => 'Live Network Health';

  /// en: 'Active LAN IPs: {count}'
  String lanInterfaces({required Object count}) => 'Active LAN IPs: ${count}';

  /// en: 'Port {port} · {protocol}'
  String portProtocol({required Object port, required Object protocol}) => 'Port ${port} · ${protocol}';

  /// en: 'VPN filter: On'
  String get vpnFilterOn => 'VPN filter: On';

  /// en: 'VPN filter: Off'
  String get vpnFilterOff => 'VPN filter: Off';
}

// Path: receiveHistoryPage.entryActions
class TranslationsReceiveHistoryPageEntryActionsEn {
  TranslationsReceiveHistoryPageEntryActionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Open file'
  String get open => 'Open file';

  /// en: 'Show in folder'
  String get showInFolder => 'Show in folder';

  /// en: 'Information'
  String get info => 'Information';

  /// en: 'Delete from history'
  String get deleteFromHistory => 'Delete from history';
}

// Path: progressPage.total
class TranslationsProgressPageTotalEn {
  TranslationsProgressPageTotalEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations
  late final TranslationsProgressPageTotalTitleEn title = TranslationsProgressPageTotalTitleEn.internal(_root);

  /// en: 'Files: {curr} / {n}'
  String count({required Object curr, required Object n}) => 'Files: ${curr} / ${n}';

  /// en: 'Size: {curr} / {n}'
  String size({required Object curr, required Object n}) => 'Size: ${curr} / ${n}';

  /// en: 'Speed: {speed}/s'
  String speed({required Object speed}) => 'Speed: ${speed}/s';
}

// Path: progressPage.actions
class TranslationsProgressPageActionsEn {
  TranslationsProgressPageActionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Open'
  String get openFile => 'Open';

  /// en: 'Open folder'
  String get openFolder => 'Open folder';

  /// en: 'Share'
  String get share => 'Share';

  /// en: 'Share all files'
  String get shareAll => 'Share all files';
}

// Path: progressPage.remainingTime
class TranslationsProgressPageRemainingTimeEn {
  TranslationsProgressPageRemainingTimeEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: '{n}:{ss}'
  String seconds({required Object n, required Object ss}) => '${n}:${ss}';

  /// en: '{n}:{ss}'
  String minutes({required Object n, required Object ss}) => '${n}:${ss}';

  /// Use 'h' for hours abbreviation and 'm' for minutes
  ///
  /// en: '{h}h {m}m'
  String hours({required Object h, required Object m}) => '${h}h ${m}m';

  /// Use 'd' for days, 'h' for hours, and 'm' for minutes
  ///
  /// en: '{d}d {h}h {m}m'
  String days({required Object d, required Object h, required Object m}) => '${d}d ${h}h ${m}m';
}

// Path: webWorkspacePage.webUi
class TranslationsWebWorkspacePageWebUiEn {
  TranslationsWebWorkspacePageWebUiEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'PulseDrop Workspace'
  String get brand => 'PulseDrop Workspace';

  /// en: 'Connecting…'
  String get connecting => 'Connecting…';

  /// en: 'Live Connected'
  String get connected => 'Live Connected';

  /// en: 'Reconnecting…'
  String get reconnecting => 'Reconnecting…';

  /// en: 'Session closed'
  String get closed => 'Session closed';

  /// en: 'Link expired'
  String get expired => 'Link expired';

  /// en: 'Link invalid or closed'
  String get invalid => 'Link invalid or closed';

  /// en: 'PIN Required'
  String get pinTitle => 'PIN Required';

  /// en: 'Enter PIN'
  String get pinPlaceholder => 'Enter PIN';

  /// en: 'Unlock'
  String get unlock => 'Unlock';

  /// en: 'Invalid PIN, please retry'
  String get wrongPin => 'Invalid PIN, please retry';

  /// en: 'Too many incorrect PIN attempts'
  String get tooManyPin => 'Too many incorrect PIN attempts';

  /// en: 'Send to PC (8 MB Resumable)'
  String get uploadTitle => 'Send to PC (8 MB Resumable)';

  /// en: 'Device name'
  String get devicePlaceholder => 'Device name';

  /// en: 'Pick photos, any files, or drop here (8 MB chunked resume)'
  String get dropHint => 'Pick photos, any files, or drop here (8 MB chunked resume)';

  /// en: 'Photos / Videos'
  String get pickMedia => 'Photos / Videos';

  /// en: 'Any Files'
  String get pickFiles => 'Any Files';

  /// en: 'Cancel'
  String get cancel => 'Cancel';

  /// en: 'Clear'
  String get clear => 'Clear';

  /// en: 'Send Files'
  String get sendFiles => 'Send Files';

  /// en: 'Queued'
  String get queued => 'Queued';

  /// en: 'Uploading'
  String get sending => 'Uploading';

  /// en: 'Saved on PC'
  String get finished => 'Saved on PC';

  /// en: 'Failed'
  String get failed => 'Failed';

  /// en: 'All files saved to PC!'
  String get uploadOk => 'All files saved to PC!';

  /// en: 'Upload canceled'
  String get uploadCanceled => 'Upload canceled';

  /// en: 'Waiting for PC confirmation…'
  String get waitingApproval => 'Waiting for PC confirmation…';

  /// en: 'PC declined the upload'
  String get uploadDeclined => 'PC declined the upload';

  /// en: 'Files from PC'
  String get sharedTitle => 'Files from PC';

  /// en: 'Download all (ZIP)'
  String get downloadZip => 'Download all (ZIP)';

  /// en: 'Download'
  String get download => 'Download';

  /// en: 'Downloaded {n}x'
  String downloadedCount({required Object n}) => 'Downloaded ${n}x';

  /// en: 'No files shared from PC yet.'
  String get noShared => 'No files shared from PC yet.';

  /// en: 'Live Clipboard'
  String get clipTitle => 'Live Clipboard';

  /// en: 'Auto-write PC clipboard'
  String get clipAutoOn => 'Auto-write PC clipboard';

  /// en: 'Paste 2FA code, URL, or text to send to PC…'
  String get clipPlaceholder => 'Paste 2FA code, URL, or text to send to PC…';

  /// en: 'Push to PC'
  String get clipSend => 'Push to PC';

  /// en: 'No clipboard messages yet.'
  String get clipEmpty => 'No clipboard messages yet.';

  /// en: 'From PC'
  String get fromHost => 'From PC';

  /// en: 'From Phone'
  String get fromPhone => 'From Phone';

  /// en: 'Copy'
  String get copy => 'Copy';

  /// en: 'Copied to clipboard'
  String get copied => 'Copied to clipboard';

  /// en: 'Open'
  String get open => 'Open';

  /// en: 'Expires {time}'
  String expiresIn({required Object time}) => 'Expires ${time}';

  /// en: 'Active until closed'
  String get noExpiry => 'Active until closed';

  /// en: 'Retry failed'
  String get retryFailed => 'Retry failed';

  /// en: 'Reconnect'
  String get reconnect => 'Reconnect';

  /// en: 'Send'
  String get tabUpload => 'Send';

  /// en: 'Files'
  String get tabShared => 'Files';

  /// en: 'Clipboard'
  String get tabClipboard => 'Clipboard';

  /// en: 'Paste screenshot or files (Ctrl+V)'
  String get pasteHint => 'Paste screenshot or files (Ctrl+V)';

  /// en: 'Folder'
  String get pickFolder => 'Folder';

  /// en: 'Pause'
  String get pause => 'Pause';

  /// en: 'Resume'
  String get resume => 'Resume';

  /// en: 'Paused'
  String get paused => 'Paused';

  /// en: 'Preview'
  String get preview => 'Preview';

  /// en: 'Download folder (ZIP)'
  String get downloadFolderZip => 'Download folder (ZIP)';

  /// en: 'Preview unavailable in browser; please download.'
  String get previewUnsupported => 'Preview unavailable in browser; please download.';

  /// en: 'File too large for inline text preview.'
  String get previewTooLarge => 'File too large for inline text preview.';

  /// en: 'Disconnected by host.'
  String get kicked => 'Disconnected by host.';

  /// en: 'Read-only mode: uploads and clipboard push are disabled.'
  String get permReadOnlyHint => 'Read-only mode: uploads and clipboard push are disabled.';

  /// en: 'Upload-only mode: shared downloads are hidden.'
  String get permUploadOnlyHint => 'Upload-only mode: shared downloads are hidden.';
}

// Path: webReceivePage.webUpload
class TranslationsWebReceivePageWebUploadEn {
  TranslationsWebReceivePageWebUploadEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'PulseDrop'
  String get title => 'PulseDrop';

  /// en: 'Send files to {alias}'
  String sendTo({required Object alias}) => 'Send files to ${alias}';

  /// en: '{remaining}/{total} uploads left'
  String usesStatusLimited({required Object remaining, required Object total}) => '${remaining}/${total} uploads left';

  /// en: 'Uploads: unlimited'
  String get usesStatusUnlimited => 'Uploads: unlimited';

  /// en: 'Expires in {time}'
  String expiresIn({required Object time}) => 'Expires in ${time}';

  /// en: 'No expiry'
  String get noExpiry => 'No expiry';

  /// en: 'Your name (optional)'
  String get senderNameLabel => 'Your name (optional)';

  /// en: 'Browser / Device'
  String get senderNamePlaceholder => 'Browser / Device';

  /// en: 'PIN'
  String get pinLabel => 'PIN';

  /// en: 'Enter PIN'
  String get pinPlaceholder => 'Enter PIN';

  /// en: 'Drag and drop files here, or click to select'
  String get dropHint => 'Drag and drop files here, or click to select';

  /// en: 'Select files'
  String get selectFiles => 'Select files';

  /// en: 'Selected files'
  String get selectedFiles => 'Selected files';

  /// en: 'Clear'
  String get clearAll => 'Clear';

  /// en: 'Send files'
  String get sendFiles => 'Send files';

  /// en: 'Send text message'
  String get sendMessageTitle => 'Send text message';

  /// en: 'Type text to send…'
  String get messagePlaceholder => 'Type text to send…';

  /// en: 'Send text'
  String get sendMessage => 'Send text';

  /// en: 'Waiting for receiver confirmation…'
  String get waitingConfirmation => 'Waiting for receiver confirmation…';

  /// en: 'Sending files…'
  String get uploading => 'Sending files…';

  /// en: 'Cancel'
  String get cancel => 'Cancel';

  /// en: 'All files sent successfully.'
  String get uploadSuccess => 'All files sent successfully.';

  /// en: 'Text message sent.'
  String get messageSuccess => 'Text message sent.';

  /// en: 'The receiver declined your request.'
  String get rejected => 'The receiver declined your request.';

  /// en: 'Invalid PIN. Please check and try again.'
  String get invalidPin => 'Invalid PIN. Please check and try again.';

  /// en: 'Too many failed PIN attempts. Access locked.'
  String get tooManyAttempts => 'Too many failed PIN attempts. Access locked.';

  /// en: 'This receive link has expired.'
  String get expiredError => 'This receive link has expired.';

  /// en: 'This receive link has reached its usage limit.'
  String get consumedError => 'This receive link has reached its usage limit.';

  /// en: 'This receive link is invalid or has been closed.'
  String get invalidLinkError => 'This receive link is invalid or has been closed.';

  /// en: 'Upload canceled.'
  String get canceled => 'Upload canceled.';

  /// en: 'Upload failed'
  String get uploadFailed => 'Upload failed';

  /// en: 'Please select at least one file.'
  String get noFilesSelected => 'Please select at least one file.';

  /// en: 'Please enter a message first.'
  String get emptyMessage => 'Please enter a message first.';

  /// en: 'Queued'
  String get queue => 'Queued';

  /// en: 'Sending'
  String get sending => 'Sending';

  /// en: 'Sent'
  String get finished => 'Sent';

  /// en: 'Failed'
  String get failed => 'Failed';
}

// Path: dialogs.addFile
class TranslationsDialogsAddFileEn {
  TranslationsDialogsAddFileEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Add to selection'
  String get title => 'Add to selection';

  /// en: 'What do you want to add?'
  String get content => 'What do you want to add?';
}

// Path: dialogs.openFile
class TranslationsDialogsOpenFileEn {
  TranslationsDialogsOpenFileEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Open file'
  String get title => 'Open file';

  /// en: 'Do you want to open the received file?'
  String get content => 'Do you want to open the received file?';
}

// Path: dialogs.addressInput
class TranslationsDialogsAddressInputEn {
  TranslationsDialogsAddressInputEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Enter address'
  String get title => 'Enter address';

  /// en: 'Hashtag'
  String get hashtag => 'Hashtag';

  /// en: 'IP Address'
  String get ip => 'IP Address';

  /// en: 'Recently used: '
  String get recentlyUsed => 'Recently used: ';
}

// Path: dialogs.cancelSession
class TranslationsDialogsCancelSessionEn {
  TranslationsDialogsCancelSessionEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Cancel files transfer'
  String get title => 'Cancel files transfer';

  /// en: 'Do you really want to cancel the files transfer?'
  String get content => 'Do you really want to cancel the files transfer?';
}

// Path: dialogs.cannotOpenFile
class TranslationsDialogsCannotOpenFileEn {
  TranslationsDialogsCannotOpenFileEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Cannot open file'
  String get title => 'Cannot open file';

  /// en: 'Could not open "{file}". Has this file been moved, renamed or deleted?'
  String content({required Object file}) => 'Could not open "${file}". Has this file been moved, renamed or deleted?';
}

// Path: dialogs.encryptionDisabledNotice
class TranslationsDialogsEncryptionDisabledNoticeEn {
  TranslationsDialogsEncryptionDisabledNoticeEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Encryption disabled'
  String get title => 'Encryption disabled';

  /// en: 'Communication now takes place via the unencrypted HTTP protocol. To use HTTPS protocol, enable encryption again.'
  String get content => 'Communication now takes place via the unencrypted HTTP protocol. To use HTTPS protocol, enable encryption again.';
}

// Path: dialogs.errorDialog
class TranslationsDialogsErrorDialogEn {
  TranslationsDialogsErrorDialogEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Error'
  String get title => _root.general.error;
}

// Path: dialogs.favoriteDialog
class TranslationsDialogsFavoriteDialogEn {
  TranslationsDialogsFavoriteDialogEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Favorites'
  String get title => 'Favorites';

  /// en: 'No favorite devices yet.'
  String get noFavorites => 'No favorite devices yet.';

  /// en: 'Add'
  String get addFavorite => 'Add';
}

// Path: dialogs.favoriteDeleteDialog
class TranslationsDialogsFavoriteDeleteDialogEn {
  TranslationsDialogsFavoriteDeleteDialogEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Delete from favorites'
  String get title => 'Delete from favorites';

  /// en: 'Do you really want to delete from favorites "{name}"?'
  String content({required Object name}) => 'Do you really want to delete from favorites "${name}"?';
}

// Path: dialogs.favoriteEditDialog
class TranslationsDialogsFavoriteEditDialogEn {
  TranslationsDialogsFavoriteEditDialogEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Add to favorites'
  String get titleAdd => 'Add to favorites';

  /// en: 'Settings'
  String get titleEdit => 'Settings';

  /// en: 'Device name'
  String get name => 'Device name';

  /// en: '(auto)'
  String get auto => '(auto)';

  /// en: 'IP Address'
  String get ip => 'IP Address';

  /// en: 'Port'
  String get port => 'Port';
}

// Path: dialogs.fileInfo
class TranslationsDialogsFileInfoEn {
  TranslationsDialogsFileInfoEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'File information'
  String get title => 'File information';

  /// en: 'File name:'
  String get fileName => 'File name:';

  /// en: 'Path:'
  String get path => 'Path:';

  /// en: 'Size:'
  String get size => 'Size:';

  /// en: 'Sender:'
  String get sender => 'Sender:';

  /// en: 'Recipient:'
  String get recipient => 'Recipient:';

  /// en: 'Time:'
  String get time => 'Time:';

  /// en: 'SHA-256:'
  String get sha256 => 'SHA-256:';
}

// Path: dialogs.fileNameInput
class TranslationsDialogsFileNameInputEn {
  TranslationsDialogsFileNameInputEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Enter file name'
  String get title => 'Enter file name';

  /// en: 'Original: {original}'
  String original({required Object original}) => 'Original: ${original}';
}

// Path: dialogs.historyClearDialog
class TranslationsDialogsHistoryClearDialogEn {
  TranslationsDialogsHistoryClearDialogEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Clear history'
  String get title => 'Clear history';

  /// en: 'Do you really want to delete the entire history?'
  String get content => 'Do you really want to delete the entire history?';
}

// Path: dialogs.localNetworkUnauthorized
class TranslationsDialogsLocalNetworkUnauthorizedEn {
  TranslationsDialogsLocalNetworkUnauthorizedEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'No permission'
  String get title => _root.dialogs.noPermission.title;

  /// en: 'PulseDrop can't find other devices without having the permission to scan the local network. Please grant this permission in the settings.'
  String get description =>
      'PulseDrop can\'t find other devices without having the permission to scan the local network. Please grant this permission in the settings.';

  /// en: 'Settings'
  String get gotoSettings => 'Settings';
}

// Path: dialogs.messageInput
class TranslationsDialogsMessageInputEn {
  TranslationsDialogsMessageInputEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Type message'
  String get title => 'Type message';

  /// en: 'Multiline'
  String get multiline => 'Multiline';
}

// Path: dialogs.noFiles
class TranslationsDialogsNoFilesEn {
  TranslationsDialogsNoFilesEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'No files selected'
  String get title => 'No files selected';

  /// en: 'Please select at least one file.'
  String get content => 'Please select at least one file.';

  /// en: 'Send to {alias}'
  String sendToTitle({required Object alias}) => 'Send to ${alias}';
}

// Path: dialogs.noPermission
class TranslationsDialogsNoPermissionEn {
  TranslationsDialogsNoPermissionEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'No permission'
  String get title => 'No permission';

  /// en: 'You have not granted the necessary permissions. Please grant them in the settings.'
  String get content => 'You have not granted the necessary permissions. Please grant them in the settings.';
}

// Path: dialogs.notAvailableOnPlatform
class TranslationsDialogsNotAvailableOnPlatformEn {
  TranslationsDialogsNotAvailableOnPlatformEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Not available'
  String get title => 'Not available';

  /// en: 'This feature is only available on:'
  String get content => 'This feature is only available on:';
}

// Path: dialogs.qr
class TranslationsDialogsQrEn {
  TranslationsDialogsQrEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'QR Code'
  String get title => 'QR Code';

  /// en: 'Share via QR Code'
  String get shareTitle => 'Share via QR Code';

  /// en: 'Preparing share link…'
  String get loading => 'Preparing share link…';

  /// en: 'Expires in {time}'
  String expiresIn({required Object time}) => 'Expires in ${time}';

  /// en: 'This share link has expired.'
  String get expired => 'This share link has expired.';

  /// en: 'All uses have been consumed. The QR code is no longer valid.'
  String get consumed => 'All uses have been consumed. The QR code is no longer valid.';

  /// en: '{n} uses remaining'
  String usesRemaining({required Object n}) => '${n} uses remaining';

  /// en: '{remaining}/{total} scans remaining'
  String usesStatusLimited({required Object remaining, required Object total}) => '${remaining}/${total} scans remaining';

  /// en: 'Scans: unlimited'
  String get usesStatusUnlimited => 'Scans: unlimited';

  /// en: 'QR share use limit'
  String get useLimit => 'QR share use limit';

  /// en: '1 use'
  String get useLimitSingle => '1 use';

  /// en: '3 uses'
  String get useLimitTriple => '3 uses';

  /// en: '5 uses'
  String get useLimitFive => '5 uses';

  /// en: 'Unlimited'
  String get useLimitUnlimited => 'Unlimited';

  /// en: 'Scan the QR code or copy the link below. Only works on the same local network.'
  String get hint => 'Scan the QR code or copy the link below. Only works on the same local network.';

  /// en: 'Network address'
  String get selectIp => 'Network address';

  /// en: 'Hotspot'
  String get hotspotTag => 'Hotspot';

  /// en: 'HTTPS is enabled. Browsers may warn about an untrusted certificate. Disable HTTPS in settings, or scan with the PulseDrop app instead.'
  String get httpsBrowserWarning =>
      'HTTPS is enabled. Browsers may warn about an untrusted certificate. Disable HTTPS in settings, or scan with the PulseDrop app instead.';

  /// en: 'Could not start sharing. Check your network connection.'
  String get error => 'Could not start sharing. Check your network connection.';

  /// en: 'Scan QR Code'
  String get scanTitle => 'Scan QR Code';

  /// en: 'Point the camera at a PulseDrop QR code to download files.'
  String get scanHint => 'Point the camera at a PulseDrop QR code to download files.';

  /// en: 'This QR code is not a valid PulseDrop share link.'
  String get invalidCode => 'This QR code is not a valid PulseDrop share link.';

  /// en: 'Download via Link'
  String get downloadTitle => 'Download via Link';

  /// en: 'Connecting to sender…'
  String get connecting => 'Connecting to sender…';

  /// en: 'This share link has expired or is no longer valid.'
  String get expiredOrInvalid => 'This share link has expired or is no longer valid.';

  /// en: 'Files from {alias}'
  String filesFrom({required Object alias}) => 'Files from ${alias}';

  /// en: 'Download all'
  String get downloadAll => 'Download all';

  /// en: 'All files downloaded successfully.'
  String get downloadFinished => 'All files downloaded successfully.';

  /// en: 'Open in browser'
  String get openInBrowser => 'Open in browser';

  /// en: 'Camera permission required'
  String get cameraPermissionTitle => 'Camera permission required';

  /// en: 'Camera permission is required to scan QR codes.'
  String get cameraRequired => 'Camera permission is required to scan QR codes.';

  /// en: 'Please grant camera permission in system settings to scan QR codes.'
  String get cameraPermissionDenied => 'Please grant camera permission in system settings to scan QR codes.';

  /// en: 'Open settings'
  String get openSettings => 'Open settings';

  /// en: 'Security & approvals'
  String get securitySection => 'Security & approvals';

  /// en: 'Use limit'
  String get useLimitLabel => 'Use limit';
}

// Path: dialogs.quickActions
class TranslationsDialogsQuickActionsEn {
  TranslationsDialogsQuickActionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Quick Actions'
  String get title => 'Quick Actions';

  /// en: 'Counter'
  String get counter => 'Counter';

  /// en: 'Prefix'
  String get prefix => 'Prefix';

  /// en: 'Pad with zeros'
  String get padZero => 'Pad with zeros';

  /// en: 'Sort alphabetically beforehand (A-Z)'
  String get sortBeforeCount => 'Sort alphabetically beforehand (A-Z)';

  /// en: 'Random'
  String get random => 'Random';
}

// Path: dialogs.quickSaveNotice
class TranslationsDialogsQuickSaveNoticeEn {
  TranslationsDialogsQuickSaveNoticeEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Quick Save'
  String get title => _root.general.quickSave;

  /// en: 'File requests are now accepted automatically. Be aware that everyone on the local network can send you files.'
  String get content => 'File requests are now accepted automatically. Be aware that everyone on the local network can send you files.';
}

// Path: dialogs.quickSaveFromFavoritesNotice
class TranslationsDialogsQuickSaveFromFavoritesNoticeEn {
  TranslationsDialogsQuickSaveFromFavoritesNoticeEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Quick Save for "Favorites"'
  String get title => _root.general.quickSaveFromFavorites;

  List<String> get content => [
    'File requests are now accepted automatically from devices in your favorites list.',
    'Warning! Currently, this is not entirely secure, as a hacker who has the fingerprint of any device from your favorites list can send you files without restriction.',
    'However, this option is still safer than allowing all users on the local network to send you files without restriction.',
  ];
}

// Path: dialogs.pin
class TranslationsDialogsPinEn {
  TranslationsDialogsPinEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Enter PIN'
  String get title => 'Enter PIN';
}

// Path: dialogs.sendModeHelp
class TranslationsDialogsSendModeHelpEn {
  TranslationsDialogsSendModeHelpEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Send modes'
  String get title => 'Send modes';

  /// en: 'Sends files to one recipient. Selection will be cleared after finished files transfer.'
  String get single => 'Sends files to one recipient. Selection will be cleared after finished files transfer.';

  /// en: 'Sends files to multiple recipients. Selection will not be cleared after finished files transfer.'
  String get multiple => 'Sends files to multiple recipients. Selection will not be cleared after finished files transfer.';

  /// en: 'Recipients who do not have PulseDrop installed can download the selected files by opening the link in their browser.'
  String get link => 'Recipients who do not have PulseDrop installed can download the selected files by opening the link in their browser.';
}

// Path: dialogs.zoom
class TranslationsDialogsZoomEn {
  TranslationsDialogsZoomEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'URL'
  String get title => 'URL';
}

// Path: dialogs.deviceProfile
class TranslationsDialogsDeviceProfileEn {
  TranslationsDialogsDeviceProfileEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Device Identity'
  String get title => 'Device Identity';

  /// en: 'Device name'
  String get aliasLabel => 'Device name';

  /// en: 'Enter device name'
  String get aliasHint => 'Enter device name';

  /// en: 'Random name'
  String get randomAlias => 'Random name';

  /// en: 'Avatar'
  String get avatarTitle => 'Avatar';
}

// Path: dialogs.shortCodeConnect
class TranslationsDialogsShortCodeConnectEn {
  TranslationsDialogsShortCodeConnectEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Connect with Code'
  String get title => 'Connect with Code';

  /// en: 'Enter the 6-digit access code shown on the other PulseDrop device. No camera or long link needed.'
  String get description => 'Enter the 6-digit access code shown on the other PulseDrop device. No camera or long link needed.';

  /// en: 'Access code'
  String get codeLabel => 'Access code';

  /// en: 'Connect'
  String get connectAction => 'Connect';

  /// en: 'Specify device address / paste link'
  String get manualTargetToggle => 'Specify device address / paste link';

  /// en: 'Address or link (optional)'
  String get manualTargetLabel => 'Address or link (optional)';

  /// en: 'e.g. #105, 192.168.1.105, or full link'
  String get manualTargetHint => 'e.g. #105, 192.168.1.105, or full link';

  /// en: 'Please enter all 6 digits.'
  String get incompleteCode => 'Please enter all 6 digits.';

  /// en: 'Incorrect code. {n} attempts remaining.'
  String invalidCode({required Object n}) => 'Incorrect code. ${n} attempts remaining.';

  /// en: 'Incorrect code. {n} attempt left before this device is blocked.'
  String invalidCodeFinalWarning({required Object n}) => 'Incorrect code. ${n} attempt left before this device is blocked.';

  /// en: 'Too many wrong attempts. Please wait {seconds}s.'
  String cooldown({required Object seconds}) => 'Too many wrong attempts. Please wait ${seconds}s.';

  /// en: 'This device has been blocked for this session. Scan the QR code or ask the host to rotate the code.'
  String get ipBlocked => 'This device has been blocked for this session. Scan the QR code or ask the host to rotate the code.';

  /// en: 'This share session has expired.'
  String get expiredError => 'This share session has expired.';

  /// en: 'This share session has reached its usage limit.'
  String get consumedError => 'This share session has reached its usage limit.';

  /// en: 'No nearby session matched. Enter the host #ID or IP address above and try again.'
  String get notFoundHint => 'No nearby session matched. Enter the host #ID or IP address above and try again.';

  /// en: 'Could not reach the target device.'
  String get networkError => 'Could not reach the target device.';

  /// en: 'Rotate short code'
  String get rotateCode => 'Rotate short code';

  /// en: 'Rotate code'
  String get rotateCodeAction => 'Rotate code';

  /// en: 'New access code generated. Active links remain valid.'
  String get codeRotatedToast => 'New access code generated. Active links remain valid.';

  /// en: 'Detected {count} failed code attempts across the network. Rotate the code if unexpected.'
  String anomalyGlobalWarning({required Object count}) => 'Detected ${count} failed code attempts across the network. Rotate the code if unexpected.';

  /// en: 'A device hit the code retry limit. You can rotate the code anytime.'
  String get anomalySingleUseWarning => 'A device hit the code retry limit. You can rotate the code anytime.';
}

// Path: settingsTab.general.brightnessOptions
class TranslationsSettingsTabGeneralBrightnessOptionsEn {
  TranslationsSettingsTabGeneralBrightnessOptionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'System'
  String get system => 'System';

  /// en: 'Dark'
  String get dark => 'Dark';

  /// en: 'Light'
  String get light => 'Light';
}

// Path: settingsTab.general.colorOptions
class TranslationsSettingsTabGeneralColorOptionsEn {
  TranslationsSettingsTabGeneralColorOptionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'System'
  String get system => 'System';

  /// en: 'OLED'
  String get oled => 'OLED';
}

// Path: settingsTab.general.languageOptions
class TranslationsSettingsTabGeneralLanguageOptionsEn {
  TranslationsSettingsTabGeneralLanguageOptionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'System'
  String get system => 'System';
}

// Path: settingsTab.receive.conflictOptions
class TranslationsSettingsTabReceiveConflictOptionsEn {
  TranslationsSettingsTabReceiveConflictOptionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Auto rename'
  String get rename => 'Auto rename';

  /// en: 'Overwrite existing'
  String get overwrite => 'Overwrite existing';

  /// en: 'Skip if SHA-256 matches (Instant)'
  String get skipIfSha256Match => 'Skip if SHA-256 matches (Instant)';
}

// Path: settingsTab.network.avatar
class TranslationsSettingsTabNetworkAvatarEn {
  TranslationsSettingsTabNetworkAvatarEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Avatar'
  String get title => 'Avatar';

  /// en: 'Choose image'
  String get pickImage => 'Choose image';

  /// en: 'Edit crop'
  String get edit => 'Edit crop';

  /// en: 'Remove'
  String get remove => 'Remove';

  /// en: 'https://example.com/avatar.png'
  String get urlHint => 'https://example.com/avatar.png';

  /// en: 'Crop avatar'
  String get cropTitle => 'Crop avatar';

  /// en: 'Selection size'
  String get cropSize => 'Selection size';

  /// en: '{size} × {size} px'
  String cropSizePixels({required Object size}) => '${size} × ${size} px';

  /// en: 'Range: {min} – {max} px (shortest image side)'
  String cropSizeRangeHint({required Object min, required Object max}) => 'Range: ${min} – ${max} px (shortest image side)';

  /// en: 'Confirm'
  String get confirm => 'Confirm';

  /// en: 'Cancel'
  String get cancel => 'Cancel';

  /// en: 'Could not load image from URL'
  String get fetchFailed => 'Could not load image from URL';
}

// Path: settingsTab.network.networkOptions
class TranslationsSettingsTabNetworkNetworkOptionsEn {
  TranslationsSettingsTabNetworkNetworkOptionsEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'All'
  String get all => 'All';

  /// en: 'Filtered'
  String get filtered => 'Filtered';
}

// Path: progressPage.total.title
class TranslationsProgressPageTotalTitleEn {
  TranslationsProgressPageTotalTitleEn.internal(this._root);

  final Translations _root; // ignore: unused_field

  // Translations

  /// en: 'Total progress ({time})'
  String sending({required Object time}) => 'Total progress (${time})';

  /// en: 'Finished with error'
  String get finishedError => 'Finished with error';

  /// en: 'Canceled by sender'
  String get canceledSender => 'Canceled by sender';

  /// en: 'Canceled by receiver'
  String get canceledReceiver => 'Canceled by receiver';
}
