import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/short_code_guard.dart';

void main() {
  group('Short-code helpers', () {
    test('generateShortCode returns 6 zero-padded digits', () {
      final code = generateShortCode(Random(42));
      expect(code, matches(RegExp(r'^\d{6}$')));
      expect(code.length, 6);
    });

    test('normalizeShortCode strips spaces and dashes and validates 6 digits', () {
      expect(normalizeShortCode('482917'), '482917');
      expect(normalizeShortCode('482 917'), '482917');
      expect(normalizeShortCode('482-917'), '482917');
      expect(normalizeShortCode(' 48 - 29 17 '), '482917');
      expect(normalizeShortCode('000 007'), '000007');

      expect(normalizeShortCode('12345'), isNull);
      expect(normalizeShortCode('1234567'), isNull);
      expect(normalizeShortCode('482a17'), isNull);
      expect(normalizeShortCode(''), isNull);
    });

    test('formatShortCode groups 6 digits as 3+3', () {
      expect(formatShortCode('482917'), '482 917');
      expect(formatShortCode('12345'), '12345');
    });
  });

  group('ShortCodeGuardState progressive per-IP rate limiting', () {
    final baseTime = DateTime(2026, 12, 11, 14, 0, 0);
    const expected = '482917';

    test('enforces 3-attempt cooldown, 5-attempt per-IP block, and isolates other IPs', () {
      var guard = const ShortCodeGuardState();

      // Empty input does not penalize
      final emptyRes = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '   ',
        expectedCode: expected,
        now: baseTime,
      );
      expect(emptyRes.status, ShortCodeVerifyStatus.invalid);
      expect(emptyRes.remainingAttempts, 3);
      expect(emptyRes.state.totalFailedAttempts, 0);
      guard = emptyRes.state;

      // 1st wrong -> 2 left before cooldown
      final r1 = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '111111',
        expectedCode: expected,
        now: baseTime,
      );
      expect(r1.status, ShortCodeVerifyStatus.invalid);
      expect(r1.remainingAttempts, 2);
      expect(r1.isPostCooldown, isFalse);
      guard = r1.state;

      // 2nd wrong -> 1 left before cooldown
      final r2 = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '222222',
        expectedCode: expected,
        now: baseTime.add(const Duration(seconds: 1)),
      );
      expect(r2.status, ShortCodeVerifyStatus.invalid);
      expect(r2.remainingAttempts, 1);
      expect(r2.isPostCooldown, isFalse);
      guard = r2.state;

      // 3rd wrong -> 30s cooldown for IP1 only
      final r3 = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '333333',
        expectedCode: expected,
        now: baseTime.add(const Duration(seconds: 2)),
      );
      expect(r3.status, ShortCodeVerifyStatus.cooldown);
      expect(r3.retryAfterSeconds, 30);
      expect(r3.state.hasAnyLockedIp, isTrue);
      expect(r3.state.totalFailedAttempts, 3);
      guard = r3.state;

      // During cooldown, even the right code from IP1 is rejected without bumping total count
      final duringCooldown = guard.verify(
        ip: '192.168.1.10',
        submittedCode: expected,
        expectedCode: expected,
        now: baseTime.add(const Duration(seconds: 12)),
      );
      expect(duringCooldown.status, ShortCodeVerifyStatus.cooldown);
      expect(duringCooldown.retryAfterSeconds, 20);
      expect(duringCooldown.state.totalFailedAttempts, 3);
      guard = duringCooldown.state;

      // Meanwhile IP2 is completely unaffected and can connect immediately!
      final ip2Match = guard.verify(
        ip: '192.168.1.20',
        submittedCode: '482 917',
        expectedCode: expected,
        now: baseTime.add(const Duration(seconds: 12)),
      );
      expect(ip2Match.status, ShortCodeVerifyStatus.matched);
      guard = ip2Match.state;

      // After cooldown expires (+31s from r3), IP1 gets post-cooldown attempts
      final afterCooldownTime = baseTime.add(const Duration(seconds: 33));
      final r4 = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '444444',
        expectedCode: expected,
        now: afterCooldownTime,
      );
      expect(r4.status, ShortCodeVerifyStatus.invalid);
      expect(r4.remainingAttempts, 1);
      expect(r4.isPostCooldown, isTrue);
      guard = r4.state;

      // 5th wrong -> IP1 permanently blocked for this session
      final r5 = guard.verify(
        ip: '192.168.1.10',
        submittedCode: '555555',
        expectedCode: expected,
        now: afterCooldownTime.add(const Duration(seconds: 1)),
      );
      expect(r5.status, ShortCodeVerifyStatus.blocked);
      expect(r5.state.blockedIpCount, 1);
      expect(r5.state.totalFailedAttempts, 5);
      guard = r5.state;

      // Blocked IP1 stays blocked even with right code
      final blockedRight = guard.verify(
        ip: '192.168.1.10',
        submittedCode: expected,
        expectedCode: expected,
        now: afterCooldownTime.add(const Duration(minutes: 2)),
      );
      expect(blockedRight.status, ShortCodeVerifyStatus.blocked);
      expect(blockedRight.state.totalFailedAttempts, 5);

      // IP3 is still completely unaffected
      final ip3Match = guard.verify(
        ip: '192.168.1.30',
        submittedCode: '482-917',
        expectedCode: expected,
        now: afterCooldownTime.add(const Duration(minutes: 2)),
      );
      expect(ip3Match.status, ShortCodeVerifyStatus.matched);
    });

    test('successful verification clears failed record for that IP', () {
      var guard = const ShortCodeGuardState();
      guard = guard
          .verify(ip: '192.168.1.10', submittedCode: '000000', expectedCode: expected, now: baseTime)
          .state;
      guard = guard
          .verify(ip: '192.168.1.10', submittedCode: '000000', expectedCode: expected, now: baseTime)
          .state;
      expect(guard.ipRecords['192.168.1.10']?.failedAttempts, 2);

      final matched = guard.verify(
        ip: '192.168.1.10',
        submittedCode: expected,
        expectedCode: expected,
        now: baseTime,
      );
      expect(matched.isMatched, isTrue);
      expect(matched.state.ipRecords.containsKey('192.168.1.10'), isFalse);
    });

    test('triggers global anomaly alert at 15 total failed attempts without invalidating code', () {
      var guard = const ShortCodeGuardState();
      for (var ipIdx = 1; ipIdx <= 3; ipIdx++) {
        final ip = '192.168.1.$ipIdx';
        for (var i = 0; i < 3; i++) {
          guard = guard.verify(ip: ip, submittedCode: '000000', expectedCode: expected, now: baseTime).state;
        }
        for (var i = 0; i < 2; i++) {
          guard = guard
              .verify(
                ip: ip,
                submittedCode: '000000',
                expectedCode: expected,
                now: baseTime.add(const Duration(seconds: 35)),
              )
              .state;
        }
      }

      expect(guard.totalFailedAttempts, kShortCodeGlobalAlertThreshold);
      expect(guard.hasGlobalAnomaly, isTrue);

      final innocent = guard.verify(
        ip: '192.168.1.99',
        submittedCode: expected,
        expectedCode: expected,
        now: baseTime.add(const Duration(seconds: 40)),
      );
      expect(innocent.isMatched, isTrue);
    });

    test('buckets public IPv6 by /64 prefix, enforces global circuit breaker, and caps ipRecords at 512', () {
      var guard = const ShortCodeGuardState();
      const v6a = '2001:db8:abcd:0012::1';
      const v6b = '2001:db8:abcd:0012::dead:beef';
      const v6other = '2001:db8:abcd:0013::1';

      for (var i = 0; i < 3; i++) {
        guard = guard.verify(ip: i.isEven ? v6a : v6b, submittedCode: '000000', expectedCode: expected, now: baseTime).state;
      }
      final rotatedRes = guard.verify(ip: v6b, submittedCode: expected, expectedCode: expected, now: baseTime);
      expect(rotatedRes.status, ShortCodeVerifyStatus.cooldown);

      final otherSubnet = guard.verify(ip: v6other, submittedCode: expected, expectedCode: expected, now: baseTime);
      expect(otherSubnet.isMatched, isTrue);

      // Capacity cap
      var capGuard = const ShortCodeGuardState();
      for (var i = 0; i < kShortCodeMaxIpRecords + 50; i++) {
        capGuard = ShortCodeGuardState(ipRecords: capGuard.ipRecords, totalFailedAttempts: 0)
            .recordFailure(ip: '10.0.${i ~/ 250}.${i % 250}', now: baseTime)
            .state;
      }
      expect(capGuard.ipRecords.length, lessThanOrEqualTo(kShortCodeMaxIpRecords));

      // Global circuit breaker at kShortCodeGlobalBlockThreshold
      final tripped = ShortCodeGuardState(totalFailedAttempts: kShortCodeGlobalBlockThreshold);
      expect(
        tripped.verify(ip: '192.168.1.250', submittedCode: expected, expectedCode: expected, now: baseTime).status,
        ShortCodeVerifyStatus.blocked,
      );
    });
  });
}
