import 'dart:async';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/qr_scan_page.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab_vm.dart';
import 'package:localsend_app/pages/web_receive_page.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/column_list_view.dart';
import 'package:localsend_app/widget/custom_icon_button.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/dialogs/device_profile_sheet.dart';
import 'package:localsend_app/widget/dialogs/short_code_connect_dialog.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum _QuickSaveMode {
  off,
  favorites,
  on,
}

class ReceiveTab extends StatelessWidget {
  const ReceiveTab();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch(receiveTabVmProvider);

    return Stack(
      children: [
        checkPlatform([TargetPlatform.macOS])
            ? SizedBox(height: 50, child: MoveWindow())
            : SizedBox(height: 0, width: 0), // makes the top part that's not occupied by another widget draggable
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ResponsiveListView.defaultMaxWidth),
            child: Padding(
              padding: const EdgeInsets.all(30),
              child: ColumnListView(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Consumer(
                          builder: (context, ref) {
                            final myDevice = ref.watch(deviceFullInfoProvider);
                            final avatarRevision = ref.watch(avatarLocalProvider);
                            final avatarBytes = ref.watch(avatarLocalBytesProvider);
                            final animations = ref.watch(animationProvider);
                            final isOnline = vm.serverState != null;
                            final colorScheme = Theme.of(context).colorScheme;
                            return Semantics(
                              button: true,
                              label: t.receiveTab.editProfile,
                              child: Tooltip(
                                message: t.receiveTab.editProfile,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () => DeviceProfileSheet.open(context),
                                  child: _OnlinePulseRing(
                                    active: isOnline && animations,
                                    color: colorScheme.primary,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: isOnline
                                                  ? colorScheme.primary.withValues(alpha: 0.35)
                                                  : colorScheme.outlineVariant,
                                              width: 2,
                                            ),
                                          ),
                                          child: DeviceAvatar(
                                            device: myDevice,
                                            size: 136,
                                            useLocalAvatarFile: avatarRevision > 0 || avatarBytes != null,
                                            localAvatarRevision: avatarRevision,
                                          ),
                                        ),
                                        Positioned(
                                          right: 4,
                                          bottom: 4,
                                          child: Container(
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: colorScheme.primaryContainer,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: colorScheme.surface, width: 2),
                                            ),
                                            child: Icon(
                                              Icons.edit_outlined,
                                              size: 16,
                                              color: colorScheme.onPrimaryContainer,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => DeviceProfileSheet.open(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                vm.serverState?.alias ?? vm.aliasSettings,
                                style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w700, letterSpacing: -0.5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (vm.serverState == null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.errorContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              t.general.offline,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onErrorContainer,
                              ),
                            ),
                          )
                        else
                          Text(
                            vm.localIps.map((ip) => '#${ip.visualId}').toSet().join(' '),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w500,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Center(
                      child: Column(
                        children: [
                          Text(t.general.quickSave),
                          const SizedBox(height: 10),
                          SegmentedButton<_QuickSaveMode>(
                            multiSelectionEnabled: false,
                            emptySelectionAllowed: false,
                            showSelectedIcon: false,
                            onSelectionChanged: (selection) async {
                              if (selection.contains(_QuickSaveMode.off)) {
                                await vm.onSetQuickSave(context, false);
                                if (context.mounted) {
                                  await vm.onSetQuickSaveFromFavorites(context, false);
                                }
                              } else if (selection.contains(_QuickSaveMode.favorites)) {
                                await vm.onSetQuickSave(context, false);
                                if (context.mounted) {
                                  await vm.onSetQuickSaveFromFavorites(context, true);
                                }
                              } else if (selection.contains(_QuickSaveMode.on)) {
                                await vm.onSetQuickSaveFromFavorites(context, false);
                                if (context.mounted) {
                                  await vm.onSetQuickSave(context, true);
                                }
                              }
                            },
                            selected: {
                              if (!vm.quickSaveSettings && !vm.quickSaveFromFavoritesSettings) _QuickSaveMode.off,
                              if (vm.quickSaveFromFavoritesSettings) _QuickSaveMode.favorites,
                              if (vm.quickSaveSettings) _QuickSaveMode.on,
                            },
                            segments: [
                              ButtonSegment(
                                value: _QuickSaveMode.off,
                                label: Text(t.receiveTab.quickSave.off),
                              ),
                              ButtonSegment(
                                value: _QuickSaveMode.favorites,
                                label: Text(t.receiveTab.quickSave.favorites),
                              ),
                              ButtonSegment(
                                value: _QuickSaveMode.on,
                                label: Text(t.receiveTab.quickSave.on),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              await context.push(() => const WebReceivePage());
                            },
                            icon: const Icon(Icons.link),
                            label: Text(t.receiveTab.receiveViaLink),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),
                ],
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _CornerButtons(
                  showAdvanced: vm.showAdvanced,
                  toggleAdvanced: vm.toggleAdvanced,
                ),
                _InfoBox(vm),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CornerButtons extends StatelessWidget {
  final bool showAdvanced;
  final Future<void> Function() toggleAdvanced;

  const _CornerButtons({
    required this.showAdvanced,
    required this.toggleAdvanced,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Consumer(
          builder: (context, ref) {
            if (!checkPlatformWithCamera() || ref.watch(tvProvider)) {
              return const SizedBox.shrink();
            }
            return CustomIconButton(
              onPressed: () async => QrScanPage.open(context),
              child: const Icon(Icons.qr_code_scanner),
            );
          },
        ),
        Tooltip(
          message: t.dialogs.shortCodeConnect.title,
          child: CustomIconButton(
            key: const ValueKey('receive-tab-short-code-btn'),
            onPressed: () async => ShortCodeConnectDialog.open(context),
            child: const Icon(Icons.dialpad_rounded),
          ),
        ),
        CustomIconButton(
          onPressed: () async {
            await context.push(() => const ReceiveHistoryPage());
          },
          child: const Icon(Icons.history),
        ),
        CustomIconButton(
          key: const ValueKey('info-btn'),
          onPressed: toggleAdvanced,
          child: Icon(showAdvanced ? Icons.info : Icons.info_outline),
        ),
      ],
    );
  }
}

class _InfoBox extends StatelessWidget {
  final ReceiveTabVm vm;

  const _InfoBox(this.vm);

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      alignment: Alignment.topRight,
      child: vm.showAdvanced
          ? Card(
              child: Padding(
                padding: const EdgeInsets.all(15),
                child: Table(
                  columnWidths: const {
                    0: IntrinsicColumnWidth(),
                    1: IntrinsicColumnWidth(),
                    2: IntrinsicColumnWidth(),
                  },
                  children: [
                    TableRow(
                      children: [
                        Text(t.receiveTab.infoBox.alias),
                        const SizedBox(width: 10),
                        SelectableText(vm.serverState?.alias ?? '-'),
                      ],
                    ),
                    TableRow(
                      children: [
                        Text(t.receiveTab.infoBox.ip),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (vm.localIps.isEmpty) Text(t.general.unknown),
                            ...vm.localIps.map(
                              (ip) => Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SelectableText(ip),
                                  const SizedBox(width: 4),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () async {
                                      await Clipboard.setData(ClipboardData(text: ip));
                                      if (context.mounted) {
                                        context.showSnackBar(t.general.copiedToClipboard);
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        Icons.copy_rounded,
                                        size: 14,
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    TableRow(
                      children: [
                        Text(t.receiveTab.infoBox.port),
                        const SizedBox(width: 10),
                        SelectableText(vm.serverState?.port.toString() ?? '-'),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _OnlinePulseRing extends StatefulWidget {
  final bool active;
  final Color color;
  final Widget child;

  const _OnlinePulseRing({
    required this.active,
    required this.color,
    required this.child,
  });

  @override
  State<_OnlinePulseRing> createState() => _OnlinePulseRingState();
}

class _OnlinePulseRingState extends State<_OnlinePulseRing> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    if (widget.active) {
      unawaited(_controller.repeat());
    }
  }

  @override
  void didUpdateWidget(covariant _OnlinePulseRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) {
      return;
    }
    if (widget.active) {
      unawaited(_controller.repeat());
    } else {
      _controller
        ..stop()
        ..reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) {
      return Padding(
        padding: const EdgeInsets.all(14),
        child: widget.child,
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t1 = _controller.value;
        final t2 = (_controller.value + 0.5) % 1.0;
        return Padding(
          padding: const EdgeInsets.all(14),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              _buildWave(t1),
              _buildWave(t2),
              child!,
            ],
          ),
        );
      },
      child: widget.child,
    );
  }

  Widget _buildWave(double progress) {
    final scale = 1.0 + progress * 0.22;
    final opacity = (1.0 - progress).clamp(0.0, 1.0) * 0.30;
    return Positioned.fill(
      child: Transform.scale(
        scale: scale,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: widget.color.withValues(alpha: opacity),
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}
