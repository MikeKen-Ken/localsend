import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/dto/info_register_dto.dart';
import 'package:common/model/dto/pulsedrop_capabilities.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'prepare_upload_request_dto.mapper.dart';

@MappableClass(ignoreNull: true)
class PrepareUploadRequestDto with PrepareUploadRequestDtoMappable {
  final InfoRegisterDto info;
  final Map<String, FileDto> files;
  final PulseDropPrepareRequest? pulsedrop;

  const PrepareUploadRequestDto({
    required this.info,
    required this.files,
    this.pulsedrop,
  });

  static const fromJson = PrepareUploadRequestDtoMapper.fromJson;
}
