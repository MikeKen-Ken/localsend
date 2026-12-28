import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/file_conflict_strategy.dart';
import 'package:crypto/crypto.dart';
import 'package:gal/gal.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('ChunkedUploadStore');

const int kDefaultWebUploadChunkSize = 8 * 1024 * 1024; // 8 MiB
const int _streamWriteBufferBytes = 256 * 1024; // 256 KiB coalesced streaming flush buffer

class ChunkedUploadOffsetException implements Exception {
  final int expectedOffset;
  final int actualOffset;

  const ChunkedUploadOffsetException({
    required this.expectedOffset,
    required this.actualOffset,
  });

  @override
  String toString() => 'Offset mismatch: expected $expectedOffset, got $actualOffset';
}

class ChunkedUploadSizeException implements Exception {
  final String message;

  const ChunkedUploadSizeException(this.message);

  @override
  String toString() => message;
}

class ChunkedUploadChunkTooLargeException implements Exception {
  final int maxBytes;

  const ChunkedUploadChunkTooLargeException(this.maxBytes);

  @override
  String toString() => 'Chunk exceeds maximum size of $maxBytes bytes.';
}

class ChunkedUploadIntegrityException implements Exception {
  final String expected;
  final String actual;

  const ChunkedUploadIntegrityException({
    required this.expected,
    required this.actual,
  });

  @override
  String toString() => 'SHA-256 mismatch: expected $expected, got $actual';
}

class ChunkedUploadNotFoundException implements Exception {
  final String uploadId;

  const ChunkedUploadNotFoundException(this.uploadId);

  @override
  String toString() => 'Chunked upload not found: $uploadId';
}

class ChunkedUploadBusyException implements Exception {
  final String uploadId;

  const ChunkedUploadBusyException(this.uploadId);

  @override
  String toString() => 'Chunked upload busy finalizing: $uploadId';
}

class ChunkedUploadSessionSnapshot {
  final String uploadId;
  final String fileName;
  final String partPath;
  final int expectedSize;
  final int receivedBytes;
  final int totalReceivedBytes;
  final List<({int start, int end})> receivedRanges;

  const ChunkedUploadSessionSnapshot({
    required this.uploadId,
    required this.fileName,
    required this.partPath,
    required this.expectedSize,
    required this.receivedBytes,
    int? totalReceivedBytes,
    this.receivedRanges = const [],
  }) : totalReceivedBytes = totalReceivedBytes ?? receivedBytes;
}

class ChunkedUploadFinalizedResult {
  final String finalPath;
  final bool savedToGallery;
  final int size;
  final String sha256;

  const ChunkedUploadFinalizedResult({
    required this.finalPath,
    required this.savedToGallery,
    required this.size,
    required this.sha256,
  });
}

class _ChunkedUploadEntry {
  final String uploadId;
  final String destinationDirectory;
  final String fileName;
  final String partPath;
  final int expectedSize;
  final bool saveToGallery;
  final bool isImage;
  final int? androidSdkInt;
  final void Function(int savedBytes)? onProgress;

  final List<({int start, int end})> _intervals = [];
  int contiguousPrefixBytes = 0;
  int totalReceivedBytes = 0;
  RandomAccessFile? raf;
  StreamingSha256 hasher = StreamingSha256();
  bool hashDirty = false;
  Future<void> _tail = Future<void>.value();
  bool closed = false;
  bool finalizing = false;
  DateTime lastActivityAt = DateTime.now();

  _ChunkedUploadEntry({
    required this.uploadId,
    required this.destinationDirectory,
    required this.fileName,
    required this.partPath,
    required this.expectedSize,
    required this.saveToGallery,
    required this.isImage,
    this.raf,
    this.androidSdkInt,
    this.onProgress,
  });

  int get receivedBytes => contiguousPrefixBytes;

  List<({int start, int end})> get receivedRanges => List<({int start, int end})>.unmodifiable(_intervals);

  bool get isComplete {
    if (expectedSize == 0) {
      return totalReceivedBytes == 0;
    }
    return _intervals.length == 1 && _intervals.first.start == 0 && _intervals.first.end == expectedSize;
  }

  int newlyCoveredBytes(int start, int end) {
    if (end <= start) {
      return 0;
    }
    var uncovered = end - start;
    for (final iv in _intervals) {
      if (iv.end <= start) {
        continue;
      }
      if (iv.start >= end) {
        break;
      }
      final overlapStart = iv.start > start ? iv.start : start;
      final overlapEnd = iv.end < end ? iv.end : end;
      if (overlapEnd > overlapStart) {
        uncovered -= (overlapEnd - overlapStart);
      }
    }
    return uncovered > 0 ? uncovered : 0;
  }

  void mergeInterval(int start, int end) {
    if (end <= start) {
      return;
    }
    var mergedStart = start;
    var mergedEnd = end;
    final next = <({int start, int end})>[];
    var inserted = false;

    for (final iv in _intervals) {
      if (iv.end < mergedStart) {
        next.add(iv);
      } else if (iv.start > mergedEnd) {
        if (!inserted) {
          next.add((start: mergedStart, end: mergedEnd));
          inserted = true;
        }
        next.add(iv);
      } else {
        if (iv.start < mergedStart) {
          mergedStart = iv.start;
        }
        if (iv.end > mergedEnd) {
          mergedEnd = iv.end;
        }
      }
    }
    if (!inserted) {
      next.add((start: mergedStart, end: mergedEnd));
    }

    _intervals
      ..clear()
      ..addAll(next);
    contiguousPrefixBytes = (_intervals.isNotEmpty && _intervals.first.start == 0) ? _intervals.first.end : 0;
    var sum = 0;
    for (final iv in _intervals) {
      sum += iv.end - iv.start;
    }
    totalReceivedBytes = sum;
  }

  Future<RandomAccessFile> ensureOpenRaf() async {
    final current = raf;
    if (current != null) {
      return current;
    }
    if (totalReceivedBytes > 0) {
      throw StateError('Staging file handle closed unexpectedly for $uploadId');
    }
    // FileMode.write avoids O_APPEND so setPosition() always writes at explicit byte offsets.
    final opened = await File(partPath).open(mode: FileMode.write);
    raf = opened;
    return opened;
  }

  Future<void> closeRaf() async {
    final current = raf;
    raf = null;
    if (current != null) {
      try {
        await current.close();
      } catch (_) {}
    }
  }

  Future<T> enqueue<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  ChunkedUploadSessionSnapshot toSnapshot() {
    return ChunkedUploadSessionSnapshot(
      uploadId: uploadId,
      fileName: fileName,
      partPath: partPath,
      expectedSize: expectedSize,
      receivedBytes: contiguousPrefixBytes,
      totalReceivedBytes: totalReceivedBytes,
      receivedRanges: receivedRanges,
    );
  }
}

/// Manages 8 MB chunked resumable browser uploads via same-volume `.pulsedrop.part` staging files
/// with persistent file handles, streaming writes, truncation rollback, and native SHA-256 acceleration.
class ChunkedUploadStore {
  static const Duration defaultIdleTtl = Duration(minutes: 30);

  final Future<String> Function() _cacheDirectoryProvider;
  final Map<String, _ChunkedUploadEntry> _entries = {};
  final Map<String, Future<ChunkedUploadSessionSnapshot>> _initInFlight = {};
  final Set<String> _abortedInitIds = <String>{};
  int _cleanupGeneration = 0;
  Timer? _idleCleanupTimer;

  ChunkedUploadStore({
    Future<String> Function()? cacheDirectoryProvider,
  }) : _cacheDirectoryProvider = cacheDirectoryProvider ?? getCacheDirectory;

  static String _truncateUtf8(String input, int maxBytes) {
    if (utf8.encode(input).length <= maxBytes) {
      return input;
    }
    final buf = StringBuffer();
    var used = 0;
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      final len = utf8.encode(ch).length;
      if (used + len > maxBytes) {
        break;
      }
      buf.write(ch);
      used += len;
    }
    return buf.toString();
  }

  static String sanitizePartBaseName(String rawName) {
    final base = p.basename(rawName.trim());
    final cleaned = base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
    if (cleaned.isEmpty) {
      return 'upload.bin';
    }
    // Keep `.${safeBase}.${12-hex}.pulsedrop.part` well under 255-byte filesystem limits.
    const maxTotalBytes = 120;
    const maxExtBytes = 24;
    final ext = p.extension(cleaned);
    final safeExt = ext.isNotEmpty && utf8.encode(ext).length <= maxExtBytes ? ext : '';
    final stem = safeExt.isEmpty ? cleaned : cleaned.substring(0, cleaned.length - safeExt.length);
    final truncatedStem = _truncateUtf8(stem, maxTotalBytes - utf8.encode(safeExt).length);
    final result = '$truncatedStem$safeExt';
    return result.isEmpty ? 'upload.bin' : result;
  }

  void _ensureIdleTimer() {
    if (_idleCleanupTimer != null || _entries.isEmpty) {
      return;
    }
    _idleCleanupTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      unawaited(cleanupStale());
    });
  }

  void _cancelIdleTimerIfEmpty() {
    if (_entries.isEmpty) {
      _idleCleanupTimer?.cancel();
      _idleCleanupTimer = null;
    }
  }

  Future<ChunkedUploadSessionSnapshot> initUpload({
    required String uploadId,
    required String destinationDirectory,
    required String fileName,
    required int expectedSize,
    bool saveToGallery = false,
    bool isImage = false,
    int? androidSdkInt,
    void Function(int savedBytes)? onProgress,
  }) {
    final existing = _entries[uploadId];
    if (existing != null && !existing.closed) {
      if (existing.finalizing) {
        return Future<ChunkedUploadSessionSnapshot>.error(ChunkedUploadBusyException(uploadId));
      }
      return Future<ChunkedUploadSessionSnapshot>.value(existing.toSnapshot());
    }

    final inFlight = _initInFlight[uploadId];
    if (inFlight != null) {
      return inFlight;
    }

    final generation = _cleanupGeneration;
    _abortedInitIds.remove(uploadId);
    final future = _initUploadInternal(
      uploadId: uploadId,
      generation: generation,
      destinationDirectory: destinationDirectory,
      fileName: fileName,
      expectedSize: expectedSize,
      saveToGallery: saveToGallery,
      isImage: isImage,
      androidSdkInt: androidSdkInt,
      onProgress: onProgress,
    );
    _initInFlight[uploadId] = future;
    unawaited(
      future.then<void>(
        (_) {
          if (_initInFlight[uploadId] == future) {
            unawaited(_initInFlight.remove(uploadId));
          }
        },
        onError: (Object _, StackTrace __) {
          if (_initInFlight[uploadId] == future) {
            unawaited(_initInFlight.remove(uploadId));
          }
        },
      ),
    );
    return future;
  }

  Future<ChunkedUploadSessionSnapshot> _initUploadInternal({
    required String uploadId,
    required int generation,
    required String destinationDirectory,
    required String fileName,
    required int expectedSize,
    required bool saveToGallery,
    required bool isImage,
    required int? androidSdkInt,
    required void Function(int savedBytes)? onProgress,
  }) async {
    final existing = _entries[uploadId];
    if (existing != null && !existing.closed) {
      if (existing.finalizing) {
        throw ChunkedUploadBusyException(uploadId);
      }
      return existing.toSnapshot();
    }

    if (expectedSize < 0) {
      throw const ChunkedUploadSizeException('Expected size cannot be negative');
    }

    final useCacheStaging = saveToGallery ||
        destinationDirectory.startsWith('content://') ||
        (androidSdkInt != null && getSdCardPath(destinationDirectory) != null);
    final stagingParent = useCacheStaging
        ? (await _cacheDirectoryProvider())
        : destinationDirectory;
    await Directory(stagingParent).create(recursive: true);

    final safeBase = sanitizePartBaseName(fileName);
    final idHash = sha256.convert(utf8.encode(uploadId)).toString().substring(0, 12);
    final partPath = p.join(stagingParent, '.$safeBase.$idHash.pulsedrop.part');

    // Create staging file and keep the handle open across chunks to avoid repeated open/close syscalls.
    final raf = await File(partPath).open(mode: FileMode.write);

    if (generation != _cleanupGeneration || _abortedInitIds.remove(uploadId)) {
      try {
        await raf.close();
      } catch (_) {}
      await _deletePartFile(partPath);
      throw ChunkedUploadNotFoundException(uploadId);
    }

    final entry = _ChunkedUploadEntry(
      uploadId: uploadId,
      destinationDirectory: destinationDirectory,
      fileName: fileName,
      partPath: partPath,
      expectedSize: expectedSize,
      saveToGallery: saveToGallery,
      isImage: isImage,
      raf: raf,
      androidSdkInt: androidSdkInt,
      onProgress: onProgress,
    );
    _entries[uploadId] = entry;
    _ensureIdleTimer();
    return entry.toSnapshot();
  }

  ChunkedUploadSessionSnapshot? getStatus(String uploadId) {
    final entry = _entries[uploadId];
    if (entry == null || entry.closed) {
      return null;
    }
    if (entry.finalizing) {
      throw ChunkedUploadBusyException(uploadId);
    }
    return entry.toSnapshot();
  }

  Future<int> appendChunk({
    required String uploadId,
    required int offset,
    required Uint8List bytes,
    bool allowOutOfOrder = false,
    void Function(int newBytes)? onBytesCommitted,
  }) async {
    final entry = _entries[uploadId];
    if (entry == null || entry.closed) {
      throw ChunkedUploadNotFoundException(uploadId);
    }
    if (entry.finalizing) {
      throw ChunkedUploadBusyException(uploadId);
    }

    if (offset < 0) {
      throw ChunkedUploadSizeException('Offset cannot be negative: $offset');
    }

    return entry.enqueue(() async {
      if (entry.closed) {
        throw ChunkedUploadNotFoundException(uploadId);
      }
      if (entry.finalizing) {
        throw ChunkedUploadBusyException(uploadId);
      }
      entry.lastActivityAt = DateTime.now();
      if (!allowOutOfOrder && offset != entry.receivedBytes) {
        throw ChunkedUploadOffsetException(
          expectedOffset: entry.receivedBytes,
          actualOffset: offset,
        );
      }
      final nextSize = offset + bytes.length;
      if (nextSize > entry.expectedSize) {
        throw ChunkedUploadSizeException(
          'Chunk exceeds expected size ($nextSize > ${entry.expectedSize})',
        );
      }

      if (bytes.isNotEmpty) {
        final raf = await entry.ensureOpenRaf();
        try {
          await raf.setPosition(offset);
          await raf.writeFrom(bytes);
        } catch (_) {
          if (!allowOutOfOrder) {
            try {
              await raf.truncate(offset);
              await raf.setPosition(offset);
            } catch (_) {}
          }
          rethrow;
        }
        final isContiguousSeq = !entry.hashDirty &&
            entry._intervals.length <= 1 &&
            offset == entry.contiguousPrefixBytes;
        if (isContiguousSeq) {
          entry.hasher.add(bytes);
        } else if (!entry.hashDirty) {
          entry.hashDirty = true;
          entry.hasher.dispose();
        }
        final newlyAdded = entry.newlyCoveredBytes(offset, nextSize);
        entry.mergeInterval(offset, nextSize);
        if (newlyAdded > 0) {
          onBytesCommitted?.call(newlyAdded);
        }
        entry.onProgress?.call(allowOutOfOrder ? entry.totalReceivedBytes : entry.receivedBytes);
      }
      return allowOutOfOrder ? entry.totalReceivedBytes : entry.receivedBytes;
    });
  }

  /// Streams an incoming chunk directly onto the persistent staging handle with 256 KiB coalescing.
  ///
  /// When [allowOutOfOrder] is false (default), enforces sequential offsets and truncates `.part`
  /// back to [offset] on stream error/overflow.
  /// When [allowOutOfOrder] is true, reads concurrently off the network in up to 256 KiB blocks and
  /// serializes each seek+write via [entry.enqueue] while tracking covered byte intervals.
  Future<int> appendChunkStream({
    required String uploadId,
    required int offset,
    required Stream<Uint8List> stream,
    required int maxChunkBytes,
    Future<void> Function()? onChunkTooLarge,
    bool allowOutOfOrder = false,
    void Function(int newBytes)? onBytesCommitted,
  }) async {
    final entry = _entries[uploadId];
    if (entry == null || entry.closed) {
      throw ChunkedUploadNotFoundException(uploadId);
    }
    if (entry.finalizing) {
      throw ChunkedUploadBusyException(uploadId);
    }
    if (offset < 0) {
      throw ChunkedUploadSizeException('Offset cannot be negative: $offset');
    }

    if (allowOutOfOrder) {
      if (offset > entry.expectedSize) {
        throw ChunkedUploadSizeException(
          'Chunk exceeds expected size ($offset > ${entry.expectedSize})',
        );
      }
      final bufferCap = maxChunkBytes < _streamWriteBufferBytes ? maxChunkBytes : _streamWriteBufferBytes;
      final writeBuffer = bufferCap > 0 ? Uint8List(bufferCap) : Uint8List(0);
      var bufferedOffset = 0;
      var chunkBytesRead = 0;
      var writeCursor = offset;
      final stopwatch = Stopwatch()..start();

      Future<void> commitBlock(Uint8List block, int blockStart, int length) async {
        if (length <= 0) {
          return;
        }
        await entry.enqueue(() async {
          if (entry.closed) {
            throw ChunkedUploadNotFoundException(uploadId);
          }
          if (entry.finalizing) {
            throw ChunkedUploadBusyException(uploadId);
          }
          entry.lastActivityAt = DateTime.now();
          final raf = await entry.ensureOpenRaf();
          await raf.setPosition(blockStart);
          await raf.writeFrom(block, 0, length);

          final isContiguousSeq = !entry.hashDirty &&
              entry._intervals.length <= 1 &&
              blockStart == entry.contiguousPrefixBytes;
          if (isContiguousSeq) {
            entry.hasher.add(block, 0, length);
          } else if (!entry.hashDirty) {
            entry.hashDirty = true;
            entry.hasher.dispose();
          }

          final newlyAdded = entry.newlyCoveredBytes(blockStart, blockStart + length);
          entry.mergeInterval(blockStart, blockStart + length);
          if (newlyAdded > 0) {
            onBytesCommitted?.call(newlyAdded);
          }
          if (stopwatch.elapsedMilliseconds >= 80) {
            stopwatch.reset();
            entry.onProgress?.call(entry.totalReceivedBytes);
          }
        });
      }

      Future<void> flushPending() async {
        if (bufferedOffset > 0) {
          final len = bufferedOffset;
          final start = writeCursor;
          bufferedOffset = 0;
          writeCursor += len;
          await commitBlock(writeBuffer, start, len);
        }
      }

      await for (final data in stream) {
        if (data.isEmpty) {
          continue;
        }
        final nextChunkBytes = chunkBytesRead + data.length;
        if (nextChunkBytes > maxChunkBytes) {
          if (onChunkTooLarge != null) {
            try {
              await onChunkTooLarge();
            } catch (_) {}
          }
          throw ChunkedUploadChunkTooLargeException(maxChunkBytes);
        }
        final nextFileBytes = offset + nextChunkBytes;
        if (nextFileBytes > entry.expectedSize) {
          throw ChunkedUploadSizeException(
            'Chunk exceeds expected size ($nextFileBytes > ${entry.expectedSize})',
          );
        }

        if (bufferedOffset == 0 && data.length >= bufferCap) {
          var srcOffset = 0;
          var remaining = data.length;
          while (remaining >= bufferCap && bufferCap > 0) {
            await commitBlock(
              Uint8List.sublistView(data, srcOffset, srcOffset + bufferCap),
              writeCursor,
              bufferCap,
            );
            writeCursor += bufferCap;
            srcOffset += bufferCap;
            remaining -= bufferCap;
          }
          if (remaining > 0) {
            writeBuffer.setRange(0, remaining, data, srcOffset);
            bufferedOffset = remaining;
          }
        } else {
          var srcOffset = 0;
          var remaining = data.length;
          while (remaining > 0) {
            final space = bufferCap - bufferedOffset;
            final toCopy = remaining < space ? remaining : space;
            writeBuffer.setRange(bufferedOffset, bufferedOffset + toCopy, data, srcOffset);
            bufferedOffset += toCopy;
            srcOffset += toCopy;
            remaining -= toCopy;
            if (bufferedOffset == bufferCap) {
              await flushPending();
            }
          }
        }

        chunkBytesRead = nextChunkBytes;
      }

      await flushPending();
      return entry.enqueue(() async {
        if (entry.closed) {
          throw ChunkedUploadNotFoundException(uploadId);
        }
        entry.lastActivityAt = DateTime.now();
        entry.onProgress?.call(entry.totalReceivedBytes);
        return entry.totalReceivedBytes;
      });
    }

    return entry.enqueue(() async {
      if (entry.closed) {
        throw ChunkedUploadNotFoundException(uploadId);
      }
      if (entry.finalizing) {
        throw ChunkedUploadBusyException(uploadId);
      }
      entry.lastActivityAt = DateTime.now();
      if (offset != entry.receivedBytes) {
        throw ChunkedUploadOffsetException(
          expectedOffset: entry.receivedBytes,
          actualOffset: offset,
        );
      }

      final startOffset = entry.receivedBytes;
      final raf = await entry.ensureOpenRaf();
      await raf.setPosition(startOffset);

      var chunkBytesRead = 0;
      var wroteAny = false;
      var hashedAny = false;
      final bufferCap = maxChunkBytes < _streamWriteBufferBytes ? maxChunkBytes : _streamWriteBufferBytes;
      Uint8List? writeBuffer;
      var bufferedOffset = 0;
      final stopwatch = Stopwatch()..start();

      Future<void> flushPending() async {
        if (writeBuffer != null && bufferedOffset > 0) {
          wroteAny = true;
          await raf.writeFrom(writeBuffer, 0, bufferedOffset);
          if (!entry.hashDirty) {
            hashedAny = true;
            entry.hasher.add(writeBuffer, 0, bufferedOffset);
          }
          bufferedOffset = 0;
        }
      }

      try {
        await for (final data in stream) {
          if (data.isEmpty) {
            continue;
          }
          final nextChunkBytes = chunkBytesRead + data.length;
          if (nextChunkBytes > maxChunkBytes) {
            // Flush HTTP 413 before exiting the loop (which cancels HttpRequest and may trigger TCP RST).
            if (onChunkTooLarge != null) {
              try {
                await onChunkTooLarge();
              } catch (_) {}
            }
            throw ChunkedUploadChunkTooLargeException(maxChunkBytes);
          }
          final nextFileBytes = startOffset + nextChunkBytes;
          if (nextFileBytes > entry.expectedSize) {
            throw ChunkedUploadSizeException(
              'Chunk exceeds expected size ($nextFileBytes > ${entry.expectedSize})',
            );
          }

          if (bufferedOffset == 0 && data.length >= bufferCap) {
            wroteAny = true;
            await raf.writeFrom(data);
            if (!entry.hashDirty) {
              hashedAny = true;
              entry.hasher.add(data);
            }
          } else {
            writeBuffer ??= Uint8List(bufferCap);
            var srcOffset = 0;
            var remaining = data.length;
            while (remaining > 0) {
              final space = bufferCap - bufferedOffset;
              final toCopy = remaining < space ? remaining : space;
              writeBuffer.setRange(bufferedOffset, bufferedOffset + toCopy, data, srcOffset);
              bufferedOffset += toCopy;
              srcOffset += toCopy;
              remaining -= toCopy;
              if (bufferedOffset == bufferCap) {
                await flushPending();
              }
            }
          }

          chunkBytesRead = nextChunkBytes;
          if (stopwatch.elapsedMilliseconds >= 80) {
            stopwatch.reset();
            entry.onProgress?.call(startOffset + chunkBytesRead);
          }
        }

        await flushPending();
        final nextEnd = startOffset + chunkBytesRead;
        final newlyAdded = entry.newlyCoveredBytes(startOffset, nextEnd);
        entry.mergeInterval(startOffset, nextEnd);
        if (newlyAdded > 0) {
          onBytesCommitted?.call(newlyAdded);
        }
        entry.onProgress?.call(entry.receivedBytes);
        return entry.receivedBytes;
      } catch (_) {
        if (wroteAny || bufferedOffset > 0) {
          try {
            await raf.truncate(startOffset);
            await raf.setPosition(startOffset);
          } catch (_) {}
        }
        if (hashedAny) {
          entry.hashDirty = true;
          entry.hasher.dispose();
        }
        rethrow;
      }
    });
  }

  Future<String> _computeFileSha256(String path) async {
    final hasher = StreamingSha256();
    final raf = await File(path).open(mode: FileMode.read);
    try {
      final buf = Uint8List(1024 * 1024);
      while (true) {
        final read = await raf.readInto(buf);
        if (read <= 0) {
          break;
        }
        hasher.add(buf, 0, read);
      }
      return hasher.finishHex();
    } catch (_) {
      hasher.dispose();
      rethrow;
    } finally {
      await raf.close();
    }
  }

  Future<ChunkedUploadFinalizedResult> finalize({
    required String uploadId,
    required Set<String> createdDirectories,
    String? expectedSha256,
    FileConflictStrategy conflictStrategy = FileConflictStrategy.rename,
  }) async {
    final entry = _entries[uploadId];
    if (entry == null || entry.closed) {
      throw ChunkedUploadNotFoundException(uploadId);
    }
    if (entry.finalizing) {
      throw ChunkedUploadBusyException(uploadId);
    }

    entry.finalizing = true;
    return entry.enqueue(() async {
      if (entry.closed) {
        throw ChunkedUploadNotFoundException(uploadId);
      }
      entry.closed = true;

      var activePartPath = entry.partPath;
      try {
        await entry.closeRaf();

        if (!entry.isComplete) {
          throw ChunkedUploadSizeException(
            'Incomplete upload: received ${entry.totalReceivedBytes} of ${entry.expectedSize} bytes',
          );
        }

        final physicalLength = await File(entry.partPath).length();
        if (physicalLength != entry.expectedSize) {
          throw ChunkedUploadSizeException(
            'Staging file size mismatch: expected ${entry.expectedSize}, got $physicalLength',
          );
        }

        final actualSha256 = entry.hashDirty
            ? await _computeFileSha256(entry.partPath)
            : entry.hasher.finishHex();

        final normalizedExpected = expectedSha256?.trim().toLowerCase();
        if (normalizedExpected != null && normalizedExpected.isNotEmpty && normalizedExpected != actualSha256) {
          throw ChunkedUploadIntegrityException(
            expected: normalizedExpected,
            actual: actualSha256,
          );
        }

        if (entry.saveToGallery) {
          // Gal inspects the file extension to detect image/video MIME type; rename to original extension first.
          final ext = p.extension(sanitizePartBaseName(entry.fileName));
          final mediaStagingPath = ext.isEmpty
              ? entry.partPath
              : '${entry.partPath}$ext';
          if (mediaStagingPath != entry.partPath) {
            await moveFileSafe(entry.partPath, mediaStagingPath);
            activePartPath = mediaStagingPath;
          }
          try {
            entry.isImage
                ? await Gal.putImage(mediaStagingPath)
                : await Gal.putVideo(mediaStagingPath);
            await _deletePartFile(mediaStagingPath);
            return ChunkedUploadFinalizedResult(
              finalPath: mediaStagingPath,
              savedToGallery: true,
              size: entry.expectedSize,
              sha256: actualSha256,
            );
          } on GalException catch (e) {
            if (e.type != GalExceptionType.notSupportedFormat) {
              await _deletePartFile(mediaStagingPath);
              rethrow;
            }
            // Fall through to save in destinationDirectory using mediaStagingPath.
            final (finalPath, _, _) = await digestFilePathAndPrepareDirectory(
              parentDirectory: entry.destinationDirectory,
              fileName: entry.fileName,
              createdDirectories: createdDirectories,
              reservePath: true,
            );
            try {
              await moveFileSafe(mediaStagingPath, finalPath);
              return ChunkedUploadFinalizedResult(
                finalPath: finalPath,
                savedToGallery: false,
                size: entry.expectedSize,
                sha256: actualSha256,
              );
            } catch (_) {
              await _deletePartFile(mediaStagingPath);
              rethrow;
            } finally {
              releaseReservedDestinationPath(finalPath);
            }
          }
        }

        // Stream directly into SAF if destination is content:// or Android SD card.
        // Skip redundant SHA-256 computation because we already verified actualSha256 above.
        if (entry.destinationDirectory.startsWith('content://') ||
            (entry.androidSdkInt != null && getSdCardPath(entry.destinationDirectory) != null)) {
          final stream = File(entry.partPath).openRead().map((c) => c is Uint8List ? c : Uint8List.fromList(c));
          final (savedToGallery, savedPath) = await saveFile(
            destinationDirectory: entry.destinationDirectory,
            fileName: entry.fileName,
            saveToGallery: false,
            isImage: entry.isImage,
            stream: stream,
            expectedSize: entry.expectedSize,
            computeSha256: false,
            onProgress: (_) {},
            createdDirectories: createdDirectories,
            androidSdkInt: entry.androidSdkInt,
          );
          await _deletePartFile(entry.partPath);
          return ChunkedUploadFinalizedResult(
            finalPath: savedPath ?? entry.partPath,
            savedToGallery: savedToGallery,
            size: entry.expectedSize,
            sha256: actualSha256,
          );
        }

        final effectiveStrategy = conflictStrategy == FileConflictStrategy.overwrite
            ? FileConflictStrategy.overwrite
            : FileConflictStrategy.rename;
        final (finalPath, _, _) = await digestFilePathAndPrepareDirectory(
          parentDirectory: entry.destinationDirectory,
          fileName: entry.fileName,
          createdDirectories: createdDirectories,
          reservePath: true,
          conflictStrategy: effectiveStrategy,
        );
        try {
          await moveFileSafe(
            entry.partPath,
            finalPath,
            overwrite: effectiveStrategy == FileConflictStrategy.overwrite,
          );
        } finally {
          releaseReservedDestinationPath(finalPath);
        }
        return ChunkedUploadFinalizedResult(
          finalPath: finalPath,
          savedToGallery: false,
          size: entry.expectedSize,
          sha256: actualSha256,
        );
      } catch (_) {
        entry.hasher.dispose();
        await entry.closeRaf();
        await _deletePartFile(activePartPath);
        rethrow;
      } finally {
        _entries.remove(uploadId);
        _cancelIdleTimerIfEmpty();
      }
    });
  }

  Future<void> abort(String uploadId) async {
    final inFlight = _initInFlight[uploadId];
    if (inFlight != null) {
      _abortedInitIds.add(uploadId);
    }
    final entry = _entries.remove(uploadId);
    _cancelIdleTimerIfEmpty();
    if (entry == null) {
      if (inFlight != null) {
        try {
          await inFlight;
        } catch (_) {}
        final lateEntry = _entries.remove(uploadId);
        _cancelIdleTimerIfEmpty();
        if (lateEntry != null) {
          await lateEntry.enqueue(() async {
            lateEntry.closed = true;
            lateEntry.hasher.dispose();
            await lateEntry.closeRaf();
            await _deletePartFile(lateEntry.partPath);
          });
        }
      }
      return;
    }
    await entry.enqueue(() async {
      entry.closed = true;
      entry.hasher.dispose();
      await entry.closeRaf();
      await _deletePartFile(entry.partPath);
    });
  }

  Future<int> cleanupStale([Duration maxIdle = defaultIdleTtl, DateTime? now]) async {
    final cutoff = (now ?? DateTime.now()).subtract(maxIdle);
    final staleIds = _entries.values
        .where((e) => !e.closed && !e.finalizing && e.lastActivityAt.isBefore(cutoff))
        .map((e) => e.uploadId)
        .toList();
    for (final id in staleIds) {
      await abort(id);
    }
    _cancelIdleTimerIfEmpty();
    return staleIds.length;
  }

  Future<void> cleanupAll() async {
    _cleanupGeneration++;
    final pendingInFlight = _initInFlight.values.toList();
    final ids = _entries.keys.toList();
    for (final id in ids) {
      await abort(id);
    }
    for (final future in pendingInFlight) {
      try {
        await future;
      } catch (_) {}
    }
    final lateIds = _entries.keys.toList();
    for (final id in lateIds) {
      await abort(id);
    }
    _abortedInitIds.clear();
    _idleCleanupTimer?.cancel();
    _idleCleanupTimer = null;
  }

  Future<void> _deletePartFile(String partPath) async {
    try {
      final f = File(partPath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (e) {
      _logger.warning('Failed to delete partial upload $partPath', e);
    }
  }
}
