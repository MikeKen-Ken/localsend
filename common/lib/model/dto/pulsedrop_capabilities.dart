import 'package:dart_mappable/dart_mappable.dart';

part 'pulsedrop_capabilities.mapper.dart';

@MappableClass(ignoreNull: true)
class PulseDropCapabilities with PulseDropCapabilitiesMappable {
  final int protocol;
  final bool chunkedUpload;
  final int chunkSize;
  final bool sha256Skip;
  final bool emptyDirs;

  const PulseDropCapabilities({
    this.protocol = 1,
    this.chunkedUpload = false,
    this.chunkSize = 8 * 1024 * 1024,
    this.sha256Skip = false,
    this.emptyDirs = false,
  });

  static const fromJson = PulseDropCapabilitiesMapper.fromJson;
}

@MappableClass(ignoreNull: true)
class PulseDropPrepareRequest with PulseDropPrepareRequestMappable {
  final bool chunkedUpload;
  final bool conflictCheck;
  final List<String> emptyDirectories;

  const PulseDropPrepareRequest({
    this.chunkedUpload = false,
    this.conflictCheck = false,
    this.emptyDirectories = const [],
  });

  static const fromJson = PulseDropPrepareRequestMapper.fromJson;
}

@MappableClass(ignoreNull: true)
class PulseDropPrepareResponse with PulseDropPrepareResponseMappable {
  final bool chunkedUpload;
  final int chunkSize;
  final List<String> skippedFileIds;
  final String? conflictStrategy;

  const PulseDropPrepareResponse({
    this.chunkedUpload = false,
    this.chunkSize = 8 * 1024 * 1024,
    this.skippedFileIds = const [],
    this.conflictStrategy,
  });

  static const fromJson = PulseDropPrepareResponseMapper.fromJson;
}
