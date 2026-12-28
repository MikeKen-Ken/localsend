// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
// ignore_for_file: type=lint
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: unused_element, unnecessary_cast, override_on_non_overriding_member
// ignore_for_file: strict_raw_type, inference_failure_on_untyped_parameter

part of 'file_conflict_strategy.dart';

class FileConflictStrategyMapper extends EnumMapper<FileConflictStrategy> {
  FileConflictStrategyMapper._();

  static FileConflictStrategyMapper? _instance;
  static FileConflictStrategyMapper ensureInitialized() {
    if (_instance == null) {
      MapperContainer.globals.use(_instance = FileConflictStrategyMapper._());
    }
    return _instance!;
  }

  static FileConflictStrategy fromValue(dynamic value) {
    ensureInitialized();
    return MapperContainer.globals.fromValue(value);
  }

  @override
  FileConflictStrategy decode(dynamic value) {
    switch (value) {
      case r'rename':
        return FileConflictStrategy.rename;
      case r'overwrite':
        return FileConflictStrategy.overwrite;
      case r'skipIfSha256Match':
        return FileConflictStrategy.skipIfSha256Match;
      default:
        return FileConflictStrategy.values[0];
    }
  }

  @override
  dynamic encode(FileConflictStrategy self) {
    switch (self) {
      case FileConflictStrategy.rename:
        return r'rename';
      case FileConflictStrategy.overwrite:
        return r'overwrite';
      case FileConflictStrategy.skipIfSha256Match:
        return r'skipIfSha256Match';
    }
  }
}

extension FileConflictStrategyMapperExtension on FileConflictStrategy {
  String toValue() {
    FileConflictStrategyMapper.ensureInitialized();
    return MapperContainer.globals.toValue<FileConflictStrategy>(this)
        as String;
  }
}

