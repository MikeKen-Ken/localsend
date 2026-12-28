// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'pulsedrop_capabilities.dart';

class PulseDropCapabilitiesMapper
    extends ClassMapperBase<PulseDropCapabilities> {
  PulseDropCapabilitiesMapper._();

  static PulseDropCapabilitiesMapper? _instance;
  static PulseDropCapabilitiesMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = PulseDropCapabilitiesMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'PulseDropCapabilities';

  static int _$protocol(PulseDropCapabilities v) => v.protocol;
  static const Field<PulseDropCapabilities, int> _f$protocol = Field(
    'protocol',
    _$protocol,
    opt: true,
    def: 1,
  );
  static bool _$chunkedUpload(PulseDropCapabilities v) => v.chunkedUpload;
  static const Field<PulseDropCapabilities, bool> _f$chunkedUpload = Field(
    'chunkedUpload',
    _$chunkedUpload,
    opt: true,
    def: false,
  );
  static int _$chunkSize(PulseDropCapabilities v) => v.chunkSize;
  static const Field<PulseDropCapabilities, int> _f$chunkSize = Field(
    'chunkSize',
    _$chunkSize,
    opt: true,
    def: 8 * 1024 * 1024,
  );
  static bool _$sha256Skip(PulseDropCapabilities v) => v.sha256Skip;
  static const Field<PulseDropCapabilities, bool> _f$sha256Skip = Field(
    'sha256Skip',
    _$sha256Skip,
    opt: true,
    def: false,
  );
  static bool _$emptyDirs(PulseDropCapabilities v) => v.emptyDirs;
  static const Field<PulseDropCapabilities, bool> _f$emptyDirs = Field(
    'emptyDirs',
    _$emptyDirs,
    opt: true,
    def: false,
  );

  @override
  final MappableFields<PulseDropCapabilities> fields = const {
    #protocol: _f$protocol,
    #chunkedUpload: _f$chunkedUpload,
    #chunkSize: _f$chunkSize,
    #sha256Skip: _f$sha256Skip,
    #emptyDirs: _f$emptyDirs,
  };
  @override
  final bool ignoreNull = true;

  static PulseDropCapabilities _instantiate(DecodingData data) {
    return PulseDropCapabilities(
      protocol: data.dec(_f$protocol),
      chunkedUpload: data.dec(_f$chunkedUpload),
      chunkSize: data.dec(_f$chunkSize),
      sha256Skip: data.dec(_f$sha256Skip),
      emptyDirs: data.dec(_f$emptyDirs),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static PulseDropCapabilities fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<PulseDropCapabilities>(map);
  }

  static PulseDropCapabilities deserialize(String json) {
    return ensureInitialized().decodeJson<PulseDropCapabilities>(json);
  }
}

mixin PulseDropCapabilitiesMappable {
  String serialize() {
    return PulseDropCapabilitiesMapper.ensureInitialized()
        .encodeJson<PulseDropCapabilities>(this as PulseDropCapabilities);
  }

  Map<String, dynamic> toJson() {
    return PulseDropCapabilitiesMapper.ensureInitialized()
        .encodeMap<PulseDropCapabilities>(this as PulseDropCapabilities);
  }

  PulseDropCapabilitiesCopyWith<
    PulseDropCapabilities,
    PulseDropCapabilities,
    PulseDropCapabilities
  >
  get copyWith =>
      _PulseDropCapabilitiesCopyWithImpl<
        PulseDropCapabilities,
        PulseDropCapabilities
      >(this as PulseDropCapabilities, $identity, $identity);
  @override
  String toString() {
    return PulseDropCapabilitiesMapper.ensureInitialized().stringifyValue(
      this as PulseDropCapabilities,
    );
  }

  @override
  bool operator ==(Object other) {
    return PulseDropCapabilitiesMapper.ensureInitialized().equalsValue(
      this as PulseDropCapabilities,
      other,
    );
  }

  @override
  int get hashCode {
    return PulseDropCapabilitiesMapper.ensureInitialized().hashValue(
      this as PulseDropCapabilities,
    );
  }
}

extension PulseDropCapabilitiesValueCopy<$R, $Out>
    on ObjectCopyWith<$R, PulseDropCapabilities, $Out> {
  PulseDropCapabilitiesCopyWith<$R, PulseDropCapabilities, $Out>
  get $asPulseDropCapabilities => $base.as(
    (v, t, t2) => _PulseDropCapabilitiesCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class PulseDropCapabilitiesCopyWith<
  $R,
  $In extends PulseDropCapabilities,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({
    int? protocol,
    bool? chunkedUpload,
    int? chunkSize,
    bool? sha256Skip,
    bool? emptyDirs,
  });
  PulseDropCapabilitiesCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _PulseDropCapabilitiesCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, PulseDropCapabilities, $Out>
    implements PulseDropCapabilitiesCopyWith<$R, PulseDropCapabilities, $Out> {
  _PulseDropCapabilitiesCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<PulseDropCapabilities> $mapper =
      PulseDropCapabilitiesMapper.ensureInitialized();
  @override
  $R call({
    int? protocol,
    bool? chunkedUpload,
    int? chunkSize,
    bool? sha256Skip,
    bool? emptyDirs,
  }) => $apply(
    FieldCopyWithData({
      if (protocol != null) #protocol: protocol,
      if (chunkedUpload != null) #chunkedUpload: chunkedUpload,
      if (chunkSize != null) #chunkSize: chunkSize,
      if (sha256Skip != null) #sha256Skip: sha256Skip,
      if (emptyDirs != null) #emptyDirs: emptyDirs,
    }),
  );
  @override
  PulseDropCapabilities $make(CopyWithData data) => PulseDropCapabilities(
    protocol: data.get(#protocol, or: $value.protocol),
    chunkedUpload: data.get(#chunkedUpload, or: $value.chunkedUpload),
    chunkSize: data.get(#chunkSize, or: $value.chunkSize),
    sha256Skip: data.get(#sha256Skip, or: $value.sha256Skip),
    emptyDirs: data.get(#emptyDirs, or: $value.emptyDirs),
  );

  @override
  PulseDropCapabilitiesCopyWith<$R2, PulseDropCapabilities, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _PulseDropCapabilitiesCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class PulseDropPrepareRequestMapper
    extends ClassMapperBase<PulseDropPrepareRequest> {
  PulseDropPrepareRequestMapper._();

  static PulseDropPrepareRequestMapper? _instance;
  static PulseDropPrepareRequestMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = PulseDropPrepareRequestMapper._(),
      );
    }
    return _instance!;
  }

  @override
  final String id = 'PulseDropPrepareRequest';

  static bool _$chunkedUpload(PulseDropPrepareRequest v) => v.chunkedUpload;
  static const Field<PulseDropPrepareRequest, bool> _f$chunkedUpload = Field(
    'chunkedUpload',
    _$chunkedUpload,
    opt: true,
    def: false,
  );
  static bool _$conflictCheck(PulseDropPrepareRequest v) => v.conflictCheck;
  static const Field<PulseDropPrepareRequest, bool> _f$conflictCheck = Field(
    'conflictCheck',
    _$conflictCheck,
    opt: true,
    def: false,
  );
  static List<String> _$emptyDirectories(PulseDropPrepareRequest v) =>
      v.emptyDirectories;
  static const Field<PulseDropPrepareRequest, List<String>>
  _f$emptyDirectories = Field(
    'emptyDirectories',
    _$emptyDirectories,
    opt: true,
    def: const [],
  );

  @override
  final MappableFields<PulseDropPrepareRequest> fields = const {
    #chunkedUpload: _f$chunkedUpload,
    #conflictCheck: _f$conflictCheck,
    #emptyDirectories: _f$emptyDirectories,
  };
  @override
  final bool ignoreNull = true;

  static PulseDropPrepareRequest _instantiate(DecodingData data) {
    return PulseDropPrepareRequest(
      chunkedUpload: data.dec(_f$chunkedUpload),
      conflictCheck: data.dec(_f$conflictCheck),
      emptyDirectories: data.dec(_f$emptyDirectories),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static PulseDropPrepareRequest fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<PulseDropPrepareRequest>(map);
  }

  static PulseDropPrepareRequest deserialize(String json) {
    return ensureInitialized().decodeJson<PulseDropPrepareRequest>(json);
  }
}

mixin PulseDropPrepareRequestMappable {
  String serialize() {
    return PulseDropPrepareRequestMapper.ensureInitialized()
        .encodeJson<PulseDropPrepareRequest>(this as PulseDropPrepareRequest);
  }

  Map<String, dynamic> toJson() {
    return PulseDropPrepareRequestMapper.ensureInitialized()
        .encodeMap<PulseDropPrepareRequest>(this as PulseDropPrepareRequest);
  }

  PulseDropPrepareRequestCopyWith<
    PulseDropPrepareRequest,
    PulseDropPrepareRequest,
    PulseDropPrepareRequest
  >
  get copyWith =>
      _PulseDropPrepareRequestCopyWithImpl<
        PulseDropPrepareRequest,
        PulseDropPrepareRequest
      >(this as PulseDropPrepareRequest, $identity, $identity);
  @override
  String toString() {
    return PulseDropPrepareRequestMapper.ensureInitialized().stringifyValue(
      this as PulseDropPrepareRequest,
    );
  }

  @override
  bool operator ==(Object other) {
    return PulseDropPrepareRequestMapper.ensureInitialized().equalsValue(
      this as PulseDropPrepareRequest,
      other,
    );
  }

  @override
  int get hashCode {
    return PulseDropPrepareRequestMapper.ensureInitialized().hashValue(
      this as PulseDropPrepareRequest,
    );
  }
}

extension PulseDropPrepareRequestValueCopy<$R, $Out>
    on ObjectCopyWith<$R, PulseDropPrepareRequest, $Out> {
  PulseDropPrepareRequestCopyWith<$R, PulseDropPrepareRequest, $Out>
  get $asPulseDropPrepareRequest => $base.as(
    (v, t, t2) => _PulseDropPrepareRequestCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class PulseDropPrepareRequestCopyWith<
  $R,
  $In extends PulseDropPrepareRequest,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get emptyDirectories;
  $R call({
    bool? chunkedUpload,
    bool? conflictCheck,
    List<String>? emptyDirectories,
  });
  PulseDropPrepareRequestCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _PulseDropPrepareRequestCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, PulseDropPrepareRequest, $Out>
    implements
        PulseDropPrepareRequestCopyWith<$R, PulseDropPrepareRequest, $Out> {
  _PulseDropPrepareRequestCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<PulseDropPrepareRequest> $mapper =
      PulseDropPrepareRequestMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get emptyDirectories => ListCopyWith(
    $value.emptyDirectories,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(emptyDirectories: v),
  );
  @override
  $R call({
    bool? chunkedUpload,
    bool? conflictCheck,
    List<String>? emptyDirectories,
  }) => $apply(
    FieldCopyWithData({
      if (chunkedUpload != null) #chunkedUpload: chunkedUpload,
      if (conflictCheck != null) #conflictCheck: conflictCheck,
      if (emptyDirectories != null) #emptyDirectories: emptyDirectories,
    }),
  );
  @override
  PulseDropPrepareRequest $make(CopyWithData data) => PulseDropPrepareRequest(
    chunkedUpload: data.get(#chunkedUpload, or: $value.chunkedUpload),
    conflictCheck: data.get(#conflictCheck, or: $value.conflictCheck),
    emptyDirectories: data.get(#emptyDirectories, or: $value.emptyDirectories),
  );

  @override
  PulseDropPrepareRequestCopyWith<$R2, PulseDropPrepareRequest, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _PulseDropPrepareRequestCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class PulseDropPrepareResponseMapper
    extends ClassMapperBase<PulseDropPrepareResponse> {
  PulseDropPrepareResponseMapper._();

  static PulseDropPrepareResponseMapper? _instance;
  static PulseDropPrepareResponseMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(
        _instance = PulseDropPrepareResponseMapper._(),
      );
    }
    return _instance!;
  }

  @override
  final String id = 'PulseDropPrepareResponse';

  static bool _$chunkedUpload(PulseDropPrepareResponse v) => v.chunkedUpload;
  static const Field<PulseDropPrepareResponse, bool> _f$chunkedUpload = Field(
    'chunkedUpload',
    _$chunkedUpload,
    opt: true,
    def: false,
  );
  static int _$chunkSize(PulseDropPrepareResponse v) => v.chunkSize;
  static const Field<PulseDropPrepareResponse, int> _f$chunkSize = Field(
    'chunkSize',
    _$chunkSize,
    opt: true,
    def: 8 * 1024 * 1024,
  );
  static List<String> _$skippedFileIds(PulseDropPrepareResponse v) =>
      v.skippedFileIds;
  static const Field<PulseDropPrepareResponse, List<String>> _f$skippedFileIds =
      Field('skippedFileIds', _$skippedFileIds, opt: true, def: const []);
  static String? _$conflictStrategy(PulseDropPrepareResponse v) =>
      v.conflictStrategy;
  static const Field<PulseDropPrepareResponse, String> _f$conflictStrategy =
      Field('conflictStrategy', _$conflictStrategy, opt: true);

  @override
  final MappableFields<PulseDropPrepareResponse> fields = const {
    #chunkedUpload: _f$chunkedUpload,
    #chunkSize: _f$chunkSize,
    #skippedFileIds: _f$skippedFileIds,
    #conflictStrategy: _f$conflictStrategy,
  };
  @override
  final bool ignoreNull = true;

  static PulseDropPrepareResponse _instantiate(DecodingData data) {
    return PulseDropPrepareResponse(
      chunkedUpload: data.dec(_f$chunkedUpload),
      chunkSize: data.dec(_f$chunkSize),
      skippedFileIds: data.dec(_f$skippedFileIds),
      conflictStrategy: data.dec(_f$conflictStrategy),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static PulseDropPrepareResponse fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<PulseDropPrepareResponse>(map);
  }

  static PulseDropPrepareResponse deserialize(String json) {
    return ensureInitialized().decodeJson<PulseDropPrepareResponse>(json);
  }
}

mixin PulseDropPrepareResponseMappable {
  String serialize() {
    return PulseDropPrepareResponseMapper.ensureInitialized()
        .encodeJson<PulseDropPrepareResponse>(this as PulseDropPrepareResponse);
  }

  Map<String, dynamic> toJson() {
    return PulseDropPrepareResponseMapper.ensureInitialized()
        .encodeMap<PulseDropPrepareResponse>(this as PulseDropPrepareResponse);
  }

  PulseDropPrepareResponseCopyWith<
    PulseDropPrepareResponse,
    PulseDropPrepareResponse,
    PulseDropPrepareResponse
  >
  get copyWith =>
      _PulseDropPrepareResponseCopyWithImpl<
        PulseDropPrepareResponse,
        PulseDropPrepareResponse
      >(this as PulseDropPrepareResponse, $identity, $identity);
  @override
  String toString() {
    return PulseDropPrepareResponseMapper.ensureInitialized().stringifyValue(
      this as PulseDropPrepareResponse,
    );
  }

  @override
  bool operator ==(Object other) {
    return PulseDropPrepareResponseMapper.ensureInitialized().equalsValue(
      this as PulseDropPrepareResponse,
      other,
    );
  }

  @override
  int get hashCode {
    return PulseDropPrepareResponseMapper.ensureInitialized().hashValue(
      this as PulseDropPrepareResponse,
    );
  }
}

extension PulseDropPrepareResponseValueCopy<$R, $Out>
    on ObjectCopyWith<$R, PulseDropPrepareResponse, $Out> {
  PulseDropPrepareResponseCopyWith<$R, PulseDropPrepareResponse, $Out>
  get $asPulseDropPrepareResponse => $base.as(
    (v, t, t2) => _PulseDropPrepareResponseCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class PulseDropPrepareResponseCopyWith<
  $R,
  $In extends PulseDropPrepareResponse,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get skippedFileIds;
  $R call({
    bool? chunkedUpload,
    int? chunkSize,
    List<String>? skippedFileIds,
    String? conflictStrategy,
  });
  PulseDropPrepareResponseCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _PulseDropPrepareResponseCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, PulseDropPrepareResponse, $Out>
    implements
        PulseDropPrepareResponseCopyWith<$R, PulseDropPrepareResponse, $Out> {
  _PulseDropPrepareResponseCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<PulseDropPrepareResponse> $mapper =
      PulseDropPrepareResponseMapper.ensureInitialized();
  @override
  ListCopyWith<$R, String, ObjectCopyWith<$R, String, String>>
  get skippedFileIds => ListCopyWith(
    $value.skippedFileIds,
    (v, t) => ObjectCopyWith(v, $identity, t),
    (v) => call(skippedFileIds: v),
  );
  @override
  $R call({
    bool? chunkedUpload,
    int? chunkSize,
    List<String>? skippedFileIds,
    Object? conflictStrategy = $none,
  }) => $apply(
    FieldCopyWithData({
      if (chunkedUpload != null) #chunkedUpload: chunkedUpload,
      if (chunkSize != null) #chunkSize: chunkSize,
      if (skippedFileIds != null) #skippedFileIds: skippedFileIds,
      if (conflictStrategy != $none) #conflictStrategy: conflictStrategy,
    }),
  );
  @override
  PulseDropPrepareResponse $make(CopyWithData data) => PulseDropPrepareResponse(
    chunkedUpload: data.get(#chunkedUpload, or: $value.chunkedUpload),
    chunkSize: data.get(#chunkSize, or: $value.chunkSize),
    skippedFileIds: data.get(#skippedFileIds, or: $value.skippedFileIds),
    conflictStrategy: data.get(#conflictStrategy, or: $value.conflictStrategy),
  );

  @override
  PulseDropPrepareResponseCopyWith<$R2, PulseDropPrepareResponse, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _PulseDropPrepareResponseCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

