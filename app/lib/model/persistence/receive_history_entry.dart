import 'package:common/model/device.dart';
import 'package:common/model/file_type.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:intl/intl.dart';
import 'package:localsend_app/gen/strings.g.dart';

part 'receive_history_entry.mapper.dart';

@MappableClass()
class ReceiveHistoryEntry with ReceiveHistoryEntryMappable {
  final String id;

  /// The name of the file.
  /// If [isMessage] is true, this is the message content.
  final String fileName;

  final FileType fileType;
  final String? path;
  final bool savedToGallery;

  @MappableField(hook: IsMessageHook())
  final bool isMessage;

  final int fileSize;
  final String senderAlias;

  /// Fingerprint of the peer device when known (sender or recipient).
  final String? senderFingerprint;

  /// Cached avatar URL at transfer time; used when the peer is offline.
  final String? senderAvatarUrl;

  /// Device type fallback when no avatar URL is available.
  final DeviceType? senderDeviceType;

  /// True when this device sent the file (e.g. via QR code or link share).
  @MappableField(hook: IsOutgoingHook())
  final bool isOutgoing;

  /// Lowercase SHA-256 hex digest computed during transfer when available.
  final String? sha256;

  final DateTime timestamp;

  const ReceiveHistoryEntry({
    required this.id,
    required this.fileName,
    required this.fileType,
    required this.path,
    required this.savedToGallery,
    required this.isMessage,
    required this.fileSize,
    required this.senderAlias,
    this.senderFingerprint,
    this.senderAvatarUrl,
    this.senderDeviceType,
    this.isOutgoing = false,
    this.sha256,
    required this.timestamp,
  });

  /// Format string using the intl package.
  /// Because the raw timestamp is saved in UTC, we need to transform it to local time zone first.
  String get timestampString {
    final localTimestamp = timestamp.toLocal();
    final languageTag = LocaleSettings.currentLocale.languageTag;
    return '${DateFormat.yMd(languageTag).format(localTimestamp)} ${DateFormat.jm(languageTag).format(localTimestamp)}';
  }

  static const fromJson = ReceiveHistoryEntryMapper.fromJson;
}

class IsMessageHook extends MappingHook {
  const IsMessageHook();

  @override
  Object? beforeDecode(Object? value) {
    return value == true;
  }
}

class IsOutgoingHook extends MappingHook {
  const IsOutgoingHook();

  @override
  Object? beforeDecode(Object? value) {
    return value == true;
  }
}
