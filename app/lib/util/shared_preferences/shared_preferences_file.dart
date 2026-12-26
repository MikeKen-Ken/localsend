import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const _beautyEncoder = JsonEncoder.withIndent('  ');
const _encoder = JsonEncoder();
const _writeCoalesceDelay = Duration(milliseconds: 150);

/// Custom implementation of SharedPreferencesStorePlatform
/// that uses a custom file with 150ms write coalescing and atomic temp-file rename.
class SharedPreferencesFile extends SharedPreferencesStorePlatform {
  static SharedPreferencesFile? _activeInstance;

  /// Synchronously flushes any pending coalesced write on the active instance (e.g. before `exit(0)`).
  static void flushCurrentSync() {
    _activeInstance?.flushSync();
  }

  final File _file;
  final bool beautify;
  Timer? _flushTimer;
  bool _dirty = false;

  SharedPreferencesFile({
    required String filePath,
    this.beautify = false,
  }) : _file = File(filePath) {
    _activeInstance = this;
  }

  late final Map<String, Object> _cache = _getAll();

  bool exists() {
    return _file.existsSync();
  }

  String getPath() {
    return _file.path;
  }

  @override
  Future<bool> clear() {
    _cache.clear();
    _dirty = true;
    flushSync();
    return Future.value(true);
  }

  @override
  Future<Map<String, Object>> getAll() async {
    return _cache;
  }

  Map<String, Object> _getAll() {
    if (!_file.existsSync()) {
      _file.createSync(recursive: true);
    }

    try {
      return json.decode(_file.readAsStringSync()).cast<String, Object>();
    } catch (e) {
      return {};
    }
  }

  @override
  Future<bool> remove(String key) {
    _cache.remove(key);
    _scheduleFlush();
    return Future.value(true);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    _cache[key] = value;
    _scheduleFlush();
    return Future.value(true);
  }

  void _scheduleFlush() {
    _dirty = true;
    _flushTimer?.cancel();
    _flushTimer = Timer(_writeCoalesceDelay, flushSync);
  }

  void flushSync() {
    _flushTimer?.cancel();
    _flushTimer = null;
    if (!_dirty) {
      return;
    }
    _dirty = false;
    _write(_cache);
  }

  void _write(Map<String, dynamic> data) {
    if (!_file.existsSync()) {
      _file.createSync(recursive: true);
    }

    final encoded = (beautify ? _beautyEncoder : _encoder).convert(data);
    final tmpFile = File('${_file.path}.tmp');
    try {
      tmpFile.writeAsStringSync(encoded, flush: true);
      tmpFile.renameSync(_file.path);
    } catch (_) {
      try {
        if (tmpFile.existsSync()) {
          tmpFile.deleteSync();
        }
      } catch (_) {}
      _file.writeAsStringSync(encoded);
    }
  }
}
