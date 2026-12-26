import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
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

class TroubleshootPage extends StatelessWidget {
  const TroubleshootPage();

  @override
  Widget build(BuildContext context) {
    final settings = context.ref.watch(settingsProvider);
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
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 30),
        children: [
          Text(t.troubleshootPage.subTitle, textAlign: TextAlign.center),
          const SizedBox(height: 5),
          _TroubleshootItem(
            symptomText: t.troubleshootPage.firewall.symptom,
            solutionText: isWindows
                ? '${t.troubleshootPage.firewall.solution(port: settings.port)}\n\n${t.troubleshootPage.firewall.programRuleHint}'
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
      padding: const EdgeInsets.only(top: 15),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.symptomText, style: Theme.of(context).textTheme.titleMedium),
              if (widget.statusBadge != null) ...[
                const SizedBox(height: 10),
                widget.statusBadge!,
              ],
              const SizedBox(height: 10),
              Text(t.troubleshootPage.solution),
              Text(widget.solutionText),
              if (widget.primaryButton != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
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
                            child: Text(cmd, style: const TextStyle(fontFamily: 'RobotoMono')),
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
    return ElevatedButton(
      style: ElevatedButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
      ),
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
    final (icon, color, label) = switch (state.status) {
      WindowsFirewallStatus.allowed => (
          Icons.verified_user_outlined,
          Colors.green,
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
