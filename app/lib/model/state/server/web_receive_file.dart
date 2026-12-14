import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';

const _unset = Object();

class WebReceiveFile {
  final String id;
  final String fileName;
  final int size;
  final FileType fileType;
  final String? uploadToken;
  final FileStatus status;
  final int savedBytes;
  final String? path;
  final bool savedToGallery;
  final String? errorMessage;
  final String? sha256;

  const WebReceiveFile({
    required this.id,
    required this.fileName,
    required this.size,
    required this.fileType,
    this.uploadToken,
    this.status = FileStatus.queue,
    this.savedBytes = 0,
    this.path,
    this.savedToGallery = false,
    this.errorMessage,
    this.sha256,
  });

  double get progress => size == 0 ? (status == FileStatus.finished ? 1.0 : 0.0) : (savedBytes / size).clamp(0.0, 1.0);

  WebReceiveFile copyWith({
    String? id,
    String? fileName,
    int? size,
    FileType? fileType,
    Object? uploadToken = _unset,
    FileStatus? status,
    int? savedBytes,
    Object? path = _unset,
    bool? savedToGallery,
    Object? errorMessage = _unset,
    Object? sha256 = _unset,
  }) {
    return WebReceiveFile(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      size: size ?? this.size,
      fileType: fileType ?? this.fileType,
      uploadToken: identical(uploadToken, _unset) ? this.uploadToken : uploadToken as String?,
      status: status ?? this.status,
      savedBytes: savedBytes ?? this.savedBytes,
      path: identical(path, _unset) ? this.path : path as String?,
      savedToGallery: savedToGallery ?? this.savedToGallery,
      errorMessage: identical(errorMessage, _unset) ? this.errorMessage : errorMessage as String?,
      sha256: identical(sha256, _unset) ? this.sha256 : sha256 as String?,
    );
  }
}
