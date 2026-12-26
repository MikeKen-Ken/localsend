import 'dart:async';

import 'package:common/model/dto/file_dto.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// A provider holding the progress of the send/receive process.
/// Maintains an O(1) incremental byte accumulator per session to avoid O(N) folds
/// across thousands of files on every UI frame, and coalesces intermediate UI
/// notifications to at most ~30 Hz (leading + trailing).
final progressProvider = ChangeNotifierProvider((ref) => ProgressNotifier());

class ProgressNotifier extends ChangeNotifier {
  static const Duration _batchInterval = Duration(milliseconds: 33);

  final _progressMap = <String, Map<String, double>>{}; // session id -> (file id -> 0..1)
  final _fileBytesMap = <String, Map<String, int>>{}; // session id -> (file id -> transferred bytes)
  final _sessionTotalBytes = <String, int>{}; // session id -> sum of transferred bytes (O(1))
  final _untrackedSizeSessions = <String>{}; // sessions that received setProgress without fileSize

  Timer? _notifyTimer;
  int _lastNotifyMs = 0;

  void _emitNow() {
    _notifyTimer?.cancel();
    _notifyTimer = null;
    _lastNotifyMs = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
  }

  void _scheduleBatchedNotify() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final elapsed = nowMs - _lastNotifyMs;
    if (_lastNotifyMs == 0 || elapsed >= _batchInterval.inMilliseconds) {
      _emitNow();
      return;
    }
    _notifyTimer ??= Timer(
      Duration(milliseconds: _batchInterval.inMilliseconds - elapsed),
      _emitNow,
    );
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    _notifyTimer = null;
    super.dispose();
  }

  void setProgress({
    required String sessionId,
    required String fileId,
    required double progress,
    int? fileSize,
  }) {
    final clamped = progress.clamp(0.0, 1.0);
    Map<String, double>? progressMap = _progressMap[sessionId];
    if (progressMap == null) {
      progressMap = {};
      _progressMap[sessionId] = progressMap;
    }

    final prevProgress = progressMap[fileId];
    if (prevProgress == clamped && (fileSize == null || fileSize < 0 || (_fileBytesMap[sessionId]?.containsKey(fileId) ?? false))) {
      return;
    }
    progressMap[fileId] = clamped;

    if (fileSize != null && fileSize >= 0) {
      final fileBytes = _fileBytesMap.putIfAbsent(sessionId, () => {});
      final prevBytes = fileBytes[fileId] ?? 0;
      final nextBytes = (clamped * fileSize).round();
      fileBytes[fileId] = nextBytes;
      _sessionTotalBytes[sessionId] = (_sessionTotalBytes[sessionId] ?? 0) + (nextBytes - prevBytes);
    } else {
      _untrackedSizeSessions.add(sessionId);
    }

    if (clamped <= 0.0 || clamped >= 1.0) {
      _emitNow();
    } else {
      _scheduleBatchedNotify();
    }
  }

  double getProgress({required String sessionId, required String fileId}) {
    return _progressMap[sessionId]?[fileId] ?? 0.0;
  }

  /// Returns total transferred bytes for [sessionId] in O(1) when [fileSize] was supplied
  /// to [setProgress], seamlessly falling back to [files] fold if any update omitted [fileSize].
  int getTotalTransferredBytes({
    required String sessionId,
    required Iterable<FileDto> files,
  }) {
    if (!_untrackedSizeSessions.contains(sessionId) && _sessionTotalBytes.containsKey(sessionId)) {
      return _sessionTotalBytes[sessionId]!;
    }
    final sessionMap = _progressMap[sessionId];
    if (sessionMap == null || sessionMap.isEmpty) {
      return 0;
    }
    var sum = 0;
    for (final file in files) {
      if (file.size <= 0) {
        continue;
      }
      final p = sessionMap[file.id];
      if (p != null && p > 0) {
        sum += (p * file.size).round();
      }
    }
    return sum;
  }

  void removeSession(String sessionId) {
    final hadData = _progressMap.remove(sessionId) != null;
    _fileBytesMap.remove(sessionId);
    _sessionTotalBytes.remove(sessionId);
    _untrackedSizeSessions.remove(sessionId);
    if (hadData) {
      _emitNow();
    }
  }

  void removeAllSessions() {
    if (_progressMap.isEmpty) {
      return;
    }
    _progressMap.clear();
    _fileBytesMap.clear();
    _sessionTotalBytes.clear();
    _untrackedSizeSessions.clear();
    _emitNow();
  }

  /// Only for debug purposes
  Map<String, Map<String, double>> getData() {
    return _progressMap;
  }
}
