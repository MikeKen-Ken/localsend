import 'package:flutter/material.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/widget/dialogs/quick_save_from_favorites_notice.dart';
import 'package:localsend_app/widget/dialogs/quick_save_notice.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// Whether the advanced network info is shown
final _showAdvancedProvider = StateProvider<bool>((ref) => false, debugLabel: '_showAdvancedProvider');

class ReceiveTabVm {
  final String aliasSettings;
  final bool quickSaveSettings;
  final bool quickSaveFromFavoritesSettings;
  final bool serverRunning;
  final String? serverAlias;
  final int? serverPort;
  final bool webWorkspaceActive;
  final List<String> localIps;
  final bool showAdvanced;
  final Future<void> Function() toggleAdvanced;
  final Future<void> Function(BuildContext context, bool enable) onSetQuickSave;
  final Future<void> Function(BuildContext context, bool enable) onSetQuickSaveFromFavorites;

  const ReceiveTabVm({
    required this.aliasSettings,
    required this.quickSaveSettings,
    required this.quickSaveFromFavoritesSettings,
    required this.serverRunning,
    required this.serverAlias,
    required this.serverPort,
    required this.webWorkspaceActive,
    required this.localIps,
    required this.showAdvanced,
    required this.toggleAdvanced,
    required this.onSetQuickSave,
    required this.onSetQuickSaveFromFavorites,
  });
}

final receiveTabVmProvider = ViewProvider((ref) {
  final (alias, quickSave, quickSaveFromFavorites) = ref.watch(settingsProvider.select((s) => (s.alias, s.quickSave, s.quickSaveFromFavorites)));
  final networkInfo = ref.watch(localIpProvider.select((s) => s.localIps));
  final serverSummary = ref.watch(
    serverProvider.select((s) => s == null ? null : (s.alias, s.port, s.webWorkspaceState != null)),
  );
  final showAdvanced = ref.watch(_showAdvancedProvider);

  return ReceiveTabVm(
    aliasSettings: alias,
    quickSaveSettings: quickSave,
    quickSaveFromFavoritesSettings: quickSaveFromFavorites,
    serverRunning: serverSummary != null,
    serverAlias: serverSummary?.$1,
    serverPort: serverSummary?.$2,
    webWorkspaceActive: serverSummary?.$3 ?? false,
    localIps: networkInfo,
    showAdvanced: showAdvanced,
    toggleAdvanced: () async {
      ref.notifier(_showAdvancedProvider).setState((value) => !value);
    },
    onSetQuickSave: (context, enable) async {
      await ref.notifier(settingsProvider).setQuickSave(enable);
      if (enable && context.mounted) {
        await QuickSaveNotice.open(context);
      }
    },
    onSetQuickSaveFromFavorites: (context, enable) async {
      await ref.notifier(settingsProvider).setQuickSaveFromFavorites(enable);
      if (enable && context.mounted) {
        await QuickSaveFromFavoritesNotice.open(context);
      }
    },
  );
});
