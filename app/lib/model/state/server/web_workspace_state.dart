import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:localsend_app/util/short_code_guard.dart';

const _unset = Object();

enum WebWorkspacePermission {
  bidirectional,
  readOnly,
  uploadOnly,
}

class WebWorkspaceSharedItem {
  final String id;
  final String fileName;
  final int size;
  final FileType fileType;
  final String? path;
  final Uint8List? bytes;
  final DateTime? lastModified;
  final int downloadCount;

  const WebWorkspaceSharedItem({
    required this.id,
    required this.fileName,
    required this.size,
    required this.fileType,
    this.path,
    this.bytes,
    this.lastModified,
    this.downloadCount = 0,
  });

  WebWorkspaceSharedItem copyWith({
    int? downloadCount,
  }) {
    return WebWorkspaceSharedItem(
      id: id,
      fileName: fileName,
      size: size,
      fileType: fileType,
      path: path,
      bytes: bytes,
      lastModified: lastModified,
      downloadCount: downloadCount ?? this.downloadCount,
    );
  }

  Map<String, dynamic> toJsonSummary() {
    return {
      'id': id,
      'fileName': fileName,
      'size': size,
      'fileType': fileType.name,
      'downloadCount': downloadCount,
      'isInline': bytes != null,
      if (bytes != null && bytes!.length <= 4096) 'previewText': _tryDecodeUtf8(bytes!),
    };
  }

  static String? _tryDecodeUtf8(Uint8List data) {
    try {
      final text = utf8.decode(data, allowMalformed: false);
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    }
  }
}

class WebWorkspaceReceivedItem {
  final String id;
  final String fileName;
  final int size;
  final FileType fileType;
  final String? uploadToken;
  final FileStatus status;
  final int savedBytes;
  final String? path;
  final bool savedToGallery;
  final String? sha256;
  final String senderLabel;
  final String senderIp;
  final DateTime timestamp;
  final String? errorMessage;
  final StreamController<bool>? approvalHandler;

  const WebWorkspaceReceivedItem({
    required this.id,
    required this.fileName,
    required this.size,
    required this.fileType,
    this.uploadToken,
    this.status = FileStatus.queue,
    this.savedBytes = 0,
    this.path,
    this.savedToGallery = false,
    this.sha256,
    required this.senderLabel,
    required this.senderIp,
    required this.timestamp,
    this.errorMessage,
    this.approvalHandler,
  });

  double get progress => size == 0 ? (status == FileStatus.finished ? 1.0 : 0.0) : (savedBytes / size).clamp(0.0, 1.0);

  WebWorkspaceReceivedItem copyWith({
    Object? uploadToken = _unset,
    FileStatus? status,
    int? savedBytes,
    Object? path = _unset,
    bool? savedToGallery,
    Object? sha256 = _unset,
    Object? errorMessage = _unset,
    Object? approvalHandler = _unset,
  }) {
    return WebWorkspaceReceivedItem(
      id: id,
      fileName: fileName,
      size: size,
      fileType: fileType,
      uploadToken: identical(uploadToken, _unset) ? this.uploadToken : uploadToken as String?,
      status: status ?? this.status,
      savedBytes: savedBytes ?? this.savedBytes,
      path: identical(path, _unset) ? this.path : path as String?,
      savedToGallery: savedToGallery ?? this.savedToGallery,
      sha256: identical(sha256, _unset) ? this.sha256 : sha256 as String?,
      senderLabel: senderLabel,
      senderIp: senderIp,
      timestamp: timestamp,
      errorMessage: identical(errorMessage, _unset) ? this.errorMessage : errorMessage as String?,
      approvalHandler: identical(approvalHandler, _unset)
          ? this.approvalHandler
          : approvalHandler as StreamController<bool>?,
    );
  }

  Map<String, dynamic> toJsonSummary() {
    return {
      'id': id,
      'fileName': fileName,
      'size': size,
      'fileType': fileType.name,
      'status': status.name,
      'savedBytes': savedBytes,
      'sha256': sha256,
      'senderLabel': senderLabel,
      'timestampMs': timestamp.millisecondsSinceEpoch,
      'errorMessage': errorMessage,
    };
  }
}

class WebWorkspaceClipboardEntry {
  final String id;
  final String text;
  final bool fromHost;
  final String senderLabel;
  final DateTime timestamp;
  final bool isLink;

  WebWorkspaceClipboardEntry({
    required this.id,
    required this.text,
    required this.fromHost,
    required this.senderLabel,
    required this.timestamp,
  }) : isLink = isSafeHttpUrl(text);

  static bool isSafeHttpUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'\s'))) {
      return false;
    }
    final uri = Uri.tryParse(trimmed);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'fromHost': fromHost,
      'senderLabel': senderLabel,
      'timestampMs': timestamp.millisecondsSinceEpoch,
      'isLink': isLink,
    };
  }
}

class WebWorkspaceClient {
  final String clientId;
  final String ip;
  final String deviceInfo;
  final DateTime connectedAt;

  const WebWorkspaceClient({
    required this.clientId,
    required this.ip,
    required this.deviceInfo,
    required this.connectedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'clientId': clientId,
      'ip': ip,
      'deviceInfo': deviceInfo,
      'connectedAtMs': connectedAt.millisecondsSinceEpoch,
    };
  }
}

class WebWorkspaceState {
  final String shareToken;
  final String shortCode;
  final ShortCodeGuardState shortCodeGuard;
  final String? pin;
  final Map<String, int> pinAttempts;
  final DateTime? expiresAt;
  final Duration? expiryDuration;
  final WebWorkspacePermission permission;
  final bool autoCopyClipboard;
  final bool autoAcceptUploads;
  final String destinationDirectory;
  final Map<String, WebWorkspaceSharedItem> sharedFiles;
  final Map<String, WebWorkspaceReceivedItem> receivedFiles;
  final List<WebWorkspaceClipboardEntry> clipboardEntries;
  final Map<String, WebWorkspaceClient> connectedClients;
  final Set<String> kickedIps;
  final Set<String> kickedClientIds;
  final int totalBytesUp;
  final int totalBytesDown;

  const WebWorkspaceState({
    required this.shareToken,
    required this.shortCode,
    this.shortCodeGuard = const ShortCodeGuardState(),
    this.pin,
    this.pinAttempts = const {},
    this.expiresAt,
    this.expiryDuration,
    this.permission = WebWorkspacePermission.bidirectional,
    this.autoCopyClipboard = true,
    this.autoAcceptUploads = true,
    required this.destinationDirectory,
    this.sharedFiles = const {},
    this.receivedFiles = const {},
    this.clipboardEntries = const [],
    this.connectedClients = const {},
    this.kickedIps = const {},
    this.kickedClientIds = const {},
    this.totalBytesUp = 0,
    this.totalBytesDown = 0,
  });

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  bool get isAcceptingRequests => !isExpired;

  bool get hasActiveUploads => receivedFiles.values.any((f) => f.status == FileStatus.sending || f.status == FileStatus.queue);

  WebWorkspaceState copyWith({
    String? shareToken,
    String? shortCode,
    ShortCodeGuardState? shortCodeGuard,
    Object? pin = _unset,
    Map<String, int>? pinAttempts,
    Object? expiresAt = _unset,
    Object? expiryDuration = _unset,
    WebWorkspacePermission? permission,
    bool? autoCopyClipboard,
    bool? autoAcceptUploads,
    String? destinationDirectory,
    Map<String, WebWorkspaceSharedItem>? sharedFiles,
    Map<String, WebWorkspaceReceivedItem>? receivedFiles,
    List<WebWorkspaceClipboardEntry>? clipboardEntries,
    Map<String, WebWorkspaceClient>? connectedClients,
    Set<String>? kickedIps,
    Set<String>? kickedClientIds,
    int? totalBytesUp,
    int? totalBytesDown,
  }) {
    return WebWorkspaceState(
      shareToken: shareToken ?? this.shareToken,
      shortCode: shortCode ?? this.shortCode,
      shortCodeGuard: shortCodeGuard ?? this.shortCodeGuard,
      pin: identical(pin, _unset) ? this.pin : pin as String?,
      pinAttempts: pinAttempts ?? this.pinAttempts,
      expiresAt: identical(expiresAt, _unset) ? this.expiresAt : expiresAt as DateTime?,
      expiryDuration: identical(expiryDuration, _unset) ? this.expiryDuration : expiryDuration as Duration?,
      permission: permission ?? this.permission,
      autoCopyClipboard: autoCopyClipboard ?? this.autoCopyClipboard,
      autoAcceptUploads: autoAcceptUploads ?? this.autoAcceptUploads,
      destinationDirectory: destinationDirectory ?? this.destinationDirectory,
      sharedFiles: sharedFiles ?? this.sharedFiles,
      receivedFiles: receivedFiles ?? this.receivedFiles,
      clipboardEntries: clipboardEntries ?? this.clipboardEntries,
      connectedClients: connectedClients ?? this.connectedClients,
      kickedIps: kickedIps ?? this.kickedIps,
      kickedClientIds: kickedClientIds ?? this.kickedClientIds,
      totalBytesUp: totalBytesUp ?? this.totalBytesUp,
      totalBytesDown: totalBytesDown ?? this.totalBytesDown,
    );
  }
}
