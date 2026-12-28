import 'dart:async';
import 'dart:io';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/qr_scan_page.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/tabs/receive_tab_vm.dart';
import 'package:localsend_app/pages/web_receive_page.dart';
import 'package:localsend_app/pages/web_workspace_page.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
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
                            final isOnline = vm.serverRunning;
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
                                            isHero: true,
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
                                vm.serverAlias ?? vm.aliasSettings,
                                style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w700, letterSpacing: -0.5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (!vm.serverRunning)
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
                        else ...[
                          Consumer(
                            builder: (context, ref) {
                              final animations = ref.watch(animationProvider);
                              final serverHttps = ref.watch(serverProvider.select((s) => s?.https));
                              final settingsHttps = ref.watch(settingsProvider.select((s) => s.https));
                              return _OnlineStatusPill(
                                port: vm.serverPort,
                                https: serverHttps ?? settingsHttps,
                                animate: animations,
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          Text(
                            formatLocalVisualIds(vm.localIps, maxCount: 2),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PulseTypography.tabular(
                              TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w500,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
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
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    key: const ValueKey('receive-tab-web-workspace-btn'),
                                    onPressed: () async {
                                      await context.push(() => const WebWorkspacePage());
                                    },
                                    icon: const Icon(Icons.sync_alt_rounded),
                                    label: Text(
                                      vm.webWorkspaceActive ? t.receiveTab.webWorkspaceRunning : t.receiveTab.webWorkspace,
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    key: const ValueKey('receive-tab-receive-via-link-btn'),
                                    onPressed: () async {
                                      await context.push(() => const WebReceivePage());
                                    },
                                    icon: const Icon(Icons.link),
                                    label: Text(t.receiveTab.receiveViaLink),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                t.receiveTab.secondaryReceiveViaLink,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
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
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (checkPlatform([TargetPlatform.windows]))
                      const Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _WindowsFirewallBadge(),
                        ),
                      )
                    else
                      const Spacer(),
                    const SizedBox(width: 8),
                    _CornerButtons(
                      showAdvanced: vm.showAdvanced,
                      toggleAdvanced: vm.toggleAdvanced,
                    ),
                  ],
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
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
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
                            SelectableText(vm.serverAlias ?? '-'),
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
                            SelectableText(vm.serverPort?.toString() ?? '-'),
                          ],
                        ),
                      ],
                    ),
                  ),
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
      duration: const Duration(milliseconds: 2700),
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
    final tokens = context.pulseTokens;
    final colors = tokens.brandGradientColors;
    final primaryGlow = colors.length > 1 ? colors[1] : widget.color;
    final secondaryGlow = colors.length > 2 ? colors[2] : tokens.accentCyan;

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: widget.active ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                child: AnimatedScale(
                  scale: widget.active ? 1.0 : 0.90,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: Transform.scale(
                          scale: 1.18,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  primaryGlow.withValues(alpha: 0.24),
                                  secondaryGlow.withValues(alpha: 0.12),
                                  secondaryGlow.withValues(alpha: 0.0),
                                ],
                                stops: const [0.42, 0.76, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.active)
                        AnimatedBuilder(
                          animation: _controller,
                          builder: (context, _) {
                            final v = _controller.value;
                            final t1 = v;
                            final t2 = (v + 1 / 3) % 1.0;
                            final t3 = (v + 2 / 3) % 1.0;
                            return Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              children: [
                                _buildWave(t1, colors.isNotEmpty ? colors[0] : widget.color),
                                _buildWave(t2, primaryGlow),
                                _buildWave(t3, secondaryGlow),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }

  Widget _buildWave(double progress, Color waveColor) {
    final eased = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    final scale = 1.0 + eased * 0.26;
    final opacity = (1.0 - eased).clamp(0.0, 1.0) * 0.34;
    return Positioned.fill(
      child: Transform.scale(
        scale: scale,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: waveColor.withValues(alpha: opacity),
              width: 2,
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowsFirewallBadge extends StatelessWidget {
  const _WindowsFirewallBadge();

  @override
  Widget build(BuildContext context) {
    final firewallState = context.watch(windowsFirewallProvider);
    if (firewallState.status == WindowsFirewallStatus.unsupported) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.pulseTokens;
    final (icon, color, label) = switch (firewallState.status) {
      WindowsFirewallStatus.allowed => (
          Icons.verified_user_outlined,
          tokens.success,
          t.troubleshootPage.firewall.badgeAllowed,
        ),
      WindowsFirewallStatus.notConfigured => (
          Icons.gpp_maybe_outlined,
          colorScheme.warning,
          t.troubleshootPage.firewall.badgeNotConfigured,
        ),
      _ => (
          Icons.shield_outlined,
          colorScheme.onSurfaceVariant,
          t.troubleshootPage.firewall.statusUnknown,
        ),
    };

    return Tooltip(
      message: t.troubleshootPage.firewall.dialogTitle,
      child: InkWell(
        key: const ValueKey('windows-firewall-badge'),
        borderRadius: BorderRadius.circular(999),
        onTap: () => _showFirewallDialog(context),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (firewallState.isBusy)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: color),
                )
              else
                Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showFirewallDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Consumer(
          builder: (context, ref) {
            final state = ref.watch(windowsFirewallProvider);
            final exePath = state.executablePath ?? Platform.resolvedExecutable;
            return AlertDialog(
              title: Text(t.troubleshootPage.firewall.dialogTitle),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (state.status) {
                        WindowsFirewallStatus.allowed => t.troubleshootPage.firewall.statusAllowed,
                        WindowsFirewallStatus.notConfigured => t.troubleshootPage.firewall.statusNotConfigured,
                        _ => t.troubleshootPage.firewall.statusUnknown,
                      },
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t.troubleshootPage.firewall.programRuleHint,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${t.troubleshootPage.firewall.executableLabel}:',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      exePath,
                      style: PulseTypography.mono(Theme.of(context).textTheme.bodySmall ?? const TextStyle()),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: state.isBusy
                      ? null
                      : () async {
                          await ref.notifier(windowsFirewallProvider).refresh();
                        },
                  child: Text(t.troubleshootPage.firewall.refreshStatus),
                ),
                TextButton(
                  onPressed: () async {
                    await Process.run('wf', [], runInShell: true);
                  },
                  child: Text(t.troubleshootPage.firewall.openFirewall),
                ),
                if (state.status == WindowsFirewallStatus.allowed)
                  OutlinedButton(
                    key: const ValueKey('dialog-remove-firewall-btn'),
                    onPressed: state.isBusy
                        ? null
                        : () async {
                            await ref.notifier(windowsFirewallProvider).removeRules();
                          },
                    child: Text(t.troubleshootPage.firewall.removeRule),
                  ),
                FilledButton(
                  key: const ValueKey('dialog-allow-firewall-btn'),
                  onPressed: state.isBusy
                      ? null
                      : () async {
                          await ref.notifier(windowsFirewallProvider).allowApp();
                        },
                  child: Text(t.troubleshootPage.firewall.allowApp),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _OnlineStatusPill extends StatefulWidget {
  final int? port;
  final bool https;
  final bool animate;

  const _OnlineStatusPill({
    required this.port,
    required this.https,
    required this.animate,
  });

  @override
  State<_OnlineStatusPill> createState() => _OnlineStatusPillState();
}

class _OnlineStatusPillState extends State<_OnlineStatusPill> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.animate) {
      unawaited(_controller.repeat(reverse: true));
    }
  }

  @override
  void didUpdateWidget(covariant _OnlineStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        unawaited(_controller.repeat(reverse: true));
      } else {
        _controller
          ..stop()
          ..reset();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pulseTokens;
    final protocol = widget.https ? 'HTTPS' : 'HTTP';
    final portText = widget.port?.toString() ?? '-';
    return Container(
      key: const ValueKey('receive-tab-online-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.successContainer,
        borderRadius: BorderRadius.circular(tokens.radiusPill),
        border: Border.all(color: tokens.success.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.animate)
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final scale = 0.85 + _controller.value * 0.3;
                final alpha = 0.55 + _controller.value * 0.45;
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: tokens.success.withValues(alpha: alpha),
                      shape: BoxShape.circle,
                    ),
                  ),
                );
              },
            )
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: tokens.success,
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '${t.general.online} · $portText · $protocol',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PulseTypography.tabular(
                Theme.of(context).textTheme.labelMedium?.copyWith(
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
        ],
      ),
    );
  }
}
