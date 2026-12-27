import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/window_dimensions_provider.dart';
import 'package:localsend_app/util/native/file_picker.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/shared_preferences/shared_preferences_file.dart';
import 'package:localsend_app/widget/dialogs/message_input_dialog.dart';
import 'package:localsend_app/widget/dialogs/short_code_connect_dialog.dart';
import 'package:localsend_app/widget/watcher/window_watcher.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class ShortcutWatcher extends StatelessWidget {
  final Widget child;

  const ShortcutWatcher({required this.child});

  static bool _isEditableTextFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) {
      return false;
    }
    if (focusContext.widget is EditableText) {
      return true;
    }
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static BuildContext? _activeNavContext() {
    final navContext = Routerino.navigatorKey.currentContext;
    if (navContext == null || !navContext.mounted) {
      return null;
    }
    return navContext;
  }

  static bool _isAtRootRoute(BuildContext navContext) {
    final navigator = Navigator.maybeOf(navContext);
    if (navigator == null || navigator.canPop()) {
      return false;
    }
    final modalRoute = ModalRoute.of(navContext);
    if (modalRoute != null && !modalRoute.isCurrent) {
      return false;
    }
    return true;
  }

  static bool _canRunRootShortcut() {
    if (_isEditableTextFocused()) {
      return false;
    }
    final navContext = _activeNavContext();
    if (navContext == null) {
      return false;
    }
    return _isAtRootRoute(navContext);
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: {
        // The select button on AndroidTV needs this to work
        LogicalKeySet(LogicalKeyboardKey.select): const ActivateIntent(),

        // Add Control+Q binding for Linux
        // https://github.com/localsend/localsend/issues/194
        if (checkPlatform([TargetPlatform.linux])) LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyQ): _ExitAppIntent(),
        // Add Command+W to close the window for macOS
        if (checkPlatform([TargetPlatform.macOS])) LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyW): _CloseWindowIntent(),
        // Add Control+, to open settings for macOS
        if (checkPlatform([TargetPlatform.macOS])) LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.comma): _OpenSettingsIntent(),

        LogicalKeySet(LogicalKeyboardKey.escape): _PopPageIntent(),

        // Control+V and Command+V
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyV): _PasteIntent(),
        LogicalKeySet(LogicalKeyboardKey.meta, LogicalKeyboardKey.keyV): _PasteIntent(),

        // Tab switching: Ctrl+1/2/3 & Cmd+1/2/3
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): const _SwitchTabIntent(HomeTab.receive),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): const _SwitchTabIntent(HomeTab.send),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): const _SwitchTabIntent(HomeTab.settings),
        const SingleActivator(LogicalKeyboardKey.digit1, meta: true): const _SwitchTabIntent(HomeTab.receive),
        const SingleActivator(LogicalKeyboardKey.digit2, meta: true): const _SwitchTabIntent(HomeTab.send),
        const SingleActivator(LogicalKeyboardKey.digit3, meta: true): const _SwitchTabIntent(HomeTab.settings),

        // Scan refresh: Ctrl+R / Cmd+R / F5
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _ScanRefreshIntent(),
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true): _ScanRefreshIntent(),
        const SingleActivator(LogicalKeyboardKey.f5): _ScanRefreshIntent(),

        // Short code dialog: Ctrl+K / Cmd+K
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _ShortCodeConnectIntent(),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _ShortCodeConnectIntent(),
      },
      child: Actions(
        actions: {
          _ExitAppIntent: CallbackAction(
            onInvoke: (_) async {
              if (checkPlatformIsDesktop()) {
                try {
                  await context.ref.read(windowDimensionProvider).storeCurrentBounds();
                } catch (_) {}
              }
              SharedPreferencesFile.flushCurrentSync();
              exit(0);
            },
          ),
          _PopPageIntent: CallbackAction(
            onInvoke: (_) async {
              final navContext = _activeNavContext();
              if (navContext == null) {
                return null;
              }
              return Navigator.of(navContext).maybePop();
            },
          ),
          _PasteIntent: _GuardedAction<_PasteIntent>(
            isEnabledCheck: _canRunRootShortcut,
            onInvokeAction: (_) async {
              final navContext = _activeNavContext();
              if (navContext == null || !navContext.mounted) {
                return null;
              }

              final textData = await Clipboard.getData(Clipboard.kTextPlain);
              final text = textData?.text;
              if (text != null && text.trim().isNotEmpty) {
                if (!navContext.mounted) {
                  return null;
                }
                final ref = navContext.ref;
                ref.redux(selectedSendingFilesProvider).dispatch(AddMessageAction(message: text));
                final insertedIndex = ref.read(selectedSendingFilesProvider).length - 1;
                _showTextQueuedSnackBar(
                  navContext: navContext,
                  ref: ref,
                  initialText: text,
                  insertedIndex: insertedIndex,
                );
                return null;
              }

              if (!navContext.mounted) {
                return null;
              }
              final ref = navContext.ref;
              final beforeCount = ref.read(selectedSendingFilesProvider).length;
              await ref.global.dispatchAsync(
                PickFileAction(
                  option: FilePickerOption.clipboard,
                  context: navContext,
                ),
              );
              if (navContext.mounted && ref.read(selectedSendingFilesProvider).length > beforeCount) {
                ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(HomeTab.send));
              }
              return null;
            },
          ),
          _SwitchTabIntent: _GuardedAction<_SwitchTabIntent>(
            isEnabledCheck: _canRunRootShortcut,
            onInvokeAction: (intent) {
              final navContext = _activeNavContext();
              if (navContext == null) {
                return null;
              }
              navContext.ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(intent.tab));
              return null;
            },
          ),
          _ScanRefreshIntent: _GuardedAction<_ScanRefreshIntent>(
            isEnabledCheck: _canRunRootShortcut,
            onInvokeAction: (_) async {
              final navContext = _activeNavContext();
              if (navContext == null) {
                return null;
              }
              final ref = navContext.ref;
              ref.redux(nearbyDevicesProvider).dispatch(ClearFoundDevicesAction());
              await ref.global.dispatchAsync(StartSmartScan(forceLegacy: true));
              return null;
            },
          ),
          _ShortCodeConnectIntent: _GuardedAction<_ShortCodeConnectIntent>(
            isEnabledCheck: _canRunRootShortcut,
            onInvokeAction: (_) async {
              final navContext = _activeNavContext();
              if (navContext == null || !navContext.mounted) {
                return null;
              }
              await ShortCodeConnectDialog.open(navContext);
              return null;
            },
          ),
          _CloseWindowIntent: CallbackAction<_CloseWindowIntent>(
            onInvoke: (_) async {
              if (_isFakeMetaKey()) {
                return null;
              }

              final navContext = _activeNavContext();
              if (navContext != null && navContext.mounted) {
                await WindowWatcher.closeWindow(navContext);
              }
              return null;
            },
          ),
          _OpenSettingsIntent: _GuardedAction<_OpenSettingsIntent>(
            isEnabledCheck: _canRunRootShortcut,
            onInvokeAction: (_) {
              final navContext = _activeNavContext();
              if (navContext == null) {
                return null;
              }
              navContext.ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(HomeTab.settings));
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }

  static void _showTextQueuedSnackBar({
    required BuildContext navContext,
    required Ref ref,
    required String initialText,
    required int insertedIndex,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(navContext);
    if (messenger == null) {
      return;
    }
    final theme = Theme.of(navContext);
    final tokens = navContext.pulseTokens;
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final actionColor = isDark ? tokens.accentCyan : colorScheme.inversePrimary;

    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
        backgroundColor: isDark ? colorScheme.surfaceContainerHighest : colorScheme.inverseSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusPill),
          side: isDark ? BorderSide(color: colorScheme.outline.withValues(alpha: 0.45)) : BorderSide.none,
        ),
        content: Row(
          children: [
            Expanded(
              child: Text(
                t.sendTab.clipboardQueuedToast,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark ? colorScheme.onSurface : colorScheme.onInverseSurface,
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                messenger.hideCurrentSnackBar();
                if (!navContext.mounted) {
                  return;
                }
                final edited = await showDialog<String>(
                  context: navContext,
                  builder: (_) => MessageInputDialog(initialText: initialText),
                );
                if (edited != null && edited.trim().isNotEmpty) {
                  final current = ref.read(selectedSendingFilesProvider);
                  if (insertedIndex >= 0 && insertedIndex < current.length) {
                    ref.redux(selectedSendingFilesProvider).dispatch(
                          UpdateMessageAction(message: edited, index: insertedIndex),
                        );
                  }
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: actionColor,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(t.general.edit),
            ),
            TextButton(
              onPressed: () {
                messenger.hideCurrentSnackBar();
                final current = ref.read(selectedSendingFilesProvider);
                if (insertedIndex >= 0 && insertedIndex < current.length) {
                  ref.redux(selectedSendingFilesProvider).dispatch(
                        RemoveSelectedFileAction(insertedIndex),
                      );
                }
              },
              style: TextButton.styleFrom(
                foregroundColor: actionColor,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text(t.general.undo),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuardedAction<T extends Intent> extends Action<T> {
  final bool Function() isEnabledCheck;
  final Object? Function(T intent) onInvokeAction;

  _GuardedAction({
    required this.isEnabledCheck,
    required this.onInvokeAction,
  });

  @override
  bool isEnabled(T intent) => isEnabledCheck();

  @override
  Object? invoke(T intent) => onInvokeAction(intent);
}

class _ExitAppIntent extends Intent {}

class _PopPageIntent extends Intent {}

class _PasteIntent extends Intent {}

class _CloseWindowIntent extends Intent {}

class _OpenSettingsIntent extends Intent {}

class _SwitchTabIntent extends Intent {
  final HomeTab tab;
  const _SwitchTabIntent(this.tab);
}

class _ScanRefreshIntent extends Intent {}

class _ShortCodeConnectIntent extends Intent {}

bool _ignoreMetaLast = false;
bool _isFakeMetaKey() {
  // https://github.com/localsend/localsend/issues/2037
  // We can detect the "fake" meta key by checking if the last key was a meta key
  // because the real meta key should be the first key pressed.
  if (_ignoreMetaLast) {
    final lastKey = HardwareKeyboard.instance.logicalKeysPressed.lastOrNull;
    if (lastKey?.isMeta ?? false) {
      return true;
    }
  } else {
    final firstKey = HardwareKeyboard.instance.logicalKeysPressed.firstOrNull;

    if (firstKey?.isMeta ?? false) {
      _ignoreMetaLast = true;
    }
  }

  return false;
}

extension on LogicalKeyboardKey {
  bool get isMeta => this == LogicalKeyboardKey.meta || this == LogicalKeyboardKey.metaLeft || this == LogicalKeyboardKey.metaRight;
}
