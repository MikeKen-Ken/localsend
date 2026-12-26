import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/window_dimensions_provider.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:window_manager/window_manager.dart';

final _logger = Logger('WindowWatcher');

class WindowWatcher extends StatefulWidget {
  final Widget child;

  const WindowWatcher({
    required this.child,
    super.key,
  });

  @override
  State<WindowWatcher> createState() => _WindowWatcherState();

  static Future<void> closeWindow(BuildContext context) async {
    final state = context.findAncestorStateOfType<_WindowWatcherState>();
    await state?.onWindowClose();
  }
}

class _WindowWatcherState extends State<WindowWatcher> with WindowListener, WidgetsBindingObserver, Refena {
  WindowDimensionsController? _dimensionsController;
  Timer? _saveDebounceTimer;
  bool _windowReady = false;

  @override
  Widget build(BuildContext context) {
    _dimensionsController = ref.watch(windowDimensionProvider);
    return widget.child;
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    if (checkPlatformIsDesktop()) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) {
          return;
        }
        _windowReady = true;
        try {
          // always handle close actions manually
          await windowManager.setPreventClose(true);
        } catch (e) {
          _logger.warning('Failed to set prevent close', e);
        }
      });
    }
  }

  @override
  void dispose() {
    _saveDebounceTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    windowManager.removeListener(this);
    super.dispose();
  }

  void _scheduleSaveBounds() {
    if (!checkPlatformIsDesktop() || !_windowReady || WindowDimensionsController.isRestoringStartupState) {
      return;
    }
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_saveBoundsNow());
    });
  }

  Future<void> _saveBoundsNow() async {
    _saveDebounceTimer?.cancel();
    if (!checkPlatformIsDesktop() || WindowDimensionsController.isRestoringStartupState) {
      return;
    }
    try {
      await _dimensionsController?.storeCurrentBounds();
    } catch (e) {
      _logger.warning('Failed to save window bounds', e);
    }
  }

  @override
  void didChangeMetrics() => _scheduleSaveBounds();

  @override
  void onWindowMove() => _scheduleSaveBounds();

  @override
  void onWindowResize() => _scheduleSaveBounds();

  @override
  Future<void> onWindowMoved() => _saveBoundsNow();

  @override
  Future<void> onWindowResized() => _saveBoundsNow();

  @override
  Future<void> onWindowMaximize() => _saveBoundsNow();

  @override
  Future<void> onWindowUnmaximize() => _saveBoundsNow();

  @override
  Future<void> onWindowClose() async {
    await _saveBoundsNow();

    if (!checkPlatformIsDesktop()) {
      return;
    }

    try {
      if (ref.read(settingsProvider).minimizeToTray) {
        await hideToTray();
      } else {
        await destroyTray();
        SharedPreferencesFile.flushCurrentSync();
        exit(0);
      }
    } catch (e) {
      _logger.warning('Failed to close window', e);
    }
  }

  @override
  void onWindowFocus() {
    // call set state according to window_manager README
    setState(() {});
  }

  @override
  void onWindowMinimize() {
    ref.notifier(sleepProvider).setState((_) => true);
  }

  @override
  void onWindowRestore() {
    ref.notifier(sleepProvider).setState((_) => false);
  }
}
