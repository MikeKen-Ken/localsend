import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/widget/local_ip_selector.dart';
import 'package:refena_flutter/refena_flutter.dart';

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

Device _sampleDevice(String alias) {
  return Device(
    signalingId: null,
    ip: '192.168.1.108',
    version: '2.1',
    port: 53317,
    https: false,
    fingerprint: 'fp-self',
    alias: alias,
    deviceModel: 'Pixel 9 Pro',
    avatarUrl: null,
    deviceType: DeviceType.mobile,
    download: false,
    discoveryMethods: const {},
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
  });

  testWidgets('ThisDevicePill keeps long device alias readable on 360dp width even with multi-IPv6 or long visualIds', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final formattedIds = formatLocalVisualIds(const [
      '192.168.1.108',
      '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
      '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
      '2408:8220:151:d7f0:49fd:2fe5:59f6:705',
    ], maxCount: 1);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.light, null),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(15),
              child: ThisDevicePill(
                device: _sampleDevice('我的主力安卓手机设备名称非常长'),
                visualIds: formattedIds,
                useLocalAvatarFile: false,
                localAvatarRevision: 0,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(formattedIds, '#108');
    final aliasRect = tester.getRect(find.text('我的主力安卓手机设备名称非常长'));
    expect(aliasRect.width, greaterThanOrEqualTo(100));

    // Extreme fallback: even if an abnormally long visualIds string is passed, pill does not overflow or starve alias.
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.light, null),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(15),
              child: ThisDevicePill(
                device: _sampleDevice('我的主力安卓手机设备名称非常长'),
                visualIds: '#6c55 #8b6b #705 #1234 #5678 #9abc',
                useLocalAvatarFile: false,
                localAvatarRevision: 0,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final extremeAliasRect = tester.getRect(find.text('我的主力安卓手机设备名称非常长'));
    expect(extremeAliasRect.width, greaterThanOrEqualTo(100));
  });

  testWidgets('LocalIpSelector uses ChoiceChips for <=3 IPv4 and Dropdown for IPv6 or >3 IPs on 360dp width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    int? selected;
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.light, null),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(15),
              child: LocalIpSelector(
                dropdownKey: const ValueKey('ip-dropdown'),
                localIps: const ['192.168.1.100', '192.168.137.1'],
                selectedIpIndex: 0,
                onSelectIp: (i) => selected = i,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.byKey(const ValueKey('ip-dropdown')), findsNothing);

    await tester.tap(find.text('192.168.137.1 (热点)'));
    await tester.pump();
    expect(selected, 1);

    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          theme: getTheme(ColorMode.localsend, Brightness.light, null),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(15),
              child: LocalIpSelector(
                dropdownKey: const ValueKey('ip-dropdown'),
                localIps: const [
                  '192.168.1.108',
                  '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
                  '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
                ],
                selectedIpIndex: 0,
                onSelectIp: (i) => selected = i,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byKey(const ValueKey('ip-dropdown')), findsOneWidget);
  });

  testWidgets('ScanButton popup menu truncates long IP strings without overflowing the menu card', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          nearbyDevicesProvider.overrideWithNotifier((_) => _TestNearbyDevicesService()),
          animationProvider.overrideWithBuilder((_) => false),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const Scaffold(
              body: Align(
                alignment: Alignment.topRight,
                child: ScanButton(
                  ips: [
                    '192.168.1.108',
                    '192.168.137.1',
                    '10.0.0.12',
                    '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(ScanButton));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('192.168.1.108'), findsOneWidget);
    expect(find.text('2408:8220:151:d7f0:c5a1:3200:debe:6c55'), findsOneWidget);

    // Unmount RotatingWidget and advance past its 33ms sleep tick so no pending Timer remains.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
