import 'dart:io';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/pages/web_receive_upload_page.dart';
import 'package:localsend_app/pages/web_share_download_page.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/direct_link_router.dart';
import 'package:localsend_app/util/short_code_client.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class _StubSettingsService extends PureNotifier<SettingsState> implements SettingsService {
  @override
  SettingsState init() => SettingsState(
        showToken: 'tok',
        alias: 'Tester',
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrapHost({
  required Future<void> Function(BuildContext context) onAction,
}) {
  return RefenaScope(
    overrides: [
      settingsProvider.overrideWithNotifier((_) => _StubSettingsService()),
    ],
    child: TranslationProvider(
      child: MaterialApp(
        navigatorKey: Routerino.navigatorKey,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => onAction(context),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late HttpServer dummyServer;

  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
    dummyServer = await HttpServer.bind('127.0.0.1', 0);
    dummyServer.listen((req) async {
      req.response.statusCode = 403;
      await req.response.close();
    });
  });

  tearDownAll(() async {
    await dummyServer.close(force: true);
  });

  group('DirectLinkRouter.tryParse', () {
    test('parses /, /web-receive, /workspace, and legacy tokenless / links', () {
      final sendTarget = DirectLinkRouter.tryParse('https://192.168.1.10:53317/?token=abc123&pin=4242');
      expect(
        sendTarget,
        const DirectLinkTarget(
          mode: ShortCodeTargetMode.send,
          scheme: 'https',
          host: '192.168.1.10',
          port: 53317,
          token: 'abc123',
          pin: '4242',
        ),
      );

      final receiveTarget = DirectLinkRouter.tryParse('http://192.168.1.20/web-receive?token=recv99');
      expect(
        receiveTarget,
        const DirectLinkTarget(
          mode: ShortCodeTargetMode.receive,
          scheme: 'http',
          host: '192.168.1.20',
          port: defaultPort,
          token: 'recv99',
        ),
      );

      final workspaceTarget = DirectLinkRouter.tryParse('http://10.0.0.5:8080/workspace?token=ws1&pin=9999');
      expect(
        workspaceTarget,
        const DirectLinkTarget(
          mode: ShortCodeTargetMode.workspace,
          scheme: 'http',
          host: '10.0.0.5',
          port: 8080,
          token: 'ws1',
          pin: '9999',
        ),
      );

      final legacyTokenless = DirectLinkRouter.tryParse('http://192.168.1.30:53317/');
      expect(
        legacyTokenless,
        const DirectLinkTarget(
          mode: ShortCodeTargetMode.send,
          scheme: 'http',
          host: '192.168.1.30',
          port: 53317,
          token: null,
          pin: null,
        ),
      );
    });

    test('returns null for invalid schemes, missing hosts, unknown paths, or tokenless /web-receive and /workspace', () {
      const invalidInputs = [
        '',
        '   ',
        'ftp://192.168.1.10:53317/?token=abc',
        'ws://192.168.1.10:53317/?token=abc',
        'http:///web-receive?token=abc',
        'http://192.168.1.10:53317/unknown?token=abc',
        'http://192.168.1.10:53317/web-receive',
        'http://192.168.1.10:53317/workspace',
        'not-a-url',
      ];
      for (final input in invalidInputs) {
        expect(DirectLinkRouter.tryParse(input), isNull, reason: 'Expected null for "$input"');
      }
    });
  });

  group('DirectLinkRouter.navigate', () {
    testWidgets('dispatches workspace links to externalLauncher with zone ID stripped', (tester) async {
      Uri? launchedUri;
      await tester.pumpWidget(
        _wrapHost(
          onAction: (context) => DirectLinkRouter.navigate(
            context: context,
            target: const DirectLinkTarget(
              mode: ShortCodeTargetMode.workspace,
              scheme: 'http',
              host: 'fe80::1%eth0',
              port: 53317,
              token: 'ws-tok',
              pin: '1234',
            ),
            initialFiles: const [],
            externalLauncher: (uri) async {
              launchedUri = uri;
              return true;
            },
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();

      expect(launchedUri, isNotNull);
      expect(launchedUri!.scheme, 'http');
      expect(launchedUri!.host, 'fe80::1');
      expect(launchedUri!.port, 53317);
      expect(launchedUri!.path, '/workspace');
      expect(launchedUri!.queryParameters, {'token': 'ws-tok', 'pin': '1234'});
    });

    testWidgets('dispatches send links to WebShareDownloadPage', (tester) async {
      await tester.pumpWidget(
        _wrapHost(
          onAction: (context) => DirectLinkRouter.navigate(
            context: context,
            target: DirectLinkTarget(
              mode: ShortCodeTargetMode.send,
              scheme: 'http',
              host: '127.0.0.1',
              port: dummyServer.port,
              token: '',
              pin: '7777',
            ),
            initialFiles: const [],
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      final pageFinder = find.byType(WebShareDownloadPage);
      expect(pageFinder, findsOneWidget);
      final page = tester.widget<WebShareDownloadPage>(pageFinder);
      expect(page.url.scheme, 'http');
      expect(page.url.host, '127.0.0.1');
      expect(page.url.port, dummyServer.port);
      expect(page.url.token, isNull);
      expect(page.url.pin, '7777');
    });

    testWidgets('dispatches receive links to WebReceiveUploadPage with initialFiles', (tester) async {
      const initialFiles = [
        CrossFile(
          name: 'hello.txt',
          fileType: FileType.text,
          size: 5,
          thumbnail: null,
          asset: null,
          path: null,
          bytes: null,
          lastModified: null,
          lastAccessed: null,
        ),
      ];

      await tester.pumpWidget(
        _wrapHost(
          onAction: (context) => DirectLinkRouter.navigate(
            context: context,
            target: DirectLinkTarget(
              mode: ShortCodeTargetMode.receive,
              scheme: 'http',
              host: '127.0.0.1',
              port: dummyServer.port,
              token: 'recv-tok',
            ),
            initialFiles: initialFiles,
          ),
        ),
      );

      await tester.tap(find.text('Go'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();

      final pageFinder = find.byType(WebReceiveUploadPage);
      expect(pageFinder, findsOneWidget);
      final page = tester.widget<WebReceiveUploadPage>(pageFinder);
      expect(page.scheme, 'http');
      expect(page.host, '127.0.0.1');
      expect(page.port, dummyServer.port);
      expect(page.token, 'recv-tok');
      expect(page.initialFiles, hasLength(1));
      expect(page.initialFiles.first.name, 'hello.txt');
    });
  });
}
