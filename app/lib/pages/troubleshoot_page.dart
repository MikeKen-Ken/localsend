import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/settings/network_interfaces_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/windows_firewall_provider.dart';
import 'package:localsend_app/util/native/macos_channel.dart' as macos_channel;
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/windows_firewall_helper.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/custom_icon_button.dart';
import 'package:localsend_app/widget/dialogs/not_available_on_platform_dialog.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class TroubleshootPage extends StatelessWidget {
  const TroubleshootPage();

  @override
  Widget build(BuildContext context) {
    final settings = context.ref.watch(settingsProvider);
    final localIps = context.ref.watch(localIpProvider.select((s) => s.localIps));
    final isWindows = checkPlatform([TargetPlatform.windows]);
    final firewallState = isWindows ? context.ref.watch(windowsFirewallProvider) : null;
    final firewallCommands = isWindows
        ? WindowsFirewallHelper.buildAllowCommands(
            firewallState?.executablePath ?? Platform.resolvedExecutable,
          )
        : null;

    return Scaffold(
      appBar: basicLocalSendAppbar(t.troubleshootPage.title),
      body: ResponsiveListView(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
        children: [
          _NetworkHealthCard(
            localIps: localIps,
            port: settings.port,
            https: settings.https,
            excludeVpnInterfaces: settings.networkExcludeVpnInterfaces,
            firewallState: firewallState,
          ),
          const SizedBox(height: 2),
          Text(
            t.troubleshootPage.subTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          _TroubleshootItem(
            symptomText: t.troubleshootPage.firewall.symptom,
            solutionText: isWindows
                ? '${t.troubleshootPage.firewall.solution(port: settings.port)}\n${t.troubleshootPage.firewall.programRuleHint}'
                : t.troubleshootPage.firewall.solution(port: settings.port),
            statusBadge: firewallState != null ? _FirewallStatusBanner(state: firewallState) : null,
            primaryButton: isWindows
                ? _FixButton(
                    key: const ValueKey('troubleshoot-allow-firewall-btn'),
                    label: t.troubleshootPage.firewall.allowApp,
                    disabled: firewallState?.isBusy ?? false,
                    onTapMap: {
                      TargetPlatform.windows: _NativeFixAction(
                        () => context.ref.notifier(windowsFirewallProvider).allowApp(),
                        commands: firewallCommands,
                      ),
                    },
                  )
                : _FixButton(
                    label: t.troubleshootPage.fixButton,
                    onTapMap: const {},
                  ),
            extraButtons: [
              if (isWindows && firewallState?.status == WindowsFirewallStatus.allowed)
                OutlinedButton(
                  key: const ValueKey('troubleshoot-remove-firewall-btn'),
                  onPressed: firewallState!.isBusy
                      ? null
                      : () async {
                          await context.ref.notifier(windowsFirewallProvider).removeRules();
                        },
                  child: Text(t.troubleshootPage.firewall.removeRule),
                ),
              if (isWindows)
                OutlinedButton(
                  key: const ValueKey('troubleshoot-refresh-firewall-btn'),
                  onPressed: firewallState!.isBusy
                      ? null
                      : () async {
                          await context.ref.notifier(windowsFirewallProvider).refresh();
                        },
                  child: Text(t.troubleshootPage.firewall.refreshStatus),
                ),
            ],
            secondaryButton: _FixButton(
              label: t.troubleshootPage.firewall.openFirewall,
              onTapMap: {
                TargetPlatform.windows: _CommandFixAction(
                  commands: ['wf.msc'],
                ),
                TargetPlatform.macOS: _NativeFixAction(() => macos_channel.openFirewallSettings()),
              },
            ),
          ),
          _TroubleshootItem(
            symptomText: t.troubleshootPage.noDiscovery.symptom,
            solutionText: t.troubleshootPage.noDiscovery.solution,
          ),
          _TroubleshootItem(
            symptomText: t.troubleshootPage.noConnection.symptom,
            solutionText: t.troubleshootPage.noConnection.solution,
          ),
        ],
      ),
    );
  }
}

class _TroubleshootItem extends StatefulWidget {
  final String symptomText;
  final String solutionText;
  final Widget? statusBadge;
  final _FixButton? primaryButton;
  final _FixButton? secondaryButton;
  final List<Widget> extraButtons;

  const _TroubleshootItem({
    required this.symptomText,
    required this.solutionText,
    this.statusBadge,
    this.primaryButton,
    this.secondaryButton,
    this.extraButtons = const [],
  });

  @override
  State<_TroubleshootItem> createState() => _TroubleshootItemState();
}

class _TroubleshootItemState extends State<_TroubleshootItem> {
  bool _showCommands = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.symptomText, style: Theme.of(context).textTheme.titleMedium),
              if (widget.statusBadge != null) ...[
                const SizedBox(height: 6),
                widget.statusBadge!,
              ],
              const SizedBox(height: 6),
              Text(t.troubleshootPage.solution),
              Text(widget.solutionText),
              if (widget.primaryButton != null) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    widget.primaryButton!,
                    if (widget.secondaryButton != null) widget.secondaryButton!,
                    ...widget.extraButtons,
                    if (widget.primaryButton!.onTap?.commands != null)
                      CustomIconButton(
                        onPressed: () {
                          setState(() => _showCommands = !_showCommands);
                        },
                        child: const Icon(Icons.info),
                      ),
                  ],
                ),
                AnimatedCrossFade(
                  crossFadeState: _showCommands ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                  duration: const Duration(milliseconds: 200),
                  firstChild: Container(),
                  secondChild: SelectionArea(
                    child: Column(
                      children: [
                        ...?widget.primaryButton?.onTap?.commands?.map((cmd) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              cmd,
                              style: PulseTypography.mono(Theme.of(context).textTheme.bodySmall ?? const TextStyle()),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FixButton extends StatelessWidget {
  final String label;
  final bool disabled;
  final Map<TargetPlatform, _FixAction> onTapMap;
  final _FixAction? onTap;

  _FixButton({
    super.key,
    required this.label,
    this.disabled = false,
    required this.onTapMap,
  }) : onTap = onTapMap[defaultTargetPlatform];

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: disabled
          ? null
          : () async {
              if (onTap != null) {
                onTap!.runFix();
              } else {
                await showDialog(
                  context: context,
                  builder: (_) => NotAvailableOnPlatformDialog(platforms: onTapMap.keys.toList()),
                );
              }
            },
      child: Text(label),
    );
  }
}

abstract class _FixAction {
  void runFix();

  List<String>? get commands;
}

class _CommandFixAction extends _FixAction {
  @override
  final List<String> commands;

  _CommandFixAction({
    required this.commands,
  });

  @override
  void runFix() async {
    for (final c in commands) {
      await Process.run(c, [], runInShell: true);
    }
  }
}

class _NativeFixAction extends _FixAction {
  final Future<void> Function() action;
  @override
  final List<String>? commands;

  _NativeFixAction(this.action, {this.commands});

  @override
  void runFix() async {
    await action();
  }
}

class _FirewallStatusBanner extends StatelessWidget {
  final WindowsFirewallState state;

  const _FirewallStatusBanner({required this.state});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.pulseTokens;
    final (icon, color, label) = switch (state.status) {
      WindowsFirewallStatus.allowed => (
          Icons.verified_user_outlined,
          tokens.success,
          t.troubleshootPage.firewall.statusAllowed,
        ),
      WindowsFirewallStatus.notConfigured => (
          Icons.gpp_maybe_outlined,
          colorScheme.warning,
          t.troubleshootPage.firewall.statusNotConfigured,
        ),
      _ => (
          Icons.help_outline,
          colorScheme.onSurfaceVariant,
          t.troubleshootPage.firewall.statusUnknown,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkHealthCard extends StatelessWidget {
  final List<String> localIps;
  final int port;
  final bool https;
  final bool excludeVpnInterfaces;
  final WindowsFirewallState? firewallState;

  const _NetworkHealthCard({
    required this.localIps,
    required this.port,
    required this.https,
    required this.excludeVpnInterfaces,
    required this.firewallState,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.pulseTokens;
    final hasIps = localIps.isNotEmpty;
    final lanColor = hasIps ? tokens.success : tokens.danger;

    return Card(
      key: const ValueKey('troubleshoot-health-check-card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.monitor_heart_outlined, size: 16, color: colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    t.troubleshootPage.healthCheck.title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: t.troubleshootPage.firewall.refreshStatus,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  onPressed: () async {
                    await context.ref.redux(localIpProvider).dispatchAsync(FetchLocalIpAction());
                    if (firewallState != null && context.mounted) {
                      await context.ref.notifier(windowsFirewallProvider).refresh();
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _HealthPill(
                  icon: hasIps ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  label: t.troubleshootPage.healthCheck.lanInterfaces(count: localIps.length),
                  color: lanColor,
                ),
                _HealthPill(
                  icon: https ? Icons.lock_outline_rounded : Icons.lock_open_rounded,
                  label: t.troubleshootPage.healthCheck.portProtocol(
                    port: port,
                    protocol: https ? 'HTTPS' : 'HTTP',
                  ),
                  color: colorScheme.primary,
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(tokens.radiusPill),
                  onTap: () async {
                    await context.push(() => const NetworkInterfacesPage());
                  },
                  child: _HealthPill(
                    icon: excludeVpnInterfaces ? Icons.filter_alt_outlined : Icons.filter_alt_off_outlined,
                    label: excludeVpnInterfaces
                        ? t.troubleshootPage.healthCheck.vpnFilterOn
                        : t.troubleshootPage.healthCheck.vpnFilterOff,
                    color: excludeVpnInterfaces ? tokens.success : tokens.warning,
                  ),
                ),
                if (firewallState != null && firewallState!.status != WindowsFirewallStatus.unsupported)
                  _HealthPill(
                    icon: firewallState!.status == WindowsFirewallStatus.allowed
                        ? Icons.verified_user_outlined
                        : Icons.gpp_maybe_outlined,
                    label: switch (firewallState!.status) {
                      WindowsFirewallStatus.allowed => t.troubleshootPage.firewall.badgeAllowed,
                      WindowsFirewallStatus.notConfigured => t.troubleshootPage.firewall.badgeNotConfigured,
                      _ => t.troubleshootPage.firewall.statusUnknown,
                    },
                    color: firewallState!.status == WindowsFirewallStatus.allowed ? tokens.success : tokens.warning,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _HealthPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.pulseTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(tokens.radiusPill),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: PulseTypography.tabular(
              Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ) ??
                  TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
