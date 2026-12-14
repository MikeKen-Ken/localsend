import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/troubleshoot_page.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _FakeSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  @override
  SettingsState init() => SettingsState(
        showToken: 'token',
        alias: 'WinPC',
        theme: ThemeMode.system,
        colorMode: ColorMode.system,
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
        enableAnimations: false,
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

class _FakeLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['192.168.1.50'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeServerService extends Notifier<ServerState?> implements ServerService {
  @override
  ServerState? init() => null;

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

WindowsFirewallHelper _createInMemoryFirewallHelper({required bool initiallyAllowed}) {
  const exePath = r'C:\Program Files\PulseDrop\pulsedrop.exe';
  var allowed = initiallyAllowed;
  return WindowsFirewallHelper(
    isWindows: true,
    executablePath: exePath,
    runQuery: () async {
      final json = allowed
          ? '{"Enabled":"True","Direction":"Inbound","Action":"Allow","Program":"C:\\\\Program Files\\\\PulseDrop\\\\pulsedrop.exe"}'
          : '[]';
      return (exitCode: 0, stdout: json, stderr: '');
    },
    runElevated: (script) async {
      if (script.contains('New-NetFirewallRule')) {
        allowed = true;
      } else if (script.contains('Remove-NetFirewallRule')) {
        allowed = false;
      }
      return true;
    },
  );
}

Widget _wrapApp(Widget child, {required WindowsFirewallHelper firewallHelper}) {
  const testDevice = Device(
    signalingId: null,
    ip: '192.168.1.50',
    version: protocolVersion,
    port: defaultPort,
    https: false,
    fingerprint: 'fp',
    alias: 'WinPC',
    deviceModel: 'Windows',
    deviceType: DeviceType.desktop,
    avatarUrl: null,
    download: false,
    discoveryMethods: {},
  );

  return RefenaScope(
    overrides: [
      settingsProvider.overrideWithNotifier((_) => _FakeSettingsService()),
      localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService()),
      serverProvider.overrideWithNotifier((_) => _FakeServerService()),
      avatarLocalProvider.overrideWithNotifier((_) => _FakeAvatarLocalService()),
      avatarLocalBytesProvider.overrideWithNotifier((_) => _FakeAvatarLocalBytesService()),
      deviceFullInfoProvider.overrideWithBuilder((_) => testDevice),
      animationProvider.overrideWithBuilder((_) => false),
      tvProvider.overrideWithValue(false),
      windowsFirewallProvider.overrideWithNotifier(
        (_) => WindowsFirewallService(helper: firewallHelper),
      ),
    ],
    child: TranslationProvider(
      child: MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.light, null),
        home: child,
      ),
    ),
  );
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets(
    'TroubleshootPage allows app and exposes reversible remove rule button',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
    final helper = _createInMemoryFirewallHelper(initiallyAllowed: false);
    await tester.pumpWidget(_wrapApp(const TroubleshootPage(), firewallHelper: helper));
    await tester.pumpAndSettle();

    expect(find.text(t.troubleshootPage.firewall.statusNotConfigured), findsOneWidget);
    expect(find.byKey(const ValueKey('troubleshoot-remove-firewall-btn')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('troubleshoot-allow-firewall-btn')));
    await tester.pumpAndSettle();

    expect(find.text(t.troubleshootPage.firewall.statusAllowed), findsOneWidget);
    expect(find.byKey(const ValueKey('troubleshoot-remove-firewall-btn')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('troubleshoot-remove-firewall-btn')));
    await tester.pumpAndSettle();

    expect(find.text(t.troubleshootPage.firewall.statusNotConfigured), findsOneWidget);
    expect(find.byKey(const ValueKey('troubleshoot-remove-firewall-btn')), findsNothing);
    },
  );

  testWidgets(
    'ReceiveTab shows read-only firewall badge on Windows and supports allow/remove dialog',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
    final helper = _createInMemoryFirewallHelper(initiallyAllowed: false);
    await tester.pumpWidget(_wrapApp(const Scaffold(body: ReceiveTab()), firewallHelper: helper));
    await tester.pumpAndSettle();

    final badgeFinder = find.byKey(const ValueKey('windows-firewall-badge'));
    expect(badgeFinder, findsOneWidget);
    expect(find.text(t.troubleshootPage.firewall.badgeNotConfigured), findsOneWidget);

    await tester.tap(badgeFinder);
    await tester.pumpAndSettle();

    expect(find.text(t.troubleshootPage.firewall.dialogTitle), findsOneWidget);
    expect(find.text(r'C:\Program Files\PulseDrop\pulsedrop.exe'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dialog-allow-firewall-btn')));
    await tester.pumpAndSettle();

    expect(find.text(t.troubleshootPage.firewall.statusAllowed), findsOneWidget);
    expect(find.byKey(const ValueKey('dialog-remove-firewall-btn')), findsOneWidget);
    expect(find.text(t.troubleshootPage.firewall.badgeAllowed), findsOneWidget);
    },
  );

  testWidgets(
    'ReceiveTab keeps firewall badge and corner buttons overflow-free at narrow width (340x700)',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (tester) async {
      tester.view.physicalSize = const Size(340, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final helper = _createInMemoryFirewallHelper(initiallyAllowed: false);
      await tester.pumpWidget(_wrapApp(const Scaffold(body: ReceiveTab()), firewallHelper: helper));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('windows-firewall-badge')), findsOneWidget);
      expect(find.byKey(const ValueKey('info-btn')), findsOneWidget);
    },
  );
}
