import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/http_range_helper.dart';

void main() {
  group('parseHttpRangeHeader', () {
    test('returns none when header is null or empty', () {
      expect(parseHttpRangeHeader(null, 100).status, HttpRangeParseStatus.none);
      expect(parseHttpRangeHeader('', 100).status, HttpRangeParseStatus.none);
      expect(parseHttpRangeHeader('   ', 100).status, HttpRangeParseStatus.none);
    });

    test('parses explicit byte range', () {
      final result = parseHttpRangeHeader('bytes=0-9', 100);
      expect(result.status, HttpRangeParseStatus.valid);
      expect(result.range, const HttpByteRange(start: 0, end: 9));
      expect(result.range!.length, 10);
    });

    test('parses open-ended byte range', () {
      final result = parseHttpRangeHeader('bytes=10-', 100);
      expect(result.status, HttpRangeParseStatus.valid);
      expect(result.range, const HttpByteRange(start: 10, end: 99));
      expect(result.range!.length, 90);
    });

    test('parses suffix byte range and clamps oversized suffix', () {
      final exact = parseHttpRangeHeader('bytes=-20', 100);
      expect(exact.status, HttpRangeParseStatus.valid);
      expect(exact.range, const HttpByteRange(start: 80, end: 99));

      final clamped = parseHttpRangeHeader('bytes=-500', 100);
      expect(clamped.status, HttpRangeParseStatus.valid);
      expect(clamped.range, const HttpByteRange(start: 0, end: 99));
    });

    test('clamps end offset exceeding totalLength - 1 per RFC 9110', () {
      final result = parseHttpRangeHeader('bytes=50-999', 100);
      expect(result.status, HttpRangeParseStatus.valid);
      expect(result.range, const HttpByteRange(start: 50, end: 99));
    });

    test('returns unsatisfiable for out-of-bounds, reversed, zero-suffix, or empty totalLength', () {
      expect(parseHttpRangeHeader('bytes=100-', 100).status, HttpRangeParseStatus.unsatisfiable);
      expect(parseHttpRangeHeader('bytes=150-200', 100).status, HttpRangeParseStatus.unsatisfiable);
      expect(parseHttpRangeHeader('bytes=50-20', 100).status, HttpRangeParseStatus.unsatisfiable);
      expect(parseHttpRangeHeader('bytes=-0', 100).status, HttpRangeParseStatus.unsatisfiable);
      expect(parseHttpRangeHeader('bytes=0-0', 0).status, HttpRangeParseStatus.unsatisfiable);
      expect(parseHttpRangeHeader('bytes=-10', 0).status, HttpRangeParseStatus.unsatisfiable);
    });

    test('returns none for unsupported range units or multi-range headers so server falls back to 200', () {
      expect(parseHttpRangeHeader('items=0-5', 100).status, HttpRangeParseStatus.none);
      expect(parseHttpRangeHeader('bytes=0-10, 20-30', 100).status, HttpRangeParseStatus.none);
      expect(parseHttpRangeHeader('bytes=abc-def', 100).status, HttpRangeParseStatus.none);
      expect(parseHttpRangeHeader('bytes=-', 100).status, HttpRangeParseStatus.none);
    });
  });
}
