import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:legalize/legalize.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/content_uri_helper.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:logging/logging.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:saf_stream/saf_stream.dart';
import 'package:saf_stream/saf_stream_platform_interface.dart';

final _logger = Logger('FileSaver');

final _saf = SafStream();

const int _maxWriteBufferBytes = 1024 * 1024; // 1 MiB write coalescing buffer
const int _atomicSmallFileThreshold = 256 * 1024; // <= 256 KiB written in a single C++ IO thread shot

/// In-flight destination paths reserved synchronously across concurrent transfers
/// to eliminate TOCTOU race overwrites when multiple uploads share a file name.
final Set<String> _reservedDestinationPaths = <String>{};

String _normalizeReservationKey(String path) {
  final normalized = p.normalize(path);
  if (Platform.isWindows || Platform.isMacOS) {
    return normalized.toLowerCase();
  }
  return normalized;
}

void _releaseReservedPath(String path) {
  if (path.startsWith('content://')) {
    return;
  }
  _reservedDestinationPaths.remove(_normalizeReservationKey(path));
}

Future<RandomAccessFile> _openFileForWriteSelfHealing(
  File file,
  Set<String> createdDirectories,
) async {
  try {
    return await file.open(mode: FileMode.write);
  } on PathNotFoundException {
    final normalizedDir = _normalizeReservationKey(file.parent.path);
    createdDirectories.remove(normalizedDir);
    await file.parent.create(recursive: true);
    createdDirectories.add(normalizedDir);
    return file.open(mode: FileMode.write);
  }
}

Future<void> _writeFileBytesSelfHealing(
  File file,
  Uint8List payload,
  Set<String> createdDirectories,
) async {
  try {
    await file.writeAsBytes(payload, flush: false);
  } on PathNotFoundException {
    final normalizedDir = _normalizeReservationKey(file.parent.path);
    createdDirectories.remove(normalizedDir);
    await file.parent.create(recursive: true);
    createdDirectories.add(normalizedDir);
    await file.writeAsBytes(payload, flush: false);
  }
}

/// Moves [sourcePath] to [targetPath], falling back to streaming copy + delete
/// when [File.rename] fails across different volumes/filesystems (EXDEV / ERROR_NOT_SAME_DEVICE).
Future<void> moveFileSafe(
  String sourcePath,
  String targetPath, {
  Future<File> Function(File source, String target)? renameOverride,
}) async {
  final sourceFile = File(sourcePath);
  try {
    if (renameOverride != null) {
      await renameOverride(sourceFile, targetPath);
    } else {
      await sourceFile.rename(targetPath);
    }
    return;
  } on PathNotFoundException catch (e) {
    final targetParent = File(targetPath).parent;
    if (await sourceFile.exists() && !await targetParent.exists()) {
      await targetParent.create(recursive: true);
      if (renameOverride != null) {
        await renameOverride(sourceFile, targetPath);
      } else {
        await sourceFile.rename(targetPath);
      }
      return;
    }
    _logger.info('Direct rename failed ($e); falling back to cross-volume stream copy -> $targetPath');
  } on FileSystemException catch (e) {
    _logger.info('Direct rename failed ($e); falling back to cross-volume stream copy -> $targetPath');
  }

  final expectedLength = await sourceFile.length();
  final inRaf = await sourceFile.open(mode: FileMode.read);
  // Stage into a sibling temporary file first so an interrupted cross-volume copy never clobbers an existing targetPath
  final stagingPath = '$targetPath.part.${DateTime.now().microsecondsSinceEpoch}';
  final stagingFile = File(stagingPath);
  RandomAccessFile? outRaf;
  var copied = 0;
  try {
    await stagingFile.parent.create(recursive: true);
    outRaf = await stagingFile.open(mode: FileMode.write);
    final buf = Uint8List(min(_maxWriteBufferBytes, max(64 * 1024, expectedLength)));
    while (true) {
      final read = await inRaf.readInto(buf);
      if (read <= 0) {
        break;
      }
      await outRaf.writeFrom(buf, 0, read);
      copied += read;
    }
    await outRaf.close();
    outRaf = null;
    await inRaf.close();

    if (copied != expectedLength) {
      throw FileSystemException(
        'Cross-volume copy size mismatch ($copied != $expectedLength)',
        stagingPath,
      );
    }
    await stagingFile.rename(targetPath);
    await sourceFile.delete();
  } catch (_) {
    try {
      await outRaf?.close();
    } catch (_) {}
    try {
      await inRaf.close();
    } catch (_) {}
    try {
      if (await stagingFile.exists()) {
        await stagingFile.delete();
      }
    } catch (_) {}
    rethrow;
  }
}

/// Saves file from [stream] to [destinationDirectory] with [fileName].
///
/// When [expectedSize] is provided, strictly enforces exact byte-count integrity:
/// - Aborts immediately if incoming bytes exceed [expectedSize] (prevents disk exhaustion);
/// - Treats premature EOF (`savedBytes != expectedSize`) as a failed transfer and removes partial data.
///
/// When [saveToGallery] is true:
/// - Saves to cache directory first, then transfers to OS gallery (Photos/Videos)
/// - If format is unsupported (see https://github.com/natsuk4ze/gal/wiki/Formats),
///   moves the cached file to [destinationDirectory] safely (including across volumes)
///
/// [onProgress] is called every 100ms with the number of bytes saved.
///
/// When [expectedSha256] is provided, the computed SHA-256 digest is verified after
/// transfer completion (mismatch deletes the saved file and throws [FileSystemException]).
/// When [onSha256Computed] is provided, it receives the lowercase hex SHA-256 digest.
Future<(bool, String?)> saveFile({
  required String destinationDirectory,
  required String fileName,
  required bool saveToGallery,
  required bool isImage,
  required Stream<Uint8List> stream,
  required void Function(int) onProgress,
  required Set<String> createdDirectories,
  int? expectedSize,
  String? expectedSha256,
  void Function(String sha256Hex)? onSha256Computed,
  bool computeSha256 = true,
  int? androidSdkInt,
  DateTime? lastModified,
  DateTime? lastAccessed,
}) async {
  final parentDirectory = saveToGallery ? await getCacheDirectory() : destinationDirectory;

  final (destinationPath, documentUri, finalName) = await _digestFilePathAndPrepareDirectory(
    parentDirectory: parentDirectory,
    fileName: fileName,
    createdDirectories: createdDirectories,
    reservePath: true,
  );

  try {
    // When saveToGallery is enabled, cache directory is used so SAF is not needed
    if (!saveToGallery && androidSdkInt != null) {
      SafWriteStreamInfo? safInfo;

      if (documentUri != null || destinationPath.startsWith('content://')) {
        _logger.info('Using SAF to save file to ${documentUri ?? destinationPath} as $finalName');
        safInfo = await _saf.startWriteStream(
          documentUri ?? destinationPath,
          finalName,
          lookupMimeType(finalName) ?? (isImage ? 'image/*' : '*/*'),
        );
      } else {
        final sdCardPath = getSdCardPath(destinationPath);
        if (sdCardPath != null) {
          final uriString = ContentUriHelper.encodeTreeUri(sdCardPath.path.parentPath());
          _logger.info('Using SAF to save file to $uriString');
          safInfo = await _saf.startWriteStream(
            'content://com.android.externalstorage.documents/tree/${sdCardPath.sdCardId}:$uriString',
            finalName,
            lookupMimeType(finalName) ?? (isImage ? 'image/*' : '*/*'),
          );
        }
      }

      if (safInfo != null) {
        final sessionID = safInfo.session;
        final safDocUri = safInfo.fileResult.uri.toString();
        return await _saveFile(
          destinationPath: destinationPath,
          saveToGallery: saveToGallery,
          destinationDirectory: destinationDirectory,
          fileName: fileName,
          createdDirectories: createdDirectories,
          isImage: isImage,
          stream: stream,
          expectedSize: expectedSize,
          expectedSha256: expectedSha256,
          onSha256Computed: onSha256Computed,
          computeSha256: computeSha256,
          onProgress: onProgress,
          writeAsync: (data, offset, length) async {
            final slice = (offset == 0 && length == data.length) ? data : Uint8List.sublistView(data, offset, offset + length);
            await _saf.writeChunk(sessionID, slice);
          },
          close: () async {
            await _saf.endWriteStream(sessionID);
          },
          abort: () async {
            try {
              await _saf.endWriteStream(sessionID);
            } catch (_) {}
            try {
              await android_channel.deleteDocumentUri(uri: safDocUri);
            } catch (e) {
              _logger.warning('Could not delete partial SAF document', e);
            }
          },
        );
      }
    }

    final file = File(destinationPath);

    // Fast path for small files (<= 256 KiB): buffer in memory while draining socket without blocking,
    // then commit open + write + close in a single atomic C++ IO thread task (3x fewer thread hops).
    if (expectedSize != null && expectedSize >= 0 && expectedSize <= _atomicSmallFileThreshold) {
      return await _saveSmallFileAtomically(
        file: file,
        destinationPath: destinationPath,
        saveToGallery: saveToGallery,
        destinationDirectory: destinationDirectory,
        fileName: fileName,
        createdDirectories: createdDirectories,
        isImage: isImage,
        stream: stream,
        expectedSize: expectedSize,
        expectedSha256: expectedSha256,
        onSha256Computed: onSha256Computed,
        computeSha256: computeSha256,
        onProgress: onProgress,
        lastModified: lastModified,
        lastAccessed: lastAccessed,
      );
    }

    final raf = await _openFileForWriteSelfHealing(file, createdDirectories);
    var rafClosed = false;
    return await _saveFile(
      destinationPath: destinationPath,
      saveToGallery: saveToGallery,
      destinationDirectory: destinationDirectory,
      fileName: fileName,
      createdDirectories: createdDirectories,
      isImage: isImage,
      stream: stream,
      expectedSize: expectedSize,
      expectedSha256: expectedSha256,
      onSha256Computed: onSha256Computed,
      computeSha256: computeSha256,
      onProgress: onProgress,
      writeAsync: (data, offset, length) async {
        await raf.writeFrom(data, offset, offset + length);
      },
      close: () async {
        if (!rafClosed) {
          rafClosed = true;
          await raf.close();
        }
        if (lastModified != null) {
          try {
            await file.setLastModified(lastModified);
          } catch (_) {}
        }
        if (lastAccessed != null) {
          try {
            await file.setLastAccessed(lastAccessed);
          } catch (_) {}
        }
      },
    );
  } finally {
    _releaseReservedPath(destinationPath);
  }
}

Future<(bool, String?)> _saveSmallFileAtomically({
  required File file,
  required String destinationPath,
  required bool saveToGallery,
  required String destinationDirectory,
  required String fileName,
  required Set<String> createdDirectories,
  required bool isImage,
  required Stream<Uint8List> stream,
  required int expectedSize,
  required String? expectedSha256,
  required void Function(String sha256Hex)? onSha256Computed,
  required bool computeSha256,
  required void Function(int) onProgress,
  required DateTime? lastModified,
  required DateTime? lastAccessed,
}) async {
  try {
    Uint8List? singleChunk;
    Uint8List? assembled;
    var savedBytes = 0;

    await for (final event in stream) {
      if (event.isEmpty) {
        continue;
      }
      final nextBytes = savedBytes + event.length;
      if (nextBytes > expectedSize) {
        throw FileSystemException(
          'Received more bytes ($nextBytes) than expected ($expectedSize)',
          destinationPath,
        );
      }

      if (savedBytes == 0 && nextBytes == expectedSize) {
        singleChunk = event;
      } else {
        if (assembled == null) {
          assembled = Uint8List(expectedSize);
          if (singleChunk != null) {
            assembled.setRange(0, savedBytes, singleChunk);
            singleChunk = null;
          }
        }
        assembled.setRange(savedBytes, nextBytes, event);
      }
      savedBytes = nextBytes;
    }

    if (savedBytes != expectedSize) {
      throw FileSystemException(
        'Incomplete file transfer: received $savedBytes of $expectedSize bytes',
        destinationPath,
      );
    }

    final payload = singleChunk ?? assembled ?? Uint8List(0);
    final normalizedExpected = expectedSha256?.trim().toLowerCase();
    final needHash = computeSha256 || (normalizedExpected != null && normalizedExpected.isNotEmpty) || onSha256Computed != null;
    if (needHash) {
      final hasher = StreamingSha256();
      hasher.add(payload);
      final actualSha256 = hasher.finishHex();
      if (normalizedExpected != null && normalizedExpected.isNotEmpty && normalizedExpected != actualSha256) {
        throw FileSystemException(
          'SHA-256 mismatch: expected $normalizedExpected, got $actualSha256',
          destinationPath,
        );
      }
      onSha256Computed?.call(actualSha256);
    }

    await _writeFileBytesSelfHealing(file, payload, createdDirectories);

    if (lastModified != null) {
      try {
        await file.setLastModified(lastModified);
      } catch (_) {}
    }
    if (lastAccessed != null) {
      try {
        await file.setLastAccessed(lastAccessed);
      } catch (_) {}
    }

    if (saveToGallery) {
      try {
        isImage ? await Gal.putImage(destinationPath) : await Gal.putVideo(destinationPath);
        await file.delete();
        onProgress(savedBytes);
        return (true, null);
      } on GalException catch (e) {
        if (e.type == GalExceptionType.notSupportedFormat) {
          final (fallbackPath, _, _) = await _digestFilePathAndPrepareDirectory(
            parentDirectory: destinationDirectory,
            fileName: fileName,
            createdDirectories: createdDirectories,
            reservePath: true,
          );
          try {
            await moveFileSafe(destinationPath, fallbackPath);
            onProgress(savedBytes);
            return (false, fallbackPath);
          } finally {
            _releaseReservedPath(fallbackPath);
          }
        }
        rethrow;
      }
    }

    onProgress(savedBytes);
    return (false, destinationPath);
  } catch (_) {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
    rethrow;
  }
}

Future<(bool, String?)> _saveFile({
  required String destinationPath,
  required bool saveToGallery,
  required String destinationDirectory,
  required String fileName,
  required Set<String> createdDirectories,
  required bool isImage,
  required Stream<Uint8List> stream,
  required int? expectedSize,
  required String? expectedSha256,
  required void Function(String sha256Hex)? onSha256Computed,
  required bool computeSha256,
  required void Function(int) onProgress,
  required Future<void> Function(Uint8List data, int offset, int length) writeAsync,
  required Future<void> Function() close,
  Future<void> Function()? abort,
}) async {
  final normalizedExpected = expectedSha256?.trim().toLowerCase();
  final needHash = computeSha256 || (normalizedExpected != null && normalizedExpected.isNotEmpty) || onSha256Computed != null;
  final StreamingSha256? hasher = needHash ? StreamingSha256() : null;
  var hashClosed = false;
  try {
    int savedBytes = 0;
    final stopwatch = Stopwatch()..start();

    // Allocate coalescing buffer lazily and size-proportionally (0 allocation for single-chunk small files)
    final int bufferCap = expectedSize != null
        ? (expectedSize <= 0 ? 0 : min(_maxWriteBufferBytes, expectedSize))
        : _maxWriteBufferBytes;
    Uint8List? writeBuffer;
    int bufferedOffset = 0;

    await for (final event in stream) {
      if (event.isEmpty) {
        continue;
      }

      final nextSavedBytes = savedBytes + event.length;
      if (expectedSize != null && nextSavedBytes > expectedSize) {
        throw FileSystemException(
          'Received more bytes ($nextSavedBytes) than expected ($expectedSize)',
          destinationPath,
        );
      }

      hasher?.add(event);

      if (bufferedOffset == 0 && (event.length >= bufferCap || event.length == expectedSize)) {
        // Fast zero-copy direct write when chunk already fills buffer or is the entire small file
        await writeAsync(event, 0, event.length);
      } else {
        writeBuffer ??= Uint8List(bufferCap);
        var srcOffset = 0;
        var remaining = event.length;
        while (remaining > 0) {
          final space = bufferCap - bufferedOffset;
          final toCopy = remaining < space ? remaining : space;
          writeBuffer.setRange(bufferedOffset, bufferedOffset + toCopy, event, srcOffset);
          bufferedOffset += toCopy;
          srcOffset += toCopy;
          remaining -= toCopy;

          if (bufferedOffset == bufferCap) {
            await writeAsync(writeBuffer, 0, bufferedOffset);
            bufferedOffset = 0;
          }
        }
      }

      savedBytes = nextSavedBytes;
      if (stopwatch.elapsedMilliseconds >= 100) {
        stopwatch.reset();
        onProgress(savedBytes);
      }
    }

    if (expectedSize != null && savedBytes != expectedSize) {
      throw FileSystemException(
        'Incomplete file transfer: received $savedBytes of $expectedSize bytes',
        destinationPath,
      );
    }

    if (writeBuffer != null && bufferedOffset > 0) {
      await writeAsync(writeBuffer, 0, bufferedOffset);
      bufferedOffset = 0;
    }

    if (hasher != null) {
      hashClosed = true;
      final actualSha256 = hasher.finishHex();
      if (normalizedExpected != null && normalizedExpected.isNotEmpty && normalizedExpected != actualSha256) {
        throw FileSystemException(
          'SHA-256 mismatch: expected $normalizedExpected, got $actualSha256',
          destinationPath,
        );
      }
      onSha256Computed?.call(actualSha256);
    }

    await close();

    if (saveToGallery) {
      try {
        isImage ? await Gal.putImage(destinationPath) : await Gal.putVideo(destinationPath);
        await File(destinationPath).delete();
        onProgress(savedBytes);
        return (true, null);
      } on GalException catch (e) {
        if (e.type == GalExceptionType.notSupportedFormat) {
          _logger.info('File format not supported by gallery, moving to destination directory');

          final (fallbackPath, _, _) = await _digestFilePathAndPrepareDirectory(
            parentDirectory: destinationDirectory,
            fileName: fileName,
            createdDirectories: createdDirectories,
            reservePath: true,
          );

          try {
            _logger.info('Moving file from $destinationPath to $fallbackPath');
            await moveFileSafe(destinationPath, fallbackPath);
            onProgress(savedBytes);
            return (false, fallbackPath);
          } finally {
            _releaseReservedPath(fallbackPath);
          }
        }
        rethrow;
      }
    }

    onProgress(savedBytes); // always emit final event
    return (false, destinationPath); // Saved to destination (not gallery)
  } catch (_) {
    if (!hashClosed) {
      hasher?.dispose();
    }
    try {
      await (abort ?? close)();
      if (!destinationPath.startsWith('content://')) {
        final partial = File(destinationPath);
        if (await partial.exists()) {
          await partial.delete();
        }
      }
    } catch (e) {
      _logger.warning('Could not delete partial file', e);
    }
    rethrow;
  }
}

void releaseReservedDestinationPath(String path) => _releaseReservedPath(path);

/// If there is a file with the same name, then it appends a number to its file name.
Future<(String, String?, String)> digestFilePathAndPrepareDirectory({
  required String parentDirectory,
  required String fileName,
  required Set<String> createdDirectories,
  bool reservePath = false,
}) {
  return _digestFilePathAndPrepareDirectory(
    parentDirectory: parentDirectory,
    fileName: fileName,
    createdDirectories: createdDirectories,
    reservePath: reservePath,
  );
}

Future<(String, String?, String)> _digestFilePathAndPrepareDirectory({
  required String parentDirectory,
  required String fileName,
  required Set<String> createdDirectories,
  required bool reservePath,
}) async {
  fileName = fileName.normalizeRelativePath();
  if (parentDirectory.startsWith('content://')) {
    final String documentUri;
    if (fileName.contains('/')) {
      try {
        await android_channel.createMissingDirectoriesAndroid(
          parentUri: parentDirectory,
          fileName: fileName,
          createdDirectories: createdDirectories,
        );
      } catch (e) {
        _logger.warning('Could not create missing directories', e);
      }
      documentUri = ContentUriHelper.convertTreeUriToDocumentUri(treeUri: parentDirectory, suffix: fileName.parentPath());
    } else {
      // root directory
      documentUri = ContentUriHelper.convertTreeUriToDocumentUri(treeUri: parentDirectory, suffix: null);
    }

    // destinationUri is for the history
    // documentUri is for SAF to save the file, it should point to the parent directory
    final destinationUri = ContentUriHelper.convertTreeUriToDocumentUri(treeUri: parentDirectory, suffix: fileName);
    return (destinationUri, documentUri, p.basename(fileName));
  }

  final actualFileName = legalizeFilename(p.basename(fileName), os: Platform.operatingSystem);
  final fileNameParts = p.split(fileName);
  final dir = p.joinAll([parentDirectory, ...fileNameParts.take(fileNameParts.length - 1)]);

  if (fileNameParts.length > 1) {
    // Check path traversal
    if (!p.isWithin(parentDirectory, dir) && p.normalize(parentDirectory) != p.normalize(dir)) {
      throw 'Path traversal detected';
    }

    final normalizedDir = _normalizeReservationKey(dir);
    if (!createdDirectories.contains(normalizedDir)) {
      try {
        await Directory(dir).create(recursive: true);
        createdDirectories.add(normalizedDir);
      } catch (e) {
        _logger.warning('Could not create directory', e);
      }
    }
  }

  String destinationPath;
  int counter = 1;
  while (true) {
    destinationPath = counter == 1 ? p.join(dir, actualFileName) : p.join(dir, actualFileName.withCount(counter));
    counter++;
    final key = _normalizeReservationKey(destinationPath);
    if (!_reservedDestinationPaths.add(key)) {
      continue;
    }
    final bool exists;
    try {
      exists = await File(destinationPath).exists();
    } catch (_) {
      _reservedDestinationPaths.remove(key);
      rethrow;
    }
    if (exists) {
      _reservedDestinationPaths.remove(key);
      continue;
    }
    if (!reservePath) {
      _reservedDestinationPaths.remove(key);
    }
    break;
  }
  return (destinationPath, null, p.basename(destinationPath));
}

final _sdCardPathRegex = RegExp(r'^/storage/([A-Fa-f0-9]{4}-[A-Fa-f0-9]{4})/(.*)$');

class SdCardPath {
  final String sdCardId;
  final String path;

  SdCardPath(this.sdCardId, this.path);
}

/// Checks if the [path] is on the SD card and returns the SD card path.
/// Returns `null` if the [path] is not on the SD card.
/// Only works on Android.
SdCardPath? getSdCardPath(String path) {
  final match = _sdCardPathRegex.firstMatch(path);
  if (match == null) {
    return null;
  }
  return SdCardPath(match.group(1)!, match.group(2)!);
}
