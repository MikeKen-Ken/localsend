import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/send/sending_file.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/widget/active_transfer_mini_bar.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/session_peer_header.dart';
import 'package:refena_flutter/refena_flutter.dart';

class _StubServerService extends Notifier<ServerState?> implements ServerService {
  final ServerState? _initial;
  _StubServerService(this._initial);

  @override
  ServerState? init() => _initial;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubSendNotifier extends SendNotifier {
  final Map<String, SendSessionState> _initial;
  String? closedSessionId;

  _StubSendNotifier(this._initial);

  @override
  Map<String, SendSessionState> init() => _initial;

  @override
  void closeSession(String sessionId) {
    closedSessionId = sessionId;
    state = {...state}..remove(sessionId);
  }
}

class _StubFavoritesService extends ReduxNotifier<List<FavoriteDevice>> implements FavoritesService {
  @override
  List<FavoriteDevice> init() => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Device _device(String id, String alias) {
  return Device(
    signalingId: null,
    ip: '192.168.1.10',
    version: '2.1',
    port: 53317,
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
  required String alias,
  required SessionStatus status,
}) {
  final fileStatus = status == SessionStatus.finished ? FileStatus.finished : FileStatus.sending;
  return SendSessionState(
    sessionId: sessionId,
    remoteSessionId: 'remote-$sessionId',
    background: true,
    status: status,
    target: _device(sessionId, alias),
    files: {
      'f-$sessionId': SendingFile(
        file: FileDto(
          id: 'f-$sessionId',
          fileName: 'file_$sessionId.bin',
          size: 1024 * 1024,
          fileType: FileType.other,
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

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocale(AppLocale.en);
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('finished background send stays visible with Done button and dismisses on tap', (tester) async {
    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _StubSendNotifier({
      's1': _sendSession(sessionId: 's1', alias: 'iPhone 16', status: SessionStatus.finished),
    });

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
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

    expect(find.text('iPhone 16'), findsOneWidget);
    expect(find.text(t.general.finished), findsOneWidget);
    expect(find.byKey(const Key('mini-bar-multi-switcher')), findsNothing);

    final doneBtn = find.byIcon(Icons.check_circle_rounded);
    expect(doneBtn, findsOneWidget);
    await tester.tap(doneBtn);
    await tester.pump();

    expect(sendNotifier.closedSessionId, 's1');
    expect(find.text('iPhone 16'), findsNothing);
  });

  testWidgets('shows +N switcher when >= 2 sessions exist and switches focus', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _StubSendNotifier({
      's1': _sendSession(sessionId: 's1', alias: 'Active Phone', status: SessionStatus.sending),
      's2': _sendSession(sessionId: 's2', alias: 'Finished Tablet', status: SessionStatus.finished),
    });

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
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

    expect(tester.takeException(), isNull);
    expect(find.text('Active Phone'), findsOneWidget);

    final switcher = find.byKey(const Key('mini-bar-multi-switcher'));
    expect(switcher, findsOneWidget);
    expect(find.text('+1'), findsOneWidget);

    await tester.tap(switcher);
    await tester.pumpAndSettle();

    expect(find.text('Finished Tablet'), findsOneWidget);
    await tester.tap(find.text('Finished Tablet'));
    await tester.pumpAndSettle();

    expect(find.text('Finished Tablet'), findsOneWidget);
    expect(find.text('Active Phone'), findsNothing);
  });

  testWidgets('progressProvider ticks update CustomProgressBar without rebuilding SessionPeerHeader', (tester) async {
    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _StubSendNotifier({
      's1': _sendSession(sessionId: 's1', alias: 'MacBook Pro', status: SessionStatus.sending),
    });

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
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

    var peerHeaderRebuilds = 0;
    var progressBarRebuilds = 0;
    final previousCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      if (element.widget is SessionPeerHeader) {
        peerHeaderRebuilds++;
      } else if (element.widget is CustomProgressBar) {
        progressBarRebuilds++;
      }
      previousCallback?.call(element, builtOnce);
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previousCallback);

    progress.setProgress(
      sessionId: 's1',
      fileId: 'f-s1',
      progress: 0.5,
      fileSize: 1024 * 1024,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(progressBarRebuilds, greaterThan(0));
    expect(peerHeaderRebuilds, 0);
  });

  testWidgets('applies tabular figures on mini bar status text without 360dp overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendNotifier = _StubSendNotifier({
      's1': _sendSession(sessionId: 's1', alias: 'Very Long Device Name On Narrow Phone', status: SessionStatus.sending),
    });

    progress.setProgress(
      sessionId: 's1',
      fileId: 'f-s1',
      progress: 0.5,
      fileSize: 1024 * 1024,
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => sendNotifier),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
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

    expect(tester.takeException(), isNull);
    final statusFinder = find.textContaining('50%');
    expect(statusFinder, findsOneWidget);
    final statusWidget = tester.widget<Text>(statusFinder);
    expect(statusWidget.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
  });
}
