import 'dart:async';

import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/model/state/server/web_receive_file.dart';
import 'package:localsend_app/model/state/server/web_receive_session.dart';
import 'package:localsend_app/model/state/server/web_receive_state.dart';
import 'package:localsend_app/pages/web_receive_page.dart';
import 'package:localsend_app/util/short_code_guard.dart';

WebReceiveState _buildSampleState({
  bool includeWaiting = true,
  bool includeCompleted = true,
  String shortCode = '482917',
  ShortCodeGuardState shortCodeGuard = const ShortCodeGuardState(),
  int? maxUses,
}) {
  final sessions = <String, WebReceiveSession>{};
  if (includeWaiting) {
    sessions['s1'] = WebReceiveSession(
      sessionId: 's1',
      ip: '192.168.1.28',
      deviceInfo: 'iPhone · Safari',
      files: {
        'f1': const WebReceiveFile(
          id: 'f1',
          fileName: '设计稿.zip',
          size: 50541363,
          fileType: FileType.other,
          status: FileStatus.queue,
        ),
        'f2': const WebReceiveFile(
          id: 'f2',
          fileName: '会议纪要.pdf',
          size: 2516582,
          fileType: FileType.pdf,
          status: FileStatus.queue,
        ),
      },
      status: SessionStatus.waiting,
      responseHandler: StreamController<bool>.broadcast(),
      createdAt: DateTime(2026, 12, 11, 12, 50),
      createdDirectories: {},
      destinationDirectory: '/tmp',
    );
  }
  if (includeCompleted) {
    sessions['s2'] = WebReceiveSession(
      sessionId: 's2',
      ip: '192.168.1.42',
      deviceInfo: 'MacBook · Chrome',
      files: {
        'f3': const WebReceiveFile(
          id: 'f3',
          fileName: '需求文档.pdf',
          size: 3250585,
          fileType: FileType.pdf,
          status: FileStatus.finished,
          savedBytes: 3250585,
        ),
      },
      status: SessionStatus.finished,
      responseHandler: null,
      createdAt: DateTime(2026, 12, 11, 12, 40),
      createdDirectories: {},
      destinationDirectory: '/tmp',
    );
  }

  return WebReceiveState(
    shareToken: 'abc123token',
    shortCode: shortCode,
    shortCodeGuard: shortCodeGuard,
    sessions: sessions,
    autoAccept: false,
    pin: null,
    pinAttempts: const {},
    maxUses: maxUses,
    useCount: 0,
    expiresAt: DateTime.now().add(const Duration(minutes: 9, seconds: 42)),
  );
}

Widget _buildTestApp({
  required WebReceiveState state,
  List<String> localIps = const ['192.168.1.105'],
  ValueChanged<int>? onSelectIp,
  ValueChanged<String>? onAcceptSession,
  ValueChanged<String>? onDeclineSession,
  VoidCallback? onRotateShortCode,
}) {
  return TranslationProvider(
    child: MaterialApp(
      theme: getTheme(ColorMode.localsend, Brightness.light, null),
      home: Scaffold(
        appBar: AppBar(title: Text(t.webReceivePage.title)),
        body: WebReceiveBody(
          webReceiveState: state,
          localIps: localIps,
          selectedIpIndex: 0,
          effectivePort: 53318,
          effectiveHttps: false,
          serverHttpsWarning: false,
          selectedExpiry: const Duration(minutes: 10),
          onSelectIp: onSelectIp ?? (_) {},
          onResetLink: () {},
          onRotateShortCode: onRotateShortCode,
          onStopReceiving: () {},
          onSelectMaxUses: (_) {},
          onSelectExpiry: (_) {},
          onToggleAutoAccept: (_) {},
          onTogglePin: (_) async {},
          onAcceptSession: onAcceptSession ?? (_) {},
          onDeclineSession: onDeclineSession ?? (_) {},
          onCancelSession: (_) {},
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await LocaleSettings.setLocaleRaw('zh-CN');
  });

  testWidgets('desktop wide (1100x780) renders dual columns, aligned buttons, expandable security, and large accept/decline buttons', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final state = _buildSampleState();
    try {
      await tester.binding.setSurfaceSize(const Size(1100, 780));
      String? acceptedId;
      String? declinedId;

      await tester.pumpWidget(
        _buildTestApp(
          state: state,
          onAcceptSession: (id) => acceptedId = id,
          onDeclineSession: (id) => declinedId = id,
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);

      // 1. Reset link and Stop receiving buttons must have identical height & vertical center.
      final resetRect = tester.getRect(find.byKey(const ValueKey('reset-link-btn')));
      final stopRect = tester.getRect(find.byKey(const ValueKey('stop-receiving-btn')));
      expect(resetRect.height, greaterThanOrEqualTo(40));
      expect((resetRect.height - stopRect.height).abs(), lessThan(0.5));
      expect((resetRect.center.dy - stopRect.center.dy).abs(), lessThan(0.5));

      // 2. Dual-column placement: connection-card on left, transfers-section on right.
      final connectionRect = tester.getRect(find.byKey(const ValueKey('connection-card')));
      final transfersRect = tester.getRect(find.byKey(const ValueKey('transfers-section')));
      expect(transfersRect.left, greaterThanOrEqualTo(connectionRect.right));

      // 3. Security settings start collapsed and expand on tap.
      expect(find.text(t.webReceivePage.autoAccept), findsNothing);
      await tester.tap(find.byKey(const ValueKey('security-card-toggle')));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(t.webReceivePage.autoAccept), findsOneWidget);

      // 4. Waiting session action buttons are large, equal-height, aligned, and clickable.
      final declineFinder = find.byKey(const ValueKey('decline-session-s1'));
      final acceptFinder = find.byKey(const ValueKey('accept-session-s1'));
      final declineRect = tester.getRect(declineFinder);
      final acceptRect = tester.getRect(acceptFinder);

      expect(declineRect.width, greaterThanOrEqualTo(100));
      expect(acceptRect.width, greaterThanOrEqualTo(100));
      expect(declineRect.height, greaterThanOrEqualTo(40));
      expect(acceptRect.height, greaterThanOrEqualTo(40));
      expect((declineRect.height - acceptRect.height).abs(), lessThan(0.5));
      expect((declineRect.center.dy - acceptRect.center.dy).abs(), lessThan(0.5));

      await tester.tap(acceptFinder);
      await tester.pump();
      expect(acceptedId, 's1');

      await tester.tap(declineFinder);
      await tester.pump();
      expect(declinedId, 's1');
    } finally {
      await tester.binding.setSurfaceSize(null);
      await state.sessions['s1']?.responseHandler?.close();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('narrow/mobile (430x900) pins waiting request above connection card without duplicating it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final state = _buildSampleState();
    try {
      await tester.binding.setSurfaceSize(const Size(430, 900));

      await tester.pumpWidget(_buildTestApp(state: state));
      await tester.pump();

      expect(tester.takeException(), isNull);

      final pinnedRect = tester.getRect(find.byKey(const ValueKey('pinned-waiting-section')));
      final connectionRect = tester.getRect(find.byKey(const ValueKey('connection-card')));
      expect(pinnedRect.top, lessThan(connectionRect.top));

      // Waiting session appears only once (pinned at top, not duplicated in history section).
      expect(find.text('iPhone · Safari'), findsOneWidget);
      expect(find.text('MacBook · Chrome'), findsOneWidget);

      final resetRect = tester.getRect(find.byKey(const ValueKey('reset-link-btn')));
      final stopRect = tester.getRect(find.byKey(const ValueKey('stop-receiving-btn')));
      expect(resetRect.height, greaterThanOrEqualTo(40));
      expect((resetRect.height - stopRect.height).abs(), lessThan(0.5));
      expect((resetRect.center.dy - stopRect.center.dy).abs(), lessThan(0.5));
    } finally {
      await tester.binding.setSurfaceSize(null);
      await state.sessions['s1']?.responseHandler?.close();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('renders short address, formatted 6-digit code, rotate button, and anomaly alerts', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final anomalyGuard = const ShortCodeGuardState(
      ipRecords: {'192.168.1.50': ShortCodeIpRecord(failedAttempts: 3)},
      totalFailedAttempts: kShortCodeGlobalAlertThreshold,
    );
    final state = _buildSampleState(
      shortCode: '482917',
      shortCodeGuard: anomalyGuard,
    );
    try {
      await tester.binding.setSurfaceSize(const Size(1100, 780));
      var rotateCount = 0;

      await tester.pumpWidget(
        _buildTestApp(
          state: state,
          onRotateShortCode: () => rotateCount++,
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('short-code-card')), findsOneWidget);
      expect(find.text('192.168.1.105:53318'), findsOneWidget);
      expect(find.text('482 917'), findsOneWidget);
      expect(find.byKey(const ValueKey('anomaly-rotate-code-btn')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rotate-short-code-btn')));
      await tester.pump();
      expect(rotateCount, 1);

      await tester.tap(find.byKey(const ValueKey('anomaly-rotate-code-btn')));
      await tester.pump();
      expect(rotateCount, 2);
    } finally {
      await tester.binding.setSurfaceSize(null);
      await state.sessions['s1']?.responseHandler?.close();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('zero layout overflow across 1100x780, 680x720, 430x900, and 390x844', (tester) async {
    final state = _buildSampleState(
      maxUses: 1,
      shortCodeGuard: const ShortCodeGuardState(
        ipRecords: {'192.168.1.50': ShortCodeIpRecord(failedAttempts: 3)},
        totalFailedAttempts: 3,
      ),
    );
    try {
      for (final (platform, size) in [
        (TargetPlatform.windows, const Size(1100, 780)),
        (TargetPlatform.windows, const Size(680, 720)),
        (TargetPlatform.android, const Size(430, 900)),
        (TargetPlatform.android, const Size(390, 844)),
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(_buildTestApp(state: state, onRotateShortCode: () {}));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'Overflow or exception at $platform $size');
      }
    } finally {
      await tester.binding.setSurfaceSize(null);
      await state.sessions['s1']?.responseHandler?.close();
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('narrow 360x800 with multi-IPv6 uses dropdown selector without overflow', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final state = _buildSampleState();
    int? selectedIp;
    try {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpWidget(
        _buildTestApp(
          state: state,
          localIps: const [
            '192.168.1.108',
            '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
            '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
          ],
          onSelectIp: (idx) => selectedIp = idx,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('web-receive-ip-selector')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('web-receive-ip-selector')));
      await tester.tap(find.byKey(const ValueKey('web-receive-ip-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('d33f:8b6b').last);
      await tester.pumpAndSettle();
      expect(selectedIp, 2);
    } finally {
      await tester.binding.setSurfaceSize(null);
      await state.sessions['s1']?.responseHandler?.close();
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
