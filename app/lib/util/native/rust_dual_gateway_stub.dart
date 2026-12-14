class RustDualGatewayHandle {
  final int boundPort;

  const RustDualGatewayHandle({required this.boundPort});

  Future<void> stop() async {}
}

class RustDualGateway {
  static RustDualGatewayHandle? tryStart({
    required int listenPort,
    required int upstreamPort,
    required String proxySecret,
    String? certPem,
    String? keyPem,
  }) {
    return null;
  }
}
