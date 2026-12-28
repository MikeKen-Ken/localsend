import 'dart:async';
import 'dart:io';

import 'package:common/constants.dart';
import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/multicast_dto.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:common/model/stored_security_context.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/pages/apk_picker_page.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/receive_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
import 'package:localsend_app/pages/tabs/settings_tab_controller.dart';
import 'package:localsend_app/pages/troubleshoot_page.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/apk_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/param/apk_provider_param.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/selection/selected_receiving_files_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/provider/version_provider.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:localsend_app/util/send_ignore.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/util/ui/dynamic_colors.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/dialogs/message_input_dialog.dart';
import 'package:localsend_app/widget/dialogs/no_files_dialog.dart';
import 'package:localsend_app/widget/dialogs/short_code_connect_dialog.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
import 'package:localsend_app/widget/watcher/shortcut_watcher.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

import '../mocks.mocks.dart';

class _FakeSimpleServer implements SimpleServer {
  @override
  Future<void> close() async {}
}

class _FakeSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _initial;

  _FakeSettingsService([SettingsState? initial]) : _initial = initial ?? _defaultSettings();

  static SettingsState _defaultSettings({
    String alias = 'HostPC',
    SendMode sendMode = SendMode.single,
    bool advancedSettings = false,
  }) {
    return SettingsState(
      showToken: 'tok',
      alias: alias,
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
      sendMode: sendMode,
      saveWindowPlacement: false,
      enableAnimations: false,
      deviceType: DeviceType.desktop,
      deviceModel: 'Windows',
      avatarUrl: null,
      shareViaLinkAutoAccept: false,
      discoveryTimeout: 500,
      advancedSettings: advancedSettings,
    );
  }

  @override
  SettingsState init() => _initial;

  @override
  Future<void> setAlias(String alias) async {
    state = state.copyWith(alias: alias);
  }

  @override
  Future<void> setSendMode(SendMode mode) async {
    state = state.copyWith(sendMode: mode);
  }

  @override
  Future<void> setConflictStrategy(FileConflictStrategy strategy) async {
    state = state.copyWith(conflictStrategy: strategy);
  }

  @override
  Future<void> setSendIgnorePatterns(List<String> patterns) async {
    state = state.copyWith(
      sendIgnorePatterns: List<String>.unmodifiable(
        patterns.map((e) => e.trim()).where((e) => e.isNotEmpty),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowAsyncSettingsService extends _FakeSettingsService {
  final Map<String, Completer<void>> pendingGates = {};

  @override
  Future<void> setAlias(String alias) async {
    final gate = pendingGates.remove(alias);
    if (gate != null) {
      await gate.future;
    }
    state = state.copyWith(alias: alias);
  }
}

class _FakeServerService extends Notifier<ServerState?> implements ServerService {
  final ServerState? _initial;
  int restartCalls = 0;
  String? lastRestartedAlias;
  bool clearWorkspaceCalled = false;

  _FakeServerService([this._initial]);

  @override
  ServerState? init() => _initial;

  @override
  Future<ServerState?> startServerFromSettings() async => state;

  @override
  Future<ServerState?> restartServer({
    required String alias,
    required int port,
    required bool https,
  }) async {
    restartCalls++;
    lastRestartedAlias = alias;
    if (state != null) {
      state = state!.copyWith(alias: alias, port: port, https: https);
    }
    return state;
  }

  @override
  Future<void> clearWebWorkspace() async {
    clearWorkspaceCalled = true;
    state = state?.copyWith(webWorkspaceState: null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeIsolateController extends ReduxNotifier<ParentIsolateState> implements IsolateController {
  int multicastRestartCount = 0;

  @override
  ParentIsolateState init() => ParentIsolateState.initial(
        SyncState(
          init: () async {},
          rootIsolateToken: RootIsolateToken.instance ?? _DummyRootIsolateToken(),
          httpClientFactory: (_, __) => throw UnimplementedError(),
          securityContext: const StoredSecurityContext(
            privateKey: '',
            publicKey: '',
            certificate: '',
            certificateHash: '',
          ),
          deviceInfo: DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
          alias: 'HostPC',
          avatarUrl: null,
          port: defaultPort,
          networkWhitelist: null,
          networkBlacklist: null,
          networkExcludeVpnInterfaces: true,
          protocol: ProtocolType.http,
          multicastGroup: defaultMulticastGroup,
          discoveryTimeout: 500,
          serverRunning: true,
          download: false,
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DummyRootIsolateToken implements RootIsolateToken {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['192.168.1.50'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeNearbyDevicesService extends ReduxNotifier<NearbyDevicesState> implements NearbyDevicesService {
  final Map<String, Device> _devices;
  int smartScanCalls = 0;

  _FakeNearbyDevicesService([this._devices = const {}]);

  @override
  NearbyDevicesState init() => NearbyDevicesState(
        runningFavoriteScan: false,
        runningIps: const {},
        devices: _devices,
        signalingDevices: const {},
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  final List<FavoriteDevice> _items;
  _FakeFavoritesService([this._items = const []]);

  @override
  List<FavoriteDevice> init() => _items;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSendNotifier extends Notifier<Map<String, SendSessionState>> implements SendNotifier {
  final List<({Device target, List<CrossFile> files, bool background})> startedSessions = [];

  @override
  Map<String, SendSessionState> init() => {};

  @override
  Future<void> startSession({
    required Device target,
    required List<CrossFile> files,
    required bool background,
  }) async {
    startedSessions.add((target: target, files: files, background: background));
  }

  @override
  void clearAllSessions() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAvatarLocalService extends Notifier<int> implements AvatarLocalService {
  @override
  int init() => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAvatarLocalBytesService extends Notifier<Uint8List?> implements AvatarLocalBytesService {
  @override
  Uint8List? init() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerState _makeServerState({
  String alias = 'HostPC',
  WebWorkspaceState? workspace,
  ReceiveSessionState? receiveSession,
}) {
  return ServerState(
    httpServer: _FakeSimpleServer(),
    alias: alias,
    port: defaultPort,
    https: false,
    session: receiveSession,
    webSendState: null,
    webReceiveState: null,
    webWorkspaceState: workspace,
    dualProtocolEnabled: false,
    pinAttempts: const {},
  );
}

Device _makeDevice({
  String ip = '192.168.1.99',
  String fp = 'peer-fp-1',
  String alias = 'PhonePeer',
}) {
  return Device(
    signalingId: null,
    ip: ip,
    version: protocolVersion,
    port: defaultPort,
    https: false,
    fingerprint: fp,
    alias: alias,
    deviceModel: 'Pixel',
    avatarUrl: null,
    deviceType: DeviceType.mobile,
    download: false,
    discoveryMethods: const {},
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('HomePage renders NavigationRail with VerticalDivider and persistent Workspace status bar with quick stop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final ws = WebWorkspaceState(
      shareToken: 'tok',
      shortCode: '112233',
      destinationDirectory: '/tmp',
      connectedClients: {
        'c1': WebWorkspaceClient(
          clientId: 'c1',
          ip: '192.168.1.88',
          deviceInfo: 'Safari',
          connectedAt: DateTime(2026, 12, 27),
        ),
      },
    );
    final server = _FakeServerService(_makeServerState(workspace: ws));

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          serverProvider.overrideWithNotifier((_) => server),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          nearbyDevicesProvider.overrideWithNotifier((_) => _FakeNearbyDevicesService()),
          favoritesProvider.overrideWithNotifier((_) => _FakeFavoritesService()),
          sendProvider.overrideWithNotifier((_) => _FakeSendNotifier()),
          selectedSendingFilesProvider.overrideWithNotifier((_) => SelectedSendingFilesNotifier()),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
          deviceRawInfoProvider.overrideWithValue(
            DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
          ),
          deviceFullInfoProvider.overrideWithBuilder((_) => _makeDevice(ip: '192.168.1.50', fp: 'self', alias: 'HostPC')),
          parentIsolateProvider.overrideWithNotifier((_) => _FakeIsolateController()),
          progressProvider.overrideWithNotifier((_) => ProgressNotifier()),
          animationProvider.overrideWithBuilder((_) => false),
          tvProvider.overrideWithValue(false),
          windowsFirewallProvider.overrideWithNotifier(
            (_) => WindowsFirewallService(helper: WindowsFirewallHelper(isWindows: false)),
          ),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const HomePage(initialTab: HomeTab.receive, appStart: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(VerticalDivider), findsOneWidget);

    final statusBar = find.byKey(const ValueKey('home-workspace-status-bar'));
    expect(statusBar, findsOneWidget);
    expect(find.text(t.webWorkspacePage.statusBarRunning(n: 1)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home-workspace-stop-btn')));
    await tester.pumpAndSettle();
    expect(server.clearWorkspaceCalled, isTrue);
    expect(find.byKey(const ValueKey('home-workspace-status-bar')), findsNothing);
  });

  testWidgets('ReceiveTab shows hero DeviceAvatar, online status pill, and promoted Web Workspace hierarchy', (tester) async {
    final server = _FakeServerService(_makeServerState());

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          serverProvider.overrideWithNotifier((_) => server),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
          deviceRawInfoProvider.overrideWithValue(
            DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
          ),
          deviceFullInfoProvider.overrideWithBuilder((_) => _makeDevice(ip: '192.168.1.50', fp: 'self', alias: 'HostPC')),
          parentIsolateProvider.overrideWithNotifier((_) => _FakeIsolateController()),
          progressProvider.overrideWithNotifier((_) => ProgressNotifier()),
          animationProvider.overrideWithBuilder((_) => false),
          tvProvider.overrideWithValue(false),
          windowsFirewallProvider.overrideWithNotifier(
            (_) => WindowsFirewallService(helper: WindowsFirewallHelper(isWindows: false)),
          ),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const Scaffold(body: ReceiveTab()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final heroAvatar = tester.widget<DeviceAvatar>(find.byType(DeviceAvatar));
    expect(heroAvatar.isHero, isTrue);
    expect(find.byKey(const ValueKey('receive-tab-online-pill')), findsOneWidget);
    expect(find.textContaining(t.general.online), findsOneWidget);
    expect(find.byKey(const ValueKey('receive-tab-web-workspace-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('receive-tab-receive-via-link-btn')), findsOneWidget);
    expect(find.text(t.receiveTab.secondaryReceiveViaLink), findsOneWidget);
  });

  testWidgets('SendTab hides SendMode.link and triggers 5s empty diagnostics', (tester) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final sendNotifier = _FakeSendNotifier();
    final settingsNotifier = _FakeSettingsService(_FakeSettingsService._defaultSettings(sendMode: SendMode.link));

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => settingsNotifier),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          nearbyDevicesProvider.overrideWithNotifier((_) => _FakeNearbyDevicesService()),
          favoritesProvider.overrideWithNotifier((_) => _FakeFavoritesService()),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          selectedSendingFilesProvider.overrideWithNotifier((_) => SelectedSendingFilesNotifier()),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
          deviceFullInfoProvider.overrideWithBuilder((_) => _makeDevice(ip: '192.168.1.50', fp: 'self', alias: 'HostPC')),
          animationProvider.overrideWithBuilder((_) => false),
          tvProvider.overrideWithValue(false),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const Scaffold(body: SendTab()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text(t.sendTab.scanningHint), findsOneWidget);
    expect(find.byKey(const ValueKey('send-empty-diagnostics')), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pump();

    expect(find.byKey(const ValueKey('send-empty-diagnostics')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-hint-firewall')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-hint-vpn')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-hint-short-code')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty-hint-workspace')), findsOneWidget);

    // SendMode button renders legacy SendMode.link as Single and omits Share via link in menu
    await tester.tap(find.byKey(const ValueKey('send-mode-btn')));
    await tester.pumpAndSettle();
    expect(find.text(t.sendTab.sendModes.single), findsWidgets);
    expect(find.text(t.sendTab.sendModes.multiple), findsOneWidget);
    expect(find.text(t.sendTab.sendModes.link), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('SendTab exposes favorite paste-send button and starts session from clipboard', (tester) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final peer = _makeDevice();
    final sendNotifier = _FakeSendNotifier();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': 'hello favorite'};
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          nearbyDevicesProvider.overrideWithNotifier((_) => _FakeNearbyDevicesService({peer.ip!: peer})),
          favoritesProvider.overrideWithNotifier(
            (_) => _FakeFavoritesService([
              FavoriteDevice(id: 'fav1', fingerprint: peer.fingerprint, ip: peer.ip!, port: peer.port, alias: 'FavPhone'),
            ]),
          ),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          selectedSendingFilesProvider.overrideWithNotifier((_) => SelectedSendingFilesNotifier()),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
          deviceFullInfoProvider.overrideWithBuilder((_) => _makeDevice(ip: '192.168.1.50', fp: 'self', alias: 'HostPC')),
          animationProvider.overrideWithBuilder((_) => false),
          tvProvider.overrideWithValue(false),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const Scaffold(body: SendTab()),
          ),
        ),
      ),
    );
    await tester.pump();

    final pasteSendBtn = find.byKey(ValueKey('device-paste-send-${peer.fingerprint}'));
    expect(pasteSendBtn, findsOneWidget);
    await tester.tap(pasteSendBtn);
    await tester.pumpAndSettle();

    expect(sendNotifier.startedSessions.length, 1);
    expect(sendNotifier.startedSessions.first.target.fingerprint, peer.fingerprint);
    expect(sendNotifier.startedSessions.first.files.single.fileType, FileType.text);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('NoFilesDialog displays Send to {alias} title and quick-pick option auto-starts session', (tester) async {
    final target = _makeDevice(alias: 'PixelTarget');
    final sendNotifier = _FakeSendNotifier();
    final filesNotifier = SelectedSendingFilesNotifier();

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          selectedSendingFilesProvider.overrideWithNotifier((_) => filesNotifier),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () {
                    unawaited(
                      showModalBottomSheet<void>(
                        context: context,
                        builder: (_) => NoFilesDialog(targetDevice: target),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text(t.dialogs.noFiles.sendToTitle(alias: 'PixelTarget')), findsOneWidget);
    expect(find.byKey(const ValueKey('no-files-pick-text')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('no-files-pick-text')));
    await tester.pumpAndSettle();

    // MessageInputDialog opens on hostContext; enter message and submit via Ctrl+Enter
    expect(find.byType(MessageInputDialog), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Direct quick message');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(sendNotifier.startedSessions.length, 1);
    expect(sendNotifier.startedSessions.first.target.alias, 'PixelTarget');
    expect(filesNotifier.state.length, 1);
  });

  testWidgets('ShortcutWatcher handles Ctrl+V text queue + Undo, Ctrl+1/2/3, Ctrl+K, and EditableText guard', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': 'clipboard-snippet'};
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final filesNotifier = SelectedSendingFilesNotifier();

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          selectedSendingFilesProvider.overrideWithNotifier((_) => filesNotifier),
          nearbyDevicesProvider.overrideWithNotifier((_) => _FakeNearbyDevicesService()),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
        ],
        child: TranslationProvider(
          child: ShortcutWatcher(
            child: MaterialApp(
              navigatorKey: Routerino.navigatorKey,
              theme: getTheme(ColorMode.localsend, Brightness.light, null),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref) {
                    final vm = ref.watch(homePageControllerProvider);
                    return PageView(
                      controller: vm.controller,
                      children: const [
                        Center(child: Text('Tab0')),
                        Center(child: TextField(key: ValueKey('editable-input'))),
                        Center(child: Text('Tab2')),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ref = tester.element(find.byType(Scaffold)).ref;

    // Ctrl+V queues plain text directly via AddMessageAction + SnackBar without switching tabs
    expect(ref.read(homePageControllerProvider).currentTab, HomeTab.receive);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(filesNotifier.state.length, 1);
    expect(ref.read(homePageControllerProvider).currentTab, HomeTab.receive);
    expect(find.text(t.sendTab.clipboardQueuedToast), findsOneWidget);

    // Undo removes queued text and stays on Receive tab
    await tester.tap(find.text(t.general.undo));
    await tester.pumpAndSettle();
    expect(filesNotifier.state, isEmpty);
    expect(ref.read(homePageControllerProvider).currentTab, HomeTab.receive);

    // Ctrl+2 switches to Send tab, Ctrl+3 to Settings, Ctrl+1 back to Receive
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ref.read(homePageControllerProvider).currentTab, HomeTab.send);

    // When EditableText is focused, Ctrl+1 must NOT hijack tab switching
    await tester.tap(find.byKey(const ValueKey('editable-input')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(ref.read(homePageControllerProvider).currentTab, HomeTab.send);

    // Unfocus EditableText and test Ctrl+K opens ShortCodeConnectDialog
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(ShortCodeConnectDialog), findsOneWidget);
  });

  testWidgets('ReceiveHistoryPage supports SliverList, date grouping, search, filter chips, and resend guards', (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('pd_hist_test_');
    addTearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final existingFile = File('${tempDir.path}/report.pdf')..writeAsBytesSync([1, 2, 3]);

    final mockPersistence = MockPersistenceService();
    when(mockPersistence.isSaveToHistory()).thenReturn(true);
    when(mockPersistence.getReceiveHistory()).thenReturn([
      ReceiveHistoryEntry(
        id: 'h1',
        fileName: 'report.pdf',
        fileType: FileType.pdf,
        path: existingFile.path,
        savedToGallery: false,
        isMessage: false,
        fileSize: 1024,
        senderAlias: 'AlicePhone',
        isOutgoing: false,
        timestamp: DateTime.now().toUtc(),
      ),
      ReceiveHistoryEntry(
        id: 'h3',
        fileName: 'deleted_archive.zip',
        fileType: FileType.other,
        path: '${tempDir.path}/does_not_exist.zip',
        savedToGallery: false,
        isMessage: false,
        fileSize: 5000,
        senderAlias: 'Charlie',
        isOutgoing: false,
        timestamp: DateTime.now().toUtc(),
      ),
      ReceiveHistoryEntry(
        id: 'h2',
        fileName: 'Secret OTP 4242',
        fileType: FileType.text,
        path: null,
        savedToGallery: false,
        isMessage: true,
        fileSize: 15,
        senderAlias: 'BobMac',
        isOutgoing: true,
        timestamp: DateTime.now().subtract(const Duration(days: 1)).toUtc(),
      ),
    ]);

    final sendingFiles = SelectedSendingFilesNotifier();

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          persistenceProvider.overrideWithValue(mockPersistence),
          receiveHistoryProvider.overrideWithNotifier((ref) => ReceiveHistoryService(mockPersistence)),
          selectedSendingFilesProvider.overrideWithNotifier((_) => sendingFiles),
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          nearbyDevicesProvider.overrideWithNotifier((_) => _FakeNearbyDevicesService()),
          favoritesProvider.overrideWithNotifier((_) => _FakeFavoritesService()),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const ReceiveHistoryPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SliverList), findsOneWidget);
    expect(find.text(t.receiveHistoryPage.today), findsOneWidget);
    expect(find.text(t.receiveHistoryPage.yesterday), findsOneWidget);

    // Filter Sent -> only h2
    await tester.tap(find.byKey(const ValueKey('history-filter-sent')));
    await tester.pumpAndSettle();
    expect(find.text('Secret OTP 4242'), findsOneWidget);
    expect(find.text('report.pdf'), findsNothing);

    // Filter All + Search
    await tester.tap(find.byKey(const ValueKey('history-filter-all')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('history-search-field')), 'deleted');
    await tester.pumpAndSettle();
    expect(find.text('deleted_archive.zip'), findsOneWidget);
    expect(find.text('report.pdf'), findsNothing);

    // Resend missing local file shows graceful error SnackBar
    await tester.tap(find.byKey(const ValueKey('history-resend-h3')));
    await tester.pumpAndSettle();
    expect(sendingFiles.state, isEmpty);
    expect(find.text(t.dialogs.cannotOpenFile.content(file: 'deleted_archive.zip')), findsOneWidget);

    // Clear search and resend existing file -> queues into selectedSendingFilesProvider
    await tester.enterText(find.byKey(const ValueKey('history-search-field')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('history-resend-h1')));
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(sendingFiles.state.length, 1);
    expect(sendingFiles.state.first.name, 'report.pdf');
  });

  testWidgets('ReceivePage shows total size, first 3 file previews with +N more, and save path', (tester) async {
    final files = [
      const FileDto(id: '1', fileName: 'a.pdf', size: 1024, fileType: FileType.pdf, hash: null, preview: null, metadata: null),
      const FileDto(id: '2', fileName: 'b.png', size: 2048, fileType: FileType.image, hash: null, preview: null, metadata: null),
      const FileDto(id: '3', fileName: 'c.mp4', size: 4096, fileType: FileType.video, hash: null, preview: null, metadata: null),
      const FileDto(id: '4', fileName: 'd.zip', size: 8192, fileType: FileType.other, hash: null, preview: null, metadata: null),
    ];

    final vmProvider = ViewProvider(
      (_) => ReceivePageVm(
        status: SessionStatus.waiting,
        sender: _makeDevice(alias: 'SenderPhone'),
        showSenderInfo: true,
        files: files,
        message: null,
        onAccept: () {},
        onDecline: () {},
        onClose: () {},
      ),
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          serverProvider.overrideWithNotifier((_) => _FakeServerService(_makeServerState())),
          favoritesProvider.overrideWithNotifier((_) => _FakeFavoritesService()),
          selectedReceivingFilesProvider.overrideWithNotifier((_) => SelectedReceivingFilesNotifier()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: ReceivePage(vmProvider),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('receive-files-preview-card')), findsOneWidget);
    expect(find.byType(SmartFileThumbnail), findsNWidgets(3));
    expect(find.text('a.pdf'), findsOneWidget);
    expect(find.text('b.png'), findsOneWidget);
    expect(find.text('c.mp4'), findsOneWidget);
    expect(find.text('d.zip'), findsNothing);
    expect(find.text(t.receivePage.moreFiles(n: 1)), findsOneWidget);
    expect(find.textContaining('Save to:'), findsOneWidget);
  });

  testWidgets('ApkPickerPage disables autofocus and uses localized search/multi-select strings', (tester) async {
    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          apkSearchParamProvider.overrideWithInitialState(
            (_) => ApkProviderParam(
              query: '',
              includeSystemApps: false,
              onlyAppsWithLaunchIntent: true,
              selectMultipleApps: false,
            ),
          ),
          apkProvider.overrideWithBuilder((_) => const AsyncValue.data([])),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const ApkPickerPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final searchField = tester.widget<TextFormField>(find.byType(TextFormField));
    expect(searchField, isNotNull);
    expect(find.text(t.apkPickerPage.searchHint), findsOneWidget);
    expect(find.text(t.apkPickerPage.selectMultiple), findsOneWidget);
    expect(find.text('Select Multiple Apps'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.context?.widget, isNot(isA<EditableText>()));
  });

  testWidgets('TroubleshootPage renders live Network Health Check card', (tester) async {
    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          windowsFirewallProvider.overrideWithNotifier(
            (_) => WindowsFirewallService(helper: WindowsFirewallHelper(isWindows: false)),
          ),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const TroubleshootPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('troubleshoot-health-check-card')), findsOneWidget);
    expect(find.text(t.troubleshootPage.healthCheck.title), findsOneWidget);
    expect(find.text(t.troubleshootPage.healthCheck.lanInterfaces(count: 1)), findsOneWidget);
    expect(find.text(t.troubleshootPage.healthCheck.portProtocol(port: defaultPort, protocol: 'HTTP')), findsOneWidget);
    expect(find.text(t.troubleshootPage.healthCheck.vpnFilterOn), findsOneWidget);
  });

  testWidgets('SettingsTab removes 150x50 Switch box, debounces alias restart, and syncs external alias changes', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final settingsService = _FakeSettingsService();
    final serverService = _FakeServerService(_makeServerState(alias: 'HostPC'));
    final isolateController = _FakeIsolateController();
    final mockPersistence = MockPersistenceService();
    when(mockPersistence.getSecurityContext()).thenReturn(
      const StoredSecurityContext(
        privateKey: '',
        publicKey: '',
        certificate: '',
        certificateHash: '',
      ),
    );
    when(mockPersistence.getAvatarUrl()).thenReturn(null);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          persistenceProvider.overrideWithValue(mockPersistence),
          settingsProvider.overrideWithNotifier((_) => settingsService),
          serverProvider.overrideWithNotifier((_) => serverService),
          parentIsolateProvider.overrideWithNotifier((_) => isolateController),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          deviceInfoProvider.overrideWithBuilder(
            (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
          ),
          dynamicColorsProvider.overrideWithValue(null),
          avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
          avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
          tvProvider.overrideWithValue(false),
          versionProvider.overrideWithFuture((_) async => '1.19.9'),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const Scaffold(body: SettingsTab()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Switch is NOT wrapped inside a 50px-tall SizedBox/Container box
    final switchFinder = find.byType(Switch).first;
    final switchParentSizedBox = find.ancestor(
      of: switchFinder,
      matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == 150 && w.height == 50),
    );
    expect(switchParentSizedBox, findsNothing);

    // Open alias dialog via TextFieldWithActions button (scroll clear of top frosted AppBar)
    final aliasButton = find.text('HostPC');
    await tester.ensureVisible(aliasButton);
    await tester.pumpAndSettle();
    if (tester.getCenter(aliasButton).dy < 80) {
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 150));
      await tester.pumpAndSettle();
    }
    await tester.tap(aliasButton);
    await tester.pumpAndSettle();

    // Random alias button applies immediately and restarts running server
    final randomAliasBtn = find.byTooltip(t.settingsTab.network.generateRandomAlias);
    await tester.tap(randomAliasBtn);
    await tester.pumpAndSettle();
    expect(serverService.restartCalls, 1);
    expect(serverService.lastRestartedAlias, settingsService.state.alias);
    expect(find.text(t.settingsTab.network.needRestart).hitTestable(), findsNothing);

    // Debounced alias typing auto-applies after 600ms
    final aliasField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(aliasField, 'TypedAliasPC');
    await tester.pump();
    expect(serverService.restartCalls, 1);
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(serverService.restartCalls, 2);
    expect(serverService.lastRestartedAlias, 'TypedAliasPC');

    // Close dialog and verify external alias change (e.g., from DeviceProfileSheet) syncs into SettingsTab
    await tester.tap(find.text(t.general.confirm));
    await tester.pumpAndSettle();
    await settingsService.setAlias('ExternalDeviceName');
    await tester.pumpAndSettle();
    expect(find.text('ExternalDeviceName'), findsOneWidget);
  });

  testWidgets('SettingsTabController does not revert fast typing while async setAlias writes are in flight', (tester) async {
    final settingsService = _SlowAsyncSettingsService();
    final serverService = _FakeServerService(_makeServerState(alias: 'HostPC'));
    final isolateController = _FakeIsolateController();

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          settingsProvider.overrideWithNotifier((_) => settingsService),
          serverProvider.overrideWithNotifier((_) => serverService),
          parentIsolateProvider.overrideWithNotifier((_) => isolateController),
          localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
          deviceInfoProvider.overrideWithBuilder(
            (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
          ),
          dynamicColorsProvider.overrideWithValue(null),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref) {
                  final vm = ref.watch(settingsTabControllerProvider);
                  return TextField(controller: vm.aliasController);
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ref = tester.element(find.byType(Scaffold)).ref;
    final controller = ref.notifier(settingsTabControllerProvider);

    final gateA = Completer<void>();
    final gateAB = Completer<void>();
    settingsService.pendingGates['A'] = gateA;
    settingsService.pendingGates['AB'] = gateAB;

    // Simulate rapid typing: 'A' then 'AB' before 'A' finishes persisting
    controller.state.aliasController.text = 'A';
    final futureA = controller.onAliasChanged('A');
    controller.state.aliasController.text = 'AB';
    final futureAB = controller.onAliasChanged('AB');

    // Complete 'A' while 'AB' is still in flight
    gateA.complete();
    await futureA;
    await tester.pump();

    // Must NOT revert aliasController back to 'A'
    expect(controller.state.aliasController.text, 'AB');

    // Complete 'AB' and let 600ms debounce fire
    gateAB.complete();
    await futureAB;
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();

    expect(controller.state.aliasController.text, 'AB');
    expect(serverService.lastRestartedAlias, 'AB');

    // External alias update (e.g., from DeviceProfileSheet) still syncs cleanly
    await settingsService.setAlias('FromProfileSheet');
    await tester.pumpAndSettle();
    expect(controller.state.aliasController.text, 'FromProfileSheet');
  });

  testWidgets('SettingsTab exposes Windows context menu without Advanced mode, conflict strategy, and ignore rules', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      tester.view.physicalSize = const Size(1100, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final settingsService = _FakeSettingsService(
        _FakeSettingsService._defaultSettings(advancedSettings: false),
      );
      final serverService = _FakeServerService(_makeServerState(alias: 'HostPC'));
      final isolateController = _FakeIsolateController();
      final mockPersistence = MockPersistenceService();
      when(mockPersistence.getSecurityContext()).thenReturn(
        const StoredSecurityContext(
          privateKey: '',
          publicKey: '',
          certificate: '',
          certificateHash: '',
        ),
      );
      when(mockPersistence.getAvatarUrl()).thenReturn(null);

      await tester.pumpWidget(
        RefenaScope(
          overrides: [
            persistenceProvider.overrideWithValue(mockPersistence),
            settingsProvider.overrideWithNotifier((_) => settingsService),
            serverProvider.overrideWithNotifier((_) => serverService),
            parentIsolateProvider.overrideWithNotifier((_) => isolateController),
            localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
            deviceInfoProvider.overrideWithBuilder(
              (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'Windows', androidSdkInt: null),
            ),
            dynamicColorsProvider.overrideWithValue(null),
            avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
            avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
            tvProvider.overrideWithValue(false),
            versionProvider.overrideWithFuture((_) async => '1.19.10'),
          ],
          child: TranslationProvider(
            child: MaterialApp(
              theme: getTheme(ColorMode.localsend, Brightness.dark, null),
              home: const Scaffold(body: SettingsTab()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> scrollClearOfAppBar(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        if (tester.getCenter(target).dy < 80) {
          await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 150));
          await tester.pumpAndSettle();
        }
      }

      // Windows context menu toggle is visible without Advanced Settings enabled
      final contextMenuToggle = find.byKey(const ValueKey('settings-windows-context-menu'));
      expect(contextMenuToggle, findsOneWidget);
      expect(find.text(t.settingsTab.general.showInContextMenu), findsOneWidget);

      // Conflict strategy selector is visible and updates settingsProvider
      final conflictDropdown = find.byKey(const ValueKey('settings-conflict-strategy-dropdown'));
      await scrollClearOfAppBar(conflictDropdown);
      expect(conflictDropdown, findsOneWidget);
      await tester.tap(find.descendant(of: conflictDropdown, matching: find.byType(DropdownButton<FileConflictStrategy>)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.settingsTab.receive.conflictOptions.skipIfSha256Match).last);
      await tester.pumpAndSettle();
      expect(settingsService.state.conflictStrategy, FileConflictStrategy.skipIfSha256Match);

      // Folder ignore rules editor + reset defaults
      final ignoreField = find.byKey(const ValueKey('settings-ignore-rules-field'));
      await scrollClearOfAppBar(ignoreField);
      expect(find.text(t.settingsTab.send.ignoreRulesTitle), findsOneWidget);
      await tester.enterText(ignoreField, '*.log, dist, .cache');
      await tester.pumpAndSettle();
      expect(settingsService.state.sendIgnorePatterns, ['*.log', 'dist', '.cache']);

      final resetBtn = find.byKey(const ValueKey('settings-ignore-rules-reset'));
      await scrollClearOfAppBar(resetBtn);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(settingsService.state.sendIgnorePatterns, kDefaultIgnorePatterns);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
