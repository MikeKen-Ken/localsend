import 'package:common/model/session_status.dart';

/// Back from the progress page should keep an in-flight transfer instead of
/// minimizing the app or cancelling the session.
bool keepTransferAliveOnBack(SessionStatus? status) {
  return status == SessionStatus.sending ||
      status == SessionStatus.paused ||
      status == SessionStatus.finishedWithErrors;
}

enum TransferOverlayKind { send, receive }

class TransferOverlayTarget {
  final String sessionId;
  final TransferOverlayKind kind;
  final SessionStatus status;

  const TransferOverlayTarget({
    required this.sessionId,
    required this.kind,
    required this.status,
  });
}

bool _receiveOverlayVisible(SessionStatus status) {
  return status == SessionStatus.sending ||
      status == SessionStatus.paused ||
      status == SessionStatus.finished ||
      status == SessionStatus.finishedWithErrors;
}

bool _sendOverlayVisible(SessionStatus status) {
  return status == SessionStatus.sending ||
      status == SessionStatus.paused ||
      status == SessionStatus.finished ||
      status == SessionStatus.finishedWithErrors;
}

int _overlayStatusPriority(SessionStatus status) {
  return switch (status) {
    SessionStatus.sending => 0,
    SessionStatus.paused => 1,
    SessionStatus.finishedWithErrors => 2,
    SessionStatus.finished => 3,
    _ => 4,
  };
}

/// Returns all transfer sessions visible in the home mini-bar, sorted by
/// status priority (`sending` > `finishedWithErrors` > `finished`) with
/// receive preferred on tie.
List<TransferOverlayTarget> listTransferOverlayTargets({
  required String? receiveSessionId,
  required SessionStatus? receiveStatus,
  required List<({String sessionId, SessionStatus status})> sendSessions,
}) {
  final indexed = <({TransferOverlayTarget target, int order})>[];
  var order = 0;

  if (receiveSessionId != null && receiveStatus != null && _receiveOverlayVisible(receiveStatus)) {
    indexed.add((
      target: TransferOverlayTarget(
        sessionId: receiveSessionId,
        kind: TransferOverlayKind.receive,
        status: receiveStatus,
      ),
      order: order++,
    ));
  }

  for (final session in sendSessions) {
    if (_sendOverlayVisible(session.status)) {
      indexed.add((
        target: TransferOverlayTarget(
          sessionId: session.sessionId,
          kind: TransferOverlayKind.send,
          status: session.status,
        ),
        order: order++,
      ));
    }
  }

  indexed.sort((a, b) {
    final statusCompare = _overlayStatusPriority(a.target.status).compareTo(_overlayStatusPriority(b.target.status));
    if (statusCompare != 0) {
      return statusCompare;
    }
    final kindCompare = (a.target.kind == TransferOverlayKind.receive ? 0 : 1).compareTo(
      b.target.kind == TransferOverlayKind.receive ? 0 : 1,
    );
    if (kindCompare != 0) {
      return kindCompare;
    }
    return a.order.compareTo(b.order);
  });

  return indexed.map((e) => e.target).toList();
}

/// Picks the transfer shown as a bar on the home page after the user leaves progress.
TransferOverlayTarget? pickTransferOverlayTarget({
  required String? receiveSessionId,
  required SessionStatus? receiveStatus,
  required List<({String sessionId, SessionStatus status})> sendSessions,
}) {
  final targets = listTransferOverlayTargets(
    receiveSessionId: receiveSessionId,
    receiveStatus: receiveStatus,
    sendSessions: sendSessions,
  );
  return targets.isEmpty ? null : targets.first;
}
