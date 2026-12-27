import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/short_code_client.dart';
import 'package:localsend_app/widget/dialogs/short_code_connect_dialog.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _FakeShortCodeClient extends ShortCodeClient {
  ShortCodeResolveResult nextResult = const ShortCodeResolveResult(status: ShortCodeResolveStatus.notFound);
  String? lastSubmittedCode;
  String? lastManualTarget;

  @override
  Future<ShortCodeResolveResult> resolveAcrossDevices({
    required List<Device> devices,
    required String code,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    lastSubmittedCode = code;
    lastManualTarget = null;
    return nextResult;
  }

  @override
  Future<ShortCodeResolveResult> resolveManualTarget({
    required String targetInput,
    required List<String> localIps,
    required int defaultServerPort,
    required bool defaultHttps,
    required String code,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    lastSubmittedCode = code;
    lastManualTarget = targetInput;
    return nextResult;
  }
}

class _TestNearbyDevicesService extends ReduxNotifier<NearbyDevicesState> implements NearbyDevicesService {
  @override
  NearbyDevicesState init() => const NearbyDevicesState(
        runningFavoriteScan: false,
        runningIps: {},
        devices: {},
        signalingDevices: {},
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  @override
  NetworkState init() => const NetworkState(localIps: ['192.168.1.50'], initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  @override
  SettingsState init() => SettingsState(
        showToken: 'token',
        alias: 'TestDevice',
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

Widget _wrapDialog(_FakeShortCodeClient fakeClient) {
  return RefenaScope(
    overrides: [
      nearbyDevicesProvider.overrideWithNotifier((_) => _TestNearbyDevicesService()),
      localIpProvider.overrideWithNotifier((_) => _TestLocalIpService()),
      settingsProvider.overrideWithNotifier((_) => _TestSettingsService()),
      selectedSendingFilesProvider.overrideWithNotifier((_) => SelectedSendingFilesNotifier()),
    ],
    child: TranslationProvider(
      child: MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.light, null),
        home: Scaffold(
          body: ShortCodeConnectDialog(client: fakeClient),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
  });

  testWidgets('ShortCodeConnectDialog normalizes code, handles invalid/cooldown/blocked, and toggles manual target', (
    tester,
  ) async {
    final fakeClient = _FakeShortCodeClient();
    await tester.pumpWidget(_wrapDialog(fakeClient));
    await tester.pump();

    // Incomplete code shows validation warning
    await tester.enterText(find.byKey(const ValueKey('short-code-input')), '123');
    await tester.tap(find.byKey(const ValueKey('short-code-submit-btn')));
    await tester.pump();
    expect(find.byKey(const ValueKey('short-code-status')), findsOneWidget);
    expect(find.text(t.dialogs.shortCodeConnect.incompleteCode), findsOneWidget);

    // Formatted code is normalized before calling client; invalidCode displays remaining count
    fakeClient.nextResult = const ShortCodeResolveResult(
      status: ShortCodeResolveStatus.invalidCode,
      remainingAttempts: 2,
    );
    await tester.enterText(find.byKey(const ValueKey('short-code-input')), '482 917');
    await tester.tap(find.byKey(const ValueKey('short-code-submit-btn')));
    await tester.pumpAndSettle();
    expect(fakeClient.lastSubmittedCode, '482917');
    expect(find.text(t.dialogs.shortCodeConnect.invalidCode(n: 2)), findsOneWidget);

    // Cooldown disables submit button and counts down every second
    fakeClient.nextResult = const ShortCodeResolveResult(
      status: ShortCodeResolveStatus.cooldown,
      retryAfterSeconds: 2,
    );
    await tester.tap(find.byKey(const ValueKey('short-code-submit-btn')));
    await tester.pump();
    expect(find.text(t.dialogs.shortCodeConnect.cooldown(seconds: 2)), findsOneWidget);
    final disabledBtn = tester.widget<FilledButton>(find.byKey(const ValueKey('short-code-submit-btn')));
    expect(disabledBtn.onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text(t.dialogs.shortCodeConnect.cooldown(seconds: 1)), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    final reEnabledBtn = tester.widget<FilledButton>(find.byKey(const ValueKey('short-code-submit-btn')));
    expect(reEnabledBtn.onPressed, isNotNull);

    // Manual target expands on tap and routes to resolveManualTarget
    await tester.tap(find.byKey(const ValueKey('manual-target-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('manual-target-input')), findsOneWidget);

    fakeClient.nextResult = const ShortCodeResolveResult(status: ShortCodeResolveStatus.ipBlocked);
    await tester.enterText(find.byKey(const ValueKey('manual-target-input')), '#105');
    await tester.tap(find.byKey(const ValueKey('short-code-submit-btn')));
    await tester.pumpAndSettle();
    expect(fakeClient.lastManualTarget, '#105');
    expect(find.text(t.dialogs.shortCodeConnect.ipBlocked), findsOneWidget);

    final statusBox = find.byKey(const ValueKey('short-code-status'));
    expect(statusBox, findsOneWidget);
  });
}
