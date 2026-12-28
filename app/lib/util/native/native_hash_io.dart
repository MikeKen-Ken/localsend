import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:localsend_app/util/native/crc32_slicing8.dart';
import 'package:path/path.dart' as p;

const int _maxScratchBytes = 1024 * 1024; // 1 MiB reusable FFI scratch buffer

typedef _Crc32UpdateNative = Uint32 Function(Uint32 crc, Pointer<Uint8> ptr, Size len);
typedef _Crc32UpdateDart = int Function(int crc, Pointer<Uint8> ptr, int len);

typedef _Sha256NewNative = Pointer<Void> Function();
typedef _Sha256NewDart = Pointer<Void> Function();

typedef _Sha256UpdateNative = Int32 Function(Pointer<Void> ctx, Pointer<Uint8> ptr, Size len);
typedef _Sha256UpdateDart = int Function(Pointer<Void> ctx, Pointer<Uint8> ptr, int len);

typedef _Sha256FinalizeNative = Int32 Function(Pointer<Void> ctx, Pointer<Uint8> out32);
typedef _Sha256FinalizeDart = int Function(Pointer<Void> ctx, Pointer<Uint8> out32);

typedef _Sha256FreeNative = Void Function(Pointer<Void> ctx);
typedef _Sha256FreeDart = void Function(Pointer<Void> ctx);

class _NativeHashBindings {
  final _Crc32UpdateDart crc32Update;
  final _Sha256NewDart sha256New;
  final _Sha256UpdateDart sha256Update;
  final _Sha256FinalizeDart sha256Finalize;
  final _Sha256FreeDart sha256Free;

  const _NativeHashBindings({
    required this.crc32Update,
    required this.sha256New,
    required this.sha256Update,
    required this.sha256Finalize,
    required this.sha256Free,
  });
}

_NativeHashBindings? _bindingsCache;
bool _triedLoad = false;
Pointer<Uint8>? _scratchPtr;
int _scratchCap = 0;

bool _hasAllSymbols(DynamicLibrary lib) {
  return lib.providesSymbol('pulsedrop_crc32_update') &&
      lib.providesSymbol('pulsedrop_sha256_new') &&
      lib.providesSymbol('pulsedrop_sha256_update') &&
      lib.providesSymbol('pulsedrop_sha256_finalize') &&
      lib.providesSymbol('pulsedrop_sha256_free');
}

_NativeHashBindings? _resolveBindings() {
  if (_bindingsCache != null) {
    return _bindingsCache;
  }
  if (_triedLoad) {
    return null;
  }
  _triedLoad = true;

  final candidates = <String>[
    if (Platform.isWindows) ...[
      'rust_lib_localsend_app.dll',
      p.join(p.dirname(Platform.resolvedExecutable), 'rust_lib_localsend_app.dll'),
    ] else if (Platform.isLinux || Platform.isAndroid) ...[
      'librust_lib_localsend_app.so',
      if (Platform.isLinux) p.join(p.dirname(Platform.resolvedExecutable), 'lib', 'librust_lib_localsend_app.so'),
    ],
  ];

  DynamicLibrary? found;
  for (final name in candidates) {
    try {
      final lib = DynamicLibrary.open(name);
      if (_hasAllSymbols(lib)) {
        found = lib;
        break;
      }
    } catch (_) {}
  }

  if (found == null && (Platform.isMacOS || Platform.isIOS)) {
    try {
      final lib = DynamicLibrary.process();
      if (_hasAllSymbols(lib)) {
        found = lib;
      }
    } catch (_) {}

    if (found == null) {
      final frameworkCandidates = <String>[
        'rust_lib_localsend_app.framework/rust_lib_localsend_app',
        p.join(p.dirname(Platform.resolvedExecutable), '..', 'Frameworks', 'rust_lib_localsend_app.framework', 'rust_lib_localsend_app'),
      ];
      for (final path in frameworkCandidates) {
        try {
          final lib = DynamicLibrary.open(path);
          if (_hasAllSymbols(lib)) {
            found = lib;
            break;
          }
        } catch (_) {}
      }
    }
  }

  if (found == null) {
    return null;
  }

  // Note on Flutter 3.38.10 / Dart 3.9+ & cargokit compatibility:
  // Because `rust_builder` builds via cargokit (not Dart Native Assets `build.dart`),
  // `@Native` cannot resolve symbols from `rust_lib_localsend_app` at runtime or in tests.
  // Passing `isLeaf: true` to `lookupFunction` works on Dart 3.9+ / Flutter 3.38.10 and
  // avoids Dart VM safepoint exit/re-enter overhead for pure C hash calls with no callbacks.
  _bindingsCache = _NativeHashBindings(
    crc32Update: found.lookupFunction<_Crc32UpdateNative, _Crc32UpdateDart>('pulsedrop_crc32_update', isLeaf: true),
    sha256New: found.lookupFunction<_Sha256NewNative, _Sha256NewDart>('pulsedrop_sha256_new', isLeaf: true),
    sha256Update: found.lookupFunction<_Sha256UpdateNative, _Sha256UpdateDart>('pulsedrop_sha256_update', isLeaf: true),
    sha256Finalize: found.lookupFunction<_Sha256FinalizeNative, _Sha256FinalizeDart>('pulsedrop_sha256_finalize', isLeaf: true),
    sha256Free: found.lookupFunction<_Sha256FreeNative, _Sha256FreeDart>('pulsedrop_sha256_free', isLeaf: true),
  );
  return _bindingsCache;
}

Pointer<Uint8> _ensureScratch(int needed) {
  final target = needed > _maxScratchBytes ? _maxScratchBytes : needed;
  if (_scratchPtr == null || _scratchCap < target) {
    if (_scratchPtr != null) {
      calloc.free(_scratchPtr!);
    }
    _scratchCap = target < 65536 ? 65536 : target;
    _scratchPtr = calloc<Uint8>(_scratchCap);
  }
  return _scratchPtr!;
}

final Finalizer<int> _sha256Finalizer = Finalizer<int>((address) {
  final bindings = _bindingsCache;
  if (bindings != null && address != 0) {
    bindings.sha256Free(Pointer<Void>.fromAddress(address));
  }
});

class NativeHash {
  static bool get isNativeAvailable => _resolveBindings() != null;

  static int crc32Update(int crc, Uint8List data, [int offset = 0, int? length]) {
    final actualLength = length ?? (data.length - offset);
    if (actualLength <= 0) {
      return crc & 0xFFFFFFFF;
    }

    final bindings = _resolveBindings();
    if (bindings == null) {
      return crc32UpdateSlicing8(crc, data, offset, actualLength);
    }

    final ptr = _ensureScratch(actualLength);
    var currCrc = crc & 0xFFFFFFFF;
    var pos = offset;
    var remaining = actualLength;
    while (remaining > 0) {
      final chunkLen = remaining > _scratchCap ? _scratchCap : remaining;
      ptr.asTypedList(chunkLen).setRange(0, chunkLen, data, pos);
      currCrc = bindings.crc32Update(currCrc, ptr, chunkLen);
      pos += chunkLen;
      remaining -= chunkLen;
    }
    return currCrc;
  }
}

class StreamingSha256 {
  final _NativeHashBindings? _bindings;
  Pointer<Void> _ctx = nullptr;
  AccumulatorSink<Digest>? _fallbackSink;
  ByteConversionSink? _fallbackInput;
  bool _closed = false;

  StreamingSha256() : _bindings = _resolveBindings() {
    final bindings = _bindings;
    if (bindings != null) {
      _ctx = bindings.sha256New();
      if (_ctx != nullptr) {
        _sha256Finalizer.attach(this, _ctx.address, detach: this);
        return;
      }
    }
    _fallbackSink = AccumulatorSink<Digest>();
    _fallbackInput = sha256.startChunkedConversion(_fallbackSink!);
  }

  void add(Uint8List data, [int offset = 0, int? length]) {
    if (_closed) {
      throw StateError('StreamingSha256 is already finalized or disposed');
    }
    final actualLength = length ?? (data.length - offset);
    if (actualLength <= 0) {
      return;
    }

    final bindings = _bindings;
    if (bindings != null && _ctx != nullptr) {
      final ptr = _ensureScratch(actualLength);
      var pos = offset;
      var remaining = actualLength;
      while (remaining > 0) {
        final chunkLen = remaining > _scratchCap ? _scratchCap : remaining;
        ptr.asTypedList(chunkLen).setRange(0, chunkLen, data, pos);
        final rc = bindings.sha256Update(_ctx, ptr, chunkLen);
        if (rc != 0) {
          throw StateError('Native sha256 update failed with code $rc');
        }
        pos += chunkLen;
        remaining -= chunkLen;
      }
      return;
    }

    final slice = (offset == 0 && actualLength == data.length)
        ? data
        : Uint8List.sublistView(data, offset, offset + actualLength);
    _fallbackInput!.add(slice);
  }

  String finishHex() {
    if (_closed) {
      throw StateError('StreamingSha256 is already finalized or disposed');
    }
    _closed = true;

    final bindings = _bindings;
    if (bindings != null && _ctx != nullptr) {
      _sha256Finalizer.detach(this);
      final outPtr = _ensureScratch(32);
      final ctx = _ctx;
      _ctx = nullptr;
      final rc = bindings.sha256Finalize(ctx, outPtr);
      if (rc != 0) {
        throw StateError('Native sha256 finalize failed with code $rc');
      }
      return hex.encode(outPtr.asTypedList(32));
    }

    _fallbackInput!.close();
    return _fallbackSink!.events.single.toString();
  }

  void dispose() {
    if (_closed) {
      return;
    }
    _closed = true;

    final bindings = _bindings;
    if (bindings != null && _ctx != nullptr) {
      _sha256Finalizer.detach(this);
      final ctx = _ctx;
      _ctx = nullptr;
      bindings.sha256Free(ctx);
      return;
    }

    try {
      _fallbackInput?.close();
    } catch (_) {}
  }
}
