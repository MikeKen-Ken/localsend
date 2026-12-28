///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:slang/generated.dart';
import 'strings.g.dart';

// Path: <root>
class TranslationsZhCn extends Translations {
  /// You can call this constructor and build your own translation instance of this locale.
  /// Constructing via the enum [AppLocale.build] is preferred.
  TranslationsZhCn({
    Map<String, Node>? overrides,
    PluralResolver? cardinalResolver,
    PluralResolver? ordinalResolver,
    TranslationMetadata<AppLocale, Translations>? meta,
  }) : assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
       $meta =
           meta ??
           TranslationMetadata(
             locale: AppLocale.zhCn,
             overrides: overrides ?? {},
             cardinalResolver: cardinalResolver,
             ordinalResolver: ordinalResolver,
           ),
       super(cardinalResolver: cardinalResolver, ordinalResolver: ordinalResolver);

  /// Metadata for the translations of <zh-CN>.
  @override
  final TranslationMetadata<AppLocale, Translations> $meta;

  late final TranslationsZhCn _root = this; // ignore: unused_field

  @override
  TranslationsZhCn $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => TranslationsZhCn(meta: meta ?? this.$meta);

  // Translations
  @override
  String get locale => '简体中文';
  @override
  String get appName => 'PulseDrop';
  @override
  late final _TranslationsGeneralZhCn general = _TranslationsGeneralZhCn._(_root);
  @override
  late final _TranslationsReceiveTabZhCn receiveTab = _TranslationsReceiveTabZhCn._(_root);
  @override
  late final _TranslationsSendTabZhCn sendTab = _TranslationsSendTabZhCn._(_root);
  @override
  late final _TranslationsSettingsTabZhCn settingsTab = _TranslationsSettingsTabZhCn._(_root);
  @override
  late final _TranslationsTroubleshootPageZhCn troubleshootPage = _TranslationsTroubleshootPageZhCn._(_root);
  @override
  late final _TranslationsReceiveHistoryPageZhCn receiveHistoryPage = _TranslationsReceiveHistoryPageZhCn._(_root);
  @override
  late final _TranslationsApkPickerPageZhCn apkPickerPage = _TranslationsApkPickerPageZhCn._(_root);
  @override
  late final _TranslationsSelectedFilesPageZhCn selectedFilesPage = _TranslationsSelectedFilesPageZhCn._(_root);
  @override
  late final _TranslationsReceivePageZhCn receivePage = _TranslationsReceivePageZhCn._(_root);
  @override
  late final _TranslationsReceiveOptionsPageZhCn receiveOptionsPage = _TranslationsReceiveOptionsPageZhCn._(_root);
  @override
  late final _TranslationsSendPageZhCn sendPage = _TranslationsSendPageZhCn._(_root);
  @override
  late final _TranslationsProgressPageZhCn progressPage = _TranslationsProgressPageZhCn._(_root);
  @override
  late final _TranslationsWebSharePageZhCn webSharePage = _TranslationsWebSharePageZhCn._(_root);
  @override
  late final _TranslationsWebWorkspacePageZhCn webWorkspacePage = _TranslationsWebWorkspacePageZhCn._(_root);
  @override
  late final _TranslationsWebReceivePageZhCn webReceivePage = _TranslationsWebReceivePageZhCn._(_root);
  @override
  late final _TranslationsWebCodePageZhCn webCodePage = _TranslationsWebCodePageZhCn._(_root);
  @override
  late final _TranslationsAboutPageZhCn aboutPage = _TranslationsAboutPageZhCn._(_root);
  @override
  late final _TranslationsDonationPageZhCn donationPage = _TranslationsDonationPageZhCn._(_root);
  @override
  late final _TranslationsChangelogPageZhCn changelogPage = _TranslationsChangelogPageZhCn._(_root);
  @override
  late final _TranslationsAppUpdatePageZhCn appUpdatePage = _TranslationsAppUpdatePageZhCn._(_root);
  @override
  late final _TranslationsAliasGeneratorZhCn aliasGenerator = _TranslationsAliasGeneratorZhCn._(_root);
  @override
  late final _TranslationsDialogsZhCn dialogs = _TranslationsDialogsZhCn._(_root);
  @override
  late final _TranslationsSanitizationZhCn sanitization = _TranslationsSanitizationZhCn._(_root);
  @override
  late final _TranslationsTrayZhCn tray = _TranslationsTrayZhCn._(_root);
  @override
  late final _TranslationsWebZhCn web = _TranslationsWebZhCn._(_root);
  @override
  late final _TranslationsAssetPickerZhCn assetPicker = _TranslationsAssetPickerZhCn._(_root);
  @override
  late final _TranslationsNetworkInterfacesPageZhCn networkInterfacesPage = _TranslationsNetworkInterfacesPageZhCn._(_root);
}

// Path: general
class _TranslationsGeneralZhCn extends TranslationsGeneralEn {
  _TranslationsGeneralZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get accept => '接受';
  @override
  String get accepted => '已接受';
  @override
  String get add => '添加';
  @override
  String get advanced => '高级';
  @override
  String get cancel => '取消';
  @override
  String get close => '关闭';
  @override
  String get confirm => '确认';
  @override
  String get continueStr => '继续';
  @override
  String get copy => '复制';
  @override
  String get copiedToClipboard => '已复制到剪贴板';
  @override
  String get decline => '拒绝';
  @override
  String get done => '完成';
  @override
  String get delete => '删除';
  @override
  String get edit => '编辑';
  @override
  String get error => '错误';
  @override
  String get example => '示例';
  @override
  String get files => '文件';
  @override
  String get finished => '已完成';
  @override
  String get hide => '隐藏';
  @override
  String get off => '关';
  @override
  String get offline => '离线';
  @override
  String get on => '开';
  @override
  String get online => '在线';
  @override
  String get open => '打开';
  @override
  String get pause => '暂停';
  @override
  String get queue => '队列';
  @override
  String get quickSave => '自动保存';
  @override
  String get quickSaveFromFavorites => '自动保存来自“收藏夹(白名单)”设备的文件';
  @override
  String get renamed => '重命名成功';
  @override
  String get reset => '重置';
  @override
  String get resume => '继续';
  @override
  String get retry => '重试';
  @override
  String get restart => '重启';
  @override
  String get settings => '设置';
  @override
  String get skipped => '已跳过';
  @override
  String get start => '开始';
  @override
  String get stop => '停止';
  @override
  String get save => '保存';
  @override
  String get unchanged => '未更改';
  @override
  String get unknown => '未知';
  @override
  String get noItemInClipboard => '剪贴板为空';
  @override
  String get undo => '撤销';
}

// Path: receiveTab
class _TranslationsReceiveTabZhCn extends TranslationsReceiveTabEn {
  _TranslationsReceiveTabZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '接收';
  @override
  String get receiveViaLink => '通过链接接收';
  @override
  String get secondaryReceiveViaLink => '单向受控链接接收';
  @override
  String get webWorkspace => '网页双向空间';
  @override
  String get webWorkspaceRunning => '双向空间运行中';
  @override
  late final _TranslationsReceiveTabInfoBoxZhCn infoBox = _TranslationsReceiveTabInfoBoxZhCn._(_root);
  @override
  late final _TranslationsReceiveTabQuickSaveZhCn quickSave = _TranslationsReceiveTabQuickSaveZhCn._(_root);
  @override
  String get editProfile => '编辑资料';
}

// Path: sendTab
class _TranslationsSendTabZhCn extends TranslationsSendTabEn {
  _TranslationsSendTabZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送';
  @override
  late final _TranslationsSendTabSelectionZhCn selection = _TranslationsSendTabSelectionZhCn._(_root);
  @override
  late final _TranslationsSendTabPickerZhCn picker = _TranslationsSendTabPickerZhCn._(_root);
  @override
  String get shareIntentInfo => '你也可以通过移动设备中的“分享”功能更简单地发送文件。';
  @override
  String get nearbyDevices => '附近的设备';
  @override
  String get thisDevice => '这台设备';
  @override
  String get scan => '扫描设备';
  @override
  String get manualSending => '手动发送';
  @override
  String get sendMode => '发送模式';
  @override
  late final _TranslationsSendTabSendModesZhCn sendModes = _TranslationsSendTabSendModesZhCn._(_root);
  @override
  String get sendModeHelp => '提示';
  @override
  String get help => '请确保目标连接到同一个 Wi‑Fi 网络。';
  @override
  String get placeItems => '列出要分享的项目。';
  @override
  String get dropZoneTitle => '拖入文件或文件夹到这里';
  @override
  String get dropZoneHint => '支持多文件与文件夹 · 松手立即加入发送列表';
  @override
  String get scanningHint => '正在局域网内搜索可用设备…';
  @override
  String get emptyHintFirewall => '检查防火墙';
  @override
  String get emptyHintVpnFilter => 'VPN / 虚拟网卡';
  @override
  String get emptyHintShortCode => '6 位口令连接';
  @override
  String get emptyHintWorkspace => '网页双向空间';
  @override
  String get quickPasteSend => '一键粘贴直发';
  @override
  String get clipboardQueuedToast => '已从剪贴板加入待发文本';
}

// Path: settingsTab
class _TranslationsSettingsTabZhCn extends TranslationsSettingsTabEn {
  _TranslationsSettingsTabZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '设置';
  @override
  late final _TranslationsSettingsTabGeneralZhCn general = _TranslationsSettingsTabGeneralZhCn._(_root);
  @override
  late final _TranslationsSettingsTabReceiveZhCn receive = _TranslationsSettingsTabReceiveZhCn._(_root);
  @override
  late final _TranslationsSettingsTabSendZhCn send = _TranslationsSettingsTabSendZhCn._(_root);
  @override
  late final _TranslationsSettingsTabNetworkZhCn network = _TranslationsSettingsTabNetworkZhCn._(_root);
  @override
  late final _TranslationsSettingsTabOtherZhCn other = _TranslationsSettingsTabOtherZhCn._(_root);
  @override
  String get advancedSettings => '高级设置';
}

// Path: troubleshootPage
class _TranslationsTroubleshootPageZhCn extends TranslationsTroubleshootPageEn {
  _TranslationsTroubleshootPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '故障排除';
  @override
  String get subTitle => '应用没有按预期工作？您可以在这里找到常用解决方案。';
  @override
  String get solution => '解决方案：';
  @override
  String get fixButton => '自动修复';
  @override
  late final _TranslationsTroubleshootPageFirewallZhCn firewall = _TranslationsTroubleshootPageFirewallZhCn._(_root);
  @override
  late final _TranslationsTroubleshootPageNoDiscoveryZhCn noDiscovery = _TranslationsTroubleshootPageNoDiscoveryZhCn._(_root);
  @override
  late final _TranslationsTroubleshootPageNoConnectionZhCn noConnection = _TranslationsTroubleshootPageNoConnectionZhCn._(_root);
  @override
  late final _TranslationsTroubleshootPageHealthCheckZhCn healthCheck = _TranslationsTroubleshootPageHealthCheckZhCn._(_root);
}

// Path: receiveHistoryPage
class _TranslationsReceiveHistoryPageZhCn extends TranslationsReceiveHistoryPageEn {
  _TranslationsReceiveHistoryPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '历史';
  @override
  String get openFolder => '打开目录';
  @override
  String get deleteHistory => '删除历史记录';
  @override
  String get empty => '无历史记录。';
  @override
  String sentTo({required Object alias}) => '发送至 ${alias}';
  @override
  String get sha256Copied => '已复制 SHA-256';
  @override
  String get searchHint => '搜索文件名或设备…';
  @override
  String get filterAll => '全部';
  @override
  String get filterReceived => '接收';
  @override
  String get filterSent => '发出';
  @override
  String get filterImages => '图片';
  @override
  String get filterVideos => '视频';
  @override
  String get filterText => '文本';
  @override
  String get filterFiles => '文件';
  @override
  String get today => '今天';
  @override
  String get yesterday => '昨天';
  @override
  String get resend => '转发重发';
  @override
  String get addedToSendQueue => '已加入发送队列';
  @override
  late final _TranslationsReceiveHistoryPageEntryActionsZhCn entryActions = _TranslationsReceiveHistoryPageEntryActionsZhCn._(_root);
}

// Path: apkPickerPage
class _TranslationsApkPickerPageZhCn extends TranslationsApkPickerPageEn {
  _TranslationsApkPickerPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '应用（APK）';
  @override
  String get excludeSystemApps => '排除系统应用';
  @override
  String get excludeAppsWithoutLaunchIntent => '排除无法启动的应用';
  @override
  String apps({required Object n}) => '${n} 个应用';
  @override
  String get selectMultiple => '多选应用';
  @override
  String addSelected({required Object n}) => '添加 ${n} 个应用';
  @override
  String get searchHint => '搜索应用…';
}

// Path: selectedFilesPage
class _TranslationsSelectedFilesPageZhCn extends TranslationsSelectedFilesPageEn {
  _TranslationsSelectedFilesPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get deleteAll => '全部删除';
}

// Path: receivePage
class _TranslationsReceivePageZhCn extends TranslationsReceivePageEn {
  _TranslationsReceivePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String subTitle({required num n}) =>
      (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(n, one: '想要发送给你一个文件', other: '想要发送给你 ${n} 个文件');
  @override
  String get subTitleMessage => '发送给你了一条消息：';
  @override
  String get subTitleLink => '发送给你了一个链接：';
  @override
  String get canceled => '发送者取消了请求。';
  @override
  String totalSize({required Object size}) => '总大小：${size}';
  @override
  String moreFiles({required Object n}) => '还有 ${n} 个文件';
  @override
  String saveTo({required Object path}) => '保存目录：${path}';
}

// Path: receiveOptionsPage
class _TranslationsReceiveOptionsPageZhCn extends TranslationsReceiveOptionsPageEn {
  _TranslationsReceiveOptionsPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '设置';
  @override
  String get destination => _root.settingsTab.receive.destination;
  @override
  String get appDirectory => '(PulseDrop 文件夹)';
  @override
  String get saveToGallery => _root.settingsTab.receive.saveToGallery;
  @override
  String get saveToGalleryOff => '由于分享内容中存在文件夹，已自动关闭。';
}

// Path: sendPage
class _TranslationsSendPageZhCn extends TranslationsSendPageEn {
  _TranslationsSendPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get waiting => '等待响应中……';
  @override
  String get rejected => '对方拒绝了请求。';
  @override
  String get tooManyAttempts => _root.web.tooManyAttempts;
  @override
  String get busy => '对方正在处理另一个请求。';
}

// Path: progressPage
class _TranslationsProgressPageZhCn extends TranslationsProgressPageEn {
  _TranslationsProgressPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get titleSending => '正在发送文件';
  @override
  String get titleReceiving => '正在接收文件';
  @override
  String get savedToGallery => '已保存到相册';
  @override
  String get paused => '已暂停';
  @override
  String get instantSkipped => '秒传跳过（SHA-256 一致）';
  @override
  String emptyDirectoriesCount({required Object n}) => '含 ${n} 个空文件夹';
  @override
  late final _TranslationsProgressPageTotalZhCn total = _TranslationsProgressPageTotalZhCn._(_root);
  @override
  String get minimizeWindow => '迷你窗口';
  @override
  String get restoreWindow => '还原窗口';
  @override
  late final _TranslationsProgressPageActionsZhCn actions = _TranslationsProgressPageActionsZhCn._(_root);
  @override
  late final _TranslationsProgressPageRemainingTimeZhCn remainingTime = _TranslationsProgressPageRemainingTimeZhCn._(_root);
}

// Path: webSharePage
class _TranslationsWebSharePageZhCn extends TranslationsWebSharePageEn {
  _TranslationsWebSharePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '分享为链接';
  @override
  String get loading => '正在启动服务器……';
  @override
  String get stopping => '正在停止服务器……';
  @override
  String get error => '在启动服务器过程中发生了错误。';
  @override
  String openLink({required num n}) =>
      (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('zh'))(n, one: '在浏览器中打开链接：', other: '在浏览器中打开其中一个链接：');
  @override
  String get requests => '请求';
  @override
  String get noRequests => '尚无请求。';
  @override
  String get encryption => _root.settingsTab.network.encryption;
  @override
  String get autoAccept => '自动接受请求';
  @override
  String get requirePin => '启用 PIN 密码';
  @override
  String pinHint({required Object pin}) => 'PIN 为 “${pin}”';
  @override
  String get encryptionHint => 'PulseDrop 使用自签名证书。您需要在浏览器中允许它。';
  @override
  String pendingRequests({required Object n}) => '待处理请求：${n}';
  @override
  String get sharedFiles => '分享的文件';
  @override
  String downloadedCount({required Object n}) => '已下载 ${n} 次';
}

// Path: webWorkspacePage
class _TranslationsWebWorkspacePageZhCn extends TranslationsWebWorkspacePageEn {
  _TranslationsWebWorkspacePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '网页双向空间';
  @override
  String get loading => '正在启动网页双向空间……';
  @override
  String get error => '无法启动网页双向空间。';
  @override
  String get hint => '手机无需安装 App，扫一次码即可双向互传文件、文件夹并实时同步剪贴板。';
  @override
  String connectedCount({required Object n}) => '已连接 ${n} 台';
  @override
  String get resetLink => '重置链接';
  @override
  String get linkResetToast => '双向空间链接已重置';
  @override
  String get stopWorkspace => '停止服务';
  @override
  String get keepRunning => '后台保持';
  @override
  String get stopAndClose => '停止并关闭';
  @override
  String get closeDialogTitle => '双向空间仍在运行';
  @override
  String get closeDialogContent => '要在后台保持当前双向会话运行，还是立即停止并关闭链接？';
  @override
  String get tabShare => '分享到手机';
  @override
  String get tabReceived => '已接收文件';
  @override
  String get tabClipboard => '剪贴板互传';
  @override
  String get addFiles => '选择文件';
  @override
  String get addFolder => '选择文件夹';
  @override
  String get pasteClipboard => '粘贴截图/文本 (Ctrl+V)';
  @override
  String get clearList => '清空';
  @override
  String get dropHint => '拖入文件/文件夹，或直接按 Ctrl+V 分享截图与文本';
  @override
  String get noSharedFiles => '尚未添加分享文件。';
  @override
  String get noReceivedFiles => '尚未接收到文件。';
  @override
  String get noClipboardEntries => '尚无剪贴板互传记录。';
  @override
  String get openReceiveFolder => '打开接收目录';
  @override
  String get autoAcceptUploads => '自动接收上传';
  @override
  String get autoCopyClipboard => '自动写入电脑剪贴板';
  @override
  String get pushCurrentClipboard => '推送当前剪贴板';
  @override
  String get clipboardPlaceholder => '输入文本或链接发送到手机……';
  @override
  String get sendClipboard => '发送';
  @override
  String get fromPhone => '来自手机';
  @override
  String get fromHost => '来自电脑';
  @override
  String get openLink => '打开链接';
  @override
  String get pinProtect => '启用 PIN 密码';
  @override
  String trafficStats({required Object up, required Object down}) => '↑ ${up}  ↓ ${down}';
  @override
  String statusBarRunning({required Object n}) => '双向空间运行中 · 已连 ${n} 台';
  @override
  String get pastedToShare => '已将剪贴板内容加入分享队列';
  @override
  String get pastedToClipboard => '已推送剪贴板文本到手机';
  @override
  String get retryFailed => '仅重试失败项';
  @override
  String get reconnect => '重新连接';
  @override
  String get expiryLabel => '会话有效期';
  @override
  String get expiry30m => '30 分钟';
  @override
  String get expiry2h => '2 小时';
  @override
  String get expiryManual => '手动关闭';
  @override
  String get permissionLabel => '访问权限';
  @override
  String get permBidirectional => '双向协作';
  @override
  String get permReadOnly => '仅下载只读';
  @override
  String get permUploadOnly => '仅上传';
  @override
  String connectedClientsTitle({required Object n}) => '已连接设备 (${n})';
  @override
  String get kickClient => '踢出';
  @override
  String get kickedToast => '已断开该设备';
  @override
  late final _TranslationsWebWorkspacePageWebUiZhCn webUi = _TranslationsWebWorkspacePageWebUiZhCn._(_root);
}

// Path: webReceivePage
class _TranslationsWebReceivePageZhCn extends TranslationsWebReceivePageEn {
  _TranslationsWebReceivePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '通过链接接收';
  @override
  String get loading => '正在生成接收链接……';
  @override
  String get error => '无法启动链接接收服务。';
  @override
  String get hint => '同一局域网内持有此链接的设备可在浏览器中直接向您上传文件或发送文字。关闭此页面后链接将立即失效。';
  @override
  String get httpsWarning => '已启用 HTTPS 且未能开启伴生 HTTP 端口，浏览器打开时可能提示证书不受信任。';
  @override
  String get statusActive => '接收中';
  @override
  String get statusExpired => '已过期';
  @override
  String get statusConsumed => '次数已用尽';
  @override
  String expiresIn({required Object time}) => '${time} 后过期';
  @override
  String get noExpiry => '关闭前有效';
  @override
  String usesStatusLimited({required Object remaining, required Object total}) => '剩余 ${remaining}/${total} 次';
  @override
  String get usesStatusUnlimited => '次数不限';
  @override
  String get resetLink => '重置链接';
  @override
  String get linkResetToast => '旧链接已作废，已生成新链接。';
  @override
  String get stopReceiving => '停止接收';
  @override
  String get securitySettings => '安全限制';
  @override
  String get maxUsesLabel => '允许接收次数';
  @override
  String get maxUsesUnlimited => '不限';
  @override
  String maxUsesCount({required Object n}) => '${n} 次';
  @override
  String get expiryLabel => '链接有效期';
  @override
  String expiryMinutes({required Object n}) => '${n} 分钟';
  @override
  String get expiryUnlimited => '不限时';
  @override
  String get autoAccept => '自动接收传入文件';
  @override
  String get autoAcceptHint => '关闭时，每次网页上传都需要您在本机点击接受确认。';
  @override
  String get requirePin => '启用 PIN 密码保护';
  @override
  String pinHint({required Object pin}) => 'PIN 为 “${pin}”（不会附带在链接中，请单独告知对方）';
  @override
  String get requests => '传入传输记录';
  @override
  String get noRequests => '暂无网页上传请求。';
  @override
  String get closeConfirmTitle => '当前有文件正在接收';
  @override
  String get closeConfirmContent => '关闭此页面会立即中断正在进行的传输并作废接收链接，确定要退出吗？';
  @override
  String get textMessage => '文本消息';
  @override
  String get statusWaiting => '等待确认';
  @override
  String get statusSending => '接收中…';
  @override
  String get statusFinished => '已完成';
  @override
  String get statusFinishedWithErrors => '部分失败';
  @override
  String get statusDeclined => '已拒绝';
  @override
  String get statusCanceled => '已取消';
  @override
  late final _TranslationsWebReceivePageWebUploadZhCn webUpload = _TranslationsWebReceivePageWebUploadZhCn._(_root);
}

// Path: webCodePage
class _TranslationsWebCodePageZhCn extends TranslationsWebCodePageEn {
  _TranslationsWebCodePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => 'PulseDrop';
  @override
  String get sendModeSubtitle => '下载对方分享的文件';
  @override
  String get receiveModeSubtitle => '向对方上传文件或发送文字';
  @override
  String get bothModeSubtitle => '输入 6 位口令连接';
  @override
  String get workspaceModeSubtitle => '双向文件与剪贴板空间';
  @override
  String get inputLabel => '输入 6 位访问口令';
  @override
  String get inputHint => '请输入对方设备上显示的 6 位数字口令。';
  @override
  String get submitButton => '继续';
  @override
  String get incompleteCode => '请输入完整的 6 位数字口令。';
  @override
  String invalidCode({required Object n}) => '口令错误，还可尝试 ${n} 次。';
  @override
  String invalidCodeFinalWarning({required Object n}) => '口令错误，再错 ${n} 次将仅限制本设备继续尝试。';
  @override
  String cooldown({required Object seconds}) => '输错次数过多，请等待 ${seconds} 秒后再试。';
  @override
  String get ipBlocked => '本设备输错次数过多已被限制，请改扫二维码或让对方更换口令。';
  @override
  String get expiredError => '该分享会话已过期。';
  @override
  String get consumedError => '该分享会话的使用次数已用尽。';
  @override
  String get inactiveError => '当前设备未开启短口令分享会话。';
}

// Path: aboutPage
class _TranslationsAboutPageZhCn extends TranslationsAboutPageEn {
  _TranslationsAboutPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '关于 PulseDrop';
  @override
  List<String> get description => [
    'PulseDrop 是一款免费的开源应用程序，可让您通过本地网络与附近的设备安全地分享文件和信息，而无需互联网连接。',
    '本程序可在 Android、iOS、macOS、Windows 和 Linux 上使用。您可以在官方主页找到所有下载选项。',
  ];
  @override
  String get author => '作者';
  @override
  String get contributors => '贡献者';
  @override
  String get packagers => '打包者';
  @override
  String get translators => '翻译者';
}

// Path: donationPage
class _TranslationsDonationPageZhCn extends TranslationsDonationPageEn {
  _TranslationsDonationPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '捐赠';
  @override
  String get info => 'PulseDrop 免费、开源、无广告。如果您喜欢这款应用程序，可以捐款支持开发。';
  @override
  String donate({required Object amount}) => '捐款 ${amount}';
  @override
  String get thanks => '非常感谢您的支持！';
  @override
  String get restore => '恢复购买';
}

// Path: changelogPage
class _TranslationsChangelogPageZhCn extends TranslationsChangelogPageEn {
  _TranslationsChangelogPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '更新日志';
}

// Path: appUpdatePage
class _TranslationsAppUpdatePageZhCn extends TranslationsAppUpdatePageEn {
  _TranslationsAppUpdatePageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '检查更新';
  @override
  String get softwareUpdates => '软件更新';
  @override
  String get softwareUpdatesHint => '从 GitHub Releases 下载最新安装包';
  @override
  String get currentVersion => '当前版本';
  @override
  String get loading => '加载中…';
  @override
  String released({required Object date}) => '发布于 ${date}';
  @override
  String remote({required Object version, required Object tag}) => '远端 ${version} (${tag})';
  @override
  String get updateAvailable => '有可用更新';
  @override
  String get sameVersionRefresh => '同版本安装包已刷新';
  @override
  String get upToDate => '已是最新';
  @override
  String get checkAgain => '重新检查';
  @override
  String get downloadAndInstall => '下载并安装';
  @override
  String get noUpdateNeeded => '无需更新';
  @override
  String get releaseNotes => '更新说明';
  @override
  String downloadProgress({required Object percent}) => '正在下载 ${percent}%';
  @override
  String get installing => '下载完成，正在解压安装…请勿关闭窗口';
  @override
  String get installerOpened => '已打开安装器，请按提示完成更新';
  @override
  String newVersionAvailable({required Object version}) => '发现新版本：${version}';
  @override
  String get skipVersion => '跳过此版本';
  @override
  String get later => '稍后';
  @override
  String get updateNow => '立即更新';
}

// Path: aliasGenerator
class _TranslationsAliasGeneratorZhCn extends TranslationsAliasGeneratorEn {
  _TranslationsAliasGeneratorZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  List<String> get adjectives => [
    '迷人',
    '美丽',
    '巨大',
    '明亮',
    '干净',
    '聪明',
    '帅气',
    '可爱',
    '狡猾',
    '坚定',
    '有活力',
    '高效',
    '极好',
    '快速',
    '不错',
    '新鲜',
    '好',
    '华丽',
    '伟大',
    '英俊',
    '炽热',
    '善良',
    '诚实',
    '神秘',
    '整洁',
    '开心',
    '耐心',
    '漂亮',
    '强大',
    '富有',
    '秘密',
    '聪明',
    '稳固',
    '特别',
    '战略性',
    '强大',
    '整洁',
    '智慧',
  ];
  @override
  List<String> get fruits => [
    '苹果',
    '鳄梨',
    '香蕉',
    '黑莓',
    '蓝莓',
    '西兰花',
    '胡萝卜',
    '樱桃',
    '椰子',
    '葡萄',
    '柠檬',
    '莴苣',
    '芒果',
    '甜瓜',
    '蘑菇',
    '洋葱',
    '橙子',
    '木瓜',
    '桃子',
    '梨',
    '菠萝',
    '土豆',
    '南瓜',
    '覆盆子',
    '草莓',
    '番茄',
  ];
  @override
  String combination({required Object adjective, required Object fruit}) => '${adjective}的${fruit}';
}

// Path: dialogs
class _TranslationsDialogsZhCn extends TranslationsDialogsEn {
  _TranslationsDialogsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  late final _TranslationsDialogsAddFileZhCn addFile = _TranslationsDialogsAddFileZhCn._(_root);
  @override
  late final _TranslationsDialogsOpenFileZhCn openFile = _TranslationsDialogsOpenFileZhCn._(_root);
  @override
  late final _TranslationsDialogsAddressInputZhCn addressInput = _TranslationsDialogsAddressInputZhCn._(_root);
  @override
  late final _TranslationsDialogsCancelSessionZhCn cancelSession = _TranslationsDialogsCancelSessionZhCn._(_root);
  @override
  late final _TranslationsDialogsCannotOpenFileZhCn cannotOpenFile = _TranslationsDialogsCannotOpenFileZhCn._(_root);
  @override
  late final _TranslationsDialogsEncryptionDisabledNoticeZhCn encryptionDisabledNotice = _TranslationsDialogsEncryptionDisabledNoticeZhCn._(_root);
  @override
  late final _TranslationsDialogsErrorDialogZhCn errorDialog = _TranslationsDialogsErrorDialogZhCn._(_root);
  @override
  late final _TranslationsDialogsFavoriteDialogZhCn favoriteDialog = _TranslationsDialogsFavoriteDialogZhCn._(_root);
  @override
  late final _TranslationsDialogsFavoriteDeleteDialogZhCn favoriteDeleteDialog = _TranslationsDialogsFavoriteDeleteDialogZhCn._(_root);
  @override
  late final _TranslationsDialogsFavoriteEditDialogZhCn favoriteEditDialog = _TranslationsDialogsFavoriteEditDialogZhCn._(_root);
  @override
  late final _TranslationsDialogsFileInfoZhCn fileInfo = _TranslationsDialogsFileInfoZhCn._(_root);
  @override
  late final _TranslationsDialogsFileNameInputZhCn fileNameInput = _TranslationsDialogsFileNameInputZhCn._(_root);
  @override
  late final _TranslationsDialogsHistoryClearDialogZhCn historyClearDialog = _TranslationsDialogsHistoryClearDialogZhCn._(_root);
  @override
  late final _TranslationsDialogsLocalNetworkUnauthorizedZhCn localNetworkUnauthorized = _TranslationsDialogsLocalNetworkUnauthorizedZhCn._(_root);
  @override
  late final _TranslationsDialogsMessageInputZhCn messageInput = _TranslationsDialogsMessageInputZhCn._(_root);
  @override
  late final _TranslationsDialogsNoFilesZhCn noFiles = _TranslationsDialogsNoFilesZhCn._(_root);
  @override
  late final _TranslationsDialogsNoPermissionZhCn noPermission = _TranslationsDialogsNoPermissionZhCn._(_root);
  @override
  late final _TranslationsDialogsNotAvailableOnPlatformZhCn notAvailableOnPlatform = _TranslationsDialogsNotAvailableOnPlatformZhCn._(_root);
  @override
  late final _TranslationsDialogsQrZhCn qr = _TranslationsDialogsQrZhCn._(_root);
  @override
  late final _TranslationsDialogsQuickActionsZhCn quickActions = _TranslationsDialogsQuickActionsZhCn._(_root);
  @override
  late final _TranslationsDialogsQuickSaveNoticeZhCn quickSaveNotice = _TranslationsDialogsQuickSaveNoticeZhCn._(_root);
  @override
  late final _TranslationsDialogsQuickSaveFromFavoritesNoticeZhCn quickSaveFromFavoritesNotice =
      _TranslationsDialogsQuickSaveFromFavoritesNoticeZhCn._(_root);
  @override
  late final _TranslationsDialogsPinZhCn pin = _TranslationsDialogsPinZhCn._(_root);
  @override
  late final _TranslationsDialogsSendModeHelpZhCn sendModeHelp = _TranslationsDialogsSendModeHelpZhCn._(_root);
  @override
  late final _TranslationsDialogsZoomZhCn zoom = _TranslationsDialogsZoomZhCn._(_root);
  @override
  late final _TranslationsDialogsDeviceProfileZhCn deviceProfile = _TranslationsDialogsDeviceProfileZhCn._(_root);
  @override
  late final _TranslationsDialogsShortCodeConnectZhCn shortCodeConnect = _TranslationsDialogsShortCodeConnectZhCn._(_root);
}

// Path: sanitization
class _TranslationsSanitizationZhCn extends TranslationsSanitizationEn {
  _TranslationsSanitizationZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get empty => '文件名不能为空';
  @override
  String get invalid => '文件名包含无效字符';
}

// Path: tray
class _TranslationsTrayZhCn extends TranslationsTrayEn {
  _TranslationsTrayZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get open => _root.general.open;
  @override
  String get close => '退出 PulseDrop';
  @override
  String get closeWindows => '退出';
  @override
  String quickSaveLabel({required Object mode}) => '自动保存：${mode}';
  @override
  String get webWorkspaceOpen => '打开网页双向空间';
  @override
  String get webWorkspaceStart => '开启网页双向空间';
  @override
  String get sendClipboardTo => '发送剪贴板到';
  @override
  String get noFavorites => '暂无收藏设备';
  @override
  String get openReceiveFolder => '打开接收目录';
}

// Path: web
class _TranslationsWebZhCn extends TranslationsWebEn {
  _TranslationsWebZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get waiting => _root.sendPage.waiting;
  @override
  String get enterPin => '输入 PIN';
  @override
  String get invalidPin => 'PIN 无效';
  @override
  String get tooManyAttempts => '尝试次数过多';
  @override
  String get rejected => '已拒绝';
  @override
  String get files => '文件';
  @override
  String get fileName => '文件名';
  @override
  String get size => '大小';
  @override
  String filesFrom({required Object alias}) => '来自 ${alias} 的文件';
  @override
  String usesStatusLimited({required Object remaining, required Object total}) => '剩余 ${remaining}/${total} 次扫码';
  @override
  String get usesStatusUnlimited => '扫码次数：不限';
  @override
  String get downloadAllZip => '一键打包下载 (ZIP)';
  @override
  String get pinSubmit => '解锁';
  @override
  String get copied => '已复制到剪贴板';
  @override
  String get previewTitle => '文本预览';
  @override
  String get downloadedBadge => '已下载';
  @override
  String get error403Title => '链接暂不可用';
  @override
  String get error403Hint => '该分享链接无效、已过期或已被发送方关闭。';
}

// Path: assetPicker
class _TranslationsAssetPickerZhCn extends TranslationsAssetPickerEn {
  _TranslationsAssetPickerZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get confirm => '确认';
  @override
  String get cancel => '取消';
  @override
  String get edit => '编辑';
  @override
  String get gifIndicator => 'GIF';
  @override
  String get loadFailed => '加载失败';
  @override
  String get original => '原文件';
  @override
  String get preview => '预览';
  @override
  String get select => '选择';
  @override
  String get emptyList => '清空列表';
  @override
  String get unSupportedAssetType => '不支持该文件格式';
  @override
  String get unableToAccessAll => '无法访问设备上的所有文件';
  @override
  String get viewingLimitedAssetsTip => '应用程序仅能查看您允许的文件和相册。';
  @override
  String get changeAccessibleLimitedAssets => '点击以更改可访问文件范围';
  @override
  String get accessAllTip => '应用程序只能访问设备上的部分文件，请转到系统设置并允许该应用访问设备上的所有媒体文件。';
  @override
  String get goToSystemSettings => '转到系统设置';
  @override
  String get accessLimitedAssets => '继续受限访问';
  @override
  String get accessiblePathName => '可访问的文件';
  @override
  String get sTypeAudioLabel => '音频';
  @override
  String get sTypeImageLabel => '图片';
  @override
  String get sTypeVideoLabel => '视频';
  @override
  String get sTypeOtherLabel => '其他媒体文件';
  @override
  String get sActionPlayHint => '播放';
  @override
  String get sActionPreviewHint => '预览';
  @override
  String get sActionSelectHint => '选择';
  @override
  String get sActionSwitchPathLabel => '更改路径';
  @override
  String get sActionUseCameraHint => '使用摄像头';
  @override
  String get sNameDurationLabel => '时长';
  @override
  String get sUnitAssetCountLabel => '计数';
}

// Path: networkInterfacesPage
class _TranslationsNetworkInterfacesPageZhCn extends TranslationsNetworkInterfacesPageEn {
  _TranslationsNetworkInterfacesPageZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '网络接口';
  @override
  String get info => '默认情况下，PulseDrop 使用所有可用的网络接口。您可以在此处排除不需要的网络接口。您需要重新启动服务器以应用更改。';
  @override
  String get preview => '预览';
  @override
  String get whitelist => '白名单';
  @override
  String get blacklist => '黑名单';
  @override
  String get excludeVpnInterfaces => '排除常用 VPN 与虚拟网卡';
  @override
  String get excludeVpnInterfacesHint =>
      '内置过滤：198.18.0.0/15（Clash / Mihomo fake-ip）、100.64.0.0/10（Tailscale 等）、10.8.0.0/16（OpenVPN），以及 WSL2 / Hyper-V / VMware / VirtualBox / Docker / Npcap 虚拟适配器';
}

// Path: receiveTab.infoBox
class _TranslationsReceiveTabInfoBoxZhCn extends TranslationsReceiveTabInfoBoxEn {
  _TranslationsReceiveTabInfoBoxZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get ip => 'IP：';
  @override
  String get port => '端口：';
  @override
  String get alias => '设备名称：';
}

// Path: receiveTab.quickSave
class _TranslationsReceiveTabQuickSaveZhCn extends TranslationsReceiveTabQuickSaveEn {
  _TranslationsReceiveTabQuickSaveZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get off => _root.general.off;
  @override
  String get favorites => '收藏夹';
  @override
  String get on => _root.general.on;
}

// Path: sendTab.selection
class _TranslationsSendTabSelectionZhCn extends TranslationsSendTabSelectionEn {
  _TranslationsSendTabSelectionZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '选择';
  @override
  String files({required Object files}) => '文件：${files}';
  @override
  String size({required Object size}) => '大小：${size}';
}

// Path: sendTab.picker
class _TranslationsSendTabPickerZhCn extends TranslationsSendTabPickerEn {
  _TranslationsSendTabPickerZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get file => '文件';
  @override
  String get folder => '文件夹';
  @override
  String get media => '媒体';
  @override
  String get text => '文本';
  @override
  String get app => '应用';
  @override
  String get clipboard => '剪贴板';
}

// Path: sendTab.sendModes
class _TranslationsSendTabSendModesZhCn extends TranslationsSendTabSendModesEn {
  _TranslationsSendTabSendModesZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get single => '一个接收者';
  @override
  String get multiple => '多个接收者';
  @override
  String get link => '通过链接分享';
}

// Path: settingsTab.general
class _TranslationsSettingsTabGeneralZhCn extends TranslationsSettingsTabGeneralEn {
  _TranslationsSettingsTabGeneralZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '通用';
  @override
  String get brightness => '主题';
  @override
  late final _TranslationsSettingsTabGeneralBrightnessOptionsZhCn brightnessOptions = _TranslationsSettingsTabGeneralBrightnessOptionsZhCn._(_root);
  @override
  String get color => '颜色';
  @override
  late final _TranslationsSettingsTabGeneralColorOptionsZhCn colorOptions = _TranslationsSettingsTabGeneralColorOptionsZhCn._(_root);
  @override
  String get language => '语言';
  @override
  late final _TranslationsSettingsTabGeneralLanguageOptionsZhCn languageOptions = _TranslationsSettingsTabGeneralLanguageOptionsZhCn._(_root);
  @override
  String get saveWindowPlacement => '退出时保存窗口位置';
  @override
  String get saveWindowPlacementWindows => '退出时保存窗口位置';
  @override
  String get minimizeToTray => '关闭时最小化到系统托盘';
  @override
  String get launchAtStartup => '登录系统后自动启动程序';
  @override
  String get launchMinimized => '启动时最小化到任务栏';
  @override
  String get showInContextMenu => '在右键菜单中显示 PulseDrop';
  @override
  String get animations => '动画效果';
}

// Path: settingsTab.receive
class _TranslationsSettingsTabReceiveZhCn extends TranslationsSettingsTabReceiveEn {
  _TranslationsSettingsTabReceiveZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '接收';
  @override
  String get quickSave => _root.general.quickSave;
  @override
  String get quickSaveFromFavorites => _root.general.quickSaveFromFavorites;
  @override
  String get autoCopyTextFromFavorites => '收藏设备文本自动写入剪贴板';
  @override
  String get requirePin => _root.webSharePage.requirePin;
  @override
  String get destination => '保存目录';
  @override
  String get downloads => '(下载)';
  @override
  String get saveToGallery => '保存到相册';
  @override
  String get saveToHistory => '保存到历史记录';
  @override
  String get resetDestination => '恢复默认目录';
  @override
  String get conflictStrategy => '同名文件冲突策略';
  @override
  late final _TranslationsSettingsTabReceiveConflictOptionsZhCn conflictOptions = _TranslationsSettingsTabReceiveConflictOptionsZhCn._(_root);
}

// Path: settingsTab.send
class _TranslationsSettingsTabSendZhCn extends TranslationsSettingsTabSendEn {
  _TranslationsSettingsTabSendZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送';
  @override
  String get shareViaLinkAutoAccept => '通过链接分享：自动同意接收请求';
  @override
  String get ignoreRulesTitle => '文件夹忽略规则';
  @override
  String get ignoreRulesHint => '逗号分隔的忽略规则（如 .DS_Store, Thumbs.db, node_modules）';
  @override
  String get ignoreRulesReset => '恢复默认';
}

// Path: settingsTab.network
class _TranslationsSettingsTabNetworkZhCn extends TranslationsSettingsTabNetworkEn {
  _TranslationsSettingsTabNetworkZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '网络';
  @override
  String get needRestart => '重启服务器后生效！';
  @override
  String get server => '服务器';
  @override
  String get alias => '设备名称';
  @override
  String get avatarUrl => '头像 URL';
  @override
  late final _TranslationsSettingsTabNetworkAvatarZhCn avatar = _TranslationsSettingsTabNetworkAvatarZhCn._(_root);
  @override
  String get deviceType => '设备类型';
  @override
  String get deviceModel => '设备型号';
  @override
  String get port => '端口';
  @override
  String get discoveryTimeout => '搜索设备超时';
  @override
  String get useSystemName => '使用系统名称';
  @override
  String get generateRandomAlias => '生成随机昵称';
  @override
  String portWarning({required Object defaultPort}) => '由于正在使用自定义端口，你可能不会被其他设备检测到。（默认端口：${defaultPort}）';
  @override
  String get encryption => '加密';
  @override
  String get multicastGroup => '多播';
  @override
  String multicastGroupWarning({required Object defaultMulticast}) => '由于正在使用自定义多播地址，你可能不会被其他设备检测到。（默认地址：${defaultMulticast}）';
  @override
  String get network => '网络';
  @override
  late final _TranslationsSettingsTabNetworkNetworkOptionsZhCn networkOptions = _TranslationsSettingsTabNetworkNetworkOptionsZhCn._(_root);
  @override
  String get experimentalWebrtc => '实验性 WebRTC 信令连接';
}

// Path: settingsTab.other
class _TranslationsSettingsTabOtherZhCn extends TranslationsSettingsTabOtherEn {
  _TranslationsSettingsTabOtherZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '其他';
  @override
  String get support => '支持 PulseDrop';
  @override
  String get donate => '捐赠';
  @override
  String get privacyPolicy => '隐私政策';
  @override
  String get termsOfUse => '使用条款';
  @override
  String get checkForUpdates => '检查更新';
}

// Path: troubleshootPage.firewall
class _TranslationsTroubleshootPageFirewallZhCn extends TranslationsTroubleshootPageFirewallEn {
  _TranslationsTroubleshootPageFirewallZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '此设备可以发送文件至其他设备，但其它设备无法发送文件到此设备。';
  @override
  String solution({required Object port}) => '这最可能是由防火墙规则设定引起的。你可以通过在端口 ${port} 上允许（UDP 和 TCP 的）传入请求来解决这个问题。';
  @override
  String get openFirewall => '打开防火墙';
  @override
  String get statusAllowed => '防火墙已放行（覆盖全端口）';
  @override
  String get statusNotConfigured => '防火墙尚未放行';
  @override
  String get statusUnknown => '防火墙状态未知';
  @override
  String get allowApp => '一键放行应用（全端口）';
  @override
  String get removeRule => '移除规则';
  @override
  String get refreshStatus => '重新检测';
  @override
  String get programRuleHint => '按程序路径放行 PulseDrop，可同时覆盖主端口及网页收发使用的临时 HTTP 端口。';
  @override
  String get badgeAllowed => '防火墙已放行';
  @override
  String get badgeNotConfigured => '防火墙未放行';
  @override
  String get dialogTitle => 'Windows 防火墙状态';
  @override
  String get executableLabel => '当前程序路径';
}

// Path: troubleshootPage.noDiscovery
class _TranslationsTroubleshootPageNoDiscoveryZhCn extends TranslationsTroubleshootPageNoDiscoveryEn {
  _TranslationsTroubleshootPageNoDiscoveryZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '此设备未能发现其他设备。';
  @override
  String get solution => '确保所有设备都处于同一个 Wi‑Fi 网络上，且共享相同的网络配置（端口、多播地址、加密选项）。您可以尝试手动输入目标设备的 IP 地址。如果起到了效果，请考虑将此设备添加到收藏夹中，以便将来可以自动发现。';
}

// Path: troubleshootPage.noConnection
class _TranslationsTroubleshootPageNoConnectionZhCn extends TranslationsTroubleshootPageNoConnectionEn {
  _TranslationsTroubleshootPageNoConnectionZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get symptom => '双方设备均无法发现对方或者分享文件。';
  @override
  String get solution => '当问题发生在双方设备上时，请先确认双方设备处于同一个 Wi‑Fi 网络上，且共享相同的网络配置（端口、多播地址、加密选项）。若因 Wi‑Fi 不允许参与者间通信，那么请在路由器中关闭“接入点(AP)隔离”选项。';
}

// Path: troubleshootPage.healthCheck
class _TranslationsTroubleshootPageHealthCheckZhCn extends TranslationsTroubleshootPageHealthCheckEn {
  _TranslationsTroubleshootPageHealthCheckZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '实时网络体检';
  @override
  String lanInterfaces({required Object count}) => '可用局域网 IP：${count}';
  @override
  String portProtocol({required Object port, required Object protocol}) => '端口 ${port} · ${protocol}';
  @override
  String get vpnFilterOn => 'VPN 网卡过滤：已开启';
  @override
  String get vpnFilterOff => 'VPN 网卡过滤：已关闭';
}

// Path: receiveHistoryPage.entryActions
class _TranslationsReceiveHistoryPageEntryActionsZhCn extends TranslationsReceiveHistoryPageEntryActionsEn {
  _TranslationsReceiveHistoryPageEntryActionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get open => '打开文件';
  @override
  String get showInFolder => '在文件管理器中显示';
  @override
  String get info => '信息';
  @override
  String get deleteFromHistory => '从历史记录中删除';
}

// Path: progressPage.total
class _TranslationsProgressPageTotalZhCn extends TranslationsProgressPageTotalEn {
  _TranslationsProgressPageTotalZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  late final _TranslationsProgressPageTotalTitleZhCn title = _TranslationsProgressPageTotalTitleZhCn._(_root);
  @override
  String count({required Object curr, required Object n}) => '文件：${curr} / ${n}';
  @override
  String size({required Object curr, required Object n}) => '大小：${curr} / ${n}';
  @override
  String speed({required Object speed}) => '速度：${speed}/s';
}

// Path: progressPage.actions
class _TranslationsProgressPageActionsZhCn extends TranslationsProgressPageActionsEn {
  _TranslationsProgressPageActionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get openFile => '打开';
  @override
  String get openFolder => '打开目录';
  @override
  String get share => '分享';
  @override
  String get shareAll => '分享全部文件';
}

// Path: progressPage.remainingTime
class _TranslationsProgressPageRemainingTimeZhCn extends TranslationsProgressPageRemainingTimeEn {
  _TranslationsProgressPageRemainingTimeZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations

  /// 使用'h'作为小时缩写，使用'm'作为分钟缩写
  @override
  String hours({required Object h, required Object m}) => '${h}h ${m}m';

  /// 使用'd'作为天缩写，使用'h'作为小时缩写，使用'm'作为分钟缩写
  @override
  String days({required Object d, required Object h, required Object m}) => '${d}d ${h}h ${m}m';

  @override
  String seconds({required Object n, required Object ss}) => '${n}:${ss}';
  @override
  String minutes({required Object n, required Object ss}) => '${n}:${ss}';
}

// Path: webWorkspacePage.webUi
class _TranslationsWebWorkspacePageWebUiZhCn extends TranslationsWebWorkspacePageWebUiEn {
  _TranslationsWebWorkspacePageWebUiZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get brand => 'PulseDrop 双向空间';
  @override
  String get connecting => '正在连接…';
  @override
  String get connected => '实时已连接';
  @override
  String get reconnecting => '重连中…';
  @override
  String get closed => '会话已关闭';
  @override
  String get expired => '链接已过期';
  @override
  String get invalid => '链接无效或已关闭';
  @override
  String get pinTitle => '需要输入 PIN 密码';
  @override
  String get pinPlaceholder => '输入 PIN';
  @override
  String get unlock => '解锁';
  @override
  String get wrongPin => 'PIN 错误，请重试';
  @override
  String get tooManyPin => 'PIN 错误次数过多，已锁定';
  @override
  String get uploadTitle => '发送到电脑（8 MB 分片续传）';
  @override
  String get devicePlaceholder => '我的设备名';
  @override
  String get dropHint => '选择相册、任意文件或拖入文件（支持 8 MB 断点续传）';
  @override
  String get pickMedia => '相册照片 / 视频';
  @override
  String get pickFiles => '选择任意文件';
  @override
  String get cancel => '取消上传';
  @override
  String get clear => '清空';
  @override
  String get sendFiles => '开始发送';
  @override
  String get queued => '待发送';
  @override
  String get sending => '传输中';
  @override
  String get finished => '已写入电脑';
  @override
  String get failed => '失败';
  @override
  String get uploadOk => '全部文件已安全写入电脑！';
  @override
  String get uploadCanceled => '上传已取消';
  @override
  String get waitingApproval => '等待电脑端确认接收…';
  @override
  String get uploadDeclined => '电脑端已拒绝接收该次上传';
  @override
  String get sharedTitle => '电脑分享的文件';
  @override
  String get downloadZip => '一键打包下载 (ZIP)';
  @override
  String get download => '下载';
  @override
  String downloadedCount({required Object n}) => '已下载 ${n} 次';
  @override
  String get noShared => '电脑端暂未分享文件';
  @override
  String get clipTitle => '实时剪贴板互传';
  @override
  String get clipAutoOn => '自动写入电脑剪贴板';
  @override
  String get clipPlaceholder => '粘贴验证码、链接或文本发送到电脑…';
  @override
  String get clipSend => '推送到电脑';
  @override
  String get clipEmpty => '暂无剪贴板消息';
  @override
  String get fromHost => '来自电脑';
  @override
  String get fromPhone => '来自手机';
  @override
  String get copy => '复制';
  @override
  String get copied => '已复制到剪贴板';
  @override
  String get open => '打开';
  @override
  String expiresIn({required Object time}) => '剩余 ${time}';
  @override
  String get noExpiry => '手动关闭前有效';
  @override
  String get retryFailed => '仅重试失败项';
  @override
  String get reconnect => '重新连接';
  @override
  String get tabUpload => '发送';
  @override
  String get tabShared => '文件';
  @override
  String get tabClipboard => '剪贴板';
  @override
  String get pasteHint => '支持直接 Ctrl+V 粘贴截图或文件';
  @override
  String get pickFolder => '选择文件夹';
  @override
  String get pause => '暂停';
  @override
  String get resume => '继续';
  @override
  String get paused => '已暂停';
  @override
  String get preview => '预览';
  @override
  String get downloadFolderZip => '打包下载此文件夹';
  @override
  String get previewUnsupported => '暂不支持在线预览该格式，请下载查看。';
  @override
  String get previewTooLarge => '文本文件过大，请下载查看。';
  @override
  String get kicked => '已被宿主机断开连接。';
  @override
  String get permReadOnlyHint => '当前为仅下载只读模式，已禁用上传与推送。';
  @override
  String get permUploadOnlyHint => '当前为仅上传模式，不展示共享下载文件。';
}

// Path: webReceivePage.webUpload
class _TranslationsWebReceivePageWebUploadZhCn extends TranslationsWebReceivePageWebUploadEn {
  _TranslationsWebReceivePageWebUploadZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => 'PulseDrop';
  @override
  String sendTo({required Object alias}) => '发送文件给 ${alias}';
  @override
  String usesStatusLimited({required Object remaining, required Object total}) => '剩余 ${remaining}/${total} 次';
  @override
  String get usesStatusUnlimited => '次数不限';
  @override
  String expiresIn({required Object time}) => '${time} 后过期';
  @override
  String get noExpiry => '关闭前有效';
  @override
  String get senderNameLabel => '你的设备/称呼（可选）';
  @override
  String get senderNamePlaceholder => '浏览器 / 设备';
  @override
  String get pinLabel => 'PIN 密码';
  @override
  String get pinPlaceholder => '请输入 PIN 密码';
  @override
  String get dropHint => '将软件安装包或文件拖拽到此处，或点击下方按钮选择';
  @override
  String get selectFiles => '选择文件';
  @override
  String get selectedFiles => '已选文件';
  @override
  String get clearAll => '清空';
  @override
  String get sendFiles => '发送文件';
  @override
  String get sendMessageTitle => '发送文本消息';
  @override
  String get messagePlaceholder => '输入要发送的文字…';
  @override
  String get sendMessage => '发送文字';
  @override
  String get waitingConfirmation => '正在等待接收方确认…';
  @override
  String get uploading => '正在上传文件…';
  @override
  String get cancel => '取消发送';
  @override
  String get uploadSuccess => '全部文件已发送完成。';
  @override
  String get messageSuccess => '文字消息已发送。';
  @override
  String get rejected => '接收方已拒绝此次传输请求。';
  @override
  String get invalidPin => 'PIN 密码错误，请重新输入。';
  @override
  String get tooManyAttempts => 'PIN 密码连续错误次数过多，已被锁定。';
  @override
  String get expiredError => '该接收链接已过期。';
  @override
  String get consumedError => '该接收链接的使用次数已用完。';
  @override
  String get invalidLinkError => '该接收链接无效或已被接收方关闭。';
  @override
  String get canceled => '已取消发送。';
  @override
  String get uploadFailed => '上传失败';
  @override
  String get noFilesSelected => '请先选择至少一个文件。';
  @override
  String get emptyMessage => '请先输入要发送的文字。';
  @override
  String get queue => '等待中';
  @override
  String get sending => '上传中';
  @override
  String get finished => '已发送';
  @override
  String get failed => '失败';
}

// Path: dialogs.addFile
class _TranslationsDialogsAddFileZhCn extends TranslationsDialogsAddFileEn {
  _TranslationsDialogsAddFileZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '添加文件';
  @override
  String get content => '你想添加什么文件？';
}

// Path: dialogs.openFile
class _TranslationsDialogsOpenFileZhCn extends TranslationsDialogsOpenFileEn {
  _TranslationsDialogsOpenFileZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '打开文件';
  @override
  String get content => '您是否要打开接收的文件？';
}

// Path: dialogs.addressInput
class _TranslationsDialogsAddressInputZhCn extends TranslationsDialogsAddressInputEn {
  _TranslationsDialogsAddressInputZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入地址';
  @override
  String get hashtag => '标签';
  @override
  String get ip => 'IP 地址';
  @override
  String get recentlyUsed => '最近使用： ';
}

// Path: dialogs.cancelSession
class _TranslationsDialogsCancelSessionZhCn extends TranslationsDialogsCancelSessionEn {
  _TranslationsDialogsCancelSessionZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '取消文件传输';
  @override
  String get content => '要取消文件传输吗？';
}

// Path: dialogs.cannotOpenFile
class _TranslationsDialogsCannotOpenFileZhCn extends TranslationsDialogsCannotOpenFileEn {
  _TranslationsDialogsCannotOpenFileZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '无法打开文件';
  @override
  String content({required Object file}) => '无法打开 “${file}”。这个文件是否已被移动、重命名或删除？';
}

// Path: dialogs.encryptionDisabledNotice
class _TranslationsDialogsEncryptionDisabledNoticeZhCn extends TranslationsDialogsEncryptionDisabledNoticeEn {
  _TranslationsDialogsEncryptionDisabledNoticeZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '加密已关闭';
  @override
  String get content => '正在通过未加密的 HTTP 协议连接。要使用 HTTPS 协议，请开启加密选项。';
}

// Path: dialogs.errorDialog
class _TranslationsDialogsErrorDialogZhCn extends TranslationsDialogsErrorDialogEn {
  _TranslationsDialogsErrorDialogZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.error;
}

// Path: dialogs.favoriteDialog
class _TranslationsDialogsFavoriteDialogZhCn extends TranslationsDialogsFavoriteDialogEn {
  _TranslationsDialogsFavoriteDialogZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '收藏夹';
  @override
  String get noFavorites => '还没有收藏的设备。';
  @override
  String get addFavorite => '新建';
}

// Path: dialogs.favoriteDeleteDialog
class _TranslationsDialogsFavoriteDeleteDialogZhCn extends TranslationsDialogsFavoriteDeleteDialogEn {
  _TranslationsDialogsFavoriteDeleteDialogZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '删除收藏';
  @override
  String content({required Object name}) => '确定要取消收藏 “${name}” 吗?';
}

// Path: dialogs.favoriteEditDialog
class _TranslationsDialogsFavoriteEditDialogZhCn extends TranslationsDialogsFavoriteEditDialogEn {
  _TranslationsDialogsFavoriteEditDialogZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get titleAdd => '添加到收藏夹';
  @override
  String get titleEdit => '设置';
  @override
  String get name => '名称';
  @override
  String get auto => '(自动)';
  @override
  String get ip => 'IP 地址';
  @override
  String get port => '端口';
}

// Path: dialogs.fileInfo
class _TranslationsDialogsFileInfoZhCn extends TranslationsDialogsFileInfoEn {
  _TranslationsDialogsFileInfoZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '文件信息';
  @override
  String get fileName => '文件名：';
  @override
  String get path => '路径：';
  @override
  String get size => '大小：';
  @override
  String get sender => '发送者：';
  @override
  String get recipient => '接收者：';
  @override
  String get time => '时间：';
  @override
  String get sha256 => 'SHA-256：';
}

// Path: dialogs.fileNameInput
class _TranslationsDialogsFileNameInputZhCn extends TranslationsDialogsFileNameInputEn {
  _TranslationsDialogsFileNameInputZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入文件名';
  @override
  String original({required Object original}) => '原名：${original}';
}

// Path: dialogs.historyClearDialog
class _TranslationsDialogsHistoryClearDialogZhCn extends TranslationsDialogsHistoryClearDialogEn {
  _TranslationsDialogsHistoryClearDialogZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '清空历史记录';
  @override
  String get content => '确定要清空全部历史记录吗？';
}

// Path: dialogs.localNetworkUnauthorized
class _TranslationsDialogsLocalNetworkUnauthorizedZhCn extends TranslationsDialogsLocalNetworkUnauthorizedEn {
  _TranslationsDialogsLocalNetworkUnauthorizedZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.dialogs.noPermission.title;
  @override
  String get description => 'PulseDrop 在没有扫描本地网络的权限的情况下无法找到其他设备。请在设置中授予此权限。';
  @override
  String get gotoSettings => '设置';
}

// Path: dialogs.messageInput
class _TranslationsDialogsMessageInputZhCn extends TranslationsDialogsMessageInputEn {
  _TranslationsDialogsMessageInputZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入消息';
  @override
  String get multiline => '多行';
}

// Path: dialogs.noFiles
class _TranslationsDialogsNoFilesZhCn extends TranslationsDialogsNoFilesEn {
  _TranslationsDialogsNoFilesZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '未选择文件';
  @override
  String get content => '请至少选择一个文件。';
  @override
  String sendToTitle({required Object alias}) => '发给 ${alias}';
}

// Path: dialogs.noPermission
class _TranslationsDialogsNoPermissionZhCn extends TranslationsDialogsNoPermissionEn {
  _TranslationsDialogsNoPermissionZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '没有权限';
  @override
  String get content => '您尚未授予必要的权限。请在设置中授予权限。';
}

// Path: dialogs.notAvailableOnPlatform
class _TranslationsDialogsNotAvailableOnPlatformZhCn extends TranslationsDialogsNotAvailableOnPlatformEn {
  _TranslationsDialogsNotAvailableOnPlatformZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '不可用';
  @override
  String get content => '此功能只在以下平台可用：';
}

// Path: dialogs.qr
class _TranslationsDialogsQrZhCn extends TranslationsDialogsQrEn {
  _TranslationsDialogsQrZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '二维码';
  @override
  String get shareTitle => '二维码分享';
  @override
  String get loading => '正在准备分享链接…';
  @override
  String expiresIn({required Object time}) => '将于 ${time} 后过期';
  @override
  String get expired => '分享链接已过期。';
  @override
  String get consumed => '分享次数已用完，二维码已失效。';
  @override
  String usesRemaining({required Object n}) => '还可使用 ${n} 次';
  @override
  String usesStatusLimited({required Object remaining, required Object total}) => '剩余 ${remaining}/${total} 次扫码';
  @override
  String get usesStatusUnlimited => '扫码次数：不限';
  @override
  String get useLimit => '二维码使用次数';
  @override
  String get useLimitSingle => '1 次';
  @override
  String get useLimitTriple => '3 次';
  @override
  String get useLimitFive => '5 次';
  @override
  String get useLimitUnlimited => '不限次数';
  @override
  String get hint => '扫描二维码或复制下方链接即可下载，仅限同一局域网内使用。';
  @override
  String get selectIp => '选择网卡地址';
  @override
  String get hotspotTag => '热点';
  @override
  String get httpsBrowserWarning => '已启用 HTTPS，浏览器打开链接时可能提示证书不受信任。请在设置中关闭 HTTPS，或改用 PulseDrop 应用扫码下载。';
  @override
  String get error => '无法开始分享，请检查网络连接。';
  @override
  String get scanTitle => '扫描二维码';
  @override
  String get scanHint => '将相机对准 PulseDrop 二维码即可下载文件。';
  @override
  String get invalidCode => '这不是有效的 PulseDrop 分享二维码。';
  @override
  String get downloadTitle => '链接下载';
  @override
  String get connecting => '正在连接发送方…';
  @override
  String get expiredOrInvalid => '分享链接已过期或已失效。';
  @override
  String filesFrom({required Object alias}) => '来自 ${alias} 的文件';
  @override
  String get downloadAll => '全部下载';
  @override
  String get downloadFinished => '所有文件已下载完成。';
  @override
  String get openInBrowser => '在浏览器中打开';
  @override
  String get cameraPermissionTitle => '需要相机权限';
  @override
  String get cameraRequired => '扫描二维码需要相机权限。';
  @override
  String get cameraPermissionDenied => '请在系统设置中授予相机权限后再扫描二维码。';
  @override
  String get openSettings => '打开设置';
  @override
  String get securitySection => '安全与审批';
  @override
  String get useLimitLabel => '使用次数限制';
}

// Path: dialogs.quickActions
class _TranslationsDialogsQuickActionsZhCn extends TranslationsDialogsQuickActionsEn {
  _TranslationsDialogsQuickActionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '快速操作';
  @override
  String get counter => '计数器';
  @override
  String get prefix => '前缀';
  @override
  String get padZero => '以零填充';
  @override
  String get sortBeforeCount => '事先以字母顺序排序';
  @override
  String get random => '随机';
}

// Path: dialogs.quickSaveNotice
class _TranslationsDialogsQuickSaveNoticeZhCn extends TranslationsDialogsQuickSaveNoticeEn {
  _TranslationsDialogsQuickSaveNoticeZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.quickSave;
  @override
  String get content => '自动接受所有文件传输请求。请注意，这会让此网络中的所有人都可以向你发送文件。';
}

// Path: dialogs.quickSaveFromFavoritesNotice
class _TranslationsDialogsQuickSaveFromFavoritesNoticeZhCn extends TranslationsDialogsQuickSaveFromFavoritesNoticeEn {
  _TranslationsDialogsQuickSaveFromFavoritesNoticeZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => _root.general.quickSaveFromFavorites;
  @override
  List<String> get content => ['当前会自动接受收藏夹中设备的文件请求。', '警告：这目前并非绝对安全，知道您收藏夹列表中的设备指纹被黑客窃取，其仍可以向您发送文件。', '但是，此选项比“允许任何设备”更安全。'];
}

// Path: dialogs.pin
class _TranslationsDialogsPinZhCn extends TranslationsDialogsPinEn {
  _TranslationsDialogsPinZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '输入 PIN';
}

// Path: dialogs.sendModeHelp
class _TranslationsDialogsSendModeHelpZhCn extends TranslationsDialogsSendModeHelpEn {
  _TranslationsDialogsSendModeHelpZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '发送模式';
  @override
  String get single => '发送文件给一个接收者。已选择的文件在发送后会取消选择。';
  @override
  String get multiple => '发送文件给多个接收者。已选择的文件在发送后不会取消选择。';
  @override
  String get link => '未安装 PulseDrop 的接收者可以在浏览器中打开链接以下载选中的文件。';
}

// Path: dialogs.zoom
class _TranslationsDialogsZoomZhCn extends TranslationsDialogsZoomEn {
  _TranslationsDialogsZoomZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => 'URL';
}

// Path: dialogs.deviceProfile
class _TranslationsDialogsDeviceProfileZhCn extends TranslationsDialogsDeviceProfileEn {
  _TranslationsDialogsDeviceProfileZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '本机身份';
  @override
  String get aliasLabel => '设备名称';
  @override
  String get aliasHint => '输入设备名称';
  @override
  String get randomAlias => '随机名称';
  @override
  String get avatarTitle => '头像';
}

// Path: dialogs.shortCodeConnect
class _TranslationsDialogsShortCodeConnectZhCn extends TranslationsDialogsShortCodeConnectEn {
  _TranslationsDialogsShortCodeConnectZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '口令连接';
  @override
  String get description => '输入另一台 PulseDrop 设备上显示的 6 位数字口令，无需扫码或输入长链接。';
  @override
  String get codeLabel => '访问口令';
  @override
  String get connectAction => '连接';
  @override
  String get manualTargetToggle => '指定设备地址或粘贴链接';
  @override
  String get manualTargetLabel => '地址或链接（可选）';
  @override
  String get manualTargetHint => '例如 #105、192.168.1.105 或完整链接';
  @override
  String get incompleteCode => '请输入完整的 6 位数字口令。';
  @override
  String invalidCode({required Object n}) => '口令错误，还可尝试 ${n} 次。';
  @override
  String invalidCodeFinalWarning({required Object n}) => '口令错误，再错 ${n} 次将仅限制本设备继续尝试。';
  @override
  String cooldown({required Object seconds}) => '输错次数过多，请等待 ${seconds} 秒后再试。';
  @override
  String get ipBlocked => '本设备输错次数过多已被限制，请改扫二维码或让对方更换口令。';
  @override
  String get expiredError => '该分享会话已过期。';
  @override
  String get consumedError => '该分享会话的使用次数已用尽。';
  @override
  String get notFoundHint => '未在附近设备中匹配到口令，请在上方输入对方 #尾号 或 IP 地址后重试。';
  @override
  String get networkError => '无法连接到目标设备。';
  @override
  String get rotateCode => '更换短口令';
  @override
  String get rotateCodeAction => '更换口令';
  @override
  String get codeRotatedToast => '已生成新口令（原二维码及正在进行的传输不受影响）。';
  @override
  String anomalyGlobalWarning({required Object count}) => '检测到局域网内已累计 ${count} 次口令错误，如非预期建议更换口令。';
  @override
  String get anomalySingleUseWarning => '有设备触发了口令输错冷却，可随时一键更换口令。';
}

// Path: settingsTab.general.brightnessOptions
class _TranslationsSettingsTabGeneralBrightnessOptionsZhCn extends TranslationsSettingsTabGeneralBrightnessOptionsEn {
  _TranslationsSettingsTabGeneralBrightnessOptionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
  @override
  String get dark => '深色';
  @override
  String get light => '浅色';
}

// Path: settingsTab.general.colorOptions
class _TranslationsSettingsTabGeneralColorOptionsZhCn extends TranslationsSettingsTabGeneralColorOptionsEn {
  _TranslationsSettingsTabGeneralColorOptionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
  @override
  String get oled => 'OLED';
}

// Path: settingsTab.general.languageOptions
class _TranslationsSettingsTabGeneralLanguageOptionsZhCn extends TranslationsSettingsTabGeneralLanguageOptionsEn {
  _TranslationsSettingsTabGeneralLanguageOptionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get system => '跟随系统';
}

// Path: settingsTab.receive.conflictOptions
class _TranslationsSettingsTabReceiveConflictOptionsZhCn extends TranslationsSettingsTabReceiveConflictOptionsEn {
  _TranslationsSettingsTabReceiveConflictOptionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get rename => '自动重命名';
  @override
  String get overwrite => '覆盖已有文件';
  @override
  String get skipIfSha256Match => 'SHA-256 一致则秒传跳过';
}

// Path: settingsTab.network.avatar
class _TranslationsSettingsTabNetworkAvatarZhCn extends TranslationsSettingsTabNetworkAvatarEn {
  _TranslationsSettingsTabNetworkAvatarZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get title => '头像';
  @override
  String get pickImage => '选择图片';
  @override
  String get edit => '编辑裁剪';
  @override
  String get remove => '移除';
  @override
  String get urlHint => 'https://example.com/avatar.png';
  @override
  String get cropTitle => '裁剪头像';
  @override
  String get cropSize => '选区大小';
  @override
  String cropSizePixels({required Object size}) => '${size} × ${size} 像素';
  @override
  String cropSizeRangeHint({required Object min, required Object max}) => '可调范围：${min} – ${max} 像素（取决于原图较短边）';
  @override
  String get confirm => '确定';
  @override
  String get cancel => '取消';
  @override
  String get fetchFailed => '无法从 URL 加载图片';
}

// Path: settingsTab.network.networkOptions
class _TranslationsSettingsTabNetworkNetworkOptionsZhCn extends TranslationsSettingsTabNetworkNetworkOptionsEn {
  _TranslationsSettingsTabNetworkNetworkOptionsZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String get all => '所有';
  @override
  String get filtered => '已过滤';
}

// Path: progressPage.total.title
class _TranslationsProgressPageTotalTitleZhCn extends TranslationsProgressPageTotalTitleEn {
  _TranslationsProgressPageTotalTitleZhCn._(TranslationsZhCn root) : this._root = root, super.internal(root);

  final TranslationsZhCn _root; // ignore: unused_field

  // Translations
  @override
  String sending({required Object time}) => '总进度 (${time})';
  @override
  String get finishedError => '已完成，但发生错误';
  @override
  String get canceledSender => '发送者已取消';
  @override
  String get canceledReceiver => '接收者已取消';
}
