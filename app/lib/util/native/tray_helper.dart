import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/window_dimensions_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:tray_manager/tray_manager.dart' as tm;
import 'package:window_manager/window_manager.dart';

final _logger = Logger('TrayHelper');

enum TrayEntry {
  open,
  close,
}

abstract final class TrayMenuKey {
  static const String status = 'status';
  static const String open = 'open';
  static const String quickSave = 'quick_save';
  static const String quickSaveOff = 'quick_save_off';
  static const String quickSaveFavorites = 'quick_save_favorites';
  static const String quickSaveOn = 'quick_save_on';
  static const String quickSaveCycle = 'quick_save_cycle';
  static const String webWorkspace = 'web_workspace';
  static const String sendClipboard = 'send_clipboard';
  static const String sendClipPrefix = 'send_clip_';
  static const String noFavorites = 'no_favorites';
  static const String openReceiveDir = 'open_receive_dir';
  static const String close = 'close';

  static String sendClipAt(int index) => '$sendClipPrefix$index';

  static int? parseSendClipIndex(String? key) {
    if (key == null || !key.startsWith(sendClipPrefix)) {
      return null;
    }
    return int.tryParse(key.substring(sendClipPrefix.length));
  }
}

@visibleForTesting
List<tm.MenuItem> buildTrayMenuItems({
  required String alias,
  required List<String> localIps,
  required bool quickSave,
  required bool quickSaveFromFavorites,
  required bool webWorkspaceActive,
  required List<FavoriteDevice> favorites,
  required bool supportsSubmenu,
  TargetPlatform? platform,
}) {
  final effectivePlatform = platform ?? defaultTargetPlatform;
  final visualId = formatLocalVisualIds(localIps, maxCount: 1);
  final cleanAlias = alias.trim().isEmpty ? t.appName : alias.trim();
  final statusLabel = visualId.isNotEmpty ? '$cleanAlias · $visualId' : cleanAlias;

  final quickSaveModeLabel = quickSave
      ? t.receiveTab.quickSave.on
      : (quickSaveFromFavorites ? t.receiveTab.quickSave.favorites : t.receiveTab.quickSave.off);
  final quickSaveTitle = t.tray.quickSaveLabel(mode: quickSaveModeLabel);
  final topFavorites = favorites.take(3).toList(growable: false);

  return [
    tm.MenuItem(
      key: TrayMenuKey.status,
      label: statusLabel,
      disabled: true,
    ),
    tm.MenuItem.separator(),
    tm.MenuItem(
      key: TrayEntry.open.name,
      label: t.tray.open,
    ),
    if (supportsSubmenu)
      tm.MenuItem.submenu(
        key: TrayMenuKey.quickSave,
        label: quickSaveTitle,
        submenu: tm.Menu(
          items: [
            tm.MenuItem.checkbox(
              key: TrayMenuKey.quickSaveOff,
              label: t.receiveTab.quickSave.off,
              checked: !quickSave && !quickSaveFromFavorites,
            ),
            tm.MenuItem.checkbox(
              key: TrayMenuKey.quickSaveFavorites,
              label: t.receiveTab.quickSave.favorites,
              checked: !quickSave && quickSaveFromFavorites,
            ),
            tm.MenuItem.checkbox(
              key: TrayMenuKey.quickSaveOn,
              label: t.receiveTab.quickSave.on,
              checked: quickSave,
            ),
          ],
        ),
      )
    else
      tm.MenuItem(
        key: TrayMenuKey.quickSaveCycle,
        label: quickSaveTitle,
      ),
    tm.MenuItem(
      key: TrayMenuKey.webWorkspace,
      label: webWorkspaceActive ? t.tray.webWorkspaceOpen : t.tray.webWorkspaceStart,
    ),
    if (supportsSubmenu)
      tm.MenuItem.submenu(
        key: TrayMenuKey.sendClipboard,
        label: t.tray.sendClipboardTo,
        submenu: tm.Menu(
          items: topFavorites.isEmpty
              ? [
                  tm.MenuItem(
                    key: TrayMenuKey.noFavorites,
                    label: t.tray.noFavorites,
                    disabled: true,
                  ),
                ]
              : [
                  for (var i = 0; i < topFavorites.length; i++)
                    tm.MenuItem(
                      key: TrayMenuKey.sendClipAt(i),
                      label: topFavorites[i].alias,
                    ),
                ],
        ),
      )
    else if (topFavorites.isEmpty)
      tm.MenuItem(
        key: TrayMenuKey.noFavorites,
        label: '${t.tray.sendClipboardTo}: ${t.tray.noFavorites}',
        disabled: true,
      )
    else
      for (var i = 0; i < topFavorites.length; i++)
        tm.MenuItem(
          key: TrayMenuKey.sendClipAt(i),
          label: '${t.tray.sendClipboardTo}: ${topFavorites[i].alias}',
        ),
    tm.MenuItem(
      key: TrayMenuKey.openReceiveDir,
      label: t.tray.openReceiveFolder,
    ),
    tm.MenuItem.separator(),
    tm.MenuItem(
      key: TrayEntry.close.name,
      label: effectivePlatform == TargetPlatform.windows ? t.tray.closeWindows : t.tray.close,
    ),
  ];
}

Future<void> initTray() async {
  if (!checkPlatformHasTray()) {
    return;
  }
  try {
    if (checkPlatform([TargetPlatform.windows])) {
      await tm.trayManager.setIcon(Assets.img.logo);
    } else if (checkPlatform([TargetPlatform.macOS])) {
      // The menu bar icon will created in AppDelegate.swift
      return;
    } else if (checkPlatform([TargetPlatform.linux])) {
      String icon;
      if (await File('/.flatpak-info').exists()) {
        // Icon for Flatpak, which must exist in /app/share/icons/hicolor/*x*/apps.
        icon = 'org.localsend.localsend_app-tray';
      } else {
        icon = Assets.img.logo32White.path;
      }
      _logger.info('Using "$icon" as path of system tray icon');
      await tm.trayManager.setIcon(icon);
    } else {
      await tm.trayManager.setIcon(Assets.img.logo32.path);
    }

    await refreshTrayMenu(
      alias: t.appName,
      localIps: const [],
      quickSave: false,
      quickSaveFromFavorites: false,
      webWorkspaceActive: false,
      favorites: const [],
    );
  } catch (e) {
    _logger.warning('Failed to init tray', e);
  }
}

Future<void> refreshTrayMenu({
  required String alias,
  required List<String> localIps,
  required bool quickSave,
  required bool quickSaveFromFavorites,
  required bool webWorkspaceActive,
  required List<FavoriteDevice> favorites,
}) async {
  if (!checkPlatformHasTray() || checkPlatform([TargetPlatform.macOS])) {
    return;
  }

  final supportsSubmenu = checkPlatform([TargetPlatform.windows]);
  final items = buildTrayMenuItems(
    alias: alias,
    localIps: localIps,
    quickSave: quickSave,
    quickSaveFromFavorites: quickSaveFromFavorites,
    webWorkspaceActive: webWorkspaceActive,
    favorites: favorites,
    supportsSubmenu: supportsSubmenu,
    platform: defaultTargetPlatform,
  );

  try {
    await tm.trayManager.setContextMenu(tm.Menu(items: items));
  } catch (e) {
    if (supportsSubmenu) {
      try {
        final fallbackItems = buildTrayMenuItems(
          alias: alias,
          localIps: localIps,
          quickSave: quickSave,
          quickSaveFromFavorites: quickSaveFromFavorites,
          webWorkspaceActive: webWorkspaceActive,
          favorites: favorites,
          supportsSubmenu: false,
          platform: defaultTargetPlatform,
        );
        await tm.trayManager.setContextMenu(tm.Menu(items: fallbackItems));
      } catch (fallbackError) {
        _logger.warning('Failed to refresh tray menu with flat fallback', fallbackError);
      }
    } else {
      _logger.warning('Failed to refresh tray menu', e);
    }
  }

  // No Linux implementation for setToolTip available as of tray_manager 0.2.2
  // https://pub.dev/packages/tray_manager#api
  if (!checkPlatform([TargetPlatform.linux])) {
    try {
      final visualId = formatLocalVisualIds(localIps, maxCount: 1);
      final tooltip = visualId.isNotEmpty ? '${t.appName} ($visualId)' : t.appName;
      await tm.trayManager.setToolTip(tooltip);
    } catch (_) {}
  }
}

Future<void> hideToTray() async {
  await windowManager.hide();
  if (checkPlatform([TargetPlatform.macOS])) {
    // This will crash on Windows
    // https://github.com/localsend/localsend/issues/32
    await windowManager.setSkipTaskbar(true);
  }

  // Disable animations
  try {
    RefenaScope.defaultRef.notifier(sleepProvider).setState((_) => true);
  } catch (e) {
    _logger.warning('Failed to update sleep state (Refena not yet initialized)', e);
  }
}

Future<void> showFromTray({bool maximize = false}) async {
  final shouldMaximize = maximize || WindowDimensionsController.pendingMaximizeOnShow;
  WindowDimensionsController.pendingMaximizeOnShow = false;
  final prevRestoring = WindowDimensionsController.isRestoringStartupState;
  if (shouldMaximize) {
    WindowDimensionsController.isRestoringStartupState = true;
  }
  try {
    if (shouldMaximize && !checkPlatform([TargetPlatform.macOS])) {
      await windowManager.maximize();
      await windowManager.focus();
    } else {
      await windowManager.show();
      if (shouldMaximize) {
        await windowManager.maximize();
      }
      await windowManager.focus();
    }
    if (checkPlatform([TargetPlatform.macOS])) {
      // This will crash on Windows
      // https://github.com/localsend/localsend/issues/32
      await windowManager.setSkipTaskbar(false);
      appWindow.show();
    }
  } finally {
    if (shouldMaximize) {
      WindowDimensionsController.isRestoringStartupState = prevRestoring;
    }
  }

  // Enable animations
  try {
    RefenaScope.defaultRef.notifier(sleepProvider).setState((_) => false);
  } catch (e) {
    _logger.warning('Failed to update sleep state (Refena not yet initialized)', e);
  }
}

Future<void> destroyTray() async {
  if (!checkPlatform([TargetPlatform.linux])) {
    await tm.trayManager.destroy();
  }
}
