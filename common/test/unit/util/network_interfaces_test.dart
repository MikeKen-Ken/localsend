import 'package:common/util/network_interfaces.dart';
import 'package:test/test.dart';

void main() {
  test('Should allow any IP', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: null, networkBlacklist: null, interface: [ip]);

    expect(ignored('1.2.3.4'), false);
    expect(ignored('1::1'), false);
  });

  test('Should only allow explicit whitelisted IP', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: ['2.2.2.3'], networkBlacklist: null, interface: [ip]);

    expect(ignored('2.2.2.2'), true);
    expect(ignored('2.2.2.3'), false);
  });

  test('Should allow wildcard whitelisted IP', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: ['3.3.3.*'], networkBlacklist: null, interface: [ip]);

    expect(ignored('3.3.3.1'), false);
    expect(ignored('3.3.3.2'), false);
    expect(ignored('3.3.4.3'), true);
  });

  test('Should allow wildcard whitelisted ipv6', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: ['1::1:*'], networkBlacklist: null, interface: [ip]);

    expect(ignored('1::1:1'), false);
    expect(ignored('1::1:2'), false);
    expect(ignored('1::2:1'), true);
  });

  test('Should ignore explicit blacklisted IP', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: null, networkBlacklist: ['3.3.3.4'], interface: [ip]);

    expect(ignored('3.3.3.3'), false);
    expect(ignored('3.3.3.4'), true);
  });

  test('Should ignore wildcard blacklisted IP', () {
    ignored(String ip) => isNetworkIgnoredRaw(networkWhitelist: null, networkBlacklist: ['3.3.3.*'], interface: [ip]);

    expect(ignored('3.3.3.3'), true);
    expect(ignored('3.3.3.4'), true);
    expect(ignored('4.3.3.3'), false);
  });

  test('Should detect common VPN/proxy IPv4 ranges', () {
    expect(isVpnIpAddress('198.18.0.1'), true);
    expect(isVpnIpAddress('198.19.255.255'), true);
    expect(isVpnIpAddress('100.64.0.1'), true);
    expect(isVpnIpAddress('100.127.255.255'), true);
    expect(isVpnIpAddress('10.8.0.5'), true);
    expect(isVpnIpAddress('192.168.1.1'), false);
    expect(isVpnIpAddress('10.0.0.1'), false);
  });

  test('Should ignore interface when excludeVpnInterfaces is enabled', () {
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: null,
        networkBlacklist: null,
        interface: ['198.18.1.5'],
        excludeVpnInterfaces: true,
      ),
      true,
    );
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: null,
        networkBlacklist: null,
        interface: ['192.168.1.5'],
        excludeVpnInterfaces: true,
      ),
      false,
    );
  });

  test('Should detect common virtual adapter names without blocking physical or hotspot adapters', () {
    expect(isVirtualInterfaceName('vEthernet (WSL)'), true);
    expect(isVirtualInterfaceName('vEthernet (WSL (Hyper-V firewall))'), true);
    expect(isVirtualInterfaceName('vEthernet (Default Switch)'), true);
    expect(isVirtualInterfaceName('VMware Network Adapter VMnet8'), true);
    expect(isVirtualInterfaceName('VirtualBox Host-Only Network'), true);
    expect(isVirtualInterfaceName('vboxnet0'), true);
    expect(isVirtualInterfaceName('docker0'), true);
    expect(isVirtualInterfaceName('virbr0'), true);
    expect(isVirtualInterfaceName('Npcap Loopback Adapter'), true);

    expect(isVirtualInterfaceName('Wi-Fi'), false);
    expect(isVirtualInterfaceName('WLAN'), false);
    expect(isVirtualInterfaceName('Ethernet'), false);
    expect(isVirtualInterfaceName('以太网'), false);
    expect(isVirtualInterfaceName('Local Area Connection* 12'), false);
    expect(isVirtualInterfaceName('en0'), false);
    expect(isVirtualInterfaceName('wlan0'), false);
  });

  test('Should ignore virtual adapter names only when excludeVpnInterfaces is enabled', () {
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: null,
        networkBlacklist: null,
        interface: ['172.24.16.1'],
        interfaceName: 'vEthernet (WSL)',
        excludeVpnInterfaces: true,
      ),
      true,
    );
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: null,
        networkBlacklist: null,
        interface: ['172.24.16.1'],
        interfaceName: 'vEthernet (WSL)',
        excludeVpnInterfaces: false,
      ),
      false,
    );
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: null,
        networkBlacklist: null,
        interface: ['192.168.137.1'],
        interfaceName: 'Local Area Connection* 12',
        excludeVpnInterfaces: true,
      ),
      false,
    );
  });

  test('Should escape regex metacharacters and skip blank filter entries', () {
    expect(
      isNetworkIgnoredRaw(
        networkWhitelist: ['   ', ''],
        networkBlacklist: null,
        interface: ['192.168.1.10'],
      ),
      false,
    );
    expect(() => buildRegExpFromIpFilter('192.168.(1)[bad'), returnsNormally);
    final escaped = buildRegExpFromIpFilter('192.168.1+2.*');
    expect(escaped.hasMatch('192.168.1+2.9'), true);
    expect(escaped.hasMatch('192.168.1112.9'), false);
  });
}
