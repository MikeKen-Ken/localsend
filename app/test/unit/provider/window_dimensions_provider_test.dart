import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/window_dimensions_provider.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class _FakePersistenceService extends Fake implements PersistenceService {
  double? offsetX;
  double? offsetY;
  double? width;
  double? height;
  bool saveWindowPlacement = true;
  bool windowMaximized = false;

  int writeSizeCount = 0;
  int writePositionCount = 0;

  @override
  Future<void> setWindowOffsetX(double x) async {
    offsetX = x;
    writePositionCount++;
  }

  @override
  Future<void> setWindowOffsetY(double y) async {
    offsetY = y;
  }

  @override
  Future<void> setWindowHeight(double height) async {
    this.height = height;
    writeSizeCount++;
  }

  @override
  Future<void> setWindowWidth(double width) async {
    this.width = width;
  }

  @override
  WindowDimensions? getWindowLastDimensions() {
    if (width == null || height == null || !width!.isFinite || !height!.isFinite || width! <= 0 || height! <= 0) {
      return null;
    }
    final position = (offsetX != null && offsetY != null && offsetX!.isFinite && offsetY!.isFinite) ? Offset(offsetX!, offsetY!) : null;
    return WindowDimensions(
      position: position,
      size: Size(width!, height!),
    );
  }

  @override
  Future<void> setSaveWindowPlacement(bool savePlacement) async {
    saveWindowPlacement = savePlacement;
  }

  @override
  bool getSaveWindowPlacement() => saveWindowPlacement;

  @override
  Future<void> setWindowMaximized(bool maximized) async {
    windowMaximized = maximized;
  }

  @override
  bool getWindowMaximized() => windowMaximized;
}

class _FakeWindowManager extends Fake implements WindowManager {
  Size? minimumSize;
  Size? lastSetSize;
  Offset? lastSetPosition;
  bool centered = false;
  Rect currentBounds = const Rect.fromLTWH(100, 100, 1120, 760);
  Rect? forcedBoundsAfterSet;
  int setSizeCalls = 0;
  bool visible = true;
  bool minimized = false;
  bool maximized = false;
  bool fullScreen = false;

  @override
  Future<void> setMinimumSize(Size size) async {
    minimumSize = size;
  }

  @override
  Future<void> setSize(Size size, {bool animate = false}) async {
    setSizeCalls++;
    lastSetSize = size;
    currentBounds = Rect.fromLTWH(currentBounds.left, currentBounds.top, size.width, size.height);
  }

  @override
  Future<void> setBounds(
    Rect? bounds, {
    Offset? position,
    Size? size,
    bool animate = false,
  }) async {
    final targetPos = bounds?.topLeft ?? position ?? currentBounds.topLeft;
    final targetSize = bounds?.size ?? size ?? currentBounds.size;
    lastSetPosition = targetPos;
    lastSetSize = targetSize;
    currentBounds = forcedBoundsAfterSet ?? Rect.fromLTWH(targetPos.dx, targetPos.dy, targetSize.width, targetSize.height);
  }

  @override
  Future<void> center({bool animate = false}) async {
    centered = true;
  }

  @override
  Future<Rect> getBounds() async => currentBounds;

  @override
  Future<bool> isVisible() async => visible;

  @override
  Future<bool> isMinimized() async => minimized;

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<bool> isFullScreen() async => fullScreen;
}

class _FakeScreenRetriever extends Fake implements ScreenRetriever {
  Display primaryDisplay;
  List<Display> allDisplays;
  bool throwOnGetAllDisplays = false;

  _FakeScreenRetriever({
    required this.primaryDisplay,
    required this.allDisplays,
  });

  @override
  Future<Display> getPrimaryDisplay() async => primaryDisplay;

  @override
  Future<List<Display>> getAllDisplays() async {
    if (throwOnGetAllDisplays) {
      throw Exception('Display query failed');
    }
    return allDisplays;
  }
}

Display _makeDisplay({
  String id = 'primary',
  required Size size,
  Size? visibleSize,
  Offset? visiblePosition,
}) {
  return Display(
    id: id,
    size: size,
    visibleSize: visibleSize,
    visiblePosition: visiblePosition,
  );
}

void main() {
  group('computeDefaultWindowSize', () {
    test('returns 1120x760 on 1080p and 1440p displays', () {
      expect(computeDefaultWindowSize(const Size(1920, 1080)), const Size(1120, 760));
      expect(computeDefaultWindowSize(const Size(2560, 1440)), const Size(1120, 760));
    });

    test('clamps height smoothly on 1080p at 150% DPI (1280x680)', () {
      expect(computeDefaultWindowSize(const Size(1280, 680)), const Size(1120, 612));
    });

    test('scales smoothly on 1080p at 175% DPI (1097x582) instead of dropping to 400x500', () {
      final result = computeDefaultWindowSize(const Size(1097, 582));
      expect(result.width, closeTo(987.3, 0.01));
      expect(result.height, closeTo(523.8, 0.01));
      expect(result, isNot(minimalWindowSize));
    });

    test('clamps to minimalWindowSize on tiny displays', () {
      expect(computeDefaultWindowSize(const Size(300, 400)), minimalWindowSize);
    });

    test('falls back to defaultWindowSize on invalid or zero display size', () {
      expect(computeDefaultWindowSize(Size.zero), defaultWindowSize);
      expect(computeDefaultWindowSize(const Size(-100, 800)), defaultWindowSize);
      expect(computeDefaultWindowSize(const Size(double.nan, 800)), defaultWindowSize);
    });
  });

  group('isWindowPositionVisible & clampWindowSizeToDisplay', () {
    test('allows Windows DWM edge snap (-7, 0, 960, 1087) on 1920x1080', () {
      const displayRects = [Rect.fromLTWH(0, 0, 1920, 1080)];
      const pos = Offset(-7, 0);
      const size = Size(960, 1087);

      expect(isWindowPositionVisible(pos, size, displayRects), isTrue);
      expect(clampWindowSizeToDisplay(size, const Size(1920, 1080)), size);
    });

    test('supports multi-monitor negative X and primary display with left taskbar', () {
      const displayRects = [
        Rect.fromLTWH(48, 0, 1872, 1080),
        Rect.fromLTWH(-1920, 0, 1920, 1080),
      ];

      expect(isWindowPositionVisible(const Offset(-1600, 120), const Size(1120, 760), displayRects), isTrue);
      expect(isWindowPositionVisible(const Offset(100, 80), const Size(1120, 760), displayRects), isTrue);
    });

    test('supports vertically stacked monitor with negative Y', () {
      const displayRects = [
        Rect.fromLTWH(0, 0, 1920, 1080),
        Rect.fromLTWH(0, -1080, 1920, 1080),
      ];

      expect(isWindowPositionVisible(const Offset(200, -900), const Size(1120, 760), displayRects), isTrue);
    });

    test('rejects off-screen position from unplugged monitor or Windows minimized coordinates', () {
      const displayRects = [Rect.fromLTWH(48, 0, 1872, 1080)];

      expect(isWindowPositionVisible(const Offset(-1500, 100), const Size(1120, 760), displayRects), isFalse);
      expect(isWindowPositionVisible(const Offset(-32000, -32000), const Size(1120, 760), displayRects), isFalse);
    });

    test('clamps oversized saved window onto smaller monitor with border tolerance', () {
      expect(
        clampWindowSizeToDisplay(const Size(2400, 1400), const Size(1280, 720)),
        const Size(1304, 744),
      );
    });
  });

  group('WindowDimensionsController', () {
    late _FakePersistenceService persistence;
    late _FakeWindowManager windowManager;
    late _FakeScreenRetriever screenRetriever;
    late WindowDimensionsController controller;

    setUp(() {
      persistence = _FakePersistenceService();
      windowManager = _FakeWindowManager();
      screenRetriever = _FakeScreenRetriever(
        primaryDisplay: _makeDisplay(
          size: const Size(1920, 1080),
          visibleSize: const Size(1872, 1080),
          visiblePosition: const Offset(48, 0),
        ),
        allDisplays: [
          _makeDisplay(
            id: 'primary',
            size: const Size(1920, 1080),
            visibleSize: const Size(1872, 1080),
            visiblePosition: const Offset(48, 0),
          ),
        ],
      );
      controller = WindowDimensionsController(
        persistence,
        windowManager: windowManager,
        screenRetriever: screenRetriever,
      );
    });

    test('first start uses computeDefaultWindowSize and centers window', () async {
      final shouldMaximize = await controller.initDimensionsConfiguration();

      expect(shouldMaximize, isFalse);
      expect(windowManager.minimumSize, minimalWindowSize);
      expect(windowManager.lastSetSize, defaultWindowSize);
      expect(windowManager.centered, isTrue);
    });

    test('restores saved size and centers even when position was never saved', () async {
      persistence.width = 1340;
      persistence.height = 820;

      await controller.initDimensionsConfiguration();

      expect(windowManager.lastSetSize, const Size(1340, 820));
      expect(windowManager.lastSetPosition, isNull);
      expect(windowManager.centered, isTrue);
    });

    test('restores saved size and centers when saveWindowPlacement is false', () async {
      persistence.saveWindowPlacement = false;
      persistence.offsetX = 120;
      persistence.offsetY = 90;
      persistence.width = 1260;
      persistence.height = 780;

      await controller.initDimensionsConfiguration();

      expect(windowManager.lastSetSize, const Size(1260, 780));
      expect(windowManager.lastSetPosition, isNull);
      expect(windowManager.centered, isTrue);
    });

    test('restores saved size and centers when saved position is off-screen', () async {
      persistence.offsetX = -1500;
      persistence.offsetY = 100;
      persistence.width = 1280;
      persistence.height = 800;

      await controller.initDimensionsConfiguration();

      expect(windowManager.lastSetSize, const Size(1280, 800));
      expect(windowManager.lastSetPosition, isNull);
      expect(windowManager.centered, isTrue);
    });

    test('restores exact bounds via setBounds when position and size are valid', () async {
      persistence.offsetX = 220;
      persistence.offsetY = 110;
      persistence.width = 1240;
      persistence.height = 790;

      await controller.initDimensionsConfiguration();

      expect(windowManager.lastSetPosition, const Offset(220, 110));
      expect(windowManager.lastSetSize, const Size(1240, 790));
      expect(windowManager.centered, isFalse);
    });

    test('storeCurrentBounds ignores minimized, hidden, and fullscreen windows', () async {
      persistence.offsetX = 150;
      persistence.offsetY = 120;
      persistence.width = 1200;
      persistence.height = 780;

      windowManager.currentBounds = const Rect.fromLTWH(-32000, -32000, 160, 28);
      windowManager.minimized = true;
      await controller.storeCurrentBounds();

      windowManager.minimized = false;
      windowManager.visible = false;
      await controller.storeCurrentBounds();

      windowManager.visible = true;
      windowManager.fullScreen = true;
      await controller.storeCurrentBounds();

      expect(persistence.width, 1200);
      expect(persistence.height, 780);
      expect(persistence.offsetX, 150);
      expect(persistence.offsetY, 120);
    });

    test('storeCurrentBounds preserves normal size when maximized and restores maximized flag', () async {
      persistence.offsetX = 200;
      persistence.offsetY = 140;
      persistence.width = 1180;
      persistence.height = 740;

      windowManager.maximized = true;
      windowManager.currentBounds = const Rect.fromLTWH(48, 0, 1872, 1080);

      await controller.storeCurrentBounds();

      expect(persistence.windowMaximized, isTrue);
      expect(persistence.width, 1180);
      expect(persistence.height, 740);
      expect(persistence.offsetX, 200);
      expect(persistence.offsetY, 140);

      final shouldStartMaximized = await controller.initDimensionsConfiguration();
      expect(shouldStartMaximized, isTrue);
      expect(windowManager.lastSetSize, const Size(1180, 740));
      expect(windowManager.lastSetPosition, const Offset(200, 140));

      windowManager.maximized = false;
      windowManager.currentBounds = const Rect.fromLTWH(240, 160, 1300, 820);
      await controller.storeCurrentBounds();

      expect(persistence.windowMaximized, isFalse);
      expect(persistence.width, 1300);
      expect(persistence.height, 820);
      expect(persistence.offsetX, 240);
      expect(persistence.offsetY, 160);
    });

    test('storeDimensions persists valid size even when position is off-screen, and storeSize ignores tiny size', () async {
      await controller.storeDimensions(
        windowOffset: const Offset(-1500, 100),
        windowSize: const Size(1220, 790),
      );

      expect(persistence.width, 1220);
      expect(persistence.height, 790);
      expect(persistence.offsetX, isNull);
      expect(persistence.offsetY, isNull);

      await controller.storeSize(windowSize: const Size(160, 28));
      expect(persistence.width, 1220);
      expect(persistence.height, 790);
    });

    test('exposes startup restore guard and pending maximize flags defaulting to false', () {
      expect(WindowDimensionsController.isRestoringStartupState, isFalse);
      expect(WindowDimensionsController.pendingMaximizeOnShow, isFalse);
      WindowDimensionsController.pendingMaximizeOnShow = true;
      expect(WindowDimensionsController.pendingMaximizeOnShow, isTrue);
      WindowDimensionsController.pendingMaximizeOnShow = false;
    });

    test('re-applies logical size after setBounds when mixed-DPI monitor rescales window', () async {
      persistence.offsetX = 220;
      persistence.offsetY = 110;
      persistence.width = 1240;
      persistence.height = 790;
      windowManager.forcedBoundsAfterSet = const Rect.fromLTWH(220, 110, 992, 632);

      await controller.initDimensionsConfiguration();

      expect(windowManager.setSizeCalls, 1);
      expect(windowManager.lastSetSize, const Size(1240, 790));
      expect(windowManager.currentBounds.size, const Size(1240, 790));
    });
  });
}
