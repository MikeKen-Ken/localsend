import 'package:common/model/device.dart';
import 'package:common/model/session_status.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:localsend_app/model/state/send/sending_file.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';

part 'send_session_state.mapper.dart';

@MappableClass()
class SendSessionState with SendSessionStateMappable implements SessionState {
  final String sessionId;
  final String? remoteSessionId; // v2
  final bool background;

  @override
  final SessionStatus status;

  final Device target;
  final Map<String, SendingFile> files; // file id as key

  @override
  final int? startTime;

  @override
  final int? endTime;

  final List<SendingTask>? sendingTasks; // deprecated: active tasks are tracked in SendNotifier._sendingTasks
  final String? errorMessage;
  final int totalBytes;
  final int finishedCount;
  final int failedCount;
  final bool supportsChunkedResume;
  final List<String> emptyDirectories;

  const SendSessionState({
    required this.sessionId,
    required this.remoteSessionId,
    required this.background,
    required this.status,
    required this.target,
    required this.files,
    required this.startTime,
    required this.endTime,
    this.sendingTasks,
    required this.errorMessage,
    this.totalBytes = 0,
    this.finishedCount = 0,
    this.failedCount = 0,
    this.supportsChunkedResume = false,
    this.emptyDirectories = const [],
  });

  /// Custom toString() to avoid printing the bytes.
  /// The default toString() does not respect the overridden toString() of
  /// SendingFile.
  @override
  String toString() {
    return 'SendSessionState(sessionId: $sessionId, remoteSessionId: $remoteSessionId, background: $background, status: $status, target: $target, files: $files, startTime: $startTime, endTime: $endTime, sendingTasks: $sendingTasks, errorMessage: $errorMessage, totalBytes: $totalBytes, finishedCount: $finishedCount, failedCount: $failedCount, supportsChunkedResume: $supportsChunkedResume, emptyDirectories: $emptyDirectories)';
  }
}

class SendingTask {
  final int isolateIndex;
  final int taskId;

  SendingTask({
    required this.isolateIndex,
    required this.taskId,
  });
}
