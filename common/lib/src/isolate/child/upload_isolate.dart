import 'dart:io';
import 'dart:typed_data';

import 'package:common/isolate.dart';
import 'package:common/model/device.dart';
import 'package:common/src/isolate/child/main.dart';
import 'package:common/src/isolate/child/sync_provider.dart';
import 'package:common/src/isolate/dto/isolate_task.dart';
import 'package:common/src/isolate/dto/isolate_task_result.dart';
import 'package:common/src/isolate/dto/send_to_isolate_data.dart';
import 'package:common/src/task/upload/http_upload.dart';
import 'package:common/util/stream.dart';
import 'package:meta/meta.dart';
import 'package:refena/refena.dart';

sealed class BaseHttpUploadTask {}

class HttpUploadSetContentStreamResolverTask implements BaseHttpUploadTask {
  final UriContentStreamResolver resolver;

  HttpUploadSetContentStreamResolverTask({
    required this.resolver,
  });
}

class HttpUploadTask implements BaseHttpUploadTask {
  final String? remoteSessionId;
  final String remoteFileToken;
  final String fileId;
  final String? filePath;
  final List<int>? fileBytes;
  final String mime;
  final int fileSize;
  final Device device;

  HttpUploadTask({
    required this.remoteSessionId,
    required this.remoteFileToken,
    required this.fileId,
    required this.filePath,
    required this.fileBytes,
    required this.mime,
    required this.fileSize,
    required this.device,
  });
}

class HttpUploadCancelTask implements BaseHttpUploadTask {
  final int taskId;

  HttpUploadCancelTask({required this.taskId});
}

/// Map of cancel tokens for each task.
/// Task ID -> CancelToken
final _cancelTokenProvider = Provider((ref) => <int, CustomCancelToken>{});

abstract class UriContentStreamResolver {
  /// Separate initialization method to create instance in the child isolate.
  /// Cannot reference the RootIsolateToken class because it is not part of Dart.
  void init({required Object? rootIsolateToken});

  /// Resolves the content stream for the given URI.
  Stream<Uint8List> resolve(Uri uri);
}

UriContentStreamResolver? _uriContentStreamResolver;

const _uploadReadChunkSize = 1024 * 1024; // 1 MiB streaming chunk size (16x fewer syscalls/FFI hops than 64 KiB default)
const _singleReadThreshold = 256 * 1024; // Files <= 256 KiB are read in a single async operation
const _progressReportIntervalMs = 80; // Throttle cross-isolate progress events (~12.5 Hz)

Stream<Uint8List> _openOptimizedFileStream(String path, int expectedSize, CustomCancelToken cancelToken) async* {
  final file = File(path);
  if (expectedSize >= 0 && expectedSize <= _singleReadThreshold) {
    final bytes = await file.readAsBytes();
    if (bytes.isNotEmpty) {
      yield bytes;
    }
    return;
  }

  final raf = await file.open(mode: FileMode.read);
  var canceled = false;
  cancelToken.addListener(() {
    canceled = true;
  });
  try {
    while (!canceled) {
      final chunk = await raf.read(_uploadReadChunkSize);
      if (chunk.isEmpty) {
        break;
      }
      yield chunk;
    }
  } finally {
    await raf.close();
  }
}

@internal
Future<void> setupHttpUploadIsolate(
  Stream<SendToIsolateData<IsolateTask<BaseHttpUploadTask>>> receiveFromMain,
  void Function(IsolateTaskStreamResult<double>) sendToMain,
  InitialData initialData,
) async {
  await setupChildIsolateHelper(
    debugLabel: 'HttpUploadIsolate',
    receiveFromMain: receiveFromMain,
    sendToMain: sendToMain,
    initialData: initialData,
    handler: (ref, task) async {
      final HttpUploadTask uploadTask;
      switch (task.data) {
        case HttpUploadSetContentStreamResolverTask task:
          final rootIsolateToken = ref.read(syncProvider).rootIsolateToken;
          task.resolver.init(
            rootIsolateToken: rootIsolateToken,
          );
          _uriContentStreamResolver = task.resolver;
          return;
        case HttpUploadTask task:
          uploadTask = task;
          break;
        case HttpUploadCancelTask task:
          final cancelToken = ref.read(_cancelTokenProvider).remove(task.taskId);
          cancelToken?.cancel();
          return;
      }

      final cancelToken = CustomCancelToken();
      ref.read(_cancelTokenProvider)[task.id] = cancelToken;

      final bool isContentUri =
          uploadTask.filePath != null && _uriContentStreamResolver != null && uploadTask.filePath!.startsWith('content://');
      final (contentController, contentSubscription) =
          isContentUri ? _uriContentStreamResolver!.resolve(Uri.parse(uploadTask.filePath!)).digested() : (null, null);

      final Stream<List<int>> payloadStream;
      if (isContentUri) {
        payloadStream = contentController!.stream;
      } else if (uploadTask.filePath != null) {
        payloadStream = _openOptimizedFileStream(uploadTask.filePath!, uploadTask.fileSize, cancelToken);
      } else {
        payloadStream = Stream.fromIterable([uploadTask.fileBytes!]);
      }

      final progressTimer = Stopwatch()..start();

      try {
        await ref.read(httpUploadProvider).upload(
              stream: payloadStream,
              contentLength: uploadTask.fileSize,
              contentType: uploadTask.mime,
              target: uploadTask.device,
              remoteSessionId: uploadTask.remoteSessionId,
              fileId: uploadTask.fileId,
              token: uploadTask.remoteFileToken,
              onSendProgress: (progress) {
                // Skip redundant 1.0 event since IsolateTaskStreamResult.done immediately follows
                // and triggers final 100% progress on the main isolate.
                if (progress < 1.0 && progressTimer.elapsedMilliseconds >= _progressReportIntervalMs) {
                  progressTimer.reset();
                  sendToMain(IsolateTaskStreamResult.event(
                    id: task.id,
                    data: progress,
                  ));
                }
              },
              cancelToken: cancelToken,
            );

        sendToMain(IsolateTaskStreamResult.done(
          id: task.id,
        ));
      } catch (e) {
        sendToMain(IsolateTaskStreamResult.error(
          id: task.id,
          error: e.toString(),
        ));
      } finally {
        ref.read(_cancelTokenProvider).remove(task.id);

        // Close the stream if it is still open
        // ignore: unawaited_futures
        contentController?.close();

        // Cancel the subscription if it is still open
        // ignore: unawaited_futures
        contentSubscription?.cancel();
      }
    },
  );
}
