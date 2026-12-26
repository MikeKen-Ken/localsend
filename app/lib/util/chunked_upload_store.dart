import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:convert/convert.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _logger = Logger('ChunkedUploadStore');

const int kDefaultWebUploadChunkSize = 8 * 1024 * 1024; // 8 MiB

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

  const ChunkedUploadSessionSnapshot({
    required this.uploadId,
    required this.fileName,
    required this.partPath,
    required this.expectedSize,
    required this.receivedBytes,
  });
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

  int receivedBytes = 0;
  AccumulatorSink<Digest> digestSink = AccumulatorSink<Digest>();
  late ByteConversionSink hashInput = sha256.startChunkedConversion(digestSink);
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
    this.androidSdkInt,
    this.onProgress,
  });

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
      receivedBytes: receivedBytes,
    );
  }
}

/// Manages 8 MB chunked resumable browser uploads via same-volume `.pulsedrop.part` staging files.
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

  static String sanitizePartBaseName(String rawName) {
    final base = p.basename(rawName.trim());
    final cleaned = base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
    return cleaned.isEmpty ? 'upload.bin' : cleaned;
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
            _initInFlight.remove(uploadId);
          }
        },
        onError: (Object _, StackTrace __) {
          if (_initInFlight[uploadId] == future) {
            _initInFlight.remove(uploadId);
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

    // Create empty staging file immediately so disk permissions/path issues surface at init.
    final raf = await File(partPath).open(mode: FileMode.write);
    await raf.close();

    if (generation != _cleanupGeneration || _abortedInitIds.remove(uploadId)) {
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
  }) async {
    final entry = _entries[uploadId];
    if (entry == null || entry.closed) {
      throw ChunkedUploadNotFoundException(uploadId);
    }
    if (entry.finalizing) {
      throw ChunkedUploadBusyException(uploadId);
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
      final nextSize = entry.receivedBytes + bytes.length;
      if (nextSize > entry.expectedSize) {
        throw ChunkedUploadSizeException(
          'Chunk exceeds expected size ($nextSize > ${entry.expectedSize})',
        );
      }

      if (bytes.isNotEmpty) {
        final raf = await File(entry.partPath).open(mode: FileMode.append);
        try {
          await raf.writeFrom(bytes);
        } finally {
          await raf.close();
        }
        entry.hashInput.add(bytes);
        entry.receivedBytes = nextSize;
        entry.onProgress?.call(nextSize);
      }
      return entry.receivedBytes;
    });
  }

  Future<ChunkedUploadFinalizedResult> finalize({
    required String uploadId,
    required Set<String> createdDirectories,
    String? expectedSha256,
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
        if (entry.receivedBytes != entry.expectedSize) {
          throw ChunkedUploadSizeException(
            'Incomplete upload: received ${entry.receivedBytes} of ${entry.expectedSize} bytes',
          );
        }

        entry.hashInput.close();
        final actualSha256 = entry.digestSink.events.single.toString();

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
              size: entry.receivedBytes,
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
                size: entry.receivedBytes,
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
        if (entry.destinationDirectory.startsWith('content://') ||
            (entry.androidSdkInt != null && getSdCardPath(entry.destinationDirectory) != null)) {
          final stream = File(entry.partPath).openRead().map((c) => c is Uint8List ? c : Uint8List.fromList(c));
          final (savedToGallery, savedPath) = await saveFile(
            destinationDirectory: entry.destinationDirectory,
            fileName: entry.fileName,
            saveToGallery: false,
            isImage: entry.isImage,
            stream: stream,
            expectedSize: entry.receivedBytes,
            onProgress: (_) {},
            createdDirectories: createdDirectories,
            androidSdkInt: entry.androidSdkInt,
          );
          await _deletePartFile(entry.partPath);
          return ChunkedUploadFinalizedResult(
            finalPath: savedPath ?? entry.partPath,
            savedToGallery: savedToGallery,
            size: entry.receivedBytes,
            sha256: actualSha256,
          );
        }

        final (finalPath, _, _) = await digestFilePathAndPrepareDirectory(
          parentDirectory: entry.destinationDirectory,
          fileName: entry.fileName,
          createdDirectories: createdDirectories,
          reservePath: true,
        );
        try {
          await moveFileSafe(entry.partPath, finalPath);
        } finally {
          releaseReservedDestinationPath(finalPath);
        }
        return ChunkedUploadFinalizedResult(
          finalPath: finalPath,
          savedToGallery: false,
          size: entry.receivedBytes,
          sha256: actualSha256,
        );
      } catch (_) {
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
            try {
              lateEntry.hashInput.close();
            } catch (_) {}
            await _deletePartFile(lateEntry.partPath);
          });
        }
      }
      return;
    }
    await entry.enqueue(() async {
      entry.closed = true;
      try {
        entry.hashInput.close();
      } catch (_) {}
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
