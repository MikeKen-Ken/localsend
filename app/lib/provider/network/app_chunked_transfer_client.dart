import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:common/api_route_builder.dart';
import 'package:common/model/device.dart';
import 'package:common/model/dto/prepare_upload_request_dto.dart';
import 'package:common/model/dto/prepare_upload_response_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:rhttp/rhttp.dart';
import 'package:uri_content/uri_content.dart';

/// App-to-App files larger than 16 MiB use chunked resumable transfer when both peers support it.
const int kAppChunkedResumeThresholdBytes = 16 * 1024 * 1024;

/// Minimum file size for pre-hashing SHA-256 on sender when peer supports instant skip.
const int kAppSha256PrehashMinBytes = 1024 * 1024;

const int _sha256ReadBufferBytes = 1024 * 1024;
const Duration _progressThrottle = Duration(milliseconds: 80);

/// Computes lowercase hex SHA-256 for a local disk file in a background isolate.
/// Top-level function ensures the isolate closure captures only [filePath] (no outer async context).
Future<String> computeFileSha256InIsolate(String filePath) {
  return Isolate.run(() => computeFileSha256(filePath));
}

/// Computes lowercase hex SHA-256 for a local disk file using [StreamingSha256].
/// Intended to run inside `Isolate.run`.
Future<String> computeFileSha256(String filePath) async {
  final hasher = StreamingSha256();
  final raf = await File(filePath).open(mode: FileMode.read);
  try {
    final buf = Uint8List(_sha256ReadBufferBytes);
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

class AppPrepareUploadResult {
  final int statusCode;
  final PrepareUploadResponseDto? response;

  const AppPrepareUploadResult({
    required this.statusCode,
    this.response,
  });
}

/// Handles PulseDrop capability probing, prepare-upload, chunked resume, and pause calls
/// over [RhttpClient] (preserving TLS client certificates for HTTPS peers).
class AppChunkedTransferClient {
  final RhttpClient? Function() _clientProvider;
  final UriContent _uriContent;

  AppChunkedTransferClient({
    required RhttpClient? Function() clientProvider,
    UriContent? uriContent,
  })  : _clientProvider = clientProvider,
        _uriContent = uriContent ?? UriContent();

  RhttpClient _requireClient() {
    final client = _clientProvider();
    if (client == null) {
      throw StateError('RhttpClient unavailable');
    }
    return client;
  }

  /// Fast capability probe against `GET /api/localsend/v2/info` with [timeout].
  /// Returns `null` silently on vanilla LocalSend v2 peers, timeouts, or errors.
  Future<PulseDropCapabilities?> probeCapabilities(
    Device target, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final ip = target.ip;
    if (ip == null || ip.isEmpty || target.port <= 0) {
      return null;
    }
    final client = _clientProvider();
    if (client == null) {
      return null;
    }

    final cancelToken = CancelToken();
    final timer = Timer(timeout, () {
      unawaited(cancelToken.cancel());
    });
    try {
      final url = ApiRoute.info.target(target);
      final response = await client.get(
        url,
        cancelToken: cancelToken,
      );
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final rawCaps = decoded['pulsedrop'];
      if (rawCaps is! Map) {
        return null;
      }
      return PulseDropCapabilities.fromJson(Map<String, dynamic>.from(rawCaps));
    } catch (_) {
      return null;
    } finally {
      timer.cancel();
    }
  }

  Future<AppPrepareUploadResult> prepareUpload({
    required Device target,
    required PrepareUploadRequestDto payload,
    String? pin,
    CancelToken? cancelToken,
  }) async {
    final client = _requireClient();
    final url = ApiRoute.prepareUpload.target(
      target,
      query: pin != null ? {'pin': pin} : null,
    );
    final response = await client.post(
      url,
      body: HttpBody.json(payload.toJson()),
      cancelToken: cancelToken,
    );

    if (response.statusCode == 204 || response.body.trim().isEmpty) {
      return AppPrepareUploadResult(statusCode: response.statusCode);
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return AppPrepareUploadResult(
      statusCode: response.statusCode,
      response: PrepareUploadResponseDto.fromJson(decoded),
    );
  }

  Future<int> getUploadStatus({
    required Device target,
    required String remoteSessionId,
    required String fileId,
    required String token,
    CancelToken? cancelToken,
  }) async {
    final client = _requireClient();
    final url = ApiRoute.uploadStatus.target(
      target,
      query: {
        'sessionId': remoteSessionId,
        'fileId': fileId,
        'token': token,
      },
    );
    final response = await client.get(url, cancelToken: cancelToken);
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return (decoded['receivedBytes'] as num?)?.toInt() ?? 0;
  }

  Stream<List<int>> _openSliceStream({
    required String? filePath,
    required List<int>? fileBytes,
    required int start,
    required int end,
  }) async* {
    if (fileBytes != null) {
      if (end > start) {
        yield Uint8List.sublistView(
          fileBytes is Uint8List ? fileBytes : Uint8List.fromList(fileBytes),
          start,
          end,
        );
      }
      return;
    }

    if (filePath == null) {
      throw StateError('Missing file path and bytes for chunked upload');
    }

    if (filePath.startsWith('content://')) {
      final length = end - start;
      var skipped = 0;
      var emitted = 0;
      await for (final chunk in _uriContent.getContentStream(Uri.parse(filePath))) {
        if (emitted >= length) {
          break;
        }
        var offsetInChunk = 0;
        if (skipped < start) {
          final needSkip = start - skipped;
          if (chunk.length <= needSkip) {
            skipped += chunk.length;
            continue;
          }
          offsetInChunk = needSkip;
          skipped = start;
        }
        final available = chunk.length - offsetInChunk;
        final toTake = min(available, length - emitted);
        if (toTake > 0) {
          yield offsetInChunk == 0 && toTake == chunk.length
              ? chunk
              : chunk.sublist(offsetInChunk, offsetInChunk + toTake);
          emitted += toTake;
        }
      }
      return;
    }

    await for (final chunk in File(filePath).openRead(start, end)) {
      yield chunk;
    }
  }

  Future<void> uploadChunkedFile({
    required Device target,
    required String remoteSessionId,
    required String fileId,
    required String token,
    required String? filePath,
    required List<int>? fileBytes,
    required int fileSize,
    int chunkSize = kDefaultWebUploadChunkSize,
    String? expectedSha256,
    required void Function(double progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final client = _requireClient();
    final effectiveChunkSize = chunkSize > 0 ? min(chunkSize, kDefaultWebUploadChunkSize) : kDefaultWebUploadChunkSize;

    var offset = await getUploadStatus(
      target: target,
      remoteSessionId: remoteSessionId,
      fileId: fileId,
      token: token,
      cancelToken: cancelToken,
    );
    offset = offset.clamp(0, fileSize);
    if (fileSize > 0 && offset > 0) {
      onProgress((offset / fileSize).clamp(0.0, 1.0));
    }

    var lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);
    var resyncAttempts = 0;

    while (offset < fileSize) {
      if (cancelToken != null && cancelToken.state != CancelState.idle) {
        throw const AppTransferCanceledException();
      }
      final end = min(offset + effectiveChunkSize, fileSize);
      final sliceLength = end - offset;
      final chunkUrl = ApiRoute.uploadChunk.target(
        target,
        query: {
          'sessionId': remoteSessionId,
          'fileId': fileId,
          'token': token,
          'offset': '$offset',
        },
      );

      try {
        final response = await client.requestText(
          method: HttpMethod.post,
          url: chunkUrl,
          headers: HttpHeaders.rawMap({
            'Content-Type': 'application/octet-stream',
            'Content-Length': '$sliceLength',
          }),
          body: HttpBody.stream(
            _openSliceStream(
              filePath: filePath,
              fileBytes: fileBytes,
              start: offset,
              end: end,
            ),
            length: sliceLength,
          ),
          onSendProgress: (sent, _) {
            if (fileSize <= 0) {
              return;
            }
            final now = DateTime.now();
            if (now.difference(lastProgressAt) >= _progressThrottle) {
              lastProgressAt = now;
              onProgress(((offset + sent) / fileSize).clamp(0.0, 1.0));
            }
          },
          cancelToken: cancelToken,
        );

        resyncAttempts = 0;
        final decoded = jsonDecode(response.body);
        final serverReceived = decoded is Map ? (decoded['receivedBytes'] as num?)?.toInt() : null;
        offset = serverReceived ?? end;
        if (fileSize > 0) {
          onProgress((offset / fileSize).clamp(0.0, 1.0));
        }
      } on RhttpStatusCodeException catch (e) {
        if (e.statusCode == 409 && resyncAttempts < 3) {
          resyncAttempts++;
          final body = e.body;
          int? serverReceived;
          if (body is String && body.isNotEmpty) {
            try {
              final decoded = jsonDecode(body);
              if (decoded is Map) {
                serverReceived = (decoded['receivedBytes'] as num?)?.toInt();
              }
            } catch (_) {}
          }
          if (serverReceived != null && serverReceived >= 0 && serverReceived <= fileSize) {
            offset = serverReceived;
            if (fileSize > 0) {
              onProgress((offset / fileSize).clamp(0.0, 1.0));
            }
            continue;
          }
        }
        rethrow;
      }
    }

    if (cancelToken != null && cancelToken.state != CancelState.idle) {
      throw const AppTransferCanceledException();
    }

    // SimpleServer.postJson requires Content-Type: application/json with a valid JSON body (always {}).
    final finishUrl = ApiRoute.uploadFinish.target(
      target,
      query: {
        'sessionId': remoteSessionId,
        'fileId': fileId,
        'token': token,
      },
    );
    await client.post(
      finishUrl,
      body: HttpBody.json(
        expectedSha256 != null && expectedSha256.isNotEmpty
            ? <String, dynamic>{'sha256': expectedSha256}
            : <String, dynamic>{},
      ),
      cancelToken: cancelToken,
    );
    onProgress(1.0);
  }

  Future<void> pauseSession({
    required Device target,
    required String remoteSessionId,
  }) async {
    final client = _clientProvider();
    if (client == null) {
      return;
    }
    final cancelToken = CancelToken();
    final timer = Timer(const Duration(milliseconds: 1500), () {
      unawaited(cancelToken.cancel());
    });
    try {
      final url = ApiRoute.pause.target(
        target,
        query: {'sessionId': remoteSessionId},
      );
      await client.post(url, cancelToken: cancelToken);
    } catch (_) {
      // Best-effort pause notification.
    } finally {
      timer.cancel();
    }
  }
}

class AppTransferCanceledException implements Exception {
  const AppTransferCanceledException();
}
