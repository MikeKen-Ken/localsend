import 'package:common/model/session_status.dart';
import 'package:localsend_app/model/state/server/web_receive_session.dart';
import 'package:localsend_app/util/short_code_guard.dart';

const _unset = Object();

class WebReceiveState {
  final String shareToken;
  final String shortCode;
  final ShortCodeGuardState shortCodeGuard;
  final Map<String, WebReceiveSession> sessions;
  final bool autoAccept;
  final String? pin;
  final Map<String, int> pinAttempts;
  final int? maxUses;
  final int useCount;
  final DateTime? expiresAt;

  const WebReceiveState({
    required this.shareToken,
    this.shortCode = '',
    this.shortCodeGuard = const ShortCodeGuardState(),
    required this.sessions,
    required this.autoAccept,
    required this.pin,
    required this.pinAttempts,
    this.maxUses,
    this.useCount = 0,
    this.expiresAt,
  });

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  bool get isUsesExhausted => maxUses != null && useCount >= maxUses!;

  bool get isAcceptingNewRequests => !isExpired && !isUsesExhausted;

  int? get remainingUses => maxUses != null ? (maxUses! - useCount).clamp(0, maxUses!) : null;

  bool get hasActiveUploads => sessions.values.any((s) => s.status == SessionStatus.sending);

  bool get hasWaitingRequests => sessions.values.any((s) => s.isWaiting);

  WebReceiveState copyWith({
    String? shareToken,
    String? shortCode,
    ShortCodeGuardState? shortCodeGuard,
    Map<String, WebReceiveSession>? sessions,
    bool? autoAccept,
    Object? pin = _unset,
    Map<String, int>? pinAttempts,
    Object? maxUses = _unset,
    int? useCount,
    Object? expiresAt = _unset,
  }) {
    return WebReceiveState(
      shareToken: shareToken ?? this.shareToken,
      shortCode: shortCode ?? this.shortCode,
      shortCodeGuard: shortCodeGuard ?? this.shortCodeGuard,
      sessions: sessions ?? this.sessions,
      autoAccept: autoAccept ?? this.autoAccept,
      pin: identical(pin, _unset) ? this.pin : pin as String?,
      pinAttempts: pinAttempts ?? this.pinAttempts,
      maxUses: identical(maxUses, _unset) ? this.maxUses : maxUses as int?,
      useCount: useCount ?? this.useCount,
      expiresAt: identical(expiresAt, _unset) ? this.expiresAt : expiresAt as DateTime?,
    );
  }
}
