import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/web_workspace_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/window_dimensions_provider.dart';
import 'package:localsend_app/util/device_resolver.dart';
import 'package:localsend_app/util/native/clipboard_helper.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/tray_helper.dart';
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:tray_manager/tray_manager.dart';

final _logger = Logger('TrayWatcher');

class TrayWatcher extends StatefulWidget {
  final Widget child;

  const TrayWatcher({required this.child, super.key});

  @override
  State<TrayWatcher> createState() => _TrayWatcherState();
}

class _TrayWatcherState extends State<TrayWatcher> with TrayListener, Refena {
  static const _listEq = ListEquality<String>();
  Timer? _refreshDebounce;
  _TraySnapshot? _lastSnapshot;
  bool _openingWebWorkspace = false;

  @override
  Widget build(BuildContext context) {
    final (alias, quickSave, quickSaveFromFavorites) = ref.watch(
      settingsProvider.select((s) => (s.alias, s.quickSave, s.quickSaveFromFavorites)),
    );
    final localIps = ref.watch(localIpProvider.select((s) => s.localIps));
    final favorites = ref.watch(favoritesProvider);
    final webWorkspaceActive = ref.watch(serverProvider.select((s) => s?.webWorkspaceState != null));

    final snapshot = _TraySnapshot(
      alias: alias,
      localIps: localIps,
      quickSave: quickSave,
      quickSaveFromFavorites: quickSaveFromFavorites,
      webWorkspaceActive: webWorkspaceActive,
      favoriteKeys: favorites.take(3).map((e) => '${e.fingerprint}:${e.alias}').toList(growable: false),
    );
    if (_lastSnapshot == null || !_lastSnapshot!.equals(snapshot, _listEq)) {
      _lastSnapshot = snapshot;
      _scheduleRefresh();
    }

    return widget.child;
  }

  @override
  void initState() {
    super.initState();
    trayManager.addListener(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scheduleRefresh();
      }
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _refreshDebounce = null;
    trayManager.removeListener(this);
    super.dispose();
  }

  void _scheduleRefresh() {
    if (!checkPlatformHasTray() || checkPlatform([TargetPlatform.macOS])) {
      return;
    }
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) {
        return;
      }
      final settings = ref.read(settingsProvider);
      final localIps = ref.read(localIpProvider).localIps;
      final favorites = ref.read(favoritesProvider);
      final webWorkspaceActive = ref.read(serverProvider)?.webWorkspaceState != null;
      unawaited(
        refreshTrayMenu(
          alias: settings.alias,
          localIps: localIps,
          quickSave: settings.quickSave,
          quickSaveFromFavorites: settings.quickSaveFromFavorites,
          webWorkspaceActive: webWorkspaceActive,
          favorites: favorites,
        ),
      );
    });
  }

  BuildContext? _activeNavContext() {
    try {
      final ctx = Routerino.navigatorKey.currentContext;
      return (ctx != null && ctx.mounted) ? ctx : null;
    } catch (_) {
      return null;
    }
  }

  bool _isTopRouteWebWorkspace(BuildContext navContext) {
    var isTop = false;
    Navigator.maybeOf(navContext)?.popUntil((route) {
      isTop = route.settings.name == 'WebWorkspacePage';
      return true;
    });
    return isTop;
  }

  Future<void> _setQuickSaveMode({
    required bool quickSave,
    required bool quickSaveFromFavorites,
  }) async {
    final notifier = ref.notifier(settingsProvider);
    await notifier.setQuickSave(quickSave);
    await notifier.setQuickSaveFromFavorites(quickSaveFromFavorites);
  }

  Future<void> _cycleQuickSaveMode() async {
    final settings = ref.read(settingsProvider);
    if (!settings.quickSave && !settings.quickSaveFromFavorites) {
      await _setQuickSaveMode(quickSave: false, quickSaveFromFavorites: true);
    } else if (!settings.quickSave && settings.quickSaveFromFavorites) {
      await _setQuickSaveMode(quickSave: true, quickSaveFromFavorites: false);
    } else {
      await _setQuickSaveMode(quickSave: false, quickSaveFromFavorites: false);
    }
  }

  Future<void> _openWebWorkspace() async {
    if (_openingWebWorkspace) {
      return;
    }
    _openingWebWorkspace = true;
    try {
      await showFromTray();
      if (ref.read(serverProvider) == null) {
        await ref.notifier(serverProvider).startServerFromSettings();
      }
      if (ref.read(serverProvider)?.webWorkspaceState == null) {
        await ref.notifier(serverProvider).initializeWebWorkspace();
      }
      final navContext = _activeNavContext();
      if (navContext != null && navContext.mounted && !_isTopRouteWebWorkspace(navContext)) {
        await navContext.push(() => const WebWorkspacePage());
      }
    } catch (e) {
      _logger.warning('Failed to open Web Workspace from tray', e);
    } finally {
      _openingWebWorkspace = false;
    }
  }

  Future<void> _sendClipboardToFavorite(int index) async {
    final favorites = ref.read(favoritesProvider);
    if (index < 0 || index >= favorites.length) {
      return;
    }
    final fav = favorites[index];
    final files = await readClipboardAsCrossFiles();
    if (files.isEmpty) {
      await showFromTray();
      final navContext = _activeNavContext();
      if (navContext != null && navContext.mounted) {
        navContext.showSnackBar(t.general.noItemInClipboard);
      }
      return;
    }
    final target = DeviceResolver.deviceForFavorite(ref, fav);
    await ref.notifier(sendProvider).startSession(
          target: target,
          files: files,
          background: true,
        );
  }

  Future<void> _openReceiveFolder() async {
    try {
      final dir = ref.read(settingsProvider).destination ?? await getDefaultDestinationDirectory();
      await openFolder(folderPath: dir);
    } catch (e) {
      _logger.warning('Failed to open receive folder from tray', e);
    }
  }

  @override
  void onTrayIconMouseDown() async {
    if (checkPlatform([TargetPlatform.macOS])) {
      await trayManager.popUpContextMenu();
    } else {
      await showFromTray();
    }
  }

  @override
  void onTrayIconRightMouseDown() async {
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    final key = menuItem.key;
    final clipIndex = TrayMenuKey.parseSendClipIndex(key);
    if (clipIndex != null) {
      await _sendClipboardToFavorite(clipIndex);
      return;
    }

    switch (key) {
      case TrayMenuKey.open:
        await showFromTray();
        break;
      case TrayMenuKey.quickSaveOff:
        await _setQuickSaveMode(quickSave: false, quickSaveFromFavorites: false);
        break;
      case TrayMenuKey.quickSaveFavorites:
        await _setQuickSaveMode(quickSave: false, quickSaveFromFavorites: true);
        break;
      case TrayMenuKey.quickSaveOn:
        await _setQuickSaveMode(quickSave: true, quickSaveFromFavorites: false);
        break;
      case TrayMenuKey.quickSaveCycle:
        await _cycleQuickSaveMode();
        break;
      case TrayMenuKey.webWorkspace:
        await _openWebWorkspace();
        break;
      case TrayMenuKey.openReceiveDir:
        await _openReceiveFolder();
        break;
      case TrayMenuKey.close:
        try {
          await ref.read(windowDimensionProvider).storeCurrentBounds();
        } catch (_) {}
        await destroyTray();
        SharedPreferencesFile.flushCurrentSync();
        exit(0);
      default:
        break;
    }
  }
}

class _TraySnapshot {
  final String alias;
  final List<String> localIps;
  final bool quickSave;
  final bool quickSaveFromFavorites;
  final bool webWorkspaceActive;
  final List<String> favoriteKeys;

  const _TraySnapshot({
    required this.alias,
    required this.localIps,
    required this.quickSave,
    required this.quickSaveFromFavorites,
    required this.webWorkspaceActive,
    required this.favoriteKeys,
  });

  bool equals(_TraySnapshot other, ListEquality<String> listEq) {
    return alias == other.alias &&
        quickSave == other.quickSave &&
        quickSaveFromFavorites == other.quickSaveFromFavorites &&
        webWorkspaceActive == other.webWorkspaceActive &&
        listEq.equals(localIps, other.localIps) &&
        listEq.equals(favoriteKeys, other.favoriteKeys);
  }
}
