import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/network/app_chunked_transfer_client.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/util/chunked_upload_store.dart';
import 'package:localsend_app/util/native/native_hash.dart';
import 'package:uri_content/uri_content.dart';

class WebReceiveTargetInfo {
  final String receiverAlias;
  final bool requirePin;
  final bool autoAccept;
  final int? remainingUses;
  final int? maxUses;

  const WebReceiveTargetInfo({
    required this.receiverAlias,
    required this.requirePin,
    required this.autoAccept,
    this.remainingUses,
    this.maxUses,
  });
}

class WebReceiveInfoResult {
  final int statusCode;
  final WebReceiveTargetInfo? info;
  final String? reason;
  final String? message;

  const WebReceiveInfoResult({
    required this.statusCode,
    this.info,
    this.reason,
    this.message,
  });
}

class WebReceivePrepareResult {
  final int statusCode;
  final String? sessionId;
  final Map<String, String> fileTokens;
  final bool messageAccepted;
  final String? reason;
  final String? message;

  const WebReceivePrepareResult({
    required this.statusCode,
    this.sessionId,
    this.fileTokens = const {},
    this.messageAccepted = false,
    this.reason,
    this.message,
  });
}

class WebReceiveClient {
  HttpClient _createClient(String scheme) {
    final client = HttpClient();
    if (scheme == 'https') {
      client.badCertificateCallback = (_, __, ___) => true;
    }
    return client;
  }

  Uri _buildUri({
    required String scheme,
    required String host,
    required int port,
    required String path,
    required String token,
    Map<String, String>? extraQuery,
  }) {
    return Uri(
      scheme: scheme,
      host: host,
      port: port,
      path: path,
      queryParameters: {
        'token': token,
        ...?extraQuery,
      },
    );
  }

  Future<WebReceiveInfoResult> fetchInfo({
    required String scheme,
    required String host,
    required int port,
    required String token,
  }) async {
    final client = _createClient(scheme);
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceiveInfoRoute,
        token: token,
      );
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final json = _tryDecodeMap(body);

      if (res.statusCode == 200 && json != null) {
        return WebReceiveInfoResult(
          statusCode: 200,
          info: WebReceiveTargetInfo(
            receiverAlias: (json['receiverAlias'] as String?) ?? host,
            requirePin: json['requirePin'] == true,
            autoAccept: json['autoAccept'] == true,
            remainingUses: (json['remainingUses'] as num?)?.toInt(),
            maxUses: (json['maxUses'] as num?)?.toInt(),
          ),
        );
      }

      return WebReceiveInfoResult(
        statusCode: res.statusCode,
        reason: json?['reason'] as String?,
        message: json?['message'] as String?,
      );
    } on SocketException catch (e) {
      return WebReceiveInfoResult(statusCode: 0, message: e.message);
    } on HttpException catch (e) {
      return WebReceiveInfoResult(statusCode: 0, message: e.message);
    } finally {
      client.close(force: true);
    }
  }

  Future<WebReceivePrepareResult> prepareUpload({
    required String scheme,
    required String host,
    required int port,
    required String token,
    required String senderName,
    List<({String id, CrossFile file})>? files,
    String? messageText,
    String? pin,
    void Function(void Function() abort)? onAbortReady,
  }) async {
    final client = _createClient(scheme);
    var aborted = false;
    onAbortReady?.call(() {
      aborted = true;
      client.close(force: true);
    });
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceivePrepareUploadRoute,
        token: token,
        extraQuery: {
          if (pin != null && pin.isNotEmpty) 'pin': pin,
        },
      );
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'senderName': senderName,
          if (messageText != null) 'message': messageText,
          if (files != null)
            'files': files
                .map(
                  (item) => {
                    'id': item.id,
                    'fileName': item.file.name,
                    'size': item.file.size,
                  },
                )
                .toList(),
        }),
      );

      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final json = _tryDecodeMap(body);

      if (res.statusCode == 200 && json != null) {
        final rawFiles = (json['files'] as Map?) ?? const {};
        return WebReceivePrepareResult(
          statusCode: 200,
          sessionId: json['sessionId'] as String?,
          fileTokens: rawFiles.map((k, v) => MapEntry(k.toString(), v.toString())),
          messageAccepted: json['messageAccepted'] == true,
        );
      }

      return WebReceivePrepareResult(
        statusCode: res.statusCode,
        reason: json?['reason'] as String?,
        message: json?['message'] as String?,
      );
    } on SocketException catch (e) {
      if (aborted) {
        return const WebReceivePrepareResult(statusCode: 0, reason: 'canceled', message: 'Canceled');
      }
      return WebReceivePrepareResult(statusCode: 0, message: e.message);
    } on HttpException catch (e) {
      if (aborted) {
        return const WebReceivePrepareResult(statusCode: 0, reason: 'canceled', message: 'Canceled');
      }
      return WebReceivePrepareResult(statusCode: 0, message: e.message);
    } on HandshakeException catch (e) {
      if (aborted) {
        return const WebReceivePrepareResult(statusCode: 0, reason: 'canceled', message: 'Canceled');
      }
      return WebReceivePrepareResult(statusCode: 0, message: e.message);
    } catch (e) {
      if (aborted) {
        return const WebReceivePrepareResult(statusCode: 0, reason: 'canceled', message: 'Canceled');
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> uploadFile({
    required String scheme,
    required String host,
    required int port,
    required String token,
    required String sessionId,
    required String fileId,
    required String fileToken,
    required CrossFile file,
    void Function(int sentBytes)? onProgress,
    bool Function()? isCanceled,
  }) async {
    final client = _createClient(scheme);
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceiveUploadRoute,
        token: token,
        extraQuery: {
          'sessionId': sessionId,
          'fileId': fileId,
          'fileToken': fileToken,
        },
      );
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.binary;
      req.headers.contentLength = file.size;

      final Stream<List<int>> source;
      if (file.bytes != null) {
        source = Stream.fromIterable([file.bytes!]);
      } else if (file.path != null && file.path!.startsWith('content://')) {
        source = UriContent().getContentStream(Uri.parse(file.path!));
      } else if (file.path != null) {
        source = File(file.path!).openRead();
      } else {
        throw StateError('File has neither bytes nor path: ${file.name}');
      }

      var sent = 0;
      await for (final chunk in source) {
        if (isCanceled?.call() == true) {
          throw const _UploadCanceledException();
        }
        req.add(chunk);
        sent += chunk.length;
        onProgress?.call(sent);
      }

      final res = await req.close();
      await res.drain<void>();
      if (res.statusCode != 200) {
        throw HttpException('Upload failed (${res.statusCode})', uri: uri);
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Streams a file in 8 MiB chunks via `/upload-status`, `/upload-chunk`, and `/upload-finish`.
  /// Returns `true` when finalized, or `false` if paused cleanly via [isPaused].
  Future<bool> uploadFileChunked({
    required String scheme,
    required String host,
    required int port,
    required String token,
    required String sessionId,
    required String fileId,
    required String fileToken,
    required CrossFile file,
    int chunkSize = kDefaultWebUploadChunkSize,
    void Function(int sentBytes)? onProgress,
    bool Function()? isPaused,
    bool Function()? isCanceled,
  }) async {
    final effectiveChunkSize = chunkSize > 0 ? min(chunkSize, kDefaultWebUploadChunkSize) : kDefaultWebUploadChunkSize;
    var offset = await _fetchUploadStatus(
      scheme: scheme,
      host: host,
      port: port,
      token: token,
      sessionId: sessionId,
      fileId: fileId,
      fileToken: fileToken,
    );
    offset = offset.clamp(0, file.size);
    if (offset > 0) {
      onProgress?.call(offset);
    }

    final sha256Hex = await _computeCrossFileSha256(file);
    var resyncAttempts = 0;

    while (offset < file.size) {
      if (isPaused?.call() == true) {
        return false;
      }
      if (isCanceled?.call() == true) {
        throw const _UploadCanceledException();
      }

      final end = min(offset + effectiveChunkSize, file.size);
      final sliceLength = end - offset;
      final client = _createClient(scheme);
      try {
        final uri = _buildUri(
          scheme: scheme,
          host: host,
          port: port,
          path: webReceiveUploadChunkRoute,
          token: token,
          extraQuery: {
            'sessionId': sessionId,
            'fileId': fileId,
            'fileToken': fileToken,
            'offset': '$offset',
          },
        );
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.binary;
        req.headers.contentLength = sliceLength;

        var sentInChunk = 0;
        await for (final chunk in _openCrossFileSlice(file, start: offset, end: end)) {
          if (isPaused?.call() == true) {
            return false;
          }
          if (isCanceled?.call() == true) {
            throw const _UploadCanceledException();
          }
          req.add(chunk);
          sentInChunk += chunk.length;
          onProgress?.call(offset + sentInChunk);
        }

        final res = await req.close();
        final body = await res.transform(utf8.decoder).join();
        final json = _tryDecodeMap(body);

        if (res.statusCode == 409 && resyncAttempts < 3) {
          resyncAttempts++;
          final serverReceived = (json?['receivedBytes'] as num?)?.toInt();
          if (serverReceived != null && serverReceived >= 0 && serverReceived <= file.size) {
            offset = serverReceived;
            onProgress?.call(offset);
            continue;
          }
        }
        if (res.statusCode != 200) {
          throw HttpException(
            json?['message'] as String? ?? 'Chunk upload failed (${res.statusCode})',
            uri: uri,
          );
        }

        resyncAttempts = 0;
        offset = (json?['receivedBytes'] as num?)?.toInt() ?? end;
        onProgress?.call(offset);
      } finally {
        client.close(force: true);
      }
    }

    if (isPaused?.call() == true) {
      return false;
    }
    if (isCanceled?.call() == true) {
      throw const _UploadCanceledException();
    }

    final client = _createClient(scheme);
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceiveUploadFinishRoute,
        token: token,
        extraQuery: {
          'sessionId': sessionId,
          'fileId': fileId,
          'fileToken': fileToken,
        },
      );
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode(
          sha256Hex != null ? <String, dynamic>{'sha256': sha256Hex} : <String, dynamic>{},
        ),
      );
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        final json = _tryDecodeMap(body);
        throw HttpException(
          json?['message'] as String? ?? 'Upload finish failed (${res.statusCode})',
          uri: uri,
        );
      }
      onProgress?.call(file.size);
      return true;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _fetchUploadStatus({
    required String scheme,
    required String host,
    required int port,
    required String token,
    required String sessionId,
    required String fileId,
    required String fileToken,
  }) async {
    final client = _createClient(scheme);
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceiveUploadStatusRoute,
        token: token,
        extraQuery: {
          'sessionId': sessionId,
          'fileId': fileId,
          'fileToken': fileToken,
        },
      );
      final req = await client.getUrl(uri);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw HttpException('Upload status failed (${res.statusCode})', uri: uri);
      }
      final json = _tryDecodeMap(body);
      return (json?['receivedBytes'] as num?)?.toInt() ?? 0;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _computeCrossFileSha256(CrossFile file) async {
    if (file.bytes != null) {
      final hasher = StreamingSha256();
      hasher.add(file.bytes is Uint8List ? file.bytes! as Uint8List : Uint8List.fromList(file.bytes!));
      return hasher.finishHex();
    }
    if (file.path != null && !file.path!.startsWith('content://')) {
      return computeFileSha256InIsolate(file.path!);
    }
    return null;
  }

  Stream<List<int>> _openCrossFileSlice(
    CrossFile file, {
    required int start,
    required int end,
  }) async* {
    if (file.bytes != null) {
      if (end > start) {
        final raw = file.bytes!;
        yield Uint8List.sublistView(raw is Uint8List ? raw : Uint8List.fromList(raw), start, end);
      }
      return;
    }
    final path = file.path;
    if (path == null) {
      throw StateError('File has neither bytes nor path: ${file.name}');
    }
    if (path.startsWith('content://')) {
      final length = end - start;
      var skipped = 0;
      var emitted = 0;
      await for (final chunk in UriContent().getContentStream(Uri.parse(path))) {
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

    await for (final chunk in File(path).openRead(start, end)) {
      yield chunk;
    }
  }

  Future<void> cancelSession({
    required String scheme,
    required String host,
    required int port,
    required String token,
    required String sessionId,
  }) async {
    final client = _createClient(scheme);
    try {
      final uri = _buildUri(
        scheme: scheme,
        host: host,
        port: port,
        path: webReceiveCancelRoute,
        token: token,
        extraQuery: {'sessionId': sessionId},
      );
      final req = await client.postUrl(uri);
      final res = await req.close();
      await res.drain<void>();
    } catch (_) {
      // Best-effort cancellation.
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic>? _tryDecodeMap(String body) {
    if (body.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

class _UploadCanceledException implements Exception {
  const _UploadCanceledException();
}
