import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';

void main() {
  group('rankIpAddresses', () {
    test('should only sort list if no primary', () {
      expect(rankIpAddresses(['123.456', '222.1', '321.222'], null), ['123.456', '321.222', '222.1']);
    });

    test('should only take primary', () {
      expect(rankIpAddresses([], '123.123'), ['123.123']);
    });

    test('should sort primary first', () {
      expect(rankIpAddresses(['123.456', '222.1', '321.222'], '123.123'), ['123.123', '123.456', '321.222', '222.1']);
    });

    test('should sort primary first and remove duplicates', () {
      expect(rankIpAddresses(['123.456', '123.123', '222.1', '222.1', '321.222'], '123.123'), ['123.123', '123.456', '321.222', '222.1']);
    });

    test('should prefer 192.168 over cellular/VPN 10.x when getWifiIP is wrong', () {
      expect(
        rankIpAddresses(['10.65.2.125', '192.168.1.100'], '10.65.2.125'),
        ['192.168.1.100', '10.65.2.125'],
      );
    });

    test('should keep 10.x primary when no 192.168 address exists', () {
      expect(
        rankIpAddresses(['10.0.0.10', '10.0.0.5'], '10.0.0.5'),
        ['10.0.0.5', '10.0.0.10'],
      );
    });

    test('should prefer 192.168 over 10.x and deprioritize gateway', () {
      expect(
        rankIpAddresses(['10.65.2.125', '192.168.1.100', '192.168.1.1'], null),
        ['192.168.1.100', '10.65.2.125', '192.168.1.1'],
      );
    });

    test('should detect Windows mobile hotspot IP', () {
      expect(isWindowsHotspotIp('192.168.137.1'), true);
      expect(isWindowsHotspotIp('192.168.1.1'), false);
    });

    test('should prefer Windows hotspot 192.168.137.1 over cellular/172.x and regular gateways', () {
      expect(
        rankIpAddresses(['10.65.2.125', '172.24.0.2', '192.168.137.1', '192.168.1.1'], null),
        ['192.168.137.1', '172.24.0.2', '10.65.2.125', '192.168.1.1'],
      );
    });

    test('should prefer home Wi-Fi over Windows hotspot when both exist', () {
      expect(
        rankIpAddresses(['192.168.137.1', '192.168.1.100'], null),
        ['192.168.1.100', '192.168.137.1'],
      );
    });

    test('should keep Windows hotspot as primary when reported by getWifiIP', () {
      expect(
        rankIpAddresses(['192.168.137.1', '10.0.0.5'], '192.168.137.1'),
        ['192.168.137.1', '10.0.0.5'],
      );
    });

    test('should rank public IPv6 after LAN IPv4 addresses and ahead of regular .1 gateways', () {
      expect(
        rankIpAddresses(['2409:8a00::1', '192.168.1.1', '192.168.1.50', '10.0.0.8'], null),
        ['192.168.1.50', '10.0.0.8', '2409:8a00::1', '192.168.1.1'],
      );
    });
  });
}
