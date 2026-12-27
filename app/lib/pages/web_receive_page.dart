import 'dart:async';

import 'package:common/model/file_status.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/state/server/web_receive_session.dart';
import 'package:localsend_app/model/state/server/web_receive_state.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/ui/nav_bar_padding.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/dialogs/qr_dialog.dart';
import 'package:localsend_app/widget/dialogs/zoom_dialog.dart';
import 'package:localsend_app/widget/local_ip_selector.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_app/widget/short_code_entry_card.dart';
import 'package:path/path.dart' as p;
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

const double kWebReceiveWideBreakpoint = 840;

enum _PageStatus { initializing, running, error, stopping }

class WebReceivePage extends StatefulWidget {
  const WebReceivePage({super.key});

  @override
  State<WebReceivePage> createState() => _WebReceivePageState();
}

class _WebReceivePageState extends State<WebReceivePage> with Refena {
  _PageStatus _pageStatus = _PageStatus.initializing;
  String? _error;
  int _selectedIpIndex = 0;
  Duration? _selectedExpiry = defaultWebReceiveExpiry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  Future<void> _init() async {
    try {
      if (ref.read(serverProvider) == null) {
        await ref.notifier(serverProvider).startServerFromSettings();
      }
      await ref.notifier(serverProvider).initializeWebReceive(
            maxUses: defaultWebReceiveMaxUses,
            expiry: _selectedExpiry,
            autoAccept: false,
          );
      if (!mounted) {
        return;
      }
      setState(() => _pageStatus = _PageStatus.running);
    } catch (e) {
      if (mounted) {
        setState(() {
          _pageStatus = _PageStatus.error;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _closePage() async {
    if (_pageStatus == _PageStatus.stopping) {
      return;
    }

    final webReceiveState = ref.read(serverProvider)?.webReceiveState;
    if (webReceiveState?.hasActiveUploads == true && mounted) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(t.webReceivePage.closeConfirmTitle),
          content: Text(t.webReceivePage.closeConfirmContent),
          actions: [
            TextButton(
              onPressed: () => context.pop(false),
              child: Text(t.general.cancel),
            ),
            FilledButton(
              onPressed: () => context.pop(true),
              child: Text(t.general.confirm),
            ),
          ],
        ),
      );
      if (confirm != true) {
        return;
      }
    }

    if (mounted) {
      setState(() => _pageStatus = _PageStatus.stopping);
    }
    await ref.notifier(serverProvider).clearWebReceive();
    if (mounted) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          return;
        }
        await _closePage();
      },
      child: Scaffold(
        appBar: basicLocalSendAppbar(t.webReceivePage.title),
        body: Builder(
          builder: (context) {
            if (_pageStatus != _PageStatus.running) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_pageStatus == _PageStatus.initializing || _pageStatus == _PageStatus.stopping) ...[
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          _pageStatus == _PageStatus.initializing ? t.webReceivePage.loading : t.webSharePage.stopping,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ] else ...[
                        const Icon(Icons.error_outline, size: 48, color: Colors.red),
                        const SizedBox(height: 12),
                        Text(t.webReceivePage.error, style: Theme.of(context).textTheme.titleMedium),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          SelectableText(_error!, textAlign: TextAlign.center),
                        ],
                      ],
                    ],
                  ),
                ),
              );
            }

            final serverSnapshot = context.watch(
              serverProvider.select(
                (s) => s == null
                    ? null
                    : (
                        port: s.port,
                        https: s.https,
                        dualProtocolEnabled: s.dualProtocolEnabled,
                        webReceiveState: s.webReceiveState,
                      ),
              ),
            );
            final webReceiveState = serverSnapshot?.webReceiveState;
            final localIps = context.watch(localIpProvider.select((s) => s.localIps));
            if (serverSnapshot == null || webReceiveState == null) {
              return const Center(child: CircularProgressIndicator());
            }

            final httpReceivePort = ref.notifier(serverProvider).httpReceivePort;
            final useBrowserHttp = httpReceivePort != null || serverSnapshot.dualProtocolEnabled;
            final effectivePort = httpReceivePort ?? serverSnapshot.port;
            final effectiveHttps = useBrowserHttp ? false : serverSnapshot.https;

            return WebReceiveBody(
              webReceiveState: webReceiveState,
              localIps: localIps,
              selectedIpIndex: _selectedIpIndex,
              effectivePort: effectivePort,
              effectiveHttps: effectiveHttps,
              serverHttpsWarning: serverSnapshot.https && !useBrowserHttp,
              selectedExpiry: _selectedExpiry,
              onSelectIp: (index) => setState(() => _selectedIpIndex = index),
              onResetLink: () {
                ref.notifier(serverProvider).regenerateWebReceiveToken(expiry: _selectedExpiry);
                context.showSnackBar(t.webReceivePage.linkResetToast);
              },
              onRotateShortCode: () {
                ref.notifier(serverProvider).regenerateWebReceiveShortCode();
                context.showSnackBar(t.dialogs.shortCodeConnect.codeRotatedToast);
              },
              onStopReceiving: _closePage,
              onSelectMaxUses: (limit) {
                ref.notifier(serverProvider).setWebReceiveMaxUses(limit);
              },
              onSelectExpiry: (duration) {
                setState(() => _selectedExpiry = duration);
                ref.notifier(serverProvider).setWebReceiveExpiry(duration);
              },
              onToggleAutoAccept: (value) {
                ref.notifier(serverProvider).setWebReceiveAutoAccept(value);
              },
              onTogglePin: (enabled) async {
                if (!enabled) {
                  ref.notifier(serverProvider).setWebReceivePin(null);
                  return;
                }
                final newPin = await showDialog<String>(
                  context: context,
                  builder: (_) => const PinDialog(
                    obscureText: false,
                    generateRandom: true,
                  ),
                );
                if (newPin != null && newPin.trim().isNotEmpty) {
                  ref.notifier(serverProvider).setWebReceivePin(newPin.trim());
                }
              },
              onAcceptSession: (sessionId) {
                ref.notifier(serverProvider).acceptWebReceiveRequest(sessionId);
              },
              onDeclineSession: (sessionId) {
                ref.notifier(serverProvider).declineWebReceiveRequest(sessionId);
              },
              onCancelSession: (sessionId) {
                ref.notifier(serverProvider).cancelWebReceiveSession(sessionId);
              },
              onExpired: () {
                if (mounted) {
                  setState(() {});
                }
              },
            );
          },
        ),
      ),
    );
  }
}

class WebReceiveBody extends StatelessWidget {
  final WebReceiveState webReceiveState;
  final List<String> localIps;
  final int selectedIpIndex;
  final int effectivePort;
  final bool effectiveHttps;
  final bool serverHttpsWarning;
  final Duration? selectedExpiry;
  final ValueChanged<int> onSelectIp;
  final VoidCallback onResetLink;
  final VoidCallback? onRotateShortCode;
  final VoidCallback onStopReceiving;
  final ValueChanged<int?> onSelectMaxUses;
  final ValueChanged<Duration?> onSelectExpiry;
  final ValueChanged<bool> onToggleAutoAccept;
  final Future<void> Function(bool enabled) onTogglePin;
  final ValueChanged<String> onAcceptSession;
  final ValueChanged<String> onDeclineSession;
  final ValueChanged<String> onCancelSession;
  final VoidCallback? onExpired;

  const WebReceiveBody({
    super.key,
    required this.webReceiveState,
    required this.localIps,
    required this.selectedIpIndex,
    required this.effectivePort,
    required this.effectiveHttps,
    required this.serverHttpsWarning,
    required this.selectedExpiry,
    required this.onSelectIp,
    required this.onResetLink,
    this.onRotateShortCode,
    required this.onStopReceiving,
    required this.onSelectMaxUses,
    required this.onSelectExpiry,
    required this.onToggleAutoAccept,
    required this.onTogglePin,
    required this.onAcceptSession,
    required this.onDeclineSession,
    required this.onCancelSession,
    this.onExpired,
  });

  String _buildUrl({
    required String ip,
    required int port,
    required bool https,
    required String token,
  }) {
    final scheme = https ? 'https' : 'http';
    return Uri(
      scheme: scheme,
      host: stripIpv6ZoneId(ip),
      port: port,
      path: webReceivePageRoute,
      queryParameters: {'token': token},
    ).toString();
  }

  int _sessionPriority(WebReceiveSession session) {
    if (session.isWaiting) {
      return 0;
    }
    if (session.isActiveTransfer) {
      return 1;
    }
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final safeIpIndex = localIps.isEmpty ? 0 : selectedIpIndex.clamp(0, localIps.length - 1);
    final selectedIp = localIps.isEmpty ? null : localIps[safeIpIndex];
    final primaryUrl = selectedIp == null
        ? null
        : _buildUrl(
            ip: selectedIp,
            port: effectivePort,
            https: effectiveHttps,
            token: webReceiveState.shareToken,
          );
    final hostPort = selectedIp == null ? null : formatHostPort(selectedIp, effectivePort);
    final shortAddress = hostPort == null
        ? null
        : (effectiveHttps ? 'https://$hostPort' : hostPort);

    final sessions = webReceiveState.sessions.values.toList()
      ..sort((a, b) {
        final priorityCompare = _sessionPriority(a).compareTo(_sessionPriority(b));
        if (priorityCompare != 0) {
          return priorityCompare;
        }
        return b.createdAt.compareTo(a.createdAt);
      });

    final waitingSessions = sessions.where((s) => s.isWaiting).toList();
    final nonWaitingSessions = sessions.where((s) => !s.isWaiting).toList();

    final connectionCard = _ConnectionCard(
      key: const ValueKey('connection-card'),
      state: webReceiveState,
      localIps: localIps,
      selectedIpIndex: safeIpIndex,
      primaryUrl: primaryUrl,
      shortAddress: shortAddress,
      serverHttpsWarning: serverHttpsWarning,
      onSelectIp: onSelectIp,
      onResetLink: onResetLink,
      onRotateShortCode: onRotateShortCode,
      onStopReceiving: onStopReceiving,
      onExpired: onExpired,
    );

    final securityCard = _SecurityCard(
      key: const ValueKey('security-card'),
      state: webReceiveState,
      selectedExpiry: selectedExpiry,
      onSelectMaxUses: onSelectMaxUses,
      onSelectExpiry: onSelectExpiry,
      onToggleAutoAccept: onToggleAutoAccept,
      onTogglePin: onTogglePin,
    );

    final bottomPadding = 20 + getNavBarPadding(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= kWebReceiveWideBreakpoint) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 20, 24, bottomPadding),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            connectionCard,
                            const SizedBox(height: 14),
                            securityCard,
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      flex: 6,
                      child: SingleChildScrollView(
                        child: _TransfersSection(
                          key: const ValueKey('transfers-section'),
                          title: t.webReceivePage.requests,
                          waitingCount: waitingSessions.length,
                          sessions: sessions,
                          showEmptyState: sessions.isEmpty,
                          onAcceptSession: onAcceptSession,
                          onDeclineSession: onDeclineSession,
                          onCancelSession: onCancelSession,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(15, 16, 15, bottomPadding),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ResponsiveListView.defaultMaxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (waitingSessions.isNotEmpty) ...[
                    _TransfersSection(
                      key: const ValueKey('pinned-waiting-section'),
                      title: t.webReceivePage.requests,
                      waitingCount: waitingSessions.length,
                      sessions: waitingSessions,
                      showEmptyState: false,
                      onAcceptSession: onAcceptSession,
                      onDeclineSession: onDeclineSession,
                      onCancelSession: onCancelSession,
                    ),
                    const SizedBox(height: 14),
                  ],
                  connectionCard,
                  const SizedBox(height: 14),
                  securityCard,
                  if (sessions.isEmpty || nonWaitingSessions.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    _TransfersSection(
                      key: const ValueKey('transfers-section'),
                      title: t.webReceivePage.requests,
                      waitingCount: 0,
                      sessions: nonWaitingSessions,
                      showEmptyState: sessions.isEmpty,
                      onAcceptSession: onAcceptSession,
                      onDeclineSession: onDeclineSession,
                      onCancelSession: onCancelSession,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  final WebReceiveState state;
  final List<String> localIps;
  final int selectedIpIndex;
  final String? primaryUrl;
  final String? shortAddress;
  final bool serverHttpsWarning;
  final ValueChanged<int> onSelectIp;
  final VoidCallback onResetLink;
  final VoidCallback? onRotateShortCode;
  final VoidCallback onStopReceiving;
  final VoidCallback? onExpired;

  const _ConnectionCard({
    super.key,
    required this.state,
    required this.localIps,
    required this.selectedIpIndex,
    required this.primaryUrl,
    required this.shortAddress,
    required this.serverHttpsWarning,
    required this.onSelectIp,
    required this.onResetLink,
    this.onRotateShortCode,
    required this.onStopReceiving,
    this.onExpired,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Color statusColor;
    final String statusText;
    if (state.isExpired) {
      statusColor = colorScheme.error;
      statusText = t.webReceivePage.statusExpired;
    } else if (state.isUsesExhausted) {
      statusColor = colorScheme.warning;
      statusText = t.webReceivePage.statusConsumed;
    } else {
      statusColor = colorScheme.primary;
      statusText = t.webReceivePage.statusActive;
    }

    final usesLabel = state.maxUses == null
        ? t.webReceivePage.usesStatusUnlimited
        : t.webReceivePage.usesStatusLimited(
            remaining: state.remainingUses ?? 0,
            total: state.maxUses!,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _StatusPill(
                  icon: state.isAcceptingNewRequests ? Icons.shield_outlined : Icons.block,
                  label: statusText,
                  backgroundColor: statusColor.withValues(alpha: 0.12),
                  foregroundColor: statusColor,
                  fontWeight: FontWeight.w600,
                ),
                _StatusPill(
                  label: usesLabel,
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  foregroundColor: colorScheme.onSurfaceVariant,
                ),
                _ExpiryCountdownPill(
                  expiresAt: state.expiresAt,
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  foregroundColor: colorScheme.onSurfaceVariant,
                  onExpired: onExpired,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              t.webReceivePage.hint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
            ),
            if (serverHttpsWarning) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  t.webReceivePage.httpsWarning,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.warning),
                ),
              ),
            ],
            if (primaryUrl != null) ...[
              const SizedBox(height: 14),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: _CachedQrView(
                    data: primaryUrl!,
                    size: 164,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (localIps.isEmpty)
              Text(t.general.unknown)
            else ...[
              if (localIps.length > 1) ...[
                LocalIpSelector(
                  dropdownKey: const ValueKey('web-receive-ip-selector'),
                  localIps: localIps,
                  selectedIpIndex: selectedIpIndex,
                  onSelectIp: onSelectIp,
                ),
                const SizedBox(height: 10),
              ],
              if (shortAddress != null && state.shortCode.isNotEmpty) ...[
                ShortCodeEntryCard(
                  cardKey: const ValueKey('short-code-card'),
                  shortAddress: shortAddress!,
                  shortCode: state.shortCode,
                  guardState: state.shortCodeGuard,
                  isSingleUse: state.maxUses == 1,
                  onRotateShortCode: onRotateShortCode,
                  copyCodeButtonKey: const ValueKey('copy-short-code-btn'),
                  rotateCodeButtonKey: const ValueKey('rotate-short-code-btn'),
                  anomalyRotateButtonKey: const ValueKey('anomaly-rotate-code-btn'),
                ),
                const SizedBox(height: 10),
              ],
              if (primaryUrl != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText(
                            primaryUrl!,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: t.general.copy,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.content_copy, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: primaryUrl!));
                          if (context.mounted && checkPlatformIsDesktop()) {
                            context.showSnackBar(t.general.copiedToClipboard);
                          }
                        },
                      ),
                      IconButton(
                        tooltip: t.dialogs.qr.title,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.qr_code, size: 18),
                        onPressed: () async {
                          await showDialog(
                            context: context,
                            builder: (_) => QrDialog(
                              data: primaryUrl!,
                              label: primaryUrl!,
                              pin: state.pin,
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: t.dialogs.zoom.title,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.tv, size: 18),
                        onPressed: () async {
                          final zoomLabel = (shortAddress != null && state.shortCode.isNotEmpty)
                              ? '$shortAddress\n${formatShortCode(state.shortCode)}'
                              : primaryUrl!;
                          await showDialog(
                            context: context,
                            builder: (_) => ZoomDialog(
                              label: zoomLabel,
                              pin: state.pin,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final resetButton = FilledButton.tonalIcon(
                  key: const ValueKey('reset-link-btn'),
                  onPressed: onResetLink,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(
                    t.webReceivePage.resetLink,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
                final stopButton = OutlinedButton.icon(
                  key: const ValueKey('stop-receiving-btn'),
                  onPressed: onStopReceiving,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colorScheme.error,
                    side: BorderSide(color: colorScheme.error.withValues(alpha: 0.45)),
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(
                    t.webReceivePage.stopReceiving,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );

                if (constraints.maxWidth >= 260) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: resetButton),
                      const SizedBox(width: 10),
                      Expanded(child: stopButton),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    resetButton,
                    const SizedBox(height: 8),
                    stopButton,
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final IconData? icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final FontWeight fontWeight;

  const _StatusPill({
    this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.fontWeight = FontWeight.w500,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: foregroundColor),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: foregroundColor,
                  fontWeight: fontWeight,
                ),
          ),
        ],
      ),
    );
  }
}

class _ExpiryCountdownPill extends StatefulWidget {
  final DateTime? expiresAt;
  final Color backgroundColor;
  final Color foregroundColor;
  final VoidCallback? onExpired;

  const _ExpiryCountdownPill({
    required this.expiresAt,
    required this.backgroundColor,
    required this.foregroundColor,
    this.onExpired,
  });

  @override
  State<_ExpiryCountdownPill> createState() => _ExpiryCountdownPillState();
}

class _ExpiryCountdownPillState extends State<_ExpiryCountdownPill> {
  Timer? _timer;
  bool _notifiedExpired = false;

  @override
  void initState() {
    super.initState();
    _configureTimer();
  }

  @override
  void didUpdateWidget(covariant _ExpiryCountdownPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _notifiedExpired = false;
      _configureTimer();
    }
  }

  void _configureTimer() {
    _timer?.cancel();
    _timer = null;
    if (widget.expiresAt == null) {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      final expiresAt = widget.expiresAt;
      if (expiresAt != null && !DateTime.now().isBefore(expiresAt) && !_notifiedExpired) {
        _notifiedExpired = true;
        _timer?.cancel();
        _timer = null;
        widget.onExpired?.call();
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _formatRemaining(Duration remaining) {
    if (remaining.isNegative) {
      return '00:00';
    }
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = remaining.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.expiresAt == null
        ? t.webReceivePage.noExpiry
        : t.webReceivePage.expiresIn(
            time: _formatRemaining(widget.expiresAt!.difference(DateTime.now())),
          );

    return _StatusPill(
      label: label,
      backgroundColor: widget.backgroundColor,
      foregroundColor: widget.foregroundColor,
    );
  }
}

class _SecurityCard extends StatefulWidget {
  final WebReceiveState state;
  final Duration? selectedExpiry;
  final ValueChanged<int?> onSelectMaxUses;
  final ValueChanged<Duration?> onSelectExpiry;
  final ValueChanged<bool> onToggleAutoAccept;
  final Future<void> Function(bool enabled) onTogglePin;

  const _SecurityCard({
    super.key,
    required this.state,
    required this.selectedExpiry,
    required this.onSelectMaxUses,
    required this.onSelectExpiry,
    required this.onToggleAutoAccept,
    required this.onTogglePin,
  });

  @override
  State<_SecurityCard> createState() => _SecurityCardState();
}

class _SecurityCardState extends State<_SecurityCard> {
  bool _expanded = false;

  String _buildSummary() {
    final usesSummary = widget.state.maxUses == null
        ? t.webReceivePage.maxUsesUnlimited
        : t.webReceivePage.maxUsesCount(n: widget.state.maxUses!);
    final expirySummary = widget.selectedExpiry == null
        ? t.webReceivePage.expiryUnlimited
        : t.webReceivePage.expiryMinutes(n: widget.selectedExpiry!.inMinutes);

    final parts = <String>[
      usesSummary,
      expirySummary,
      if (widget.state.autoAccept) t.webReceivePage.autoAccept,
      if (widget.state.pin != null) 'PIN: ${widget.state.pin!}',
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    const useOptions = <int?>[1, 3, 5, null];
    const expiryOptions = <Duration?>[
      Duration(minutes: 5),
      Duration(minutes: 10),
      Duration(minutes: 30),
      null,
    ];
    final colorScheme = Theme.of(context).colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              key: const ValueKey('security-card-toggle'),
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Icon(Icons.tune_outlined, size: 20, color: colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.webReceivePage.securitySettings,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _buildSummary(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: widget.state.pin != null ? colorScheme.warning : colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(Icons.expand_more, color: colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            if (_expanded) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.webReceivePage.maxUsesLabel, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: useOptions.map((limit) {
                        final label = limit == null
                            ? t.webReceivePage.maxUsesUnlimited
                            : t.webReceivePage.maxUsesCount(n: limit);
                        return ChoiceChip(
                          label: Text(label),
                          selected: widget.state.maxUses == limit,
                          onSelected: (_) => widget.onSelectMaxUses(limit),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    Text(t.webReceivePage.expiryLabel, style: Theme.of(context).textTheme.bodyMedium),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: expiryOptions.map((duration) {
                        final label = duration == null
                            ? t.webReceivePage.expiryUnlimited
                            : t.webReceivePage.expiryMinutes(n: duration.inMinutes);
                        return ChoiceChip(
                          label: Text(label),
                          selected: widget.selectedExpiry == duration,
                          onSelected: (_) => widget.onSelectExpiry(duration),
                        );
                      }).toList(),
                    ),
                    const Divider(height: 24),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.webReceivePage.autoAccept),
                      subtitle: Text(t.webReceivePage.autoAcceptHint),
                      value: widget.state.autoAccept,
                      onChanged: widget.onToggleAutoAccept,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.webReceivePage.requirePin),
                      subtitle: widget.state.pin != null
                          ? Text(
                              t.webReceivePage.pinHint(pin: widget.state.pin!),
                              style: TextStyle(color: colorScheme.warning),
                            )
                          : null,
                      value: widget.state.pin != null,
                      onChanged: (value) {
                        unawaited(widget.onTogglePin(value));
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TransfersSection extends StatelessWidget {
  final String title;
  final int waitingCount;
  final List<WebReceiveSession> sessions;
  final bool showEmptyState;
  final ValueChanged<String> onAcceptSession;
  final ValueChanged<String> onDeclineSession;
  final ValueChanged<String> onCancelSession;

  const _TransfersSection({
    super.key,
    required this.title,
    required this.waitingCount,
    required this.sessions,
    required this.showEmptyState,
    required this.onAcceptSession,
    required this.onDeclineSession,
    required this.onCancelSession,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (waitingCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  t.webSharePage.pendingRequests(n: waitingCount),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (showEmptyState)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.move_to_inbox_outlined, size: 36, color: colorScheme.outline),
                  const SizedBox(height: 10),
                  Text(
                    t.webReceivePage.noRequests,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          )
        else
          ...sessions.map(
            (session) => _SessionCard(
              session: session,
              onAcceptSession: onAcceptSession,
              onDeclineSession: onDeclineSession,
              onCancelSession: onCancelSession,
            ),
          ),
      ],
    );
  }
}

class _SessionCard extends StatelessWidget {
  final WebReceiveSession session;
  final ValueChanged<String> onAcceptSession;
  final ValueChanged<String> onDeclineSession;
  final ValueChanged<String> onCancelSession;

  const _SessionCard({
    required this.session,
    required this.onAcceptSession,
    required this.onDeclineSession,
    required this.onCancelSession,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = Theme.of(context).brightness == Brightness.light;

    final (statusLabel, statusColor) = switch (session.status) {
      SessionStatus.waiting => (t.webReceivePage.statusWaiting, colorScheme.warning),
      SessionStatus.sending => (t.webReceivePage.statusSending, colorScheme.primary),
      SessionStatus.finished => (t.webReceivePage.statusFinished, colorScheme.primary),
      SessionStatus.finishedWithErrors => (t.webReceivePage.statusFinishedWithErrors, colorScheme.error),
      SessionStatus.declined => (t.webReceivePage.statusDeclined, colorScheme.onSurfaceVariant),
      SessionStatus.canceledBySender || SessionStatus.canceledByReceiver => (
          t.webReceivePage.statusCanceled,
          colorScheme.onSurfaceVariant,
        ),
      _ => (session.status.name, colorScheme.onSurfaceVariant),
    };

    final baseCardColor = Theme.of(context).cardTheme.color ?? colorScheme.surfaceContainerLow;
    final cardColor = session.isWaiting
        ? Color.alphaBlend(
            colorScheme.primaryContainer.withValues(alpha: isLight ? 0.20 : 0.26),
            baseCardColor,
          )
        : null;

    final cardShape = session.isWaiting
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colorScheme.primary, width: 1.5),
          )
        : null;

    final subtitle = [
      session.ip,
      if (session.files.isNotEmpty)
        '${t.sendTab.selection.files(files: session.files.length)} · ${session.totalBytes.asReadableFileSize}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        color: cardColor,
        shape: cardShape,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      session.message != null && session.files.isEmpty
                          ? Icons.chat_bubble_outline
                          : Icons.upload_file_outlined,
                      size: 18,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.deviceInfo,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusPill(
                    label: statusLabel,
                    backgroundColor: statusColor.withValues(alpha: 0.14),
                    foregroundColor: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ],
              ),
              if (session.message != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: SelectableText(session.message!)),
                      IconButton(
                        tooltip: t.general.copy,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.content_copy, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: session.message!));
                          if (context.mounted && checkPlatformIsDesktop()) {
                            context.showSnackBar(t.general.copiedToClipboard);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ],
              if (session.files.isNotEmpty) ...[
                const SizedBox(height: 10),
                ...session.files.values.map((file) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                file.fileName,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Builder(
                              builder: (context) {
                                final isSending = file.status == FileStatus.sending;
                                final hasRefenaScope = isSending && context.findAncestorWidgetOfExactType<RefenaScope>() != null;
                                if (!hasRefenaScope) {
                                  return Text(
                                    isSending
                                        ? '${file.savedBytes.asReadableFileSize} / ${file.size.asReadableFileSize}'
                                        : file.size.asReadableFileSize,
                                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  );
                                }
                                return Consumer(
                                  builder: (context, ref) {
                                    final progress = ref.watch(progressProvider).getProgress(
                                          sessionId: 'web_receive_${session.sessionId}',
                                          fileId: file.id,
                                        );
                                    final displayedBytes = (file.size > 0 && progress > 0)
                                        ? (progress * file.size).round()
                                        : file.savedBytes;
                                    return Text(
                                      '${displayedBytes.asReadableFileSize} / ${file.size.asReadableFileSize}',
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                            color: colorScheme.onSurfaceVariant,
                                          ),
                                    );
                                  },
                                );
                              },
                            ),
                            if (file.status == FileStatus.finished && file.path != null) ...[
                              IconButton(
                                tooltip: t.progressPage.actions.openFile,
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.open_in_new, size: 18),
                                onPressed: () async {
                                  await openFile(context, file.fileType, file.path!);
                                },
                              ),
                              IconButton(
                                tooltip: t.progressPage.actions.openFolder,
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.folder_open, size: 18),
                                onPressed: () async {
                                  final path = file.path!;
                                  final folder = path.startsWith('content://') ? path : p.dirname(path);
                                  await openFolder(
                                    folderPath: folder,
                                    fileName: path.startsWith('content://') ? null : p.basename(path),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                        if (file.status == FileStatus.sending || file.status == FileStatus.finished)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Builder(
                              builder: (context) {
                                final isSending = file.status == FileStatus.sending;
                                final hasRefenaScope =
                                    isSending && context.findAncestorWidgetOfExactType<RefenaScope>() != null;
                                if (!hasRefenaScope) {
                                  return LinearProgressIndicator(value: file.progress);
                                }
                                return Consumer(
                                  builder: (context, ref) {
                                    final progress = ref.watch(progressProvider).getProgress(
                                          sessionId: 'web_receive_${session.sessionId}',
                                          fileId: file.id,
                                        );
                                    return LinearProgressIndicator(
                                      value: progress > 0 ? progress : file.progress,
                                    );
                                  },
                                );
                              },
                            ),
                          ),
                        if (file.errorMessage != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              file.errorMessage!,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.error),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              ],
              if (session.isWaiting) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: ValueKey('decline-session-${session.sessionId}'),
                        onPressed: () => onDeclineSession(session.sessionId),
                        icon: const Icon(Icons.close, size: 18),
                        label: Text(
                          t.general.decline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        key: ValueKey('accept-session-${session.sessionId}'),
                        onPressed: () => onAcceptSession(session.sessionId),
                        icon: const Icon(Icons.check, size: 18),
                        label: Text(
                          t.general.accept,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (session.isActiveTransfer) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    key: ValueKey('cancel-session-${session.sessionId}'),
                    onPressed: () => onCancelSession(session.sessionId),
                    icon: const Icon(Icons.cancel_outlined, size: 18),
                    label: Text(
                      t.general.cancel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

class _CachedQrView extends StatefulWidget {
  final String data;
  final double size;

  const _CachedQrView({
    required this.data,
    required this.size,
  });

  @override
  State<_CachedQrView> createState() => _CachedQrViewState();
}

class _CachedQrViewState extends State<_CachedQrView> {
  late Widget _qrWidget;

  @override
  void initState() {
    super.initState();
    _qrWidget = _buildQr();
  }

  @override
  void didUpdateWidget(covariant _CachedQrView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data || oldWidget.size != widget.size) {
      _qrWidget = _buildQr();
    }
  }

  Widget _buildQr() {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: PrettyQrView.data(
          errorCorrectLevel: QrErrorCorrectLevel.Q,
          data: widget.data,
          decoration: const PrettyQrDecoration(
            shape: PrettyQrSmoothSymbol(
              roundFactor: 0,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _qrWidget;
}
