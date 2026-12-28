import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/pages/web_workspace_page.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/widget/pulse_qr_card.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:refena_flutter/refena_flutter.dart';

WebWorkspaceState _sampleWorkspaceState({
  bool autoCopyClipboard = true,
}) {
  return WebWorkspaceState(
    shareToken: 'ws-token-123',
    shortCode: '654321',
    shortCodeGuard: const ShortCodeGuardState(),
    pin: null,
    pinAttempts: const {},
    expiresAt: DateTime.now().add(const Duration(hours: 2)),
    autoCopyClipboard: autoCopyClipboard,
    autoAcceptUploads: true,
    destinationDirectory: '/tmp/downloads',
    sharedFiles: {
      'sf1': const WebWorkspaceSharedItem(
        id: 'sf1',
        fileName: 'photos/holiday.jpg',
        size: 2048000,
        fileType: FileType.image,
        path: '/tmp/holiday.jpg',
        downloadCount: 3,
      ),
    },
    receivedFiles: {
      'rf1': WebWorkspaceReceivedItem(
        id: 'rf1',
        fileName: 'backup.zip',
        size: 4096000,
        fileType: FileType.other,
        status: FileStatus.finished,
        savedBytes: 4096000,
        path: '/tmp/downloads/backup.zip',
        sha256: 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        senderLabel: 'iPhone 16 Pro',
        senderIp: '192.168.1.45',
        timestamp: DateTime(2026, 12, 14, 15, 0),
      ),
    },
    clipboardEntries: [
      WebWorkspaceClipboardEntry(
        id: 'c1',
        text: 'OTP: 889911',
        fromHost: false,
        senderLabel: 'iPhone 16 Pro',
        timestamp: DateTime(2026, 12, 14, 15, 1),
      ),
    ],
    connectedClients: {
      'cli1': WebWorkspaceClient(
        clientId: 'cli1',
        ip: '192.168.1.45',
        deviceInfo: 'Safari (iOS)',
        connectedAt: DateTime(2026, 12, 14, 15, 0),
      ),
    },
    totalBytesUp: 4096000,
    totalBytesDown: 2048000,
  );
}

Widget _buildTestApp({
  required WebWorkspaceState state,
  List<String> localIps = const ['192.168.1.100', '192.168.137.1'],
  int selectedIpIndex = 0,
  bool serverHttpsWarning = false,
  ValueChanged<int>? onSelectIp,
  ValueChanged<bool>? onToggleAutoCopyClipboard,
  ValueChanged<String>? onSendClipboardText,
  ValueChanged<Duration?>? onChangeExpiry,
  ValueChanged<WebWorkspacePermission>? onChangePermission,
  Future<void> Function(String clientId)? onKickClient,
  double textScale = 1.0,
}) {
  return TranslationProvider(
    child: MaterialApp(
      theme: getTheme(ColorMode.localsend, Brightness.light, null),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        appBar: AppBar(title: Text(t.webWorkspacePage.title)),
        body: WebWorkspaceBody(
          state: state,
          localIps: localIps,
          selectedIpIndex: selectedIpIndex,
          effectivePort: 53319,
          effectiveHttps: serverHttpsWarning,
          serverHttpsWarning: serverHttpsWarning,
          onSelectIp: onSelectIp ?? (_) {},
          onRotateShortCode: () {},
          onResetLink: () {},
          onStopWorkspace: () {},
          onTogglePin: (_) async {},
          onChangeExpiry: onChangeExpiry,
          onChangePermission: onChangePermission,
          onKickClient: onKickClient,
          onToggleAutoAcceptUploads: (_) {},
          onToggleAutoCopyClipboard: onToggleAutoCopyClipboard ?? (_) {},
          onAddFiles: () {},
          onAddFolder: () {},
          onPasteShare: () {},
          onClearShared: () {},
          onRemoveShared: (_) {},
          onOpenReceiveFolder: () {},
          onAcceptUpload: (_) {},
          onDeclineUpload: (_) {},
          onPushCurrentClipboard: () {},
          onSendClipboardText: onSendClipboardText ?? (_) {},
          onClearClipboard: () {},
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocale(AppLocale.zhCn);
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('renders wide desktop layout, hotspot selector, shared/received/clipboard tabs without overflow', (tester) async {
    tester.view.physicalSize = const Size(1100, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    int? tappedIpIndex;
    bool? toggledAutoCopy;
    String? sentClipboardText;

    await tester.pumpWidget(
      _buildTestApp(
        state: _sampleWorkspaceState(),
        onSelectIp: (i) => tappedIpIndex = i,
        onToggleAutoCopyClipboard: (v) => toggledAutoCopy = v,
        onSendClipboardText: (txt) => sentClipboardText = txt,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('192.168.137.1 (Hotspot)'), findsOneWidget);
    expect(find.textContaining('Downloaded 3x'), findsOneWidget);

    await tester.tap(find.text('192.168.137.1 (Hotspot)'));
    await tester.pumpAndSettle();
    expect(tappedIpIndex, 1);

    // Switch to Received tab and verify SHA-256 badge
    await tester.tap(find.textContaining(t.webWorkspacePage.tabReceived));
    await tester.pumpAndSettle();
    expect(find.text('backup.zip'), findsOneWidget);
    expect(find.text('SHA-256: e3b0c442…'), findsOneWidget);

    // Switch to Clipboard tab, verify entry, toggle auto-copy, and send text
    await tester.tap(find.textContaining(t.webWorkspacePage.tabClipboard));
    await tester.pumpAndSettle();
    expect(find.text('OTP: 889911'), findsOneWidget);

    await tester.tap(find.text(t.webWorkspacePage.autoCopyClipboard));
    await tester.pumpAndSettle();
    expect(toggledAutoCopy, isFalse);

    await tester.enterText(find.byType(TextField), 'https://example.com');
    await tester.tap(find.text(t.webWorkspacePage.sendClipboard));
    await tester.pumpAndSettle();
    expect(sentClipboardText, 'https://example.com');
  });

  testWidgets('renders mobile narrow layout (390x844) without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_buildTestApp(state: _sampleWorkspaceState()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(PulseQrCard), findsOneWidget);
    expect(find.byKey(const ValueKey('workspace-short-code-card')), findsOneWidget);
    // Narrow layout must not wrap tabs in fixed SizedBox(height: 520)
    final fixed520 = tester.widgetList<SizedBox>(find.byType(SizedBox)).where((b) => b.height == 520);
    expect(fixed520, isEmpty);
  });

  testWidgets('renders zh-CN narrow phone (360x800, 1.25x scale) with multi-IPv6 dropdown and unclipped tabs', (tester) async {
    LocaleSettings.setLocaleSync(AppLocale.zhCn);
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    int? selectedIp;
    await tester.pumpWidget(
      _buildTestApp(
        state: _sampleWorkspaceState(),
        localIps: const [
          '192.168.1.108',
          '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
          '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
          '2408:8220:151:d7f0:49fd:2fe5:59f6:705',
        ],
        onSelectIp: (idx) => selectedIp = idx,
        textScale: 1.25,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('workspace-ip-selector')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('workspace-ip-selector')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('workspace-ip-selector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('debe:6c55').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(selectedIp, 1);

    final tabReceived = find.text('已接收文件 (1)');
    await tester.ensureVisible(tabReceived);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['分享到手机 (1)', '已接收文件 (1)', '剪贴板互传 (1)']) {
      final finder = find.text(label);
      expect(finder, findsOneWidget);
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(360));
    }

    await tester.tap(tabReceived);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('backup.zip'), findsOneWidget);

    await tester.tap(find.text('剪贴板互传 (1)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('OTP: 889911'), findsOneWidget);
  });

  testWidgets('renders expiry countdown chip and HTTPS warning banner when enabled', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        state: _sampleWorkspaceState(),
        serverHttpsWarning: true,
      ),
    );
    await tester.pump();

    expect(find.textContaining('Expires in'), findsOneWidget);
    expect(find.text(t.webReceivePage.httpsWarning), findsOneWidget);
  });

  testWidgets('binds live progressProvider to LinearProgressIndicator and skips PrettyQrView rebuilds on chunk updates', (tester) async {
    tester.view.physicalSize = const Size(1100, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final progress = ProgressNotifier();
    addTearDown(progress.dispose);

    final baseState = WebWorkspaceState(
      shareToken: 'ws-token-live',
      shortCode: '654321',
      destinationDirectory: '/tmp/downloads',
      receivedFiles: {
        'rf_sending': WebWorkspaceReceivedItem(
          id: 'rf_sending',
          fileName: 'large_upload.bin',
          size: 16 * 1024 * 1024,
          fileType: FileType.other,
          status: FileStatus.sending,
          savedBytes: 0,
          senderLabel: 'Desktop Chrome',
          senderIp: '192.168.1.45',
          timestamp: DateTime(2026, 12, 14, 15, 0),
        ),
      },
      totalBytesUp: 0,
    );

    Widget wrapWithScope(WebWorkspaceState wsState) {
      return RefenaScope(
        overrides: [
          progressProvider.overrideWithNotifier((_) => progress),
        ],
        child: _buildTestApp(state: wsState),
      );
    }

    await tester.pumpWidget(wrapWithScope(baseState));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining(t.webWorkspacePage.tabReceived));
    await tester.pumpAndSettle();

    var qrRebuilds = 0;
    final previousCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is PrettyQrView) {
        qrRebuilds++;
      }
      previousCallback?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previousCallback);

    progress.setProgress(
      sessionId: 'web_workspace',
      fileId: 'rf_sending',
      progress: 0.625,
      fileSize: 16 * 1024 * 1024,
    );
    await tester.pump();

    final indicator = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(indicator.value, closeTo(0.625, 0.001));
    expect(find.text('10.0 MB / 16.0 MB'), findsOneWidget);

    // Simulate 8 MB chunk updating totalBytesUp on WebWorkspaceState while shareToken/URL stays constant.
    await tester.pumpWidget(wrapWithScope(baseState.copyWith(totalBytesUp: 8 * 1024 * 1024)));
    await tester.pump();

    expect(find.textContaining('8.0 MB'), findsOneWidget);
    expect(qrRebuilds, 0);
  });

  testWidgets('renders expiry presets, permission presets, and connected client kick action', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Duration? selectedExpiry;
    var expiryChanged = false;
    WebWorkspacePermission? selectedPermission;
    String? kickedId;

    await tester.pumpWidget(
      _buildTestApp(
        state: _sampleWorkspaceState(),
        onChangeExpiry: (d) {
          expiryChanged = true;
          selectedExpiry = d;
        },
        onChangePermission: (p) => selectedPermission = p,
        onKickClient: (id) async {
          kickedId = id;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const ValueKey('workspace-expiry-30m')));
    await tester.tap(find.byKey(const ValueKey('workspace-expiry-30m')));
    await tester.pumpAndSettle();
    expect(expiryChanged, isTrue);
    expect(selectedExpiry, const Duration(minutes: 30));

    await tester.ensureVisible(find.byKey(const ValueKey('workspace-expiry-manual')));
    await tester.tap(find.byKey(const ValueKey('workspace-expiry-manual')));
    await tester.pumpAndSettle();
    expect(selectedExpiry, isNull);

    await tester.ensureVisible(find.byKey(const ValueKey('workspace-perm-readOnly')));
    await tester.tap(find.byKey(const ValueKey('workspace-perm-readOnly')));
    await tester.pumpAndSettle();
    expect(selectedPermission, WebWorkspacePermission.readOnly);

    await tester.ensureVisible(find.byKey(const ValueKey('workspace-perm-uploadOnly')));
    await tester.tap(find.byKey(const ValueKey('workspace-perm-uploadOnly')));
    await tester.pumpAndSettle();
    expect(selectedPermission, WebWorkspacePermission.uploadOnly);

    expect(find.text('Safari (iOS)'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('workspace-kick-cli1')));
    await tester.tap(find.byKey(const ValueKey('workspace-kick-cli1')));
    await tester.pumpAndSettle();
    expect(kickedId, 'cli1');
  });
}
