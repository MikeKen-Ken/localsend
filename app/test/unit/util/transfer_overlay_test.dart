import 'package:common/model/session_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/util/transfer_overlay.dart';
import 'package:localsend_app/widget/active_transfer_mini_bar.dart';

void main() {
  group('keepTransferAliveOnBack', () {
    test('keeps sending and error sessions so back can return to the previous page', () {
      expect(keepTransferAliveOnBack(SessionStatus.sending), isTrue);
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

    test('hides the bar when nothing is transferring', () {
      expect(
        pickTransferOverlayTarget(
          receiveSessionId: null,
          receiveStatus: null,
          sendSessions: [(sessionId: 'done', status: SessionStatus.finished)],
        ),
        isNull,
      );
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

    test('formats finished and error states', () {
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
