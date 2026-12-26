import 'dart:async';
import 'dart:ui';

import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class WindowDimensions {
  final Offset? position;
  final Size size;

  const WindowDimensions({
    required this.position,
    required this.size,
  });
}

final windowDimensionProvider = Provider<WindowDimensionsController>((ref) {
  return WindowDimensionsController(ref.read(persistenceProvider));
});

const Size minimalWindowSize = Size(400, 500);
const Size defaultWindowSize = Size(1120, 760);
const double _frameBorderTolerance = 24.0;

Size computeDefaultWindowSize(Size primaryDisplaySize) {
  if (!primaryDisplaySize.width.isFinite ||
      !primaryDisplaySize.height.isFinite ||
      primaryDisplaySize.width <= 0 ||
      primaryDisplaySize.height <= 0) {
    return defaultWindowSize;
  }

  final maxWidth = primaryDisplaySize.width > minimalWindowSize.width
      ? (primaryDisplaySize.width * 0.9).clamp(minimalWindowSize.width, primaryDisplaySize.width).toDouble()
      : minimalWindowSize.width;
  final maxHeight = primaryDisplaySize.height > minimalWindowSize.height
      ? (primaryDisplaySize.height * 0.9).clamp(minimalWindowSize.height, primaryDisplaySize.height).toDouble()
      : minimalWindowSize.height;

  return Size(
    defaultWindowSize.width.clamp(minimalWindowSize.width, maxWidth).toDouble(),
    defaultWindowSize.height.clamp(minimalWindowSize.height, maxHeight).toDouble(),
  );
}

bool isValidWindowSize(Size size) {
  return size.width.isFinite &&
      size.height.isFinite &&
      size.width >= minimalWindowSize.width &&
      size.height >= minimalWindowSize.height;
}

Size clampWindowSizeToDisplay(Size size, Size displaySize) {
  final safeWidth = size.width.isFinite ? size.width : defaultWindowSize.width;
  final safeHeight = size.height.isFinite ? size.height : defaultWindowSize.height;

  if (!displaySize.width.isFinite ||
      !displaySize.height.isFinite ||
      displaySize.width <= 0 ||
      displaySize.height <= 0) {
    return Size(
      safeWidth < minimalWindowSize.width ? minimalWindowSize.width : safeWidth,
      safeHeight < minimalWindowSize.height ? minimalWindowSize.height : safeHeight,
    );
  }

  final maxWidth = (displaySize.width + _frameBorderTolerance).clamp(minimalWindowSize.width, double.infinity).toDouble();
  final maxHeight = (displaySize.height + _frameBorderTolerance).clamp(minimalWindowSize.height, double.infinity).toDouble();

  return Size(
    safeWidth.clamp(minimalWindowSize.width, maxWidth).toDouble(),
    safeHeight.clamp(minimalWindowSize.height, maxHeight).toDouble(),
  );
}

List<Rect> displaysToRects(List<Display> displays) {
  return displays
      .where((d) {
        final size = d.digestedSize;
        return size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0;
      })
      .map((d) {
        final size = d.digestedSize;
        return Rect.fromLTWH(
          d.visiblePosition?.dx ?? 0,
          d.visiblePosition?.dy ?? 0,
          size.width,
          size.height,
        );
      })
      .toList();
}

Rect? findIntersectingDisplay(Offset position, Size size, List<Rect> displayRects) {
  if (displayRects.isEmpty ||
      !position.dx.isFinite ||
      !position.dy.isFinite ||
      !size.width.isFinite ||
      !size.height.isFinite ||
      size.width <= 0 ||
      size.height <= 0) {
    return null;
  }

  final titleStrip = Rect.fromLTWH(
    position.dx,
    position.dy,
    size.width,
    size.height < 60.0 ? size.height : 60.0,
  );
  final minOverlapWidth = (size.width * 0.25).clamp(1.0, 100.0).toDouble();
  const minOverlapHeight = 10.0;

  Rect? bestRect;
  double bestArea = 0.0;

  for (final rect in displayRects) {
    final overlap = titleStrip.intersect(rect);
    if (overlap.width >= minOverlapWidth && overlap.height >= minOverlapHeight) {
      final area = overlap.width * overlap.height;
      if (area > bestArea) {
        bestArea = area;
        bestRect = rect;
      }
    }
  }

  return bestRect;
}

bool isWindowPositionVisible(Offset position, Size size, List<Rect> displayRects) {
  return findIntersectingDisplay(position, size, displayRects) != null;
}

class WindowDimensionsController {
  /// Suppresses persisting transient window metrics while startup bounds/maximize state is being applied.
  static bool isRestoringStartupState = false;

  /// Remembers maximized launch preference when started with `--hidden` so the first tray show applies it.
  static bool pendingMaximizeOnShow = false;

  final PersistenceService _service;
  final WindowManager _windowManager;
  final ScreenRetriever _screenRetriever;
  Future<void> _storeTail = Future<void>.value();

  WindowDimensionsController(
    this._service, {
    WindowManager? windowManager,
    ScreenRetriever? screenRetriever,
  }) : _windowManager = windowManager ?? WindowManager.instance,
       _screenRetriever = screenRetriever ?? ScreenRetriever.instance;

  /// Sets window position & size according to saved settings.
  /// Returns whether the window should be maximized once shown.
  Future<bool> initDimensionsConfiguration() async {
    await _windowManager.setMinimumSize(minimalWindowSize);

    Display? primaryDisplay;
    try {
      primaryDisplay = await _screenRetriever.getPrimaryDisplay();
    } catch (_) {}

    List<Display> allDisplays = const [];
    try {
      allDisplays = await _screenRetriever.getAllDisplays();
    } catch (_) {}

    final displayRects = displaysToRects(
      allDisplays.isNotEmpty ? allDisplays : [if (primaryDisplay != null) primaryDisplay],
    );
    final primarySize = primaryDisplay?.digestedSize ?? defaultWindowSize;

    // load saved Window placement and preferences
    final useSavedPlacement = _service.getSaveWindowPlacement();
    final persistedDimensions = _service.getWindowLastDimensions();
    final shouldStartMaximized = _service.getWindowMaximized();

    if (persistedDimensions != null) {
      final savedPosition = useSavedPlacement ? persistedDimensions.position : null;
      final matchedDisplay = savedPosition != null
          ? findIntersectingDisplay(savedPosition, persistedDimensions.size, displayRects)
          : null;
      final targetSize = clampWindowSizeToDisplay(
        persistedDimensions.size,
        matchedDisplay?.size ?? primarySize,
      );

      if (matchedDisplay != null && savedPosition != null) {
        await _windowManager.setBounds(null, position: savedPosition, size: targetSize);
        // Re-apply logical size once when crossing mixed-DPI monitors triggers WM_DPICHANGED rescaling.
        final actual = await _windowManager.getBounds();
        if ((actual.width - targetSize.width).abs() > 2.0 || (actual.height - targetSize.height).abs() > 2.0) {
          await _windowManager.setSize(targetSize);
        }
      } else {
        await _windowManager.setSize(targetSize);
        await _windowManager.center();
      }
    } else {
      final initialSize = computeDefaultWindowSize(primarySize);
      await _windowManager.setSize(initialSize);
      await _windowManager.center();
    }

    return shouldStartMaximized;
  }

  Future<bool> isInScreenBounds(Offset windowPosition, [Size? windowSize]) async {
    List<Display> allDisplays = const [];
    try {
      allDisplays = await _screenRetriever.getAllDisplays();
    } catch (_) {}

    if (allDisplays.isEmpty) {
      try {
        final primaryDisplay = await _screenRetriever.getPrimaryDisplay();
        allDisplays = [primaryDisplay];
      } catch (_) {}
    }

    final displayRects = displaysToRects(allDisplays);
    return isWindowPositionVisible(
      windowPosition,
      windowSize ?? minimalWindowSize,
      displayRects,
    );
  }

  Future<void> storeCurrentBounds({bool allowHidden = false}) {
    final completer = Completer<void>();
    _storeTail = _storeTail.then((_) async {
      try {
        await _storeCurrentBoundsImpl(allowHidden: allowHidden);
        completer.complete();
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _storeCurrentBoundsImpl({bool allowHidden = false}) async {
    if (!allowHidden && !await _windowManager.isVisible()) {
      return;
    }

    if (await _windowManager.isMinimized() || await _windowManager.isFullScreen()) {
      return;
    }

    if (await _windowManager.isMaximized()) {
      if (!_service.getWindowMaximized()) {
        await _service.setWindowMaximized(true);
      }
      return;
    }

    if (_service.getWindowMaximized()) {
      await _service.setWindowMaximized(false);
    }

    final bounds = await _windowManager.getBounds();
    await storeDimensions(
      windowOffset: bounds.topLeft,
      windowSize: bounds.size,
    );
  }

  Future<void> storeDimensions({
    required Offset windowOffset,
    required Size windowSize,
  }) async {
    await storeSize(windowSize: windowSize);
    await storePosition(windowOffset: windowOffset, windowSize: windowSize);
  }

  Future<void> storePosition({
    required Offset windowOffset,
    Size? windowSize,
  }) async {
    if (await isInScreenBounds(windowOffset, windowSize)) {
      if (_service.getWindowLastDimensions()?.position == windowOffset) {
        return;
      }
      await _service.setWindowOffsetX(windowOffset.dx);
      await _service.setWindowOffsetY(windowOffset.dy);
    }
  }

  Future<void> storeSize({required Size windowSize}) async {
    if (!isValidWindowSize(windowSize)) {
      return;
    }
    if (_service.getWindowLastDimensions()?.size == windowSize) {
      return;
    }
    await _service.setWindowHeight(windowSize.height);
    await _service.setWindowWidth(windowSize.width);
  }
}

extension on Display {
  Size get digestedSize => visibleSize ?? size;
}
