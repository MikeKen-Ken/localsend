import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('RustDualGateway');

typedef _GatewayStartNative = Int64 Function(
  Uint16 listenPort,
  Uint16 upstreamPort,
  Pointer<Utf8> certPem,
  Pointer<Utf8> keyPem,
  Pointer<Utf8> proxySecret,
  Uint8 enableTls,
  Pointer<Uint16> outBoundPort,
);
typedef _GatewayStartDart = int Function(
  int listenPort,
  int upstreamPort,
  Pointer<Utf8> certPem,
  Pointer<Utf8> keyPem,
  Pointer<Utf8> proxySecret,
  int enableTls,
  Pointer<Uint16> outBoundPort,
);

typedef _GatewayStopNative = Int32 Function(Int64 handleId);
typedef _GatewayStopDart = int Function(int handleId);

typedef _GatewayIpv6EnabledNative = Int32 Function(Int64 handleId);
typedef _GatewayIpv6EnabledDart = int Function(int handleId);

DynamicLibrary? _cachedLib;

DynamicLibrary? _openGatewayLibrary() {
  if (_cachedLib != null) {
    return _cachedLib;
  }

  final candidates = <String>[
    if (Platform.isWindows) ...[
      'rust_lib_localsend_app.dll',
      p.join(p.dirname(Platform.resolvedExecutable), 'rust_lib_localsend_app.dll'),
    ] else if (Platform.isLinux || Platform.isAndroid) ...[
      'librust_lib_localsend_app.so',
      if (Platform.isLinux) p.join(p.dirname(Platform.resolvedExecutable), 'lib', 'librust_lib_localsend_app.so'),
    ],
  ];

  for (final name in candidates) {
    try {
      final lib = DynamicLibrary.open(name);
      if (lib.providesSymbol('pulsedrop_gateway_start') && lib.providesSymbol('pulsedrop_gateway_stop')) {
        _cachedLib = lib;
        return lib;
      }
    } catch (_) {}
  }

  if (Platform.isMacOS || Platform.isIOS) {
    try {
      final lib = DynamicLibrary.process();
      if (lib.providesSymbol('pulsedrop_gateway_start') && lib.providesSymbol('pulsedrop_gateway_stop')) {
        _cachedLib = lib;
        return lib;
      }
    } catch (_) {}

    final frameworkCandidates = <String>[
      'rust_lib_localsend_app.framework/rust_lib_localsend_app',
      p.join(p.dirname(Platform.resolvedExecutable), '..', 'Frameworks', 'rust_lib_localsend_app.framework', 'rust_lib_localsend_app'),
    ];
    for (final path in frameworkCandidates) {
      try {
        final lib = DynamicLibrary.open(path);
        if (lib.providesSymbol('pulsedrop_gateway_start') && lib.providesSymbol('pulsedrop_gateway_stop')) {
          _cachedLib = lib;
          return lib;
        }
      } catch (_) {}
    }
  }

  return null;
}

int _stopHandleSync(int handleId) {
  final lib = _openGatewayLibrary();
  if (lib == null) {
    return -1;
  }
  final stopFn = lib.lookupFunction<_GatewayStopNative, _GatewayStopDart>('pulsedrop_gateway_stop');
  return stopFn(handleId);
}

final Finalizer<int> _gatewayFinalizer = Finalizer<int>((handleId) {
  try {
    _stopHandleSync(handleId);
  } catch (_) {}
});

({int handleId, int boundPort, bool ipv6Enabled, int errorCode}) _startGatewaySync({
  required int listenPort,
  required int upstreamPort,
  required String proxySecret,
  required String? certPem,
  required String? keyPem,
}) {
  final lib = _openGatewayLibrary();
  if (lib == null) {
    return (handleId: 0, boundPort: 0, ipv6Enabled: false, errorCode: -100);
  }

  final startFn = lib.lookupFunction<_GatewayStartNative, _GatewayStartDart>('pulsedrop_gateway_start');
  final ipv6Fn = lib.providesSymbol('pulsedrop_gateway_ipv6_enabled')
      ? lib.lookupFunction<_GatewayIpv6EnabledNative, _GatewayIpv6EnabledDart>('pulsedrop_gateway_ipv6_enabled')
      : null;

  final enableTls = certPem != null && keyPem != null;
  final certPtr = enableTls ? certPem.toNativeUtf8() : nullptr;
  final keyPtr = enableTls ? keyPem.toNativeUtf8() : nullptr;
  final secretPtr = proxySecret.toNativeUtf8();
  final outPortPtr = calloc<Uint16>();

  try {
    final handleId = startFn(
      listenPort,
      upstreamPort,
      certPtr,
      keyPtr,
      secretPtr,
      enableTls ? 1 : 0,
      outPortPtr,
    );
    if (handleId <= 0) {
      return (handleId: 0, boundPort: 0, ipv6Enabled: false, errorCode: handleId);
    }

    final boundPort = outPortPtr.value > 0 ? outPortPtr.value : listenPort;
    final ipv6Enabled = ipv6Fn != null ? (ipv6Fn(handleId) == 1) : true;
    return (handleId: handleId, boundPort: boundPort, ipv6Enabled: ipv6Enabled, errorCode: 0);
  } finally {
    if (certPtr != nullptr) calloc.free(certPtr);
    if (keyPtr != nullptr) calloc.free(keyPtr);
    calloc.free(secretPtr);
    calloc.free(outPortPtr);
  }
}

class RustDualGatewayHandle {
  final int handleId;
  final int boundPort;
  final bool ipv6Enabled;
  bool _stopped = false;

  RustDualGatewayHandle._({
    required this.handleId,
    required this.boundPort,
    required this.ipv6Enabled,
  }) {
    _gatewayFinalizer.attach(this, handleId, detach: this);
  }

  Future<void> stop() async {
    if (_stopped) {
      return;
    }
    _stopped = true;
    _gatewayFinalizer.detach(this);
    try {
      final id = handleId;
      await Isolate.run(() => _stopHandleSync(id));
    } catch (e) {
      _logger.warning('Failed to stop RustDualGateway handle $handleId', e);
    }
  }
}

class RustDualGateway {
  /// Attempts to start the native Rust dual-protocol gateway on a background isolate.
  ///
  /// Returns `null` cleanly when the native library is unavailable (e.g. unit test VM),
  /// allowing [ServerService] to fall back to Dart dual-stack sockets.
  static Future<RustDualGatewayHandle?> tryStart({
    required int listenPort,
    required int upstreamPort,
    required String proxySecret,
    String? certPem,
    String? keyPem,
  }) async {
    try {
      final result = await Isolate.run(
        () => _startGatewaySync(
          listenPort: listenPort,
          upstreamPort: upstreamPort,
          proxySecret: proxySecret,
          certPem: certPem,
          keyPem: keyPem,
        ),
      );
      if (result.errorCode == -100) {
        return null;
      }
      if (result.handleId <= 0) {
        _logger.warning('RustDualGateway start returned error code ${result.errorCode}');
        return null;
      }
      return RustDualGatewayHandle._(
        handleId: result.handleId,
        boundPort: result.boundPort,
        ipv6Enabled: result.ipv6Enabled,
      );
    } catch (e) {
      _logger.warning('RustDualGateway FFI invocation failed', e);
      return null;
    }
  }
}
