import 'dart:async';
import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
import 'package:localsend_app/pages/web_workspace_page.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/widget/active_transfer_mini_bar.dart';
import 'package:localsend_app/widget/local_send_logo.dart';
import 'package:localsend_app/widget/responsive_builder.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum HomeTab {
  receive(Icons.wifi_rounded, Icons.wifi_rounded),
  send(Icons.send_outlined, Icons.send_rounded),
  settings(Icons.settings_outlined, Icons.settings_rounded);

  const HomeTab(this.icon, this.selectedIcon);

  final IconData icon;
  final IconData selectedIcon;

  String get label {
    switch (this) {
      case HomeTab.receive:
        return t.receiveTab.title;
      case HomeTab.send:
        return t.sendTab.title;
      case HomeTab.settings:
        return t.settingsTab.title;
    }
  }
}

class HomePage extends StatefulWidget {
  final HomeTab initialTab;

  /// It is important for the initializing step
  /// because the first init clears the cache
  final bool appStart;

  const HomePage({
    required this.initialTab,
    required this.appStart,
    super.key,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Refena {
  bool _dragAndDropIndicator = false;

  @override
  void initState() {
    super.initState();

    ensureRef((ref) async {
      ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(widget.initialTab));
      await postInit(context, ref, widget.appStart);
    });
  }

  @override
  Widget build(BuildContext context) {
    Translations.of(context); // rebuild on locale change
    ref.watch(avatarResolvedUrlProvider);
    final vm = context.watch(homePageControllerProvider);
    final webWorkspaceState = ref.watch(serverProvider.select((s) => s?.webWorkspaceState));
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.pulseTokens;

    return DropTarget(
      onDragEntered: (_) {
        setState(() {
          _dragAndDropIndicator = true;
        });
      },
      onDragExited: (_) {
        setState(() {
          _dragAndDropIndicator = false;
        });
      },
      onDragDone: (event) async {
        final directories = <String>[];
        final regularFiles = <DropItem>[];
        for (final file in event.files) {
          if (!kIsWeb && Directory(file.path).existsSync()) {
            directories.add(file.path);
          } else {
            regularFiles.add(file);
          }
        }
        for (final dirPath in directories) {
          await ref.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(dirPath));
        }
        if (regularFiles.isNotEmpty) {
          await ref
              .redux(selectedSendingFilesProvider)
              .dispatchAsync(
                AddFilesAction(
                  files: regularFiles,
                  converter: CrossFileConverters.convertXFile,
                ),
              );
        }
        vm.changeTab(HomeTab.send);
      },
      child: ResponsiveBuilder(
        builder: (sizingInformation) {
          return Scaffold(
            body: Row(
              children: [
                if (!sizingInformation.isMobile) ...[
                  Stack(
                    children: [
                      NavigationRail(
                        selectedIndex: vm.currentTab.index,
                        onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                        extended: sizingInformation.isDesktop,
                        backgroundColor: colorScheme.surfaceContainerLow,
                        leading: sizingInformation.isDesktop
                            ? Column(
                                children: [
                                  checkPlatform([TargetPlatform.macOS])
                                      ? const SizedBox(height: 40)
                                      : const SizedBox(height: 20),
                                  const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      LocalSendLogo(withText: false, size: 32),
                                      SizedBox(width: 10),
                                      Text(
                                        'PulseDrop',
                                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 20),
                                ],
                              )
                            : checkPlatform([TargetPlatform.macOS])
                            ? const SizedBox(
                                height: 20,
                              )
                            : const Padding(
                                padding: EdgeInsets.only(top: 16, bottom: 8),
                                child: LocalSendLogo(withText: false, size: 32),
                              ),
                        destinations: HomeTab.values.map((tab) {
                          return NavigationRailDestination(
                            icon: Icon(tab.icon),
                            selectedIcon: Icon(tab.selectedIcon),
                            label: Text(tab.label),
                          );
                        }).toList(),
                      ),
                      // makes the top draggable
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 40,
                        child: MoveWindow(),
                      ),
                    ],
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ],
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                            PageView(
                              controller: vm.controller,
                              physics: const NeverScrollableScrollPhysics(),
                              children: const [
                                SafeArea(child: ReceiveTab()),
                                SafeArea(child: SendTab()),
                                SettingsTab(),
                              ],
                            ),
                            if (_dragAndDropIndicator)
                              Container(
                                width: double.infinity,
                                height: double.infinity,
                                color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.45),
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surface,
                                      borderRadius: BorderRadius.circular(24),
                                      border: Border.all(
                                        color: Theme.of(context).colorScheme.primary,
                                        width: 2,
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.file_download_outlined,
                                          size: 72,
                                          color: Theme.of(context).colorScheme.primary,
                                        ),
                                        const SizedBox(height: 16),
                                        Text(t.sendTab.dropZoneTitle, style: Theme.of(context).textTheme.titleLarge),
                                        const SizedBox(height: 6),
                                        Text(
                                          t.sendTab.dropZoneHint,
                                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (webWorkspaceState != null)
                        Material(
                          key: const ValueKey('home-workspace-status-bar'),
                          color: tokens.successContainer.withValues(alpha: 0.72),
                          child: InkWell(
                            onTap: () async {
                              await context.push(() => const WebWorkspacePage());
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: tokens.success.withValues(alpha: 0.35)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: tokens.success,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      t.webWorkspacePage.statusBarRunning(
                                        n: webWorkspaceState.connectedClients.length,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PulseTypography.tabular(
                                        Theme.of(context).textTheme.labelLarge?.copyWith(
                                              color: tokens.onSuccessContainer,
                                              fontWeight: FontWeight.w600,
                                            ) ??
                                            TextStyle(
                                              color: tokens.onSuccessContainer,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    key: const ValueKey('home-workspace-stop-btn'),
                                    tooltip: t.webWorkspacePage.stopWorkspace,
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(Icons.stop_circle_outlined, color: tokens.onSuccessContainer, size: 20),
                                    onPressed: () {
                                      unawaited(ref.notifier(serverProvider).clearWebWorkspace());
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ActiveTransferMiniBar(padBottomSafeArea: !sizingInformation.isMobile),
                    ],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: sizingInformation.isMobile
                ? NavigationBar(
                    selectedIndex: vm.currentTab.index,
                    onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                    destinations: HomeTab.values.map((tab) {
                      return NavigationDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.selectedIcon),
                        label: tab.label,
                      );
                    }).toList(),
                  )
                : null,
          );
        },
      ),
    );
  }
}
