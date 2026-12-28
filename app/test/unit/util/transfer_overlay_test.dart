import 'package:common/model/session_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/util/transfer_overlay.dart';
import 'package:localsend_app/widget/active_transfer_mini_bar.dart';

void main() {
  group('keepTransferAliveOnBack', () {
    test('keeps sending, paused, and error sessions so back can return to the previous page', () {
      expect(keepTransferAliveOnBack(SessionStatus.sending), isTrue);
      expect(keepTransferAliveOnBack(SessionStatus.paused), isTrue);
      expect(keepTransferAliveOnBack(SessionStatus.finishedWithErrors), isTrue);
    });

    test('does not keep finished or cancelled sessions', () {
      expect(keepTransferAliveOnBack(SessionStatus.finished), isFalse);
      expect(keepTransferAliveOnBack(SessionStatus.canceledBySender), isFalse);
      expect(keepTransferAliveOnBack(null), isFalse);
    });
  });

  group('pickTransferOverlayTarget', () {
    test('prefers an in-flight receive session', () {
      final target = pickTransferOverlayTarget(
        receiveSessionId: 'recv',
        receiveStatus: SessionStatus.sending,
        sendSessions: [(sessionId: 'send', status: SessionStatus.sending)],
      );
      expect(target?.sessionId, 'recv');
      expect(target?.kind, TransferOverlayKind.receive);
    });

    test('falls back to a sending session after leaving progress', () {
      final target = pickTransferOverlayTarget(
        receiveSessionId: null,
        receiveStatus: null,
        sendSessions: [
          (sessionId: 'idle', status: SessionStatus.finished),
          (sessionId: 'active', status: SessionStatus.sending),
        ],
      );
      expect(target?.sessionId, 'active');
      expect(target?.kind, TransferOverlayKind.send);
    });

    test('retains finished background send sessions so completion feedback stays visible', () {
      final target = pickTransferOverlayTarget(
        receiveSessionId: null,
        receiveStatus: null,
        sendSessions: [(sessionId: 'done', status: SessionStatus.finished)],
      );
      expect(target?.sessionId, 'done');
      expect(target?.kind, TransferOverlayKind.send);
      expect(target?.status, SessionStatus.finished);
    });

    test('prefers active sending send session over finished receive session', () {
      final target = pickTransferOverlayTarget(
        receiveSessionId: 'recv-done',
        receiveStatus: SessionStatus.finished,
        sendSessions: [(sessionId: 'send-active', status: SessionStatus.sending)],
      );
      expect(target?.sessionId, 'send-active');
      expect(target?.kind, TransferOverlayKind.send);
    });

    test('hides the bar when no visible sessions exist', () {
      expect(
        pickTransferOverlayTarget(
          receiveSessionId: null,
          receiveStatus: null,
          sendSessions: [
            (sessionId: 'canceled', status: SessionStatus.canceledBySender),
            (sessionId: 'waiting', status: SessionStatus.waiting),
          ],
        ),
        isNull,
      );
    });
  });

  group('listTransferOverlayTargets', () {
    test('returns >= 2 visible sessions sorted by priority (sending > paused > finishedWithErrors > finished, receive first on tie)', () {
      final targets = listTransferOverlayTargets(
        receiveSessionId: 'recv-done',
        receiveStatus: SessionStatus.finished,
        sendSessions: [
          (sessionId: 'send-done', status: SessionStatus.finished),
          (sessionId: 'send-err', status: SessionStatus.finishedWithErrors),
          (sessionId: 'send-paused', status: SessionStatus.paused),
          (sessionId: 'send-active', status: SessionStatus.sending),
        ],
      );

      expect(targets.map((t) => t.sessionId).toList(), [
        'send-active',
        'send-paused',
        'send-err',
        'recv-done',
        'send-done',
      ]);
    });
  });

  group('formatTransferMiniStatus', () {
    setUp(() {
      LocaleSettings.setLocaleRawSync('en');
    });

    test('formats percent and byte sizes while sending without speed', () {
      final label = formatTransferMiniStatus(
        status: SessionStatus.sending,
        currBytes: 512 * 1024,
        totalBytes: 1024 * 1024,
      );
      expect(label, '50% · 512.0 KB / 1.0 MB');
    });

    test('includes speed when bytesPerSecond is positive', () {
      final label = formatTransferMiniStatus(
        status: SessionStatus.sending,
        currBytes: 1024 * 1024,
        totalBytes: 2 * 1024 * 1024,
        bytesPerSecond: 4 * 1024 * 1024,
      );
      expect(label, '50% · 1.0 MB / 2.0 MB · 4.0 MB/s');
    });

    test('formats paused, finished, and error states', () {
      expect(
        formatTransferMiniStatus(
          status: SessionStatus.paused,
          currBytes: 512 * 1024,
          totalBytes: 1024 * 1024,
        ),
        'Paused · 50% · 512.0 KB / 1.0 MB',
      );
      expect(
        formatTransferMiniStatus(
          status: SessionStatus.paused,
          currBytes: 0,
          totalBytes: 0,
        ),
        'Paused',
      );
      expect(
        formatTransferMiniStatus(
          status: SessionStatus.finished,
          currBytes: 100,
          totalBytes: 100,
        ),
        'Finished',
      );
      expect(
        formatTransferMiniStatus(
          status: SessionStatus.finishedWithErrors,
          currBytes: 50,
          totalBytes: 100,
        ),
        'Finished with error',
      );
    });
  });
}
