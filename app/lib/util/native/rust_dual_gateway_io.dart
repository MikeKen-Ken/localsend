import 'dart:ffi';
import 'dart:io';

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

class RustDualGatewayHandle {
  final int handleId;
  final int boundPort;
  final _GatewayStopDart _stopFn;
  bool _stopped = false;

  RustDualGatewayHandle._({
    required this.handleId,
    required this.boundPort,
    required _GatewayStopDart stopFn,
  }) : _stopFn = stopFn;

  Future<void> stop() async {
    if (_stopped) {
      return;
    }
    _stopped = true;
    try {
      _stopFn(handleId);
    } catch (e) {
      _logger.warning('Failed to stop RustDualGateway handle $handleId', e);
    }
  }
}

class RustDualGateway {
  static DynamicLibrary? _cachedLib;
  static bool _loadAttempted = false;

  static DynamicLibrary? _openLibrary() {
    if (_loadAttempted) {
      return _cachedLib;
    }
    _loadAttempted = true;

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
    }

    return null;
  }

  /// Attempts to start the native Rust dual-protocol gateway.
  ///
  /// Returns `null` cleanly when the native library is unavailable (e.g. unit test VM),
  /// allowing [ServerService] to fall back to Dart dual-stack sockets.
  static RustDualGatewayHandle? tryStart({
    required int listenPort,
    required int upstreamPort,
    required String proxySecret,
    String? certPem,
    String? keyPem,
  }) {
    final lib = _openLibrary();
    if (lib == null) {
      return null;
    }

    final startFn = lib.lookupFunction<_GatewayStartNative, _GatewayStartDart>('pulsedrop_gateway_start');
    final stopFn = lib.lookupFunction<_GatewayStopNative, _GatewayStopDart>('pulsedrop_gateway_stop');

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
        _logger.warning('RustDualGateway start returned error code $handleId');
        return null;
      }

      final boundPort = outPortPtr.value > 0 ? outPortPtr.value : listenPort;
      return RustDualGatewayHandle._(
        handleId: handleId,
        boundPort: boundPort,
        stopFn: stopFn,
      );
    } catch (e) {
      _logger.warning('RustDualGateway FFI invocation failed', e);
      return null;
    } finally {
      if (certPtr != nullptr) calloc.free(certPtr);
      if (keyPtr != nullptr) calloc.free(keyPtr);
      calloc.free(secretPtr);
      calloc.free(outPortPtr);
    }
  }
}
