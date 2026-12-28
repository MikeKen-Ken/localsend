import 'dart:convert' show jsonDecode, utf8;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:common/model/file_type.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/cache_helper.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/content_uri_helper.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/util/send_ignore.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';
import 'package:share_handler/share_handler.dart';
import 'package:uuid/uuid.dart';

final _logger = Logger('SelectedSendingFiles');
const _uuid = Uuid();

/// Manages files selected for sending.
/// Will stay alive even after a session has been completed to send the same files to another device.
final selectedSendingFilesProvider = ReduxProvider<SelectedSendingFilesNotifier, List<CrossFile>>((ref) {
  return SelectedSendingFilesNotifier(ref);
});

/// Companion provider tracking empty subdirectory relative paths captured during folder scans.
final selectedEmptyDirectoriesProvider = NotifierProvider<SelectedEmptyDirectoriesNotifier, List<String>>((ref) {
  return SelectedEmptyDirectoriesNotifier();
});

class SelectedEmptyDirectoriesNotifier extends Notifier<List<String>> {
  @override
  List<String> init() => const [];

  void addDirectories(Iterable<String> dirs) {
    final next = <String>{...state};
    for (final dir in dirs) {
      final normalized = dir.replaceAll('\\', '/').trim();
      if (normalized.isNotEmpty) {
        next.add(normalized);
      }
    }
    state = List<String>.unmodifiable(next);
  }

  void clear() {
    if (state.isNotEmpty) {
      state = const [];
    }
  }
}

class SelectedSendingFilesNotifier extends ReduxNotifier<List<CrossFile>> {
  final Ref? _ref;

  SelectedSendingFilesNotifier([this._ref]);

  @override
  List<CrossFile> init() => [];

  List<String> readIgnorePatternsSafely() {
    final ref = _ref;
    if (ref == null) {
      return kDefaultIgnorePatterns;
    }
    try {
      return ref.read(settingsProvider).sendIgnorePatterns;
    } catch (_) {
      return kDefaultIgnorePatterns;
    }
  }

  void addEmptyDirectories(Iterable<String> dirs) {
    final ref = _ref;
    if (ref == null) {
      return;
    }
    try {
      ref.notifier(selectedEmptyDirectoriesProvider).addDirectories(dirs);
    } catch (_) {}
  }

  void clearEmptyDirectories() {
    final ref = _ref;
    if (ref == null) {
      return;
    }
    try {
      ref.notifier(selectedEmptyDirectoriesProvider).clear();
    } catch (_) {}
  }
}

/// Adds a message.
class AddMessageAction extends ReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> {
  final String message;
  final int? index;

  AddMessageAction({
    required this.message,
    this.index,
  });

  @override
  List<CrossFile> reduce() {
    final List<int> bytes = utf8.encode(message);
    final file = CrossFile(
      name: '${_uuid.v4()}.txt',
      fileType: FileType.text,
      size: bytes.length,
      thumbnail: null,
      asset: null,
      path: null,
      bytes: bytes,
      lastModified: null,
      lastAccessed: null,
    );

    return List.unmodifiable(
      [
        ...state,
      ]..insert(index ?? state.length, file),
    );
  }
}

/// Updates a message.
class UpdateMessageAction extends ReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> {
  final String message;
  final int index;

  UpdateMessageAction({
    required this.message,
    required this.index,
  });

  @override
  List<CrossFile> reduce() {
    dispatch(RemoveSelectedFileAction(index));
    dispatch(AddMessageAction(message: message, index: index));
    return state;
  }
}

/// Adds a binary file to the list.
/// During the sending process, the file will be read from the memory.
class AddBinaryAction extends ReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> {
  final Uint8List bytes;
  final FileType fileType;
  final String fileName;

  AddBinaryAction({
    required this.bytes,
    required this.fileType,
    required this.fileName,
  });

  @override
  List<CrossFile> reduce() {
    final file = CrossFile(
      name: fileName,
      fileType: fileType,
      size: bytes.length,
      thumbnail: fileType == FileType.image ? bytes : null,
      asset: null,
      path: null,
      bytes: bytes,
      lastModified: null,
      lastAccessed: null,
    );

    return List.unmodifiable([
      ...state,
      file,
    ]);
  }
}

String _dedupKey(CrossFile file) => file.path ?? '${file.name}:${file.size}';

class _ScannedDirectoryFile {
  final String relativeName;
  final String path;
  final int size;
  final DateTime lastModified;
  final DateTime lastAccessed;

  const _ScannedDirectoryFile({
    required this.relativeName,
    required this.path,
    required this.size,
    required this.lastModified,
    required this.lastAccessed,
  });
}

class _ScannedDirectoryResult {
  final List<_ScannedDirectoryFile> files;
  final List<String> emptyDirectories;

  const _ScannedDirectoryResult({
    required this.files,
    required this.emptyDirectories,
  });
}

Future<_ScannedDirectoryResult> _scanDirectoryIsolate(
  String directoryPath, {
  List<String> defaultIgnorePatterns = kDefaultIgnorePatterns,
}) async {
  final results = <_ScannedDirectoryFile>[];
  final directoryName = p.basename(directoryPath);
  final sendIgnore = SendIgnore(initialPatterns: defaultIgnorePatterns);

  final entities = <FileSystemEntity>[];
  await for (final entity in Directory(directoryPath).list(recursive: true, followLinks: false)) {
    entities.add(entity);
  }
  entities.sort((a, b) => a.path.length.compareTo(b.path.length));

  // Pass 1: Load all .sendignore files first (shallowest to deepest) so directory ignore rules
  // apply accurately even when a directory path is shorter than `.sendignore`.
  for (final entity in entities) {
    if (entity is File && sendIgnore.isIgnoreFile(p.basename(entity.path))) {
      final innerRelative = p.relative(entity.path, from: directoryPath).replaceAll('\\', '/');
      try {
        sendIgnore.loadIgnoreContent(
          parentPath: innerRelative.contains('/') ? p.dirname(innerRelative) : null,
          ignoreContents: await entity.readAsLines(),
        );
      } on FileSystemException {
        continue;
      }
    }
  }

  final allDirectories = <String>{directoryName};
  final nonEmptyDirectories = <String>{};

  // Pass 2: Evaluate directories and non-ignore files against loaded rules.
  for (final entity in entities) {
    final innerRelative = p.relative(entity.path, from: directoryPath).replaceAll('\\', '/');
    final relative = '$directoryName/$innerRelative';
    if (entity is Directory) {
      if (!sendIgnore.isIgnored(innerRelative, isDirectory: true)) {
        allDirectories.add(relative);
      }
      continue;
    }
    if (entity is File) {
      try {
        if (sendIgnore.isIgnoreFile(p.basename(entity.path))) {
          continue;
        } else if (sendIgnore.isIgnored(innerRelative)) {
          continue;
        }

        results.add(
          _ScannedDirectoryFile(
            relativeName: relative,
            path: entity.path,
            size: entity.lengthSync(),
            lastModified: entity.lastModifiedSync().toUtc(),
            lastAccessed: entity.lastAccessedSync().toUtc(),
          ),
        );

        // Mark all ancestor directories as non-empty.
        var parent = p.posix.dirname(relative);
        while (parent.isNotEmpty && parent != '.') {
          if (!nonEmptyDirectories.add(parent)) {
            break;
          }
          parent = p.posix.dirname(parent);
        }
      } on FileSystemException {
        continue;
      }
    }
  }

  // Also mark ancestor directories of any kept empty subdirectories so only leaf/empty dirs remain,
  // or keep all empty directories (excluding root if non-empty, and pruning intermediate parents of empty dirs).
  final emptyDirs = <String>[];
  final sortedDirs = allDirectories.toList()..sort((a, b) => b.length.compareTo(a.length));
  final coveredByChildEmptyDir = <String>{};
  for (final dir in sortedDirs) {
    if (nonEmptyDirectories.contains(dir) || coveredByChildEmptyDir.contains(dir)) {
      continue;
    }
    emptyDirs.add(dir);
    var parent = p.posix.dirname(dir);
    while (parent.isNotEmpty && parent != '.') {
      coveredByChildEmptyDir.add(parent);
      parent = p.posix.dirname(parent);
    }
  }
  emptyDirs.sort();

  return _ScannedDirectoryResult(
    files: results,
    emptyDirectories: emptyDirs,
  );
}

/// Adds one or more files to the list.
class AddFilesAction<T> extends AsyncReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> {
  final Iterable<T> files;
  final Future<CrossFile> Function(T) converter;

  AddFilesAction({
    required this.files,
    required this.converter,
  });

  @override
  Future<List<CrossFile>> reduce() async {
    final existingKeys = <String>{
      for (final f in state) _dedupKey(f),
    };
    final newFiles = <CrossFile>[];
    for (final file in files) {
      // we do it sequential because there are bugs
      //  https://github.com/fluttercandies/flutter_photo_manager/issues/589

      final crossFile = await converter(file);
      if (existingKeys.add(_dedupKey(crossFile))) {
        newFiles.add(crossFile);
      }
    }
    return List.unmodifiable([
      ...state,
      ...newFiles,
    ]);
  }
}

/// Adds files inside the directory recursively.
class AddDirectoryAction extends AsyncReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> with GlobalActions {
  final String directoryPath;
  final List<String>? ignorePatterns;

  AddDirectoryAction(this.directoryPath, {this.ignorePatterns});

  @override
  Future<List<CrossFile>> reduce() async {
    final targetPath = directoryPath;
    final patterns = ignorePatterns ?? notifier.readIgnorePatternsSafely();
    _logger.info('Reading files in $targetPath');
    final scanned = await Isolate.run(
      () => _scanDirectoryIsolate(
        targetPath,
        defaultIgnorePatterns: patterns,
      ),
    );
    final existingKeys = <String>{
      for (final f in state) _dedupKey(f),
    };
    final newFiles = <CrossFile>[];
    for (final item in scanned.files) {
      if (!existingKeys.add(item.path)) {
        continue;
      }
      newFiles.add(
        CrossFile(
          name: item.relativeName,
          fileType: item.relativeName.guessFileType(),
          size: item.size,
          thumbnail: null,
          asset: null,
          path: item.path,
          bytes: null,
          lastModified: item.lastModified,
          lastAccessed: item.lastAccessed,
        ),
      );
    }

    if (scanned.emptyDirectories.isNotEmpty) {
      notifier.addEmptyDirectories(scanned.emptyDirectories);
    }

    _logger.info('Added ${newFiles.length} file(s) and ${scanned.emptyDirectories.length} empty dir(s) from $directoryPath');

    return List.unmodifiable([
      ...state,
      ...newFiles,
    ]);
  }
}

/// A special [AddDirectoryAction] specifically for Android.
class AddAndroidDirectoryAction extends AsyncReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> {
  final android_channel.PickDirectoryResult result;

  AddAndroidDirectoryAction(this.result);

  @override
  Future<List<CrossFile>> reduce() async {
    final newFiles = <CrossFile>[];
    _logger.info('Reading files in ${result.directoryUri}');

    final basePath = ContentUriHelper.getPathFromTreeUri(result.directoryUri);
    if (basePath == null) {
      _logger.warning('Could not get base path from ${result.directoryUri}');
      return state;
    }
    final folderName = ContentUriHelper.getEntityNameFromPath(basePath);
    if (folderName == null) {
      _logger.warning('Could not get folder name from $basePath');
      return state;
    }

    final existingKeys = <String>{
      for (final f in state) _dedupKey(f),
    };

    for (final file in result.files) {
      final relative = ContentUriHelper.guessRelativePathFromPickedFileContentUri(
        folderContentUri: result.directoryUri,
        basePath: basePath,
        folderName: folderName,
        uri: file.uri,
      );
      if (relative == null) {
        _logger.warning('Could not get relative path from ${file.uri}');
        continue;
      }
      _logger.info('Add file $relative (${file.uri})');

      final crossFile = CrossFile(
        name: relative,
        fileType: file.name.guessFileType(),
        size: file.size,
        thumbnail: null,
        asset: null,
        path: file.uri,
        bytes: null,
        lastModified: DateTime.fromMillisecondsSinceEpoch(file.lastModified, isUtc: true),
        lastAccessed: null,
      );

      if (existingKeys.add(_dedupKey(crossFile))) {
        newFiles.add(crossFile);
      }
    }

    return List.unmodifiable([
      ...state,
      ...newFiles,
    ]);
  }
}

/// Removes a file at the given [index].
class RemoveSelectedFileAction extends ReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> with GlobalActions {
  final int index;

  RemoveSelectedFileAction(this.index);

  @override
  List<CrossFile> reduce() {
    return List<CrossFile>.unmodifiable([...state]..removeAt(index));
  }

  @override
  void after() {
    if (state.isEmpty) {
      notifier.clearEmptyDirectories();
      global.dispatchAsync(ClearCacheAction()); // ignore: discarded_futures
    }
  }
}

/// Loads the selection from the arguments of the app start.
/// Returns `true` if files were added.
class LoadSelectionFromArgsAction extends AsyncReduxActionWithResult<SelectedSendingFilesNotifier, List<CrossFile>, bool> {
  final List<String> args;

  LoadSelectionFromArgsAction(this.args);

  @override
  Future<(List<CrossFile>, bool)> reduce() async {
    bool filesAdded = false;
    bool nextShare = false;
    bool nextText = false;
    for (final arg in args) {
      if (arg == '--share') {
        nextShare = true;
        continue;
      }
      if (arg == '--text' || arg == '-t') {
        nextText = true;
        continue;
      }
      if (nextShare) {
        nextShare = false;
        final json = jsonDecode(arg);
        final SharedMedia payload = SharedMedia.decode(json);
        final message = payload.content;
        if (message != null && message.trim().isNotEmpty) {
          dispatch(AddMessageAction(message: message));
        }
        await dispatchAsync(
          AddFilesAction(
            files: payload.attachments?.where((a) => a != null).cast<SharedAttachment>() ?? <SharedAttachment>[],
            converter: CrossFileConverters.convertSharedAttachment,
          ),
        );
        filesAdded = true;
        continue;
      }
      if (nextText) {
        nextText = false;
        if (arg.trim().isNotEmpty) {
          dispatch(AddMessageAction(message: arg.trim()));
          filesAdded = true;
        }
        continue;
      }
      if (arg.startsWith('-')) {
        continue;
      }

      final file = File(arg);
      final directory = Directory(arg);

      if (file.existsSync()) {
        await dispatchAsync(
          AddFilesAction(
            files: [file],
            converter: CrossFileConverters.convertFile,
          ),
        );
        filesAdded = true;
      } else if (directory.existsSync()) {
        await dispatchAsync(AddDirectoryAction(arg));
        filesAdded = true;
      }
    }

    return (state, filesAdded);
  }
}

/// Removes all files from the list.
class ClearSelectionAction extends ReduxAction<SelectedSendingFilesNotifier, List<CrossFile>> with GlobalActions {
  @override
  List<CrossFile> reduce() {
    return const [];
  }

  @override
  void after() {
    notifier.clearEmptyDirectories();
    global.dispatchAsync(ClearCacheAction()); // ignore: discarded_futures
  }
}
