import 'package:common/constants.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/state/network_state.dart';
import 'package:localsend_app/model/state/send/web/web_send_state.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/widget/dialogs/qr_share_dialog.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _FakeLocalIpService extends ReduxNotifier<NetworkState> implements LocalIpService {
  final List<String> _ips;

  _FakeLocalIpService(this._ips);

  @override
  NetworkState init() => NetworkState(localIps: _ips, initialized: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSimpleServer implements SimpleServer {
  @override
  Future<void> close() async {}
}

class _FakeServerService extends Notifier<ServerState?> implements ServerService {
  final ServerState _initialState;
  final int? _httpSharePort;

  _FakeServerService(this._initialState, {int? httpSharePort}) : _httpSharePort = httpSharePort;

  @override
  ServerState? init() => _initialState;

  @override
  int? get httpSharePort => _httpSharePort;

  @override
  Future<void> initializeWebSend(
    List<CrossFile> files, {
    int? maxUses,
    bool quickShare = false,
    Duration? expiry,
  }) async {}

  @override
  void clearWebSend() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerState _buildServerState({bool dualProtocolEnabled = false}) {
  return ServerState(
    httpServer: _FakeSimpleServer(),
    alias: 'Tester',
    port: defaultPort,
    https: true,
    session: null,
    webSendState: WebSendState(
      sessions: const {},
      files: const {},
      autoAccept: true,
      pin: null,
      pinAttempts: const {},
      maxUses: 1,
      shareToken: 'share-tok',
      shortCode: '123456',
      shortCodeGuard: const ShortCodeGuardState(),
      expiresAt: DateTime.now().add(const Duration(minutes: 10)),
      useCount: 0,
    ),
    webReceiveState: null,
    dualProtocolEnabled: dualProtocolEnabled,
    pinAttempts: const {},
  );
}

Widget _buildApp({
  required List<String> ips,
  bool dualProtocolEnabled = false,
  int? httpSharePort = 53318,
}) {
  final files = [
    const CrossFile(
      name: 'demo.txt',
      fileType: FileType.text,
      size: 4,
      thumbnail: null,
      asset: null,
      path: null,
      bytes: [1, 2, 3, 4],
      lastModified: null,
      lastAccessed: null,
    ),
  ];

  return RefenaScope(
    overrides: [
      localIpProvider.overrideWithNotifier((_) => _FakeLocalIpService(ips)),
      serverProvider.overrideWithNotifier(
        (_) => _FakeServerService(
          _buildServerState(dualProtocolEnabled: dualProtocolEnabled),
          httpSharePort: httpSharePort,
        ),
      ),
    ],
    child: TranslationProvider(
      child: MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.light, null),
        home: Scaffold(
          body: QrShareDialog(files: files, maxUses: 1),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('hides IP selector when only one IP exists', (tester) async {
    await tester.pumpWidget(_buildApp(ips: ['192.168.1.88']));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('qr-ip-selector')), findsNothing);
    expect(find.text('http://192.168.1.88:53318?token=share-tok'), findsOneWidget);
    expect(find.text('192.168.1.88:53318'), findsOneWidget);
  });

  testWidgets('switches QR URL and short address when selecting hotspot IP', (tester) async {
    await tester.pumpWidget(_buildApp(ips: ['192.168.1.88', '192.168.137.1']));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('qr-ip-selector')), findsOneWidget);
    expect(find.text('http://192.168.1.88:53318?token=share-tok'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('qr-ip-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('192.168.137.1 (Hotspot)').last);
    await tester.pumpAndSettle();

    expect(find.text('http://192.168.137.1:53318?token=share-tok'), findsOneWidget);
    expect(find.text('192.168.137.1:53318'), findsOneWidget);
  });

  testWidgets('formats [IPv6]:port and uses primary port directly when dualProtocolEnabled is true', (tester) async {
    await tester.pumpWidget(
      _buildApp(
        ips: ['192.168.1.88', '2409:8a00::1'],
        dualProtocolEnabled: true,
        httpSharePort: null,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('http://192.168.1.88:53317?token=share-tok'), findsOneWidget);
    expect(find.text(t.dialogs.qr.httpsBrowserWarning), findsNothing);

    await tester.tap(find.byKey(const ValueKey('qr-ip-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2409:8a00::1 (IPv6)').last);
    await tester.pumpAndSettle();

    expect(find.text('http://[2409:8a00::1]:53317?token=share-tok'), findsOneWidget);
    expect(find.text('[2409:8a00::1]:53317'), findsOneWidget);
  });
}
