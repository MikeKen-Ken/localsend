/// Inclusive byte range `[start, end]` for an HTTP 206 Partial Content response.
class HttpByteRange {
  final int start;
  final int end;

  const HttpByteRange({
    required this.start,
    required this.end,
  });

  int get length => end - start + 1;

  @override
  bool operator ==(Object other) {
    return other is HttpByteRange && other.start == start && other.end == end;
  }

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'HttpByteRange($start-$end)';
}

enum HttpRangeParseStatus {
  /// No Range header, unsupported unit, or multi-range (server should serve 200).
  none,

  /// Valid single byte range (server should serve 206).
  valid,

  /// Unsatisfiable byte range for [totalLength] (server should serve 416).
  unsatisfiable,
}

class HttpRangeParseResult {
  final HttpRangeParseStatus status;
  final HttpByteRange? range;

  const HttpRangeParseResult._(this.status, [this.range]);

  const HttpRangeParseResult.none() : this._(HttpRangeParseStatus.none);

  const HttpRangeParseResult.unsatisfiable() : this._(HttpRangeParseStatus.unsatisfiable);

  const HttpRangeParseResult.valid(HttpByteRange range) : this._(HttpRangeParseStatus.valid, range);
}

final _rangeSpecRegex = RegExp(r'^bytes=(\d*)-(\d*)$');

/// Parses a single-range `Range` request header per RFC 9110 §14.1.2.
///
/// Multi-range requests (e.g. `bytes=0-10, 20-30`) and non-`bytes` units
/// return [HttpRangeParseStatus.none] so the caller falls back cleanly to 200 OK.
HttpRangeParseResult parseHttpRangeHeader(String? header, int totalLength) {
  if (header == null) {
    return const HttpRangeParseResult.none();
  }

  final trimmed = header.trim();
  if (trimmed.isEmpty) {
    return const HttpRangeParseResult.none();
  }

  final lower = trimmed.toLowerCase();
  if (!lower.startsWith('bytes=') || lower.contains(',')) {
    return const HttpRangeParseResult.none();
  }

  final match = _rangeSpecRegex.firstMatch(lower);
  if (match == null) {
    return const HttpRangeParseResult.none();
  }

  final startText = match.group(1)!;
  final endText = match.group(2)!;
  if (startText.isEmpty && endText.isEmpty) {
    return const HttpRangeParseResult.none();
  }

  if (totalLength <= 0) {
    return const HttpRangeParseResult.unsatisfiable();
  }

  if (startText.isEmpty) {
    // Suffix byte range: bytes=-<suffixLength>
    final suffixLength = int.tryParse(endText);
    if (suffixLength == null || suffixLength <= 0) {
      return const HttpRangeParseResult.unsatisfiable();
    }
    final start = suffixLength >= totalLength ? 0 : totalLength - suffixLength;
    return HttpRangeParseResult.valid(
      HttpByteRange(start: start, end: totalLength - 1),
    );
  }

  final start = int.tryParse(startText);
  if (start == null || start < 0 || start >= totalLength) {
    return const HttpRangeParseResult.unsatisfiable();
  }

  if (endText.isEmpty) {
    return HttpRangeParseResult.valid(
      HttpByteRange(start: start, end: totalLength - 1),
    );
  }

  final requestedEnd = int.tryParse(endText);
  if (requestedEnd == null || requestedEnd < start) {
    return const HttpRangeParseResult.unsatisfiable();
  }

  final clampedEnd = requestedEnd >= totalLength ? totalLength - 1 : requestedEnd;
  return HttpRangeParseResult.valid(
    HttpByteRange(start: start, end: clampedEnd),
  );
}
