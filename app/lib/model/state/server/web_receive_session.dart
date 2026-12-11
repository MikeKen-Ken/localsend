import 'dart:async';

import 'package:common/model/session_status.dart';
import 'package:localsend_app/model/state/server/web_receive_file.dart';

const _unset = Object();

class WebReceiveSession {
  final String sessionId;
  final String ip;
  final String deviceInfo;
  final String? message;
  final Map<String, WebReceiveFile> files;
  final SessionStatus status;
  final StreamController<bool>? responseHandler;
  final DateTime createdAt;
  final Set<String> createdDirectories;
  final String destinationDirectory;

  const WebReceiveSession({
    required this.sessionId,
    required this.ip,
    required this.deviceInfo,
    this.message,
    required this.files,
    required this.status,
    required this.responseHandler,
    required this.createdAt,
    required this.createdDirectories,
    required this.destinationDirectory,
  });

  bool get isWaiting => responseHandler != null && status == SessionStatus.waiting;

  bool get isActiveTransfer => status == SessionStatus.sending;

  int get totalBytes => files.values.fold(0, (sum, f) => sum + f.size);

  int get savedBytes => files.values.fold(0, (sum, f) => sum + f.savedBytes);

  WebReceiveSession copyWith({
    String? sessionId,
    String? ip,
    String? deviceInfo,
    Object? message = _unset,
    Map<String, WebReceiveFile>? files,
    SessionStatus? status,
    Object? responseHandler = _unset,
    DateTime? createdAt,
    Set<String>? createdDirectories,
    String? destinationDirectory,
  }) {
    return WebReceiveSession(
      sessionId: sessionId ?? this.sessionId,
      ip: ip ?? this.ip,
      deviceInfo: deviceInfo ?? this.deviceInfo,
      message: identical(message, _unset) ? this.message : message as String?,
      files: files ?? this.files,
      status: status ?? this.status,
      responseHandler: identical(responseHandler, _unset) ? this.responseHandler : responseHandler as StreamController<bool>?,
      createdAt: createdAt ?? this.createdAt,
      createdDirectories: createdDirectories ?? this.createdDirectories,
      destinationDirectory: destinationDirectory ?? this.destinationDirectory,
    );
  }
}
