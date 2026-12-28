import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'prepare_upload_response_dto.mapper.dart';

@MappableClass(ignoreNull: true)
class PrepareUploadResponseDto with PrepareUploadResponseDtoMappable {
  final String sessionId;
  final Map<String, String> files;
  final PulseDropPrepareResponse? pulsedrop;

  const PrepareUploadResponseDto({
    required this.sessionId,
    required this.files,
    this.pulsedrop,
  });

  static const fromJson = PrepareUploadResponseDtoMapper.fromJson;
}
