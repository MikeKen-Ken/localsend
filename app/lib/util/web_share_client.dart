import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/dto/receive_request_response_dto.dart';
import 'package:common/model/file_conflict_strategy.dart';
import 'package:crypto/crypto.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/native/file_saver.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:localsend_app/util/web_share_url.dart';
import 'package:path/path.dart' as p;

class WebSharePrepareResult {
  final int statusCode;
  final ReceiveRequestResponseDto? response;
  final String? message;

  const WebSharePrepareResult({
    required this.statusCode,
    this.response,
    this.message,
  });
}

class WebSharePausedException implements Exception {
  const WebSharePausedException();
}

class WebShareCanceledException implements Exception {
  const WebShareCanceledException();
}

class WebShareClient {
  final Map<String, String> _etagsByPartPath = {};

  HttpClient _createClient(String scheme) {
    final client = HttpClient();
    if (scheme == 'https') {
      client.badCertificateCallback = (_, __, ___) => true;
    }
    return client;
  }

  Future<WebSharePrepareResult> prepareDownload(
    WebShareUrl url, {
    String? pin,
  }) async {
    final client = _createClient(url.scheme);
    try {
      final uri = url.prepareDownloadUri(pinOverride: pin);
      final request = await client.postUrl(uri);
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        return WebSharePrepareResult(
          statusCode: 200,
          response: ReceiveRequestResponseDtoMapper.fromJson(jsonDecode(body) as Map<String, dynamic>),
        );
      }

      String? message;
      try {
        final json = jsonDecode(body) as Map<String, dynamic>;
        message = json['message'] as String?;
      } catch (_) {
        message = body.isNotEmpty ? body : null;
      }

      return WebSharePrepareResult(
        statusCode: response.statusCode,
        message: message,
      );
    } on SocketException catch (e) {
      return WebSharePrepareResult(statusCode: 0, message: e.message);
    } on HttpException catch (e) {
      return WebSharePrepareResult(statusCode: 0, message: e.message);
    } finally {
      client.close(force: true);
    }
  }

  Stream<Uint8List> downloadStream(
    WebShareUrl url, {
    required String sessionId,
    required String fileId,
  }) async* {
    final client = _createClient(url.scheme);
    final uri = url.downloadUri(sessionId: sessionId, fileId: fileId);
    try {
      final request = await client.getUrl(uri);
      final response = await request.close();

      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})', uri: uri);
      }

      final expectedLength = response.contentLength;
      var receivedBytes = 0;
      await for (final chunk in response) {
        if (chunk.isEmpty) {
          continue;
        }
        receivedBytes += chunk.length;
        if (expectedLength >= 0 && receivedBytes > expectedLength) {
          throw HttpException(
            'Download exceeded Content-Length ($receivedBytes > $expectedLength)',
            uri: uri,
          );
        }
        yield chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      }

      if (expectedLength >= 0 && receivedBytes != expectedLength) {
        throw HttpException(
          'Incomplete download: received $receivedBytes of $expectedLength bytes',
          uri: uri,
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Downloads a shared file to [destinationDirectory].
  ///
  /// For regular local filesystem targets larger than 16 MiB (or when [forceRangeResume] is true),
  /// stages into a `.pulsedrop.part` file and uses HTTP `Range` / `If-Range` 206 resume (with clean
  /// `200 OK` fallback when server ignores Range or ETag changes).
  Future<({String? finalPath, bool paused})> downloadFileResumable({
    required WebShareUrl url,
    required String sessionId,
    required String fileId,
    required String destinationDirectory,
    required String fileName,
    required bool isImage,
    required int? expectedSize,
    required String? expectedSha256,
    required Set<String> createdDirectories,
    required int? androidSdkInt,
    DateTime? lastModified,
    DateTime? lastAccessed,
    required void Function(int savedBytes) onProgress,
    bool Function()? isPaused,
    bool Function()? isCanceled,
    FileConflictStrategy conflictStrategy = FileConflictStrategy.rename,
    bool forceRangeResume = false,
  }) async {
    final canUseRangeStaging = !destinationDirectory.startsWith('content://') &&
        (androidSdkInt == null || getSdCardPath(destinationDirectory) == null) &&
        (forceRangeResume || (expectedSize != null && expectedSize > kAppChunkedResumeThresholdBytes));

    if (!canUseRangeStaging) {
      final stream = downloadStream(url, sessionId: sessionId, fileId: fileId).map((chunk) {
        if (isPaused?.call() == true) {
          throw const WebSharePausedException();
        }
        if (isCanceled?.call() == true) {
          throw const WebShareCanceledException();
        }
        return chunk;
      });
      try {
        final (_, savedPath) = await saveFile(
          destinationDirectory: destinationDirectory,
          fileName: fileName,
          saveToGallery: false,
          isImage: isImage,
          stream: stream,
          expectedSize: expectedSize != null && expectedSize >= 0 ? expectedSize : null,
          expectedSha256: expectedSha256,
          onProgress: onProgress,
          lastModified: lastModified,
          lastAccessed: lastAccessed,
          androidSdkInt: androidSdkInt,
          createdDirectories: createdDirectories,
          conflictStrategy: conflictStrategy,
        );
        return (finalPath: savedPath, paused: false);
      } on WebSharePausedException {
        return (finalPath: null, paused: true);
      }
    }

    final safeBase = ChunkedUploadStore.sanitizePartBaseName(fileName);
    final idHash = sha256.convert(utf8.encode('${sessionId}_$fileId')).toString().substring(0, 12);
    await Directory(destinationDirectory).create(recursive: true);
    final partPath = p.join(destinationDirectory, '.$safeBase.$idHash.pulsedrop.part');
    final partFile = File(partPath);

    var existingOffset = await partFile.exists() ? await partFile.length() : 0;
    if (expectedSize != null && existingOffset > expectedSize) {
      existingOffset = 0;
      await partFile.writeAsBytes(const [], flush: false);
    }

    if (expectedSize != null && expectedSize > 0 && existingOffset == expectedSize) {
      final finalizedPath = await _finalizePartFile(
        partPath: partPath,
        destinationDirectory: destinationDirectory,
        fileName: fileName,
        expectedSha256: expectedSha256,
        createdDirectories: createdDirectories,
        conflictStrategy: conflictStrategy,
        lastModified: lastModified,
        lastAccessed: lastAccessed,
      );
      _etagsByPartPath.remove(partPath);
      onProgress(expectedSize);
      return (finalPath: finalizedPath, paused: false);
    }

    final client = _createClient(url.scheme);
    final uri = url.downloadUri(sessionId: sessionId, fileId: fileId);
    RandomAccessFile? raf;
    try {
      final request = await client.getUrl(uri);
      if (existingOffset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingOffset-');
        final cachedEtag = _etagsByPartPath[partPath];
        if (cachedEtag != null && cachedEtag.isNotEmpty) {
          request.headers.set(HttpHeaders.ifRangeHeader, cachedEtag);
        }
      }

      final response = await request.close();
      final responseEtag = response.headers.value(HttpHeaders.etagHeader);
      if (responseEtag != null && responseEtag.isNotEmpty) {
        _etagsByPartPath[partPath] = responseEtag;
      }

      int startOffset = 0;
      final RandomAccessFile openRaf;
      if (response.statusCode == HttpStatus.partialContent) {
        final contentRange = response.headers.value(HttpHeaders.contentRangeHeader);
        final parsedStart = _parseContentRangeStart(contentRange);
        if (parsedStart != null && parsedStart == existingOffset) {
          startOffset = existingOffset;
          // Use writeOnlyAppend (NOT writeOnly, which truncates the existing partial file to 0!).
          openRaf = await partFile.open(mode: FileMode.writeOnlyAppend);
          raf = openRaf;
          await openRaf.setPosition(startOffset);
          if (startOffset > 0) {
            onProgress(startOffset);
          }
        } else {
          // Unexpected Content-Range start; restart cleanly from 0.
          await response.drain<void>();
          throw HttpException('Unexpected Content-Range header: $contentRange', uri: uri);
        }
      } else if (response.statusCode == HttpStatus.ok) {
        startOffset = 0;
        openRaf = await partFile.open(mode: FileMode.write);
        raf = openRaf;
      } else if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          expectedSize != null &&
          existingOffset == expectedSize) {
        await response.drain<void>();
        final finalizedPath = await _finalizePartFile(
          partPath: partPath,
          destinationDirectory: destinationDirectory,
          fileName: fileName,
          expectedSha256: expectedSha256,
          createdDirectories: createdDirectories,
          conflictStrategy: conflictStrategy,
          lastModified: lastModified,
          lastAccessed: lastAccessed,
        );
        _etagsByPartPath.remove(partPath);
        onProgress(expectedSize);
        return (finalPath: finalizedPath, paused: false);
      } else {
        await response.drain<void>();
        throw HttpException('Download failed (${response.statusCode})', uri: uri);
      }

      var savedBytes = startOffset;
      final expectedChunkLen = response.contentLength;
      var receivedInResponse = 0;
      var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);

      await for (final chunk in response) {
        if (isPaused?.call() == true) {
          await openRaf.close();
          raf = null;
          client.close(force: true);
          return (finalPath: null, paused: true);
        }
        if (isCanceled?.call() == true) {
          throw const WebShareCanceledException();
        }
        if (chunk.isEmpty) {
          continue;
        }
        receivedInResponse += chunk.length;
        if (expectedChunkLen >= 0 && receivedInResponse > expectedChunkLen) {
          throw HttpException(
            'Download exceeded Content-Length ($receivedInResponse > $expectedChunkLen)',
            uri: uri,
          );
        }
        final nextTotal = savedBytes + chunk.length;
        if (expectedSize != null && expectedSize >= 0 && nextTotal > expectedSize) {
          throw FileSystemException(
            'Download exceeded expected size ($nextTotal > $expectedSize)',
            partPath,
          );
        }
        await openRaf.writeFrom(chunk);
        savedBytes = nextTotal;
        final now = DateTime.now();
        if (now.difference(lastProgressAt).inMilliseconds >= 80) {
          lastProgressAt = now;
          onProgress(savedBytes);
        }
      }

      await openRaf.close();
      raf = null;

      if (expectedChunkLen >= 0 && receivedInResponse != expectedChunkLen) {
        throw HttpException(
          'Incomplete download: received $receivedInResponse of $expectedChunkLen bytes',
          uri: uri,
        );
      }
      if (expectedSize != null && expectedSize >= 0 && savedBytes != expectedSize) {
        throw FileSystemException(
          'Incomplete download: saved $savedBytes of $expectedSize bytes',
          partPath,
        );
      }

      final finalizedPath = await _finalizePartFile(
        partPath: partPath,
        destinationDirectory: destinationDirectory,
        fileName: fileName,
        expectedSha256: expectedSha256,
        createdDirectories: createdDirectories,
        conflictStrategy: conflictStrategy,
        lastModified: lastModified,
        lastAccessed: lastAccessed,
      );
      _etagsByPartPath.remove(partPath);
      onProgress(savedBytes);
      return (finalPath: finalizedPath, paused: false);
    } on WebShareCanceledException {
      await _cleanupPart(raf, partFile);
      _etagsByPartPath.remove(partPath);
      rethrow;
    } catch (_) {
      try {
        await raf?.close();
      } catch (_) {}
      // Keep .part file on transient/pause failures so user can resume unless canceled or corrupt.
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _cleanupPart(RandomAccessFile? raf, File partFile) async {
    try {
      await raf?.close();
    } catch (_) {}
    try {
      if (await partFile.exists()) {
        await partFile.delete();
      }
    } catch (_) {}
  }

  Future<String> _finalizePartFile({
    required String partPath,
    required String destinationDirectory,
    required String fileName,
    required String? expectedSha256,
    required Set<String> createdDirectories,
    required FileConflictStrategy conflictStrategy,
    DateTime? lastModified,
    DateTime? lastAccessed,
  }) async {
    final normalizedExpected = expectedSha256?.trim().toLowerCase();
    if (normalizedExpected != null && normalizedExpected.isNotEmpty) {
      final hasher = StreamingSha256();
      final raf = await File(partPath).open(mode: FileMode.read);
      try {
        final buf = Uint8List(1024 * 1024);
        while (true) {
          final read = await raf.readInto(buf);
          if (read <= 0) {
            break;
          }
          hasher.add(buf, 0, read);
        }
        final actual = hasher.finishHex();
        if (actual != normalizedExpected) {
          await raf.close();
          try {
            await File(partPath).delete();
          } catch (_) {}
          throw FileSystemException(
            'SHA-256 mismatch: expected $normalizedExpected, got $actual',
            partPath,
          );
        }
      } catch (_) {
        hasher.dispose();
        rethrow;
      } finally {
        try {
          await raf.close();
        } catch (_) {}
      }
    }

    final effectiveStrategy = conflictStrategy == FileConflictStrategy.overwrite
        ? FileConflictStrategy.overwrite
        : FileConflictStrategy.rename;
    final (finalPath, _, _) = await digestFilePathAndPrepareDirectory(
      parentDirectory: destinationDirectory,
      fileName: fileName,
      createdDirectories: createdDirectories,
      reservePath: true,
      conflictStrategy: effectiveStrategy,
    );
    try {
      await moveFileSafe(
        partPath,
        finalPath,
        overwrite: effectiveStrategy == FileConflictStrategy.overwrite,
      );
      final targetFile = File(finalPath);
      if (lastModified != null) {
        try {
          await targetFile.setLastModified(lastModified);
        } catch (_) {}
      }
      if (lastAccessed != null) {
        try {
          await targetFile.setLastAccessed(lastAccessed);
        } catch (_) {}
      }
      return finalPath;
    } finally {
      releaseReservedDestinationPath(finalPath);
    }
  }

  static int? _parseContentRangeStart(String? header) {
    if (header == null) {
      return null;
    }
    final match = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', caseSensitive: false).firstMatch(header.trim());
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(1)!);
  }
}
