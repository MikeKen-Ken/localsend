import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';

void main() {
  test('SharedPreferencesFile coalesces rapid writes and flushes synchronously on demand', () async {
    final tempDir = await Directory.systemTemp.createTemp('prefs_coalesce_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final filePath = '${tempDir.path}${Platform.pathSeparator}settings.json';
    final store = SharedPreferencesFile(filePath: filePath);
    await store.getAll(); // initialize cache and file

    for (var i = 0; i < 5; i++) {
      await store.setValue('Int', 'flutter.k$i', i);
    }

    // Immediate disk file should not yet reflect coalesced updates until flushSync() or debounce timer
    expect(await File(filePath).readAsString(), isEmpty);

    SharedPreferencesFile.flushCurrentSync();
    final flushed = jsonDecode(await File(filePath).readAsString()) as Map<String, dynamic>;
    expect(flushed['flutter.k0'], 0);
    expect(flushed['flutter.k4'], 4);
    expect(File('$filePath.tmp').existsSync(), isFalse);
  });

  test('SharedPreferencesFile persists coalesced writes automatically after delay', () async {
    final tempDir = await Directory.systemTemp.createTemp('prefs_timer_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final filePath = '${tempDir.path}${Platform.pathSeparator}settings.json';
    final store = SharedPreferencesFile(filePath: filePath);
    await store.getAll();
    await store.setValue('String', 'flutter.alias', 'PulseDrop');

    await Future<void>.delayed(const Duration(milliseconds: 220));
    final saved = jsonDecode(await File(filePath).readAsString()) as Map<String, dynamic>;
    expect(saved['flutter.alias'], 'PulseDrop');
  });
}
