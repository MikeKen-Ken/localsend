import 'dart:typed_data';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/features/avatar/avatar_crop_page.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/send/sending_file.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/pages/qr_scan_page.dart';
import 'package:localsend_app/pages/send_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/util/ui/animations_status.dart';
import 'package:localsend_app/widget/active_transfer_mini_bar.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/local_send_logo.dart';
import 'package:localsend_app/widget/rotating_widget.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _FakeSimpleServer implements SimpleServer {
  @override
  Future<void> close() async {}
}

class _MutableServerService extends Notifier<ServerState?> implements ServerService {
  final ServerState? _initial;
  _MutableServerService(this._initial);

  @override
  ServerState? init() => _initial;

  void setServer(ServerState? next) {
    state = next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MutableSendNotifier extends SendNotifier {
  final Map<String, SendSessionState> _initial;
  _MutableSendNotifier(this._initial);

  @override
  Map<String, SendSessionState> init() => _initial;

  void setSessions(Map<String, SendSessionState> next) {
    state = next;
  }

  @override
  void setBackground(String sessionId, bool background) {
    final s = state[sessionId];
    if (s != null) {
      state = {...state, sessionId: s.copyWith(background: background)};
    }
  }

  @override
  void closeSession(String sessionId) {
    state = {...state}..remove(sessionId);
  }
}

class _StubFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  @override
  List<FavoriteDevice> init() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  @override
  SettingsState init() => SettingsState(
        showToken: 'tok',
        alias: 'PulseHost',
        theme: ThemeMode.dark,
        colorMode: ColorMode.localsend,
        locale: null,
        port: defaultPort,
        networkWhitelist: null,
        networkBlacklist: null,
        networkExcludeVpnInterfaces: true,
        multicastGroup: defaultMulticastGroup,
        destination: null,
        saveToGallery: false,
        saveToHistory: true,
        quickSave: false,
        quickSaveFromFavorites: false,
        receivePin: null,
        minimizeToTray: false,
        https: false,
        sendMode: SendMode.single,
        saveWindowPlacement: false,
        enableAnimations: true,
        deviceType: DeviceType.desktop,
        deviceModel: 'Windows',
        avatarUrl: null,
        shareViaLinkAutoAccept: false,
        discoveryTimeout: 500,
        advancedSettings: false,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['192.168.1.105'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAvatarLocalBytesService extends Notifier<Uint8List?> implements AvatarLocalBytesService {
  @override
  Uint8List? init() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubWindowsFirewallService extends Notifier<WindowsFirewallState> implements WindowsFirewallService {
  @override
  WindowsFirewallState init() => const WindowsFirewallState(
        status: WindowsFirewallStatus.allowed,
        isBusy: false,
        executablePath: null,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Device _device(String id, String alias) {
  return Device(
    signalingId: null,
    ip: '192.168.1.10',
    version: '2.1',
    port: defaultPort,
    https: false,
    fingerprint: 'fp-$id',
    alias: alias,
    deviceModel: alias,
    deviceType: DeviceType.mobile,
    download: false,
    avatarUrl: null,
    discoveryMethods: const {},
  );
}

SendSessionState _sendSession({
  required String sessionId,
  required SessionStatus status,
  bool background = false,
}) {
  final fileStatus = switch (status) {
    SessionStatus.finished => FileStatus.finished,
    SessionStatus.sending => FileStatus.sending,
    _ => FileStatus.queue,
  };
  return SendSessionState(
    sessionId: sessionId,
    remoteSessionId: 'remote-$sessionId',
    background: background,
    status: status,
    target: _device(sessionId, 'Pixel 9 Pro'),
    files: {
      'f1': SendingFile(
        file: const FileDto(
          id: 'f1',
          fileName: 'clip.mp4',
          size: 4 * 1024 * 1024,
          fileType: FileType.video,
          hash: null,
          preview: null,
          metadata: null,
        ),
        status: fileStatus,
        token: 'tok',
        thumbnail: null,
        asset: null,
        path: null,
        bytes: null,
        errorMessage: null,
      ),
    },
    startTime: DateTime.now().millisecondsSinceEpoch - 1000,
    endTime: status == SessionStatus.finished ? DateTime.now().millisecondsSinceEpoch : null,
    sendingTasks: const [],
    errorMessage: null,
  );
}

Uint8List _createTestPng({int width = 120, int height = 120}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(37, 99, 235));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocale(AppLocale.en);
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('RotatingWidget uses RotationTransition and pauses when animationProvider is false', (tester) async {
    final animEnabled = StateProvider<bool>((ref) => true);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          animationProvider.overrideWithBuilder((ref) => ref.watch(animEnabled)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: RotatingWidget(
              duration: Duration(milliseconds: 1000),
              spinning: true,
              reverse: true,
              child: Icon(Icons.sync),
            ),
          ),
        ),
      ),
    );

    final transitionFinder = find.descendant(
      of: find.byType(RotatingWidget),
      matching: find.byType(RotationTransition),
    );
    expect(transitionFinder, findsOneWidget);
    final initialTurns = tester.widget<RotationTransition>(transitionFinder).turns.value;
    expect(initialTurns, 0.0);

    await tester.pump(const Duration(milliseconds: 250));
    final rotatedTurns = tester.widget<RotationTransition>(transitionFinder).turns.value;
    expect(rotatedTurns, lessThan(0.0)); // reverse: true rotates negatively

    // Disable animations via animationProvider -> should stop advancing and allow pumpAndSettle.
    final scopeContext = tester.element(transitionFinder);
    scopeContext.ref.notifier(animEnabled).setState((_) => false);
    await tester.pump();
    final pausedTurns = tester.widget<RotationTransition>(transitionFinder).turns.value;
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<RotationTransition>(transitionFinder).turns.value, pausedTurns);
    // Toggle animations off via MediaQuery.disableAnimations -> stops rotation too.
    scopeContext.ref.notifier(animEnabled).setState((_) => true);
    await tester.pump();
    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          animationProvider.overrideWithBuilder((ref) => ref.watch(animEnabled)),
        ],
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: RotatingWidget(
                duration: Duration(milliseconds: 500),
                spinning: true,
                reverse: false,
                child: Icon(Icons.sync),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final disabledTurns = tester.widget<RotationTransition>(transitionFinder).turns.value;
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<RotationTransition>(transitionFinder).turns.value, disabledTurns);
    await tester.pumpAndSettle();
  });

  testWidgets('tryWatchAnimationEnabled respects MediaQuery.disableAnimations and fallback without RefenaScope', (tester) async {
    late bool fallbackFalseResult;
    late bool fallbackTrueResult;
    late bool disabledResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Builder(
              builder: (context) {
                fallbackFalseResult = tryWatchAnimationEnabled(context, fallback: false);
                fallbackTrueResult = tryWatchAnimationEnabled(context, fallback: true);
                return const SizedBox.shrink();
              },
            ),
            MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Builder(
                builder: (context) {
                  disabledResult = tryWatchAnimationEnabled(context, fallback: true);
                  return const SizedBox.shrink();
                },
              ),
            ),
          ],
        ),
      ),
    );

    expect(fallbackFalseResult, isFalse);
    expect(fallbackTrueResult, isTrue);
    expect(disabledResult, isFalse);
  });

  testWidgets('ReceiveTab _OnlinePulseRing renders 3 staggered ripples and 300ms online/offline transition', (tester) async {
    final serverState = ServerState(
      httpServer: _FakeSimpleServer(),
      alias: 'PulseHost',
      port: defaultPort,
      https: false,
      session: null,
      webSendState: null,
      pinAttempts: const {},
    );
    final serverNotifier = _MutableServerService(serverState);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => serverNotifier),
          settingsProvider.overrideWithNotifier((_) => _StubSettingsService()),
          localIpProvider.overrideWithNotifier((_) => _StubLocalIpService()),
          deviceFullInfoProvider.overrideWithBuilder((_) => _device('me', 'PulseHost')),
          avatarLocalProvider.overrideWithNotifier((_) => _StubAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _StubAvatarLocalBytesService()),
          windowsFirewallProvider.overrideWithNotifier((_) => _StubWindowsFirewallService()),
          tvProvider.overrideWithBuilder((_) => false),
          animationProvider.overrideWithBuilder((_) => true),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const Scaffold(body: ReceiveTab()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final animatedOpacityFinder = find.descendant(
      of: find.byType(ReceiveTab),
      matching: find.byType(AnimatedOpacity),
    );
    expect(animatedOpacityFinder, findsOneWidget);
    final onlineOpacity = tester.widget<AnimatedOpacity>(animatedOpacityFinder);
    expect(onlineOpacity.opacity, 1.0);
    expect(onlineOpacity.duration, const Duration(milliseconds: 300));

    // Verify radial feathered glow + 3 staggered ripple border rings inside AnimatedOpacity.
    final ringDecorations = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: animatedOpacityFinder,
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(ringDecorations.where((d) => d.gradient is RadialGradient), hasLength(1));
    expect(ringDecorations.where((d) => d.shape == BoxShape.circle && d.border != null), hasLength(3));

    // Toggle server offline -> transitions smoothly to opacity 0.0 over 300ms.
    serverNotifier.setServer(null);
    await tester.pump();
    final offlineOpacity = tester.widget<AnimatedOpacity>(animatedOpacityFinder);
    expect(offlineOpacity.opacity, 0.0);
    await tester.pumpAndSettle();
  });

  testWidgets('CustomProgressBar removes TweenAnimationBuilder and supports brandGradient + shimmer', (tester) async {
    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          animationProvider.overrideWithBuilder((_) => true),
        ],
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.dark, null),
          home: const Scaffold(
            body: CustomProgressBar(
              progress: 0.6,
              useBrandGradient: true,
              showShimmer: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);

    final decoratedBoxes = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(CustomProgressBar),
        matching: find.byType(DecoratedBox),
      ),
    );
    final hasBrandGradient = decoratedBoxes.any((box) {
      final decoration = box.decoration;
      return decoration is BoxDecoration &&
          decoration.gradient is LinearGradient &&
          (decoration.gradient as LinearGradient).colors.length == 3;
    });
    expect(hasBrandGradient, isTrue);

    // Advance shimmer frame without errors.
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ActiveTransferMiniBar animates slide/fade and renders _BreathingStatusDot when enabled', (tester) async {
    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _MutableSendNotifier({});

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _MutableServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
          animationProvider.overrideWithBuilder((_) => true),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ActiveTransferMiniBar(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('mini-bar-empty')), findsOneWidget);
    expect(find.byType(AnimatedSwitcher), findsOneWidget);

    sendNotifier.setSessions({
      's1': _sendSession(sessionId: 's1', status: SessionStatus.sending, background: true),
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byKey(const ValueKey('mini-bar-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-panel-status-dot')), findsOneWidget);
    expect(find.byType(SlideTransition), findsWidgets);
    expect(find.byType(FadeTransition), findsWidgets);

    final miniBar = tester.widget<CustomProgressBar>(find.byType(CustomProgressBar));
    expect(miniBar.useBrandGradient, isTrue);
    expect(miniBar.showShimmer, isTrue);
  });

  testWidgets('SendPage renders _ChevronPulseStream while waiting and static chevron when animations disabled', (tester) async {
    final animEnabled = StateProvider<bool>((ref) => true);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _MutableServerService(null)),
          sendProvider.overrideWithNotifier(
            (_) => _MutableSendNotifier({
              's-wait': _sendSession(sessionId: 's-wait', status: SessionStatus.waiting),
            }),
          ),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
          deviceFullInfoProvider.overrideWithBuilder((_) => _device('me', 'HostPC')),
          avatarLocalProvider.overrideWithNotifier((_) => _StubAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _StubAvatarLocalBytesService()),
          animationProvider.overrideWithBuilder((ref) => ref.watch(animEnabled)),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const SendPage(
              showAppBar: false,
              closeSessionOnClose: false,
              sessionId: 's-wait',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const ValueKey('send-chevron-pulse-stream')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('send-chevron-pulse-stream')),
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsNWidgets(3),
    );

    final scopeContext = tester.element(find.byType(SendPage));
    scopeContext.ref.notifier(animEnabled).setState((_) => false);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('send-chevron-pulse-stream')), findsNothing);
    expect(find.byKey(const ValueKey('send-chevron-static')), findsOneWidget);
  });

  testWidgets('ProgressPage applies brandGradient + shimmer and shows completion checkmark pulse on finish', (tester) async {
    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _MutableSendNotifier({
      's-prog': _sendSession(sessionId: 's-prog', status: SessionStatus.sending),
    });

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _MutableServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
          animationProvider.overrideWithBuilder((_) => true),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const ProgressPage(
              showAppBar: false,
              closeSessionOnClose: false,
              sessionId: 's-prog',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('progress-completion-checkmark')), findsNothing);
    final bars = tester.widgetList<CustomProgressBar>(find.byType(CustomProgressBar)).toList();
    expect(bars, isNotEmpty);
    expect(bars.every((b) => b.useBrandGradient && b.showShimmer), isTrue);

    sendNotifier.setSessions({
      's-prog': _sendSession(sessionId: 's-prog', status: SessionStatus.finished),
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byKey(const ValueKey('progress-completion-checkmark')), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('AvatarCropPage uses circular overlay cutout and renders live 32px & 64px circular previews', (tester) async {
    final pngBytes = _createTestPng();

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.dark, null),
          home: AvatarCropPage(imageBytes: pngBytes),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('avatar-crop-overlay')), findsOneWidget);
    final preview32Finder = find.byKey(const ValueKey('avatar-crop-preview-32'));
    final preview64Finder = find.byKey(const ValueKey('avatar-crop-preview-64'));
    expect(preview32Finder, findsOneWidget);
    expect(preview64Finder, findsOneWidget);
    expect(tester.getSize(preview32Finder), const Size(32, 32));
    expect(tester.getSize(preview64Finder), const Size(64, 64));
    expect(find.descendant(of: preview32Finder, matching: find.byType(ClipOval)), findsOneWidget);
    expect(find.descendant(of: preview64Finder, matching: find.byType(ClipOval)), findsOneWidget);
  });

  testWidgets('QrScannerOverlay renders scanner cutout overlay and respects animationProvider', (tester) async {
    final animEnabled = StateProvider<bool>((ref) => true);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          animationProvider.overrideWithBuilder((ref) => ref.watch(animEnabled)),
        ],
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.dark, null),
          home: const Scaffold(
            body: SizedBox(
              width: 400,
              height: 500,
              child: QrScannerOverlay(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('qr-scanner-overlay')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final scopeContext = tester.element(find.byType(QrScannerOverlay));
    scopeContext.ref.notifier(animEnabled).setState((_) => false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomePage DragDropOverlay renders BackdropFilter blur and dashed gradient border', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.dark, null),
          home: const Scaffold(
            body: SizedBox.expand(
              child: DragDropOverlay(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('home-drag-drop-overlay')), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byKey(const ValueKey('home-drag-drop-border')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LocalSendLogo selects size-tiered logo-128 for <=128 and logo-512 for >128', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            LocalSendLogo(key: ValueKey('logo-small'), withText: false, size: 32),
            LocalSendLogo(key: ValueKey('logo-medium'), withText: false, size: 128),
            LocalSendLogo(key: ValueKey('logo-large'), withText: false, size: 200),
          ],
        ),
      ),
    );

    String resolveAssetName(Key logoKey) {
      final image = tester.widget<Image>(
        find.descendant(of: find.byKey(logoKey), matching: find.byType(Image)),
      );
      final provider = image.image;
      if (provider is ResizeImage) {
        return (provider.imageProvider as AssetImage).assetName;
      }
      return (provider as AssetImage).assetName;
    }

    expect(resolveAssetName(const ValueKey('logo-small')), 'assets/img/logo-128.png');
    expect(resolveAssetName(const ValueKey('logo-medium')), 'assets/img/logo-128.png');
    expect(resolveAssetName(const ValueKey('logo-large')), 'assets/img/logo-512.png');
  });
}
