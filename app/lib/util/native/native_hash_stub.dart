import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:localsend_app/util/native/crc32_slicing8.dart';

class NativeHash {
  static bool get isNativeAvailable => false;

  static int crc32Update(int crc, Uint8List data, [int offset = 0, int? length]) {
    return crc32UpdateSlicing8(crc, data, offset, length);
  }
}

class StreamingSha256 {
  final AccumulatorSink<Digest> _sink = AccumulatorSink<Digest>();
  late final ByteConversionSink _input = sha256.startChunkedConversion(_sink);
  bool _closed = false;

  void add(Uint8List data, [int offset = 0, int? length]) {
    if (_closed) {
      throw StateError('StreamingSha256 is already finalized or disposed');
    }
    final actualLength = length ?? (data.length - offset);
    if (actualLength <= 0) {
      return;
    }
    final slice = (offset == 0 && actualLength == data.length)
        ? data
        : Uint8List.sublistView(data, offset, offset + actualLength);
    _input.add(slice);
  }

  String finishHex() {
    if (_closed) {
      throw StateError('StreamingSha256 is already finalized or disposed');
    }
    _closed = true;
    _input.close();
    return _sink.events.single.toString();
  }

  void dispose() {
    if (_closed) {
      return;
    }
    _closed = true;
    try {
      _input.close();
    } catch (_) {}
  }
}
