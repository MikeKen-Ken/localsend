// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'short_code_guard.dart';

class ShortCodeIpRecordMapper extends ClassMapperBase<ShortCodeIpRecord> {
  ShortCodeIpRecordMapper._();

  static ShortCodeIpRecordMapper? _instance;
  static ShortCodeIpRecordMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ShortCodeIpRecordMapper._());
    }
    return _instance!;
  }

  @override
  final String id = 'ShortCodeIpRecord';

  static int _$failedAttempts(ShortCodeIpRecord v) => v.failedAttempts;
  static const Field<ShortCodeIpRecord, int> _f$failedAttempts = Field(
    'failedAttempts',
    _$failedAttempts,
    opt: true,
    def: 0,
  );
  static DateTime? _$cooldownUntil(ShortCodeIpRecord v) => v.cooldownUntil;
  static const Field<ShortCodeIpRecord, DateTime> _f$cooldownUntil = Field(
    'cooldownUntil',
    _$cooldownUntil,
    opt: true,
  );

  @override
  final MappableFields<ShortCodeIpRecord> fields = const {
    #failedAttempts: _f$failedAttempts,
    #cooldownUntil: _f$cooldownUntil,
  };

  static ShortCodeIpRecord _instantiate(DecodingData data) {
    return ShortCodeIpRecord(
      failedAttempts: data.dec(_f$failedAttempts),
      cooldownUntil: data.dec(_f$cooldownUntil),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ShortCodeIpRecord fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ShortCodeIpRecord>(map);
  }

  static ShortCodeIpRecord deserialize(String json) {
    return ensureInitialized().decodeJson<ShortCodeIpRecord>(json);
  }
}

mixin ShortCodeIpRecordMappable {
  String serialize() {
    return ShortCodeIpRecordMapper.ensureInitialized()
        .encodeJson<ShortCodeIpRecord>(this as ShortCodeIpRecord);
  }

  Map<String, dynamic> toJson() {
    return ShortCodeIpRecordMapper.ensureInitialized()
        .encodeMap<ShortCodeIpRecord>(this as ShortCodeIpRecord);
  }

  ShortCodeIpRecordCopyWith<
    ShortCodeIpRecord,
    ShortCodeIpRecord,
    ShortCodeIpRecord
  >
  get copyWith =>
      _ShortCodeIpRecordCopyWithImpl<ShortCodeIpRecord, ShortCodeIpRecord>(
        this as ShortCodeIpRecord,
        $identity,
        $identity,
      );
  @override
  String toString() {
    return ShortCodeIpRecordMapper.ensureInitialized().stringifyValue(
      this as ShortCodeIpRecord,
    );
  }

  @override
  bool operator ==(Object other) {
    return ShortCodeIpRecordMapper.ensureInitialized().equalsValue(
      this as ShortCodeIpRecord,
      other,
    );
  }

  @override
  int get hashCode {
    return ShortCodeIpRecordMapper.ensureInitialized().hashValue(
      this as ShortCodeIpRecord,
    );
  }
}

extension ShortCodeIpRecordValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ShortCodeIpRecord, $Out> {
  ShortCodeIpRecordCopyWith<$R, ShortCodeIpRecord, $Out>
  get $asShortCodeIpRecord => $base.as(
    (v, t, t2) => _ShortCodeIpRecordCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ShortCodeIpRecordCopyWith<
  $R,
  $In extends ShortCodeIpRecord,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  $R call({int? failedAttempts, DateTime? cooldownUntil});
  ShortCodeIpRecordCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ShortCodeIpRecordCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ShortCodeIpRecord, $Out>
    implements ShortCodeIpRecordCopyWith<$R, ShortCodeIpRecord, $Out> {
  _ShortCodeIpRecordCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ShortCodeIpRecord> $mapper =
      ShortCodeIpRecordMapper.ensureInitialized();
  @override
  $R call({int? failedAttempts, Object? cooldownUntil = $none}) => $apply(
    FieldCopyWithData({
      if (failedAttempts != null) #failedAttempts: failedAttempts,
      if (cooldownUntil != $none) #cooldownUntil: cooldownUntil,
    }),
  );
  @override
  ShortCodeIpRecord $make(CopyWithData data) => ShortCodeIpRecord(
    failedAttempts: data.get(#failedAttempts, or: $value.failedAttempts),
    cooldownUntil: data.get(#cooldownUntil, or: $value.cooldownUntil),
  );

  @override
  ShortCodeIpRecordCopyWith<$R2, ShortCodeIpRecord, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  ) => _ShortCodeIpRecordCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

class ShortCodeGuardStateMapper extends ClassMapperBase<ShortCodeGuardState> {
  ShortCodeGuardStateMapper._();

  static ShortCodeGuardStateMapper? _instance;
  static ShortCodeGuardStateMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = ShortCodeGuardStateMapper._());
      ShortCodeIpRecordMapper.ensureInitialized();
    }
    return _instance!;
  }

  @override
  final String id = 'ShortCodeGuardState';

  static Map<String, ShortCodeIpRecord> _$ipRecords(ShortCodeGuardState v) =>
      v.ipRecords;
  static const Field<ShortCodeGuardState, Map<String, ShortCodeIpRecord>>
  _f$ipRecords = Field('ipRecords', _$ipRecords, opt: true, def: const {});
  static int _$totalFailedAttempts(ShortCodeGuardState v) =>
      v.totalFailedAttempts;
  static const Field<ShortCodeGuardState, int> _f$totalFailedAttempts = Field(
    'totalFailedAttempts',
    _$totalFailedAttempts,
    opt: true,
    def: 0,
  );
  static bool _$hasGlobalAnomaly(ShortCodeGuardState v) => v.hasGlobalAnomaly;
  static const Field<ShortCodeGuardState, bool> _f$hasGlobalAnomaly = Field(
    'hasGlobalAnomaly',
    _$hasGlobalAnomaly,
    mode: FieldMode.member,
  );
  static bool _$hasAnyLockedIp(ShortCodeGuardState v) => v.hasAnyLockedIp;
  static const Field<ShortCodeGuardState, bool> _f$hasAnyLockedIp = Field(
    'hasAnyLockedIp',
    _$hasAnyLockedIp,
    mode: FieldMode.member,
  );
  static int _$blockedIpCount(ShortCodeGuardState v) => v.blockedIpCount;
  static const Field<ShortCodeGuardState, int> _f$blockedIpCount = Field(
    'blockedIpCount',
    _$blockedIpCount,
    mode: FieldMode.member,
  );

  @override
  final MappableFields<ShortCodeGuardState> fields = const {
    #ipRecords: _f$ipRecords,
    #totalFailedAttempts: _f$totalFailedAttempts,
    #hasGlobalAnomaly: _f$hasGlobalAnomaly,
    #hasAnyLockedIp: _f$hasAnyLockedIp,
    #blockedIpCount: _f$blockedIpCount,
  };

  static ShortCodeGuardState _instantiate(DecodingData data) {
    return ShortCodeGuardState(
      ipRecords: data.dec(_f$ipRecords),
      totalFailedAttempts: data.dec(_f$totalFailedAttempts),
    );
  }

  @override
  final Function instantiate = _instantiate;

  static ShortCodeGuardState fromJson(Map<String, dynamic> map) {
    return ensureInitialized().decodeMap<ShortCodeGuardState>(map);
  }

  static ShortCodeGuardState deserialize(String json) {
    return ensureInitialized().decodeJson<ShortCodeGuardState>(json);
  }
}

mixin ShortCodeGuardStateMappable {
  String serialize() {
    return ShortCodeGuardStateMapper.ensureInitialized()
        .encodeJson<ShortCodeGuardState>(this as ShortCodeGuardState);
  }

  Map<String, dynamic> toJson() {
    return ShortCodeGuardStateMapper.ensureInitialized()
        .encodeMap<ShortCodeGuardState>(this as ShortCodeGuardState);
  }

  ShortCodeGuardStateCopyWith<
    ShortCodeGuardState,
    ShortCodeGuardState,
    ShortCodeGuardState
  >
  get copyWith =>
      _ShortCodeGuardStateCopyWithImpl<
        ShortCodeGuardState,
        ShortCodeGuardState
      >(this as ShortCodeGuardState, $identity, $identity);
  @override
  String toString() {
    return ShortCodeGuardStateMapper.ensureInitialized().stringifyValue(
      this as ShortCodeGuardState,
    );
  }

  @override
  bool operator ==(Object other) {
    return ShortCodeGuardStateMapper.ensureInitialized().equalsValue(
      this as ShortCodeGuardState,
      other,
    );
  }

  @override
  int get hashCode {
    return ShortCodeGuardStateMapper.ensureInitialized().hashValue(
      this as ShortCodeGuardState,
    );
  }
}

extension ShortCodeGuardStateValueCopy<$R, $Out>
    on ObjectCopyWith<$R, ShortCodeGuardState, $Out> {
  ShortCodeGuardStateCopyWith<$R, ShortCodeGuardState, $Out>
  get $asShortCodeGuardState => $base.as(
    (v, t, t2) => _ShortCodeGuardStateCopyWithImpl<$R, $Out>(v, t, t2),
  );
}

abstract class ShortCodeGuardStateCopyWith<
  $R,
  $In extends ShortCodeGuardState,
  $Out
>
    implements ClassCopyWith<$R, $In, $Out> {
  MapCopyWith<
    $R,
    String,
    ShortCodeIpRecord,
    ShortCodeIpRecordCopyWith<$R, ShortCodeIpRecord, ShortCodeIpRecord>
  >
  get ipRecords;
  $R call({
    Map<String, ShortCodeIpRecord>? ipRecords,
    int? totalFailedAttempts,
  });
  ShortCodeGuardStateCopyWith<$R2, $In, $Out2> $chain<$R2, $Out2>(
    Then<$Out2, $R2> t,
  );
}

class _ShortCodeGuardStateCopyWithImpl<$R, $Out>
    extends ClassCopyWithBase<$R, ShortCodeGuardState, $Out>
    implements ShortCodeGuardStateCopyWith<$R, ShortCodeGuardState, $Out> {
  _ShortCodeGuardStateCopyWithImpl(super.value, super.then, super.then2);

  @override
  late final ClassMapperBase<ShortCodeGuardState> $mapper =
      ShortCodeGuardStateMapper.ensureInitialized();
  @override
  MapCopyWith<
    $R,
    String,
    ShortCodeIpRecord,
    ShortCodeIpRecordCopyWith<$R, ShortCodeIpRecord, ShortCodeIpRecord>
  >
  get ipRecords => MapCopyWith(
    $value.ipRecords,
    (v, t) => v.copyWith.$chain(t),
    (v) => call(ipRecords: v),
  );
  @override
  $R call({
    Map<String, ShortCodeIpRecord>? ipRecords,
    int? totalFailedAttempts,
  }) => $apply(
    FieldCopyWithData({
      if (ipRecords != null) #ipRecords: ipRecords,
      if (totalFailedAttempts != null)
        #totalFailedAttempts: totalFailedAttempts,
    }),
  );
  @override
  ShortCodeGuardState $make(CopyWithData data) => ShortCodeGuardState(
    ipRecords: data.get(#ipRecords, or: $value.ipRecords),
    totalFailedAttempts: data.get(
      #totalFailedAttempts,
      or: $value.totalFailedAttempts,
    ),
  );

  @override
  ShortCodeGuardStateCopyWith<$R2, ShortCodeGuardState, $Out2>
  $chain<$R2, $Out2>(Then<$Out2, $R2> t) =>
      _ShortCodeGuardStateCopyWithImpl<$R2, $Out2>($value, $cast, t);
}

