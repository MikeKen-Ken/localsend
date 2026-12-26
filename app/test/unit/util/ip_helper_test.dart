import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/ip_helper.dart';

void main() {
  group('IPv6 & LAN helpers', () {
    test('detects global unicast IPv6 (2000::/3) and rejects link-local, ULA, Teredo, 6to4, loopback, and IPv4-mapped', () {
      expect(isGlobalUnicastIpv6('2409:8a00:1234::1'), isTrue);
      expect(isGlobalUnicastIpv6('2001:db8::1'), isTrue);
      expect(isGlobalUnicastIpv6('2606:4700:4700::1111'), isTrue);

      expect(isGlobalUnicastIpv6('::1'), isFalse);
      expect(isGlobalUnicastIpv6('fe80::1%12'), isFalse);
      expect(isGlobalUnicastIpv6('fc00::1'), isFalse);
      expect(isGlobalUnicastIpv6('fd12:3456::1'), isFalse);
      expect(isGlobalUnicastIpv6('ff02::1'), isFalse);
      expect(isGlobalUnicastIpv6('2001:0::1'), isFalse); // Teredo
      expect(isGlobalUnicastIpv6('2002:c0a8:101::1'), isFalse); // 6to4
      expect(isGlobalUnicastIpv6('::ffff:192.168.1.1'), isFalse); // IPv4-mapped
      expect(isGlobalUnicastIpv6('192.168.1.100'), isFalse);
    });

    test('distinguishes private/LAN IPs from external public IPv4 and IPv6 addresses', () {
      expect(isPrivateOrLanIp('127.0.0.1'), isTrue);
      expect(isPrivateOrLanIp('192.168.1.25'), isTrue);
      expect(isPrivateOrLanIp('10.0.0.8'), isTrue);
      expect(isPrivateOrLanIp('172.16.5.2'), isTrue);
      expect(isPrivateOrLanIp('100.64.0.5'), isTrue);
      expect(isPrivateOrLanIp('169.254.1.2'), isTrue);
      expect(isPrivateOrLanIp('::1'), isTrue);
      expect(isPrivateOrLanIp('fe80::1%eth0'), isTrue);
      expect(isPrivateOrLanIp('fd00::1234'), isTrue);

      expect(isPrivateOrLanIp('8.8.8.8'), isFalse);
      expect(isPrivateOrLanIp('2409:8a00:1234::1'), isFalse);
      expect(isPrivateOrLanIp('2606:4700::1'), isFalse);
    });

    test('formats hosts and ports per RFC 3986 and extracts visualId for IPv4 & IPv6', () {
      expect(formatHostForUrl('192.168.1.10'), '192.168.1.10');
      expect(formatHostForUrl('2409:8a00::1%wlan0'), '[2409:8a00::1]');
      expect(formatHostPort('192.168.1.10', 53317), '192.168.1.10:53317');
      expect(formatHostPort('2409:8a00::abcd', 53317), '[2409:8a00::abcd]:53317');

      expect('192.168.1.42'.visualId, '42');
      expect('2409:8a00::abcd'.visualId, 'abcd');
      expect('2409:8a00::'.visualId, '8a00');
    });

    test('formatLocalVisualIds keeps header labels concise when multiple IPv6s exist', () {
      expect(formatLocalVisualIds([]), '');
      expect(formatLocalVisualIds(['192.168.1.108']), '#108');
      expect(
        formatLocalVisualIds([
          '192.168.1.108',
          '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
          '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
          '2408:8220:151:d7f0:49fd:2fe5:59f6:705',
        ], maxCount: 1),
        '#108',
      );
      expect(
        formatLocalVisualIds([
          '192.168.1.108',
          '192.168.137.1',
          '10.0.0.5',
          '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
        ], maxCount: 2),
        '#108 #1 +1',
      );
      expect(
        formatLocalVisualIds([
          '2408:8220:151:d7f0:c5a1:3200:debe:6c55',
          '2408:8220:151:d7f0:3542:4172:d33f:8b6b',
          '2408:8220:151:d7f0:49fd:2fe5:59f6:705',
        ]),
        '#6c55 +2',
      );
      expect(
        formatLocalVisualIds([
          '192.168.1.108',
          '10.0.0.108',
        ], maxCount: 2),
        '#108',
      );
    });
  });
}
