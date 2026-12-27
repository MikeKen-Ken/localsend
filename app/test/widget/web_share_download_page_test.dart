import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/device_info_result.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_dto.dart';
import 'package:common/model/dto/receive_request_response_dto.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/pages/web_share_download_page.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/web_share_client.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  final SettingsState _state;
  _StubSettingsService(this._state);
  @override
  SettingsState init() => _state;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemPersistenceService implements PersistenceService {
  List<ReceiveHistoryEntry> saved = [];
  @override
  bool isSaveToHistory() => false;
  @override
  List<ReceiveHistoryEntry> getReceiveHistory() => saved;
  @override
  Future<void> setReceiveHistory(List<ReceiveHistoryEntry> entries) async {
    saved = entries;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWebShareClient extends WebShareClient {
  final Map<String, Uint8List> payloads;
  final Map<String, FileDto> files;

  _FakeWebShareClient({
    required this.files,
    required this.payloads,
  });

  @override
  Future<WebSharePrepareResult> prepareDownload(WebShareUrl url, {String? pin}) async {
    return WebSharePrepareResult(
      statusCode: 200,
      response: ReceiveRequestResponseDto(
        info: const InfoDto(
          alias: 'SenderPC',
          version: protocolVersion,
          deviceModel: 'PC',
          deviceType: DeviceType.desktop,
          fingerprint: 'sender-fp',
          avatarUrl: null,
          download: true,
        ),
        sessionId: 'ws-sess-1',
        files: files,
      ),
    );
  }

  @override
  Stream<Uint8List> downloadStream(
    WebShareUrl url, {
    required String sessionId,
    required String fileId,
  }) {
    return Stream.value(payloads[fileId]!);
  }
}

SettingsState _buildSettings(String? destination) => SettingsState(
      showToken: 'tok',
      alias: 'ReceiverPC',
      theme: ThemeMode.system,
      colorMode: ColorMode.system,
      locale: null,
      port: defaultPort,
      networkWhitelist: null,
      networkBlacklist: null,
      networkExcludeVpnInterfaces: true,
      multicastGroup: defaultMulticastGroup,
      destination: destination,
      saveToGallery: false,
      saveToHistory: false,
      quickSave: false,
      quickSaveFromFavorites: false,
      receivePin: null,
      minimizeToTray: false,
      https: false,
      sendMode: SendMode.single,
      saveWindowPlacement: false,
      enableAnimations: false,
      deviceType: DeviceType.desktop,
      deviceModel: 'PC',
      avatarUrl: null,
      shareViaLinkAutoAccept: false,
      discoveryTimeout: 500,
      advancedSettings: false,
    );

Widget _wrapPage({
  required SettingsState settings,
  required WebShareDownloadPage page,
}) {
  final memPersistence = _MemPersistenceService();
  return RefenaScope(
    overrides: [
      persistenceProvider.overrideWithValue(memPersistence),
      settingsProvider.overrideWithNotifier((_) => _StubSettingsService(settings)),
      deviceInfoProvider.overrideWithBuilder(
        (_) => DeviceInfoResult(deviceType: DeviceType.desktop, deviceModel: 'PC', androidSdkInt: null),
      ),
      receiveHistoryProvider.overrideWithNotifier((_) => ReceiveHistoryService(memPersistence)),
    ],
    child: TranslationProvider(
      child: MaterialApp(
        theme: getTheme(ColorMode.localsend, Brightness.light, null),
        home: page,
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
  });

  testWidgets('uses settingsProvider.destination, saves file, and wires Open file + Open folder buttons', (tester) async {
    final customDir = Directory.systemTemp.createTempSync('web_share_custom_');
    addTearDown(() {
      if (customDir.existsSync()) {
        customDir.deleteSync(recursive: true);
      }
    });

    final fileBytes = Uint8List.fromList(utf8.encode('hello pulse drop'));
    final fakeClient = _FakeWebShareClient(
      files: {
        'f1': FileDto(
          id: 'f1',
          fileName: 'sub/report.txt',
          size: fileBytes.length,
          fileType: FileType.text,
          hash: null,
          preview: null,
          metadata: null,
        ),
      },
      payloads: {'f1': fileBytes},
    );

    var fallbackCalled = false;
    final openedFiles = <({FileType type, String path})>[];
    final openedFolders = <({String folderPath, String? fileName})>[];

    await tester.pumpWidget(
      _wrapPage(
        settings: _buildSettings(customDir.path),
        page: WebShareDownloadPage(
          url: const WebShareUrl(scheme: 'http', host: '127.0.0.1', port: 53317, token: 't1'),
          client: fakeClient,
          destinationResolver: () async {
            fallbackCalled = true;
            return 'C:\\should_not_be_used';
          },
          openFileFn: (context, fileType, filePath) async {
            openedFiles.add((type: fileType, path: filePath));
          },
          openFolderFn: ({required folderPath, fileName}) async {
            openedFolders.add((folderPath: folderPath, fileName: fileName));
          },
        ),
      ),
    );

    // Wait for initial prepareDownload microtasks (cannot use pumpAndSettle on CircularProgressIndicator if slow,
    // but _FakeWebShareClient resolves in one microtask).
    await tester.pump();
    await tester.pump();

    // Ready state shows Download all button; Open actions are not shown yet
    expect(find.text(t.dialogs.qr.downloadAll), findsOneWidget);
    expect(find.byKey(const ValueKey('web-share-open-file-btn')), findsNothing);
    expect(find.byKey(const ValueKey('web-share-open-folder-btn')), findsNothing);

    await tester.tap(find.text(t.dialogs.qr.downloadAll));
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      if (find.byKey(const ValueKey('web-share-open-folder-btn')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    expect(fallbackCalled, isFalse);
    final expectedPath = p.join(customDir.path, 'sub', 'report.txt');
    expect(File(expectedPath).existsSync(), isTrue);
    expect(File(expectedPath).readAsBytesSync(), fileBytes);

    // Summary Open file + Open folder buttons and per-file open button appear
    expect(find.byKey(const ValueKey('web-share-open-file-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('web-share-open-folder-btn')), findsOneWidget);
    expect(find.text(t.receiveHistoryPage.entryActions.open), findsNWidgets(2));

    // Tap per-file open button (inside the Card)
    await tester.tap(find.descendant(of: find.byType(Card), matching: find.text(t.receiveHistoryPage.entryActions.open)));
    await tester.pump();
    expect(openedFiles, hasLength(1));
    expect(openedFiles.first.type, FileType.text);
    expect(openedFiles.first.path, expectedPath);

    // Tap summary Open file button
    await tester.tap(find.byKey(const ValueKey('web-share-open-file-btn')));
    await tester.pump();
    expect(openedFiles, hasLength(2));
    expect(openedFiles.last.path, expectedPath);

    // Tap summary Open folder button
    await tester.tap(find.byKey(const ValueKey('web-share-open-folder-btn')));
    await tester.pump();
    expect(openedFolders, hasLength(1));
    expect(openedFolders.single.folderPath, File(expectedPath).parent.path);
    expect(openedFolders.single.fileName, p.basename(expectedPath));
  });

  testWidgets('falls back to destinationResolver when settingsProvider.destination is null', (tester) async {
    final fallbackDir = Directory.systemTemp.createTempSync('web_share_fallback_');
    addTearDown(() {
      if (fallbackDir.existsSync()) {
        fallbackDir.deleteSync(recursive: true);
      }
    });

    final fileBytes = Uint8List.fromList([1, 2, 3, 4]);
    final fakeClient = _FakeWebShareClient(
      files: {
        'f1': FileDto(
          id: 'f1',
          fileName: 'data.bin',
          size: fileBytes.length,
          fileType: FileType.other,
          hash: null,
          preview: null,
          metadata: null,
        ),
      },
      payloads: {'f1': fileBytes},
    );

    var resolverCalls = 0;
    final openedFolders = <({String folderPath, String? fileName})>[];

    await tester.pumpWidget(
      _wrapPage(
        settings: _buildSettings(null),
        page: WebShareDownloadPage(
          url: const WebShareUrl(scheme: 'http', host: '127.0.0.1', port: 53317, token: 't2'),
          client: fakeClient,
          destinationResolver: () async {
            resolverCalls++;
            return fallbackDir.path;
          },
          openFileFn: (_, __, ___) async {},
          openFolderFn: ({required folderPath, fileName}) async {
            openedFolders.add((folderPath: folderPath, fileName: fileName));
          },
        ),
      ),
    );

    await tester.pump();
    await tester.pump();
    await tester.tap(find.text(t.dialogs.qr.downloadAll));
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      if (find.byKey(const ValueKey('web-share-open-folder-btn')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    expect(resolverCalls, 1);
    final expectedPath = p.join(fallbackDir.path, 'data.bin');
    expect(File(expectedPath).existsSync(), isTrue);
    expect(File(expectedPath).readAsBytesSync(), fileBytes);

    await tester.tap(find.byKey(const ValueKey('web-share-open-folder-btn')));
    await tester.pump();
    expect(openedFolders, hasLength(1));
    expect(openedFolders.single.folderPath, File(expectedPath).parent.path);
    expect(openedFolders.single.fileName, 'data.bin');
  });
}
