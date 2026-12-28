// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'info_register_dto.dart';

class InfoRegisterDtoMapper extends ClassMapperBase<InfoRegisterDto> {
  InfoRegisterDtoMapper._();

  static InfoRegisterDtoMapper? _instance;
  static InfoRegisterDtoMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = InfoRegisterDtoMapper._());
      DeviceTypeMapper.ensureInitialized();
      ProtocolTypeMapper.ensureInitialized();
      PulseDropCapabilitiesMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'InfoRegisterDto';

  static String _$alias(InfoRegisterDto v) => v.alias;
  static const Field<InfoRegisterDto, String> _f$alias = Field(
    'alias',
    _$alias,
  );
  static String? _$version(InfoRegisterDto v) => v.version;
  static const Field<InfoRegisterDto, String> _f$version = Field(
    'version',
    _$version,
  );
  static String? _$deviceModel(InfoRegisterDto v) => v.deviceModel;
  static const Field<InfoRegisterDto, String> _f$deviceModel = Field(
    'deviceModel',
    _$deviceModel,
  );
  static String? _$avatarUrl(InfoRegisterDto v) => v.avatarUrl;
  static const Field<InfoRegisterDto, String> _f$avatarUrl = Field(
    'avatarUrl',
    _$avatarUrl,
  );
  static DeviceType? _$deviceType(InfoRegisterDto v) => v.deviceType;
  static const Field<InfoRegisterDto, DeviceType> _f$deviceType = Field(
    'deviceType',
    _$deviceType,
  );
  static String? _$fingerprint(InfoRegisterDto v) => v.fingerprint;
  static const Field<InfoRegisterDto, String> _f$fingerprint = Field(
    'fingerprint',
    _$fingerprint,
  );
  static int? _$port(InfoRegisterDto v) => v.port;
  static const Field<InfoRegisterDto, int> _f$port = Field('port', _$port);
  static ProtocolType? _$protocol(InfoRegisterDto v) => v.protocol;
  static const Field<InfoRegisterDto, ProtocolType> _f$protocol = Field(
    'protocol',
    _$protocol,
  );
  static bool? _$download(InfoRegisterDto v) => v.download;
  static const Field<InfoRegisterDto, bool> _f$download = Field(
    'download',
    _$download,
  );
  static PulseDropCapabilities? _$capabilities(InfoRegisterDto v) =>
      v.capabilities;
  static const Field<InfoRegisterDto, PulseDropCapabilities> _f$capabilities =
      Field('capabilities', _$capabilities, key: r'pulsedrop', opt: true);

  @override
  final MappableFields<InfoRegisterDto> fields = const {
    #alias: _f$alias,
    #version: _f$version,
    #deviceModel: _f$deviceModel,
    #avatarUrl: _f$avatarUrl,
    #deviceType: _f$deviceType,
    #fingerprint: _f$fingerprint,
    #port: _f$port,
    #protocol: _f$protocol,
    #download: _f$download,
    #capabilities: _f$capabilities,
  };
  @override
  final bool ignoreNull = true;

  static InfoRegisterDto _instantiate(DecodingData data) {
    return InfoRegisterDto(
      alias: data.dec(_f$alias),
      version: data.dec(_f$version),
      deviceModel: data.dec(_f$deviceModel),
      avatarUrl: data.dec(_f$avatarUrl),
      deviceType: data.dec(_f$deviceType),
      fingerprint: data.dec(_f$fingerprint),
      port: data.dec(_f$port),
      protocol: data.dec(_f$protocol),
      download: data.dec(_f$download),
      capabilities: data.dec(_f$capabilities),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static InfoRegisterDto fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<InfoRegisterDto>(map);
  }

  static InfoRegisterDto deserialize(String json) {
    return ensureInitialized().decodeJson<InfoRegisterDto>(json);
  }
}

mixin InfoRegisterDtoMappable {
  String serialize() {
    return InfoRegisterDtoMapper.ensureInitialized()
        .encodeJson<InfoRegisterDto>(this as InfoRegisterDto);
  }

  Map<String, dynamic> toJson() {
    return InfoRegisterDtoMapper.ensureInitialized().encodeMap<InfoRegisterDto>(
      this as InfoRegisterDto,
    );
  }

  InfoRegisterDtoCopyWith<InfoRegisterDto, InfoRegisterDto, InfoRegisterDto>
  get copyWith =>
      _InfoRegisterDtoCopyWithImpl<InfoRegisterDto, InfoRegisterDto>(
        this as InfoRegisterDto,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return InfoRegisterDtoMapper.ensureInitialized().stringifyValue(
      this as InfoRegisterDto,
    );
  }

  @override
  bool operator ==(Object other) {
    return InfoRegisterDtoMapper.ensureInitialized().equalsValue(
      this as InfoRegisterDto,
      other,
    );
  }

  @override
  int get hashCode {
    return InfoRegisterDtoMapper.ensureInitialized().hashValue(
      this as InfoRegisterDto,
    );
  }
}

extension InfoRegisterDtoValueCopy<$R, $Out>
    on ObjectCopyWith<$R, InfoRegisterDto, $Out> {
  InfoRegisterDtoCopyWith<$R, InfoRegisterDto, $Out> get $asInfoRegisterDto =>
      $base.as((v, t, t2) => _InfoRegisterDtoCopyWithImpl<$R, $Out>(v, t, t2));
}

abstract class InfoRegisterDtoCopyWith<$R, $In extends InfoRegisterDto, $Out>
    implements ClassCopyWith<$R, $In, $Out> {
  PulseDropCapabilitiesCopyWith<
    $R,
    PulseDropCapabilities,
    PulseDropCapabilities
  >?
  get capabilities;
  $R call({
    String? alias,
    String? version,
    String? deviceModel,
    String? avatarUrl,
    DeviceType? deviceType,
    String? fingerprint,
    int? port,
    ProtocolType? protocol,
    bool? download,
    PulseDropCapabilities? capabilities,
  });
  InfoRegisterDtoCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _InfoRegisterDtoCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, InfoRegisterDto, $Out>
    implements InfoRegisterDtoCopyWith<$R, InfoRegisterDto, $Out> {
  _InfoRegisterDtoCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<InfoRegisterDto> $mapper =
      InfoRegisterDtoMapper.ensureInitialized();
  @override
  PulseDropCapabilitiesCopyWith<
    $R,
    PulseDropCapabilities,
    PulseDropCapabilities
  >?
  get capabilities =>
      $value.capabilities?.copyWith.$chain((v) => call(capabilities: v));
  @override
  $R call({
    String? alias,
    Object? version = $none,
    Object? deviceModel = $none,
    Object? avatarUrl = $none,
    Object? deviceType = $none,
    Object? fingerprint = $none,
    Object? port = $none,
    Object? protocol = $none,
    Object? download = $none,
    Object? capabilities = $none,
  }) => $apply(
    FieldCopyWithData({
      if (alias != null) #alias: alias,
      if (version != $none) #version: version,
      if (deviceModel != $none) #deviceModel: deviceModel,
      if (avatarUrl != $none) #avatarUrl: avatarUrl,
      if (deviceType != $none) #deviceType: deviceType,
      if (fingerprint != $none) #fingerprint: fingerprint,
      if (port != $none) #port: port,
      if (protocol != $none) #protocol: protocol,
      if (download != $none) #download: download,
      if (capabilities != $none) #capabilities: capabilities,
    }),
  );
  @override
  InfoRegisterDto $make(CopyWithData data) => InfoRegisterDto(
    alias: data.get(#alias, or: $value.alias),
    version: data.get(#version, or: $value.version),
    deviceModel: data.get(#deviceModel, or: $value.deviceModel),
    avatarUrl: data.get(#avatarUrl, or: $value.avatarUrl),
    deviceType: data.get(#deviceType, or: $value.deviceType),
    fingerprint: data.get(#fingerprint, or: $value.fingerprint),
    port: data.get(#port, or: $value.port),
    protocol: data.get(#protocol, or: $value.protocol),
    download: data.get(#download, or: $value.download),
    capabilities: data.get(#capabilities, or: $value.capabilities),
  );

  @override
  InfoRegisterDtoCopyWith<$R2, InfoRegisterDto, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _InfoRegisterDtoCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

