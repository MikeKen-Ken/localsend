import 'dart:math';

import 'package:dart_mappable/dart_mappable.dart';
import 'package:localsend_app/util/ip_helper.dart';

part 'short_code_guard.mapper.dart';

const shortCodeLength = 6;
const kShortCodeCooldownThreshold = 3;
const kShortCodeBlockThreshold = 5;
const kShortCodeCooldownDuration = Duration(seconds: 30);
const kShortCodeGlobalAlertThreshold = 15;
const kShortCodeGlobalBlockThreshold = 30;
const kShortCodeMaxIpRecords = 512;

final _sixDigitRegex = RegExp(r'^\d{6}$');
final _separatorRegex = RegExp(r'[\s\-–—]+');

/// Generates a cryptographically random 6-digit numeric short code (`000000`–`999999`).
String generateShortCode([Random? random]) {
  final rng = random ?? Random.secure();
  return rng.nextInt(1000000).toString().padLeft(shortCodeLength, '0');
}

/// Strips spaces and dashes from [raw]; returns a 6-digit string or `null`.
String? normalizeShortCode(String raw) {
  final compact = raw.replaceAll(_separatorRegex, '');
  if (!_sixDigitRegex.hasMatch(compact)) {
    return null;
  }
  return compact;
}

/// Formats a 6-digit code in `3+3` grouping (e.g. `482 917`).
String formatShortCode(String code) {
  if (code.length != shortCodeLength) {
    return code;
  }
  return '${code.substring(0, 3)} ${code.substring(3)}';
}

@MappableClass()
class ShortCodeIpRecord with ShortCodeIpRecordMappable {
  final int failedAttempts;
  final DateTime? cooldownUntil;

  const ShortCodeIpRecord({
    this.failedAttempts = 0,
    this.cooldownUntil,
  });
}

enum ShortCodeVerifyStatus {
  matched,
  invalid,
  cooldown,
  blocked,
}

class ShortCodeVerifyResult {
  final ShortCodeVerifyStatus status;
  final ShortCodeGuardState state;
  final int remainingAttempts;
  final int retryAfterSeconds;
  final bool isPostCooldown;

  const ShortCodeVerifyResult._({
    required this.status,
    required this.state,
    this.remainingAttempts = 0,
    this.retryAfterSeconds = 0,
    this.isPostCooldown = false,
  });

  factory ShortCodeVerifyResult.matched({
    required ShortCodeGuardState state,
  }) =>
      ShortCodeVerifyResult._(
        status: ShortCodeVerifyStatus.matched,
        state: state,
      );

  factory ShortCodeVerifyResult.invalid({
    required ShortCodeGuardState state,
    required int remainingAttempts,
    bool isPostCooldown = false,
  }) =>
      ShortCodeVerifyResult._(
        status: ShortCodeVerifyStatus.invalid,
        state: state,
        remainingAttempts: remainingAttempts,
        isPostCooldown: isPostCooldown,
      );

  factory ShortCodeVerifyResult.cooldown({
    required ShortCodeGuardState state,
    required int retryAfterSeconds,
  }) =>
      ShortCodeVerifyResult._(
        status: ShortCodeVerifyStatus.cooldown,
        state: state,
        retryAfterSeconds: retryAfterSeconds,
      );

  factory ShortCodeVerifyResult.blocked({
    required ShortCodeGuardState state,
  }) =>
      ShortCodeVerifyResult._(
        status: ShortCodeVerifyStatus.blocked,
        state: state,
      );

  bool get isMatched => status == ShortCodeVerifyStatus.matched;
}

@MappableClass()
class ShortCodeGuardState with ShortCodeGuardStateMappable {
  final Map<String, ShortCodeIpRecord> ipRecords;
  final int totalFailedAttempts;

  const ShortCodeGuardState({
    this.ipRecords = const {},
    this.totalFailedAttempts = 0,
  });

  bool get hasGlobalAnomaly => totalFailedAttempts >= kShortCodeGlobalAlertThreshold;

  bool get hasAnyLockedIp => ipRecords.values.any((r) => r.failedAttempts >= kShortCodeCooldownThreshold);

  int get blockedIpCount => ipRecords.values.where((r) => r.failedAttempts >= kShortCodeBlockThreshold).length;

  static int _remainingBeforeNextPenalty(int failedAttempts) {
    if (failedAttempts < kShortCodeCooldownThreshold) {
      return kShortCodeCooldownThreshold - failedAttempts;
    }
    return (kShortCodeBlockThreshold - failedAttempts).clamp(0, kShortCodeBlockThreshold);
  }

  /// Checks whether [ip] is currently allowed to attempt verification, or returns
  /// the active cooldown/block rejection without incrementing counters.
  ShortCodeVerifyResult? checkAccess({
    required String ip,
    DateTime? now,
  }) {
    if (totalFailedAttempts >= kShortCodeGlobalBlockThreshold) {
      return ShortCodeVerifyResult.blocked(state: this);
    }
    final nowTime = now ?? DateTime.now();
    final key = rateLimitKeyForIp(ip);
    final record = ipRecords[key] ?? const ShortCodeIpRecord();

    if (record.failedAttempts >= kShortCodeBlockThreshold) {
      return ShortCodeVerifyResult.blocked(state: this);
    }

    if (record.cooldownUntil != null && nowTime.isBefore(record.cooldownUntil!)) {
      final retryAfterSeconds = (record.cooldownUntil!.difference(nowTime).inMilliseconds / 1000)
          .ceil()
          .clamp(1, kShortCodeCooldownDuration.inSeconds);
      return ShortCodeVerifyResult.cooldown(
        state: this,
        retryAfterSeconds: retryAfterSeconds,
      );
    }

    return null;
  }

  /// Verifies [submittedCode] from [ip] against [expectedCode] with progressive per-IP lockout.
  ShortCodeVerifyResult verify({
    required String ip,
    required String? submittedCode,
    required String expectedCode,
    DateTime? now,
  }) {
    final nowTime = now ?? DateTime.now();
    final blockedOrCooldown = checkAccess(ip: ip, now: nowTime);
    if (blockedOrCooldown != null) {
      return blockedOrCooldown;
    }

    final key = rateLimitKeyForIp(ip);
    final record = ipRecords[key] ?? const ShortCodeIpRecord();
    final trimmed = submittedCode?.trim() ?? '';
    if (trimmed.isEmpty) {
      return ShortCodeVerifyResult.invalid(
        state: this,
        remainingAttempts: _remainingBeforeNextPenalty(record.failedAttempts),
        isPostCooldown: record.failedAttempts >= kShortCodeCooldownThreshold,
      );
    }

    final normalized = normalizeShortCode(trimmed);
    if (normalized != null && normalized == expectedCode) {
      if (!ipRecords.containsKey(key)) {
        return ShortCodeVerifyResult.matched(state: this);
      }
      final nextRecords = Map<String, ShortCodeIpRecord>.from(ipRecords)..remove(key);
      return ShortCodeVerifyResult.matched(
        state: copyWith(ipRecords: nextRecords),
      );
    }

    return recordFailure(ip: ip, now: nowTime);
  }

  /// Records one failed attempt for [ip] without re-checking code equality.
  ShortCodeVerifyResult recordFailure({
    required String ip,
    DateTime? now,
  }) {
    final nowTime = now ?? DateTime.now();
    final blockedOrCooldown = checkAccess(ip: ip, now: nowTime);
    if (blockedOrCooldown != null) {
      return blockedOrCooldown;
    }

    final key = rateLimitKeyForIp(ip);
    final record = ipRecords[key] ?? const ShortCodeIpRecord();
    final nextFailed = record.failedAttempts + 1;
    final nextTotal = totalFailedAttempts + 1;
    final nextRecords = Map<String, ShortCodeIpRecord>.from(ipRecords);

    if (nextRecords.length >= kShortCodeMaxIpRecords && !nextRecords.containsKey(key)) {
      String? evictKey;
      for (final entry in nextRecords.entries) {
        if (entry.value.failedAttempts < kShortCodeBlockThreshold) {
          evictKey = entry.key;
          break;
        }
      }
      nextRecords.remove(evictKey ?? nextRecords.keys.first);
    }

    if (nextFailed >= kShortCodeBlockThreshold) {
      nextRecords[key] = ShortCodeIpRecord(
        failedAttempts: nextFailed,
        cooldownUntil: null,
      );
      return ShortCodeVerifyResult.blocked(
        state: ShortCodeGuardState(
          ipRecords: nextRecords,
          totalFailedAttempts: nextTotal,
        ),
      );
    }

    if (nextFailed == kShortCodeCooldownThreshold) {
      nextRecords[key] = ShortCodeIpRecord(
        failedAttempts: nextFailed,
        cooldownUntil: nowTime.add(kShortCodeCooldownDuration),
      );
      return ShortCodeVerifyResult.cooldown(
        state: ShortCodeGuardState(
          ipRecords: nextRecords,
          totalFailedAttempts: nextTotal,
        ),
        retryAfterSeconds: kShortCodeCooldownDuration.inSeconds,
      );
    }

    nextRecords[key] = ShortCodeIpRecord(
      failedAttempts: nextFailed,
      cooldownUntil: null,
    );
    final remaining = _remainingBeforeNextPenalty(nextFailed);
    return ShortCodeVerifyResult.invalid(
      state: ShortCodeGuardState(
        ipRecords: nextRecords,
        totalFailedAttempts: nextTotal,
      ),
      remainingAttempts: remaining,
      isPostCooldown: nextFailed > kShortCodeCooldownThreshold,
    );
  }
}
