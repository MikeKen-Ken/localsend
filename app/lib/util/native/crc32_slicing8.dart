import 'dart:typed_data';

final List<Uint32List> _slicing8Tables = _buildSlicing8Tables();

List<Uint32List> _buildSlicing8Tables() {
  final tables = List<Uint32List>.generate(8, (_) => Uint32List(256), growable: false);
  final t0 = tables[0];
  for (var i = 0; i < 256; i++) {
    var c = i;
    for (var j = 0; j < 8; j++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
    }
    t0[i] = c;
  }
  for (var t = 1; t < 8; t++) {
    final prev = tables[t - 1];
    final curr = tables[t];
    for (var i = 0; i < 256; i++) {
      final v = prev[i];
      curr[i] = t0[v & 0xFF] ^ (v >>> 8);
    }
  }
  return tables;
}

/// Pure-Dart IEEE 802.3 CRC-32 update using Slicing-by-8 (much faster than 1-byte lookup).
int crc32UpdateSlicing8(int crc, Uint8List data, [int offset = 0, int? length]) {
  final end = offset + (length ?? (data.length - offset));
  var c = (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  var i = offset;

  final t0 = _slicing8Tables[0];
  final t1 = _slicing8Tables[1];
  final t2 = _slicing8Tables[2];
  final t3 = _slicing8Tables[3];
  final t4 = _slicing8Tables[4];
  final t5 = _slicing8Tables[5];
  final t6 = _slicing8Tables[6];
  final t7 = _slicing8Tables[7];

  final fastEnd = end - 7;
  while (i < fastEnd) {
    final lo = (data[i] |
            (data[i + 1] << 8) |
            (data[i + 2] << 16) |
            (data[i + 3] << 24)) ^
        c;
    final hi = data[i + 4] |
        (data[i + 5] << 8) |
        (data[i + 6] << 16) |
        (data[i + 7] << 24);
    c = t7[lo & 0xFF] ^
        t6[(lo >>> 8) & 0xFF] ^
        t5[(lo >>> 16) & 0xFF] ^
        t4[(lo >>> 24) & 0xFF] ^
        t3[hi & 0xFF] ^
        t2[(hi >>> 8) & 0xFF] ^
        t1[(hi >>> 16) & 0xFF] ^
        t0[(hi >>> 24) & 0xFF];
    i += 8;
  }

  while (i < end) {
    c = t0[(c ^ data[i]) & 0xFF] ^ (c >>> 8);
    i++;
  }

  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
