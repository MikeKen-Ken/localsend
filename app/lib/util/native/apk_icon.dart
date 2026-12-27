import 'dart:collection';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:common/model/file_type.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;

const int _maxApkIconCacheEntries = 64;
const int _maxApkIconCacheBytes = 8 * 1024 * 1024;

class _ApkIconCacheEntry {
  final Uint8List? bytes;
  final int byteSize;

  _ApkIconCacheEntry(this.bytes) : byteSize = bytes?.lengthInBytes ?? 0;
}

final LinkedHashMap<String, _ApkIconCacheEntry> _apkIconMemoryCache = LinkedHashMap();
int _apkIconMemoryCacheBytes = 0;

const _densityRank = <String, int>{
  'xxxhdpi': 6,
  'xxhdpi': 5,
  'xhdpi': 4,
  'hdpi': 3,
  'mdpi': 2,
  'ldpi': 1,
};

final _launcherPng = RegExp(
  r'^res/(mipmap|drawable)(?:-([a-zA-Z0-9]+))?/(ic_launcher(?:_round|_foreground)?)\.png$',
  caseSensitive: false,
);

@visibleForTesting
void debugResetApkIconCache() {
  _apkIconMemoryCache.clear();
  _apkIconMemoryCacheBytes = 0;
}

@visibleForTesting
int get debugApkIconCacheCount => _apkIconMemoryCache.length;

@visibleForTesting
int get debugApkIconCacheBytes => _apkIconMemoryCacheBytes;

@visibleForTesting
bool debugHasCachedApkIcon(String path) {
  final prefix = '${File(path).absolute.path}|';
  return _apkIconMemoryCache.keys.any((k) => k.startsWith(prefix));
}

void _putApkIconCache(String key, Uint8List? bytes) {
  final existing = _apkIconMemoryCache.remove(key);
  if (existing != null) {
    _apkIconMemoryCacheBytes -= existing.byteSize;
  }

  final entry = _ApkIconCacheEntry(bytes);
  if (entry.byteSize > _maxApkIconCacheBytes) {
    return;
  }

  _apkIconMemoryCache[key] = entry;
  _apkIconMemoryCacheBytes += entry.byteSize;

  while (_apkIconMemoryCache.length > _maxApkIconCacheEntries || _apkIconMemoryCacheBytes > _maxApkIconCacheBytes) {
    final oldestKey = _apkIconMemoryCache.keys.first;
    final evicted = _apkIconMemoryCache.remove(oldestKey);
    if (evicted != null) {
      _apkIconMemoryCacheBytes -= evicted.byteSize;
    }
  }
}

Uint8List? _getApkIconCache(String key, {required void Function(bool hit) onLookup}) {
  final existing = _apkIconMemoryCache.remove(key);
  if (existing == null) {
    onLookup(false);
    return null;
  }
  _apkIconMemoryCache[key] = existing;
  onLookup(true);
  return existing.bytes;
}

/// Picks the densest launcher PNG inside an APK zip listing.
@visibleForTesting
String? pickBestApkIconPath(Iterable<String> names) {
  String? best;
  var bestScore = -1;
  for (final raw in names) {
    final name = raw.replaceAll('\\', '/');
    final match = _launcherPng.firstMatch(name);
    if (match == null) {
      continue;
    }
    final folder = match.group(1)!.toLowerCase();
    final qualifier = (match.group(2) ?? '').toLowerCase();
    final file = match.group(3)!.toLowerCase();
    final density = _densityFromQualifier(qualifier);
    var score = density * 10;
    if (folder == 'mipmap') {
      score += 3;
    }
    if (file == 'ic_launcher') {
      score += 2;
    } else if (file == 'ic_launcher_round') {
      score += 1;
    }
    if (score > bestScore) {
      bestScore = score;
      best = name;
    }
  }
  return best;
}

int _densityFromQualifier(String qualifier) {
  if (qualifier.isEmpty) {
    return 0;
  }
  for (final entry in _densityRank.entries) {
    if (qualifier == entry.key || qualifier.split('-').contains(entry.key)) {
      return entry.value;
    }
  }
  return 0;
}

Uint8List? _extractBestIconFromArchive(Archive archive) {
  final best = pickBestApkIconPath(archive.map((e) => e.name));
  if (best == null) {
    return null;
  }
  for (final file in archive) {
    if (file.name.replaceAll('\\', '/') != best || !file.isFile) {
      continue;
    }
    final bytes = file.readBytes();
    if (bytes != null && bytes.isNotEmpty) {
      return Uint8List.fromList(bytes);
    }
  }
  return null;
}

Uint8List? extractApkIconFromArchiveBytes(List<int> zipBytes) {
  final archive = ZipDecoder().decodeBytes(zipBytes, verify: false);
  try {
    return _extractBestIconFromArchive(archive);
  } finally {
    archive.clearSync();
  }
}

Uint8List? _extractApkIconSync(String path) {
  final input = InputFileStream(path);
  Archive? archive;
  try {
    archive = ZipDecoder().decodeStream(input, verify: false);
    return _extractBestIconFromArchive(archive);
  } catch (_) {
    return null;
  } finally {
    archive?.clearSync();
    input.closeSync();
  }
}

Future<Uint8List?> extractApkIconBytes(String? path, {FileType? fileType}) async {
  if (kIsWeb || path == null || path.isEmpty) {
    return null;
  }
  if (fileType != null && fileType != FileType.apk) {
    return null;
  }
  if (fileType == null && path.fileName.guessFileType() != FileType.apk) {
    return null;
  }
  if (path.startsWith('content://')) {
    return null;
  }

  final file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  final stat = file.statSync();
  final cacheKey = '${file.absolute.path}|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
  var cacheHit = false;
  final cached = _getApkIconCache(cacheKey, onLookup: (hit) => cacheHit = hit);
  if (cacheHit) {
    return cached;
  }

  Uint8List? bytes;
  if (defaultTargetPlatform == TargetPlatform.android) {
    bytes = await android_channel.extractApkIcon(path);
  }
  bytes ??= await Isolate.run(() => _extractApkIconSync(path));
  _putApkIconCache(cacheKey, bytes);
  return bytes;
}
