import 'package:dart_mappable/dart_mappable.dart';

part 'file_conflict_strategy.mapper.dart';

@MappableEnum(defaultValue: FileConflictStrategy.rename)
enum FileConflictStrategy {
  rename,
  overwrite,
  skipIfSha256Match,
}
