import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/send/sending_file.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/receiving_file.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/simple_server.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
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
  _StubSendNotifier(this._initial);

  @override
  Map<String, SendSessionState> init() => _initial;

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

class _FakeSimpleServer implements SimpleServer {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Device _peerDevice() {
  return const Device(
    signalingId: null,
    ip: '192.168.1.50',
    version: '2.1',
    port: 53317,
    https: false,
    fingerprint: 'fp-peer-1',
    alias: 'Pixel 9 Pro',
    deviceModel: 'Pixel 9 Pro',
    deviceType: DeviceType.mobile,
    download: false,
    avatarUrl: null,
    discoveryMethods: {},
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocale(AppLocale.en);
  });

  setUp(() {
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testWidgets('shows minimize button during sending without overflow on 360dp and renders 1-line summary', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendState = SendSessionState(
      sessionId: 's-send-1',
      remoteSessionId: 'r-1',
      background: false,
      status: SessionStatus.sending,
      target: _peerDevice(),
      files: {
        'f1': SendingFile(
          file: const FileDto(
            id: 'f1',
            fileName: 'archive.zip',
            size: 2 * 1024 * 1024,
            fileType: FileType.other,
            hash: null,
            preview: null,
            metadata: null,
          ),
          status: FileStatus.sending,
          token: 'tok',
          thumbnail: null,
          asset: null,
          path: null,
          bytes: null,
          errorMessage: null,
        ),
      },
      startTime: DateTime.now().millisecondsSinceEpoch - 1000,
      endTime: null,
      sendingTasks: const [],
      errorMessage: null,
    );

    progress.setProgress(
      sessionId: 's-send-1',
      fileId: 'f1',
      progress: 0.5,
      fileSize: 2 * 1024 * 1024,
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => _StubSendNotifier({'s-send-1': sendState})),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const ProgressPage(
              showAppBar: false,
              closeSessionOnClose: true,
              sessionId: 's-send-1',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('progress-minimize-btn')), findsOneWidget);
    expect(find.text(t.progressPage.minimizeWindow), findsOneWidget);

    final summaryFinder = find.byKey(const ValueKey('progress-summary-line'));
    expect(summaryFinder, findsOneWidget);
    final summaryWidget = tester.widget<Text>(summaryFinder);
    final summaryText = summaryWidget.data!;
    expect(summaryText, contains('0 / 1'));
    expect(summaryText, contains('1.0 MB / 2.0 MB'));
    expect(summaryText, contains('/s'));
    expect(summaryWidget.style?.fontFeatures, contains(const FontFeature.tabularFigures()));

    final thumbnailWidget = tester.widget<SmartFileThumbnail>(find.byType(SmartFileThumbnail));
    expect(thumbnailWidget.fileName, 'archive.zip');

    final sizeWidget = tester.widget<Text>(find.text(' (2.0 MB)'));
    expect(sizeWidget.style?.fontFeatures, contains(const FontFeature.tabularFigures()));

    final progressBars = find.byType(CustomProgressBar);
    expect(progressBars, findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      final outerTween = find.ancestor(
        of: progressBars.at(i),
        matching: find.byType(TweenAnimationBuilder<double>),
      );
      expect(outerTween, findsNothing);
    }
  });

  testWidgets('uses incremental finishedCount/failedCount/totalBytes when sendSession.totalBytes > 0', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final progress = ProgressNotifier();
    addTearDown(progress.dispose);
    final sendState = SendSessionState(
      sessionId: 's-send-inc',
      remoteSessionId: 'r-inc',
      background: false,
      status: SessionStatus.finishedWithErrors,
      target: _peerDevice(),
      files: {
        'f1': SendingFile(
          file: const FileDto(
            id: 'f1',
            fileName: 'doc1.pdf',
            size: 1024 * 1024,
            fileType: FileType.pdf,
            hash: null,
            preview: null,
            metadata: null,
          ),
          status: FileStatus.queue,
          token: 'tok1',
          thumbnail: null,
          asset: null,
          path: null,
          bytes: null,
          errorMessage: null,
        ),
        'f2': SendingFile(
          file: const FileDto(
            id: 'f2',
            fileName: 'doc2.pdf',
            size: 2 * 1024 * 1024,
            fileType: FileType.pdf,
            hash: null,
            preview: null,
            metadata: null,
          ),
          status: FileStatus.queue,
          token: 'tok2',
          thumbnail: null,
          asset: null,
          path: null,
          bytes: null,
          errorMessage: null,
        ),
      },
      startTime: DateTime.now().millisecondsSinceEpoch - 2000,
      endTime: DateTime.now().millisecondsSinceEpoch,
      sendingTasks: null,
      errorMessage: null,
      totalBytes: 3 * 1024 * 1024,
      finishedCount: 1,
      failedCount: 1,
    );

    progress.setProgress(
      sessionId: 's-send-inc',
      fileId: 'f1',
      progress: 1.0,
      fileSize: 1024 * 1024,
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => _StubSendNotifier({'s-send-inc': sendState})),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.dark, null),
            home: const ProgressPage(
              showAppBar: false,
              closeSessionOnClose: true,
              sessionId: 's-send-inc',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    final summaryText = tester.widget<Text>(find.byKey(const ValueKey('progress-summary-line'))).data!;
    expect(summaryText, contains('1 / 2'));
    expect(summaryText, contains('1.0 MB / 3.0 MB'));
    expect(find.text(t.general.retry), findsOneWidget);
  });

  testWidgets('Android savedToGallery row tap invokes openGallery method channel', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const channel = MethodChannel('org.localsend.localsend_app/localsend');
    final invokedMethods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        invokedMethods.add(call.method);
        return null;
      },
    );

    final progress = ProgressNotifier();
    try {
      final receiveState = ReceiveSessionState(
        sessionId: 's-recv-1',
        status: SessionStatus.finished,
        sender: _peerDevice(),
        senderAlias: 'Pixel 9 Pro',
        files: {
          'img1': const ReceivingFile(
            file: FileDto(
              id: 'img1',
              fileName: 'photo.jpg',
              size: 1024,
              fileType: FileType.image,
              hash: null,
              preview: null,
              metadata: null,
            ),
            status: FileStatus.finished,
            token: 'tok',
            desiredName: 'photo.jpg',
            path: null,
            savedToGallery: true,
            errorMessage: null,
          ),
        },
        startTime: DateTime.now().millisecondsSinceEpoch - 500,
        endTime: DateTime.now().millisecondsSinceEpoch,
        destinationDirectory: '/storage/emulated/0/Download',
        cacheDirectory: '/tmp',
        saveToGallery: true,
        createdDirectories: {},
        responseHandler: null,
      );

      final serverState = ServerState(
        httpServer: _FakeSimpleServer(),
        alias: 'Receiver',
        port: 53317,
        https: false,
        session: receiveState,
        webSendState: null,
        pinAttempts: const {},
      );

      await tester.pumpWidget(
        RefenaScope(
          overrides: [
            serverProvider.overrideWithNotifier((_) => _StubServerService(serverState)),
            sendProvider.overrideWithNotifier((_) => _StubSendNotifier(const {})),
            progressProvider.overrideWithNotifier((_) => progress),
            favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
          ],
          child: TranslationProvider(
            child: MaterialApp(
              theme: getTheme(ColorMode.localsend, Brightness.light, null),
              home: const ProgressPage(
                showAppBar: false,
                closeSessionOnClose: true,
                sessionId: 's-recv-1',
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.text('photo.jpg'));
      await tester.pump();

      expect(invokedMethods, contains('openGallery'));
    } finally {
      progress.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('progressProvider ticks update CustomProgressBar without rebuilding SessionPeerHeader', (tester) async {
    final progress = ProgressNotifier();
    addTearDown(progress.dispose);

    final sendState = SendSessionState(
      sessionId: 's-send-2',
      remoteSessionId: 'r-2',
      background: false,
      status: SessionStatus.sending,
      target: _peerDevice(),
      files: {
        'f1': SendingFile(
          file: const FileDto(
            id: 'f1',
            fileName: 'video.mp4',
            size: 10 * 1024 * 1024,
            fileType: FileType.video,
            hash: null,
            preview: null,
            metadata: null,
          ),
          status: FileStatus.sending,
          token: 'tok',
          thumbnail: null,
          asset: null,
          path: null,
          bytes: null,
          errorMessage: null,
        ),
      },
      startTime: DateTime.now().millisecondsSinceEpoch - 1000,
      endTime: null,
      sendingTasks: const [],
      errorMessage: null,
    );

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          serverProvider.overrideWithNotifier((_) => _StubServerService(null)),
          sendProvider.overrideWithNotifier((_) => _StubSendNotifier({'s-send-2': sendState})),
          progressProvider.overrideWithNotifier((_) => progress),
          favoritesProvider.overrideWithNotifier((_) => _StubFavoritesService()),
        ],
        child: TranslationProvider(
          child: MaterialApp(
            theme: getTheme(ColorMode.localsend, Brightness.light, null),
            home: const ProgressPage(
              showAppBar: false,
              closeSessionOnClose: true,
              sessionId: 's-send-2',
            ),
          ),
        ),
      ),
    );
    await tester.pump();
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
      sessionId: 's-send-2',
      fileId: 'f1',
      progress: 0.4,
      fileSize: 10 * 1024 * 1024,
    );
    await tester.pump();

    progress.setProgress(
      sessionId: 's-send-2',
      fileId: 'f1',
      progress: 1.0,
      fileSize: 10 * 1024 * 1024,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(progressBarRebuilds, greaterThan(0));
    expect(peerHeaderRebuilds, 0);
  });
}
