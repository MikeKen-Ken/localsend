// ignore_for_file: discarded_futures, unawaited_futures

import 'dart:io';
import 'dart:isolate';

import 'package:common/util/logger.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_foundation/path_provider_foundation.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

final _logger = Logger('ClearCacheAction');

/// Clears the cache.
/// It runs on a separate isolate to avoid blocking the UI.
class ClearCacheAction extends AsyncGlobalAction {
  @override
  Future<void> reduce() async {
    // The token statement must be outside the lambda because it must be executed on the root isolate.
    final token = ServicesBinding.rootIsolateToken;
    if (token == null) {
      return;
    }
    await Isolate.run(() => _clear(token));
  }
}

Future<void> _runSafeClearStep(String label, Future<void> Function() step) async {
  try {
    await step();
  } catch (e) {
    _logger.warning('Failed to clear $label: $e');
  }
}

Future<void> _clear(RootIsolateToken token) async {
  initLogger(Level.ALL);
  try {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  } catch (e) {
    _logger.warning('Failed to initialize background binary messenger: $e');
    return;
  }

  await (
    _runSafeClearStep('file_picker temp files', () => FilePicker.platform.clearTemporaryFiles()),
    _runSafeClearStep('photo_manager cache', () => PhotoManager.clearFileCache()),
    checkPlatform([TargetPlatform.iOS, TargetPlatform.android])
        ? _runSafeClearStep('temp directory', () async {
            final cacheDir = await getTemporaryDirectory();
            await for (final event in cacheDir.list()) {
              if (event is File) {
                try {
                  await event.delete();
                } catch (error) {
                  _logger.warning('Failed to delete file: $error');
                }
              }
            }
          })
        : Future<void>.value(),
    checkPlatform([TargetPlatform.iOS])
        ? _runSafeClearStep('iOS app group directory', () async {
            final directoryPath = await PathProviderFoundation().getContainerPath(
              appGroupIdentifier: 'group.org.localsend.localsendApp',
            );
            if (directoryPath == null) {
              _logger.warning('Failed to get app group directory');
              return;
            }

            final directory = Directory(directoryPath);
            await for (final entry in directory.list(recursive: false, followLinks: false)) {
              if (entry is File && !entry.path.fileName.startsWith('.')) {
                _logger.info('Deleting ${entry.path}');
                entry.deleteSync();
              }
            }
          })
        : Future<void>.value(),
  ).wait;
}
