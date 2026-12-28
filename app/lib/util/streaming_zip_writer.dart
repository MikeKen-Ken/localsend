import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:localsend_app/util/native/native_hash.dart';
import 'package:path/path.dart' as p;

const int _zipReadChunkBytes = 1024 * 1024; // 1 MiB streaming read buffer
const int kDefaultZip64Threshold = 0xFFFFFFFF;

/// Input descriptor for [streamZipArchive].
class StreamingZipEntry {
  final String archivePath;
  final Uint8List? bytes;
  final String? filePath;
  final Stream<List<int>> Function()? streamFactory;
  final int? expectedSize;
  final DateTime? lastModified;

  const StreamingZipEntry._({
    required this.archivePath,
    this.bytes,
    this.filePath,
    this.streamFactory,
    this.expectedSize,
    this.lastModified,
  });

  factory StreamingZipEntry.bytes({
    required String archivePath,
    required Uint8List bytes,
    DateTime? lastModified,
  }) {
    return StreamingZipEntry._(
      archivePath: archivePath,
      bytes: bytes,
      expectedSize: bytes.length,
      lastModified: lastModified,
    );
  }

  factory StreamingZipEntry.file({
    required String archivePath,
    required String filePath,
    int? size,
    DateTime? lastModified,
  }) {
    return StreamingZipEntry._(
      archivePath: archivePath,
      filePath: filePath,
      expectedSize: size,
      lastModified: lastModified,
    );
  }

  factory StreamingZipEntry.stream({
    required String archivePath,
    required Stream<List<int>> Function() streamFactory,
    int? size,
    DateTime? lastModified,
  }) {
    return StreamingZipEntry._(
      archivePath: archivePath,
      streamFactory: streamFactory,
      expectedSize: size,
      lastModified: lastModified,
    );
  }
}

class _WrittenCentralRecord {
  final Uint8List nameBytes;
  final int flags;
  final int dosTime;
  final int dosDate;
  final int crc32;
  final int size;
  final int localHeaderOffset;
  final bool usedZip64Descriptor;

  const _WrittenCentralRecord({
    required this.nameBytes,
    required this.flags,
    required this.dosTime,
    required this.dosDate,
    required this.crc32,
    required this.size,
    required this.localHeaderOffset,
    required this.usedZip64Descriptor,
  });
}

int _updateCrc32(int crc, Uint8List data) => NativeHash.crc32Update(crc, data);

/// Sanitizes an entry path inside a ZIP archive (removes leading slashes and `..`).
String sanitizeZipArchivePath(String rawPath) {
  final normalized = rawPath.replaceAll('\\', '/');
  final segments = normalized
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .toList();
  return segments.isEmpty ? 'file' : segments.join('/');
}

String _deduplicateArchivePath(String sanitized, Set<String> usedPaths) {
  var candidate = sanitized;
  if (usedPaths.add(candidate.toLowerCase())) {
    return candidate;
  }

  final ext = p.posix.extension(sanitized);
  final base = ext.isEmpty ? sanitized : sanitized.substring(0, sanitized.length - ext.length);
  var counter = 2;
  while (true) {
    candidate = '$base ($counter)$ext';
    if (usedPaths.add(candidate.toLowerCase())) {
      return candidate;
    }
    counter++;
  }
}

(int time, int date) _toDosTimeDate(DateTime? dt) {
  final local = (dt ?? DateTime.now()).toLocal();
  final year = local.year < 1980 ? 1980 : (local.year > 2107 ? 2107 : local.year);
  final dosTime = ((local.hour & 0x1F) << 11) | ((local.minute & 0x3F) << 5) | ((local.second >> 1) & 0x1F);
  final dosDate = (((year - 1980) & 0x7F) << 9) | ((local.month & 0x0F) << 5) | (local.day & 0x1F);
  return (dosTime, dosDate);
}

Stream<Uint8List> _openEntryBytesStream(
  StreamingZipEntry entry, {
  required Uint8List bufA,
  required Uint8List bufB,
}) async* {
  if (entry.bytes != null) {
    if (entry.bytes!.isNotEmpty) {
      yield entry.bytes!;
    }
    return;
  }

  if (entry.streamFactory != null) {
    await for (final chunk in entry.streamFactory!()) {
      if (chunk.isNotEmpty) {
        yield chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      }
    }
    return;
  }

  final filePath = entry.filePath;
  if (filePath == null) {
    return;
  }

  final raf = await File(filePath).open(mode: FileMode.read);
  var useA = true;
  try {
    while (true) {
      // Double-buffer alternating between bufA and bufB avoids 1 MiB heap allocations per chunk
      // while ensuring the previously yielded slice is never overwritten before the consumer pulls the next event.
      final activeBuf = useA ? bufA : bufB;
      useA = !useA;
      final read = await raf.readInto(activeBuf);
      if (read <= 0) {
        break;
      }
      yield read == activeBuf.length ? activeBuf : Uint8List.sublistView(activeBuf, 0, read);
    }
  } finally {
    await raf.close();
  }
}

/// Streams a standard STORE-mode ZIP archive with automatic ZIP64 support and zero temporary disk usage.
///
/// Note: Disk file chunks reuse an internal double-buffered [Uint8List] pair (`bufA`/`bufB`), so
/// consumers (such as `HttpResponse.addStream`) must consume or copy each yielded chunk before
/// requesting the next stream item.
Stream<Uint8List> streamZipArchive(
  List<StreamingZipEntry> entries, {
  int zip64Threshold = kDefaultZip64Threshold,
}) async* {
  final usedPaths = <String>{};
  final records = <_WrittenCentralRecord>[];
  final bufA = Uint8List(_zipReadChunkBytes);
  final bufB = Uint8List(_zipReadChunkBytes);
  var offset = 0;

  for (final entry in entries) {
    final safePath = _deduplicateArchivePath(sanitizeZipArchivePath(entry.archivePath), usedPaths);
    final nameBytes = Uint8List.fromList(utf8.encode(safePath));
    final (dosTime, dosDate) = _toDosTimeDate(entry.lastModified);
    const flags = 0x0808; // Bit 3: Data Descriptor, Bit 11: UTF-8 filename

    final expectedSize = entry.expectedSize ?? (entry.filePath != null ? await File(entry.filePath!).length() : null);
    final useZip64Descriptor = expectedSize == null || expectedSize >= zip64Threshold || offset >= zip64Threshold;
    final versionNeeded = useZip64Descriptor ? 45 : 20;

    final localHeaderOffset = offset;
    final localHeader = ByteData(30);
    localHeader.setUint32(0, 0x04034B50, Endian.little);
    localHeader.setUint16(4, versionNeeded, Endian.little);
    localHeader.setUint16(6, flags, Endian.little);
    localHeader.setUint16(8, 0, Endian.little); // STORE (uncompressed)
    localHeader.setUint16(10, dosTime, Endian.little);
    localHeader.setUint16(12, dosDate, Endian.little);
    localHeader.setUint32(14, 0, Endian.little); // CRC-32 deferred to Data Descriptor
    localHeader.setUint32(18, 0, Endian.little); // Compressed size deferred
    localHeader.setUint32(22, 0, Endian.little); // Uncompressed size deferred
    localHeader.setUint16(26, nameBytes.length, Endian.little);
    localHeader.setUint16(28, 0, Endian.little); // Extra field length

    final localBytes = localHeader.buffer.asUint8List();
    yield localBytes;
    yield nameBytes;
    offset += localBytes.length + nameBytes.length;

    var crc = 0;
    var actualSize = 0;
    await for (final chunk in _openEntryBytesStream(entry, bufA: bufA, bufB: bufB)) {
      crc = _updateCrc32(crc, chunk);
      actualSize += chunk.length;
      yield chunk;
      offset += chunk.length;
    }

    final emitZip64Descriptor = useZip64Descriptor || actualSize >= zip64Threshold;
    if (emitZip64Descriptor) {
      final descriptor = ByteData(24);
      descriptor.setUint32(0, 0x08074B50, Endian.little);
      descriptor.setUint32(4, crc, Endian.little);
      descriptor.setUint64(8, actualSize, Endian.little);
      descriptor.setUint64(16, actualSize, Endian.little);
      final descBytes = descriptor.buffer.asUint8List();
      yield descBytes;
      offset += descBytes.length;
    } else {
      final descriptor = ByteData(16);
      descriptor.setUint32(0, 0x08074B50, Endian.little);
      descriptor.setUint32(4, crc, Endian.little);
      descriptor.setUint32(8, actualSize, Endian.little);
      descriptor.setUint32(12, actualSize, Endian.little);
      final descBytes = descriptor.buffer.asUint8List();
      yield descBytes;
      offset += descBytes.length;
    }

    records.add(
      _WrittenCentralRecord(
        nameBytes: nameBytes,
        flags: flags,
        dosTime: dosTime,
        dosDate: dosDate,
        crc32: crc,
        size: actualSize,
        localHeaderOffset: localHeaderOffset,
        usedZip64Descriptor: emitZip64Descriptor,
      ),
    );
  }

  final cdOffset = offset;
  var cdSize = 0;
  var anyZip64 = records.length >= 0xFFFF || cdOffset >= zip64Threshold;

  for (final rec in records) {
    final needZip64Size = rec.size >= zip64Threshold;
    final needZip64Offset = rec.localHeaderOffset >= zip64Threshold;
    if (needZip64Size || needZip64Offset || rec.usedZip64Descriptor) {
      anyZip64 = true;
    }

    final extraDataLen = (needZip64Size ? 16 : 0) + (needZip64Offset ? 8 : 0);
    final extraBytes = extraDataLen > 0 ? ByteData(4 + extraDataLen) : null;
    if (extraBytes != null) {
      extraBytes.setUint16(0, 0x0001, Endian.little);
      extraBytes.setUint16(2, extraDataLen, Endian.little);
      var pos = 4;
      if (needZip64Size) {
        extraBytes.setUint64(pos, rec.size, Endian.little);
        extraBytes.setUint64(pos + 8, rec.size, Endian.little);
        pos += 16;
      }
      if (needZip64Offset) {
        extraBytes.setUint64(pos, rec.localHeaderOffset, Endian.little);
      }
    }

    final versionNeeded = (needZip64Size || needZip64Offset || rec.usedZip64Descriptor) ? 45 : 20;
    final cdHeader = ByteData(46);
    cdHeader.setUint32(0, 0x02014B50, Endian.little);
    cdHeader.setUint16(4, (3 << 8) | versionNeeded, Endian.little);
    cdHeader.setUint16(6, versionNeeded, Endian.little);
    cdHeader.setUint16(8, rec.flags, Endian.little);
    cdHeader.setUint16(10, 0, Endian.little); // STORE
    cdHeader.setUint16(12, rec.dosTime, Endian.little);
    cdHeader.setUint16(14, rec.dosDate, Endian.little);
    cdHeader.setUint32(16, rec.crc32, Endian.little);
    cdHeader.setUint32(20, needZip64Size ? 0xFFFFFFFF : rec.size, Endian.little);
    cdHeader.setUint32(24, needZip64Size ? 0xFFFFFFFF : rec.size, Endian.little);
    cdHeader.setUint16(28, rec.nameBytes.length, Endian.little);
    cdHeader.setUint16(30, extraBytes?.lengthInBytes ?? 0, Endian.little);
    cdHeader.setUint16(32, 0, Endian.little); // comment length
    cdHeader.setUint16(34, 0, Endian.little); // disk number start
    cdHeader.setUint16(36, 0, Endian.little); // internal attrs
    cdHeader.setUint32(38, 0, Endian.little); // external attrs
    cdHeader.setUint32(42, needZip64Offset ? 0xFFFFFFFF : rec.localHeaderOffset, Endian.little);

    final cdBytes = cdHeader.buffer.asUint8List();
    yield cdBytes;
    yield rec.nameBytes;
    cdSize += cdBytes.length + rec.nameBytes.length;

    if (extraBytes != null) {
      final rawExtra = extraBytes.buffer.asUint8List();
      yield rawExtra;
      cdSize += rawExtra.length;
    }
  }

  if (cdSize >= zip64Threshold) {
    anyZip64 = true;
  }

  if (anyZip64) {
    final zip64EocdOffset = cdOffset + cdSize;
    final zip64Eocd = ByteData(56);
    zip64Eocd.setUint32(0, 0x06064B50, Endian.little);
    zip64Eocd.setUint64(4, 44, Endian.little); // remaining size
    zip64Eocd.setUint16(12, 45, Endian.little);
    zip64Eocd.setUint16(14, 45, Endian.little);
    zip64Eocd.setUint32(16, 0, Endian.little);
    zip64Eocd.setUint32(20, 0, Endian.little);
    zip64Eocd.setUint64(24, records.length, Endian.little);
    zip64Eocd.setUint64(32, records.length, Endian.little);
    zip64Eocd.setUint64(40, cdSize, Endian.little);
    zip64Eocd.setUint64(48, cdOffset, Endian.little);
    yield zip64Eocd.buffer.asUint8List();

    final locator = ByteData(20);
    locator.setUint32(0, 0x07064B50, Endian.little);
    locator.setUint32(4, 0, Endian.little);
    locator.setUint64(8, zip64EocdOffset, Endian.little);
    locator.setUint32(16, 1, Endian.little);
    yield locator.buffer.asUint8List();
  }

  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054B50, Endian.little);
  eocd.setUint16(4, 0, Endian.little);
  eocd.setUint16(6, 0, Endian.little);
  final clampedCount = records.length >= 0xFFFF ? 0xFFFF : records.length;
  eocd.setUint16(8, clampedCount, Endian.little);
  eocd.setUint16(10, clampedCount, Endian.little);
  eocd.setUint32(12, cdSize >= zip64Threshold ? 0xFFFFFFFF : cdSize, Endian.little);
  eocd.setUint32(16, cdOffset >= zip64Threshold ? 0xFFFFFFFF : cdOffset, Endian.little);
  eocd.setUint16(20, 0, Endian.little);
  yield eocd.buffer.asUint8List();
}
