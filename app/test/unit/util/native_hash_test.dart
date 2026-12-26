import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/native/crc32_slicing8.dart';
import 'package:localsend_app/util/native/native_hash.dart';

void main() {
  group('NativeHash CRC-32 (Slicing-by-8 / native fallback)', () {
    test('matches IEEE 802.3 standard vector for empty, aligned, and unaligned splits', () {
      final empty = Uint8List(0);
      expect(crc32UpdateSlicing8(0, empty), 0);
      expect(NativeHash.crc32Update(0, empty), 0);

      final vec = Uint8List.fromList(utf8.encode('123456789'));
      expect(crc32UpdateSlicing8(0, vec), 0xCBF43926);
      expect(NativeHash.crc32Update(0, vec), 0xCBF43926);

      // Verify all split offsets match single-shot across sizes 1..19
      for (var len = 1; len <= 19; len++) {
        final payload = Uint8List.fromList(List<int>.generate(len, (i) => (i * 37 + 11) & 0xFF));
        final full = crc32UpdateSlicing8(0, payload);
        for (var split = 0; split <= len; split++) {
          var c = crc32UpdateSlicing8(0, payload, 0, split);
          c = crc32UpdateSlicing8(c, payload, split, len - split);
          expect(c, full, reason: 'Mismatch for len=$len split=$split');
        }
      }

      // Large payload split across odd boundaries
      final large = Uint8List.fromList(List<int>.generate(70000, (i) => (i * 17 + 3) & 0xFF));
      final largeFull = NativeHash.crc32Update(0, large);
      var chunked = 0;
      for (var pos = 0; pos < large.length; pos += 1333) {
        final end = (pos + 1333).clamp(0, large.length);
        chunked = NativeHash.crc32Update(chunked, large, pos, end - pos);
      }
      expect(chunked, largeFull);
      expect(largeFull, crc32UpdateSlicing8(0, large));
    });
  });

  group('StreamingSha256', () {
    test('matches package:crypto sha256 across chunk boundaries and dispose is idempotent', () {
      final payload = Uint8List.fromList(List<int>.generate(50000, (i) => (i * 29 + 7) & 0xFF));
      final expected = sha256.convert(payload).toString();

      final hasher = StreamingSha256();
      for (var pos = 0; pos < payload.length; pos += 4093) {
        final end = (pos + 4093).clamp(0, payload.length);
        hasher.add(payload, pos, end - pos);
      }
      expect(hasher.finishHex(), expected);
      expect(hasher.dispose, returnsNormally);

      final aborted = StreamingSha256();
      aborted.add(Uint8List.fromList([1, 2, 3]));
      aborted.dispose();
      aborted.dispose();
      expect(() => aborted.add(Uint8List.fromList([4])), throwsStateError);
    });
  });
}
