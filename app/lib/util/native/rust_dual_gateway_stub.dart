class RustDualGatewayHandle {
  final int boundPort;
  final bool ipv6Enabled;

  const RustDualGatewayHandle({
    required this.boundPort,
    this.ipv6Enabled = false,
  });

  Future<void> stop() async {}
}

class RustDualGateway {
  static Future<RustDualGatewayHandle?> tryStart({
    required int listenPort,
    required int upstreamPort,
    required String proxySecret,
    String? certPem,
    String? keyPem,
  }) async {
    return null;
  }
}
