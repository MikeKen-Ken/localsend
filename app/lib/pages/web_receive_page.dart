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
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/dialogs/qr_dialog.dart';
import 'package:localsend_app/widget/dialogs/zoom_dialog.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:path/path.dart' as p;
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum _PageStatus { initializing, running, error, stopping }

class WebReceivePage extends StatefulWidget {
  const WebReceivePage({super.key});

  @override
  State<WebReceivePage> createState() => _WebReceivePageState();
}

class _WebReceivePageState extends State<WebReceivePage> with Refena {
  _PageStatus _pageStatus = _PageStatus.initializing;
  String? _error;
  Timer? _timer;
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
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _pageStatus = _PageStatus.error;
          _error = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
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

    _timer?.cancel();
    if (mounted) {
      setState(() => _pageStatus = _PageStatus.stopping);
    }
    await ref.notifier(serverProvider).clearWebReceive();
    if (mounted) {
      context.pop();
    }
  }

  String _buildUrl({
    required String ip,
    required int port,
    required bool https,
    required String token,
  }) {
    final scheme = https ? 'https' : 'http';
    return Uri(
      scheme: scheme,
      host: ip,
      port: port,
      path: webReceivePageRoute,
      queryParameters: {'token': token},
    ).toString();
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

            final serverState = context.watch(serverProvider);
            final webReceiveState = serverState?.webReceiveState;
            final localIps = context.watch(localIpProvider).localIps;
            if (serverState == null || webReceiveState == null) {
              return const Center(child: CircularProgressIndicator());
            }

            final httpReceivePort = ref.notifier(serverProvider).httpReceivePort;
            final useBrowserHttp = httpReceivePort != null;
            final effectivePort = httpReceivePort ?? serverState.port;
            final effectiveHttps = useBrowserHttp ? false : serverState.https;

            final safeIpIndex = localIps.isEmpty ? 0 : _selectedIpIndex.clamp(0, localIps.length - 1);
            final primaryUrl = localIps.isEmpty
                ? null
                : _buildUrl(
                    ip: localIps[safeIpIndex],
                    port: effectivePort,
                    https: effectiveHttps,
                    token: webReceiveState.shareToken,
                  );

            final sessions = webReceiveState.sessions.values.toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

            return ResponsiveListView(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 20),
              children: [
                _buildStatusCard(context, webReceiveState),
                const SizedBox(height: 14),
                _buildLinkAndQrCard(
                  context: context,
                  serverHttpsWarning: serverState.https && !useBrowserHttp,
                  localIps: localIps,
                  selectedIpIndex: safeIpIndex,
                  effectivePort: effectivePort,
                  effectiveHttps: effectiveHttps,
                  webReceiveState: webReceiveState,
                  primaryUrl: primaryUrl,
                ),
                const SizedBox(height: 14),
                _buildSecurityCard(context, webReceiveState),
                const SizedBox(height: 20),
                Text(t.webReceivePage.requests, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                if (sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Text(t.webReceivePage.noRequests),
                  ),
                ...sessions.map((session) => _buildSessionCard(context, session)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context, WebReceiveState state) {
    final Color statusColor;
    final String statusText;
    if (state.isExpired) {
      statusColor = Theme.of(context).colorScheme.error;
      statusText = t.webReceivePage.statusExpired;
    } else if (state.isUsesExhausted) {
      statusColor = Theme.of(context).colorScheme.warning;
      statusText = t.webReceivePage.statusConsumed;
    } else {
      statusColor = Theme.of(context).colorScheme.primary;
      statusText = t.webReceivePage.statusActive;
    }

    final usesLabel = state.maxUses == null
        ? t.webReceivePage.usesStatusUnlimited
        : t.webReceivePage.usesStatusLimited(
            remaining: state.remainingUses ?? 0,
            total: state.maxUses!,
          );
    final expiryLabel = state.expiresAt == null
        ? t.webReceivePage.noExpiry
        : t.webReceivePage.expiresIn(time: _formatRemaining(state.expiresAt!.difference(DateTime.now())));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  avatar: Icon(
                    state.isAcceptingNewRequests ? Icons.shield_outlined : Icons.block,
                    size: 18,
                    color: statusColor,
                  ),
                  label: Text(statusText, style: TextStyle(color: statusColor, fontWeight: FontWeight.w600)),
                ),
                Chip(label: Text(usesLabel)),
                Chip(label: Text(expiryLabel)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              t.webReceivePage.hint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () {
                    ref.notifier(serverProvider).regenerateWebReceiveToken(expiry: _selectedExpiry);
                    context.showSnackBar(t.webReceivePage.linkResetToast);
                  },
                  icon: const Icon(Icons.refresh),
                  label: Text(t.webReceivePage.resetLink),
                ),
                OutlinedButton.icon(
                  onPressed: _closePage,
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text(t.webReceivePage.stopReceiving),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkAndQrCard({
    required BuildContext context,
    required bool serverHttpsWarning,
    required List<String> localIps,
    required int selectedIpIndex,
    required int effectivePort,
    required bool effectiveHttps,
    required WebReceiveState webReceiveState,
    required String? primaryUrl,
  }) {
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (serverHttpsWarning) ...[
              Text(
                t.webReceivePage.httpsWarning,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.warning),
              ),
              const SizedBox(height: 10),
            ],
            if (primaryUrl != null)
              Center(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SizedBox(
                    width: 170,
                    height: 170,
                    child: PrettyQrView.data(
                      errorCorrectLevel: QrErrorCorrectLevel.Q,
                      data: primaryUrl,
                      decoration: const PrettyQrDecoration(
                        shape: PrettyQrSmoothSymbol(
                          roundFactor: 0,
                          color: Colors.black,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            if (localIps.isEmpty)
              Text(t.general.unknown)
            else
              ...localIps.asMap().entries.map((entry) {
                final index = entry.key;
                final ip = entry.value;
                final url = _buildUrl(
                  ip: ip,
                  port: effectivePort,
                  https: effectiveHttps,
                  token: webReceiveState.shareToken,
                );
                final isSelected = index == selectedIpIndex;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      if (localIps.length > 1)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            setState(() => _selectedIpIndex = index);
                          },
                          icon: Icon(
                            isSelected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            size: 20,
                            color: isSelected ? Theme.of(context).colorScheme.primary : null,
                          ),
                        ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText(
                            url,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: t.general.copy,
                        icon: const Icon(Icons.content_copy, size: 18),
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (context.mounted && checkPlatformIsDesktop()) {
                            context.showSnackBar(t.general.copiedToClipboard);
                          }
                        },
                      ),
                      IconButton(
                        tooltip: t.dialogs.qr.title,
                        icon: const Icon(Icons.qr_code, size: 18),
                        onPressed: () async {
                          await showDialog(
                            context: context,
                            builder: (_) => QrDialog(
                              data: url,
                              label: url,
                              pin: webReceiveState.pin,
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: t.dialogs.zoom.title,
                        icon: const Icon(Icons.tv, size: 18),
                        onPressed: () async {
                          await showDialog(
                            context: context,
                            builder: (_) => ZoomDialog(
                              label: url,
                              pin: webReceiveState.pin,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  Widget _buildSecurityCard(BuildContext context, WebReceiveState state) {
    const useOptions = <int?>[1, 3, 5, null];
    const expiryOptions = <Duration?>[
      Duration(minutes: 5),
      Duration(minutes: 10),
      Duration(minutes: 30),
      null,
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.webReceivePage.securitySettings, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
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
                  selected: state.maxUses == limit,
                  onSelected: (_) {
                    ref.notifier(serverProvider).setWebReceiveMaxUses(limit);
                  },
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
                  selected: _selectedExpiry == duration,
                  onSelected: (_) {
                    setState(() => _selectedExpiry = duration);
                    ref.notifier(serverProvider).setWebReceiveExpiry(duration);
                  },
                );
              }).toList(),
            ),
            const Divider(height: 24),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.webReceivePage.autoAccept),
              subtitle: Text(t.webReceivePage.autoAcceptHint),
              value: state.autoAccept,
              onChanged: (value) {
                ref.notifier(serverProvider).setWebReceiveAutoAccept(value);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.webReceivePage.requirePin),
              subtitle: state.pin != null
                  ? Text(
                      t.webReceivePage.pinHint(pin: state.pin!),
                      style: TextStyle(color: Theme.of(context).colorScheme.warning),
                    )
                  : null,
              value: state.pin != null,
              onChanged: (value) async {
                if (!value) {
                  ref.notifier(serverProvider).setWebReceivePin(null);
                } else {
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
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionCard(BuildContext context, WebReceiveSession session) {
    final statusLabel = switch (session.status) {
      SessionStatus.waiting => t.webReceivePage.statusWaiting,
      SessionStatus.sending => t.webReceivePage.statusSending,
      SessionStatus.finished => t.webReceivePage.statusFinished,
      SessionStatus.finishedWithErrors => t.webReceivePage.statusFinishedWithErrors,
      SessionStatus.declined => t.webReceivePage.statusDeclined,
      SessionStatus.canceledBySender || SessionStatus.canceledByReceiver => t.webReceivePage.statusCanceled,
      _ => session.status.name,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session.deviceInfo,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: session.isWaiting ? Theme.of(context).colorScheme.warning : null,
                          ),
                        ),
                        Text(
                          '${session.ip} · $statusLabel',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  if (session.isWaiting) ...[
                    IconButton(
                      tooltip: t.general.decline,
                      onPressed: () {
                        ref.notifier(serverProvider).declineWebReceiveRequest(session.sessionId);
                      },
                      icon: const Icon(Icons.close),
                    ),
                    IconButton(
                      tooltip: t.general.accept,
                      onPressed: () {
                        ref.notifier(serverProvider).acceptWebReceiveRequest(session.sessionId);
                      },
                      icon: const Icon(Icons.check_circle, color: Colors.green),
                    ),
                  ] else if (session.isActiveTransfer)
                    IconButton(
                      tooltip: t.general.cancel,
                      onPressed: () {
                        ref.notifier(serverProvider).cancelWebReceiveSession(session.sessionId);
                      },
                      icon: const Icon(Icons.cancel_outlined),
                    ),
                ],
              ),
              if (session.message != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: SelectableText(session.message!)),
                      IconButton(
                        tooltip: t.general.copy,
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
                            Text(
                              file.status == FileStatus.sending
                                  ? '${file.savedBytes.asReadableFileSize} / ${file.size.asReadableFileSize}'
                                  : file.size.asReadableFileSize,
                              style: Theme.of(context).textTheme.bodySmall,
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
                            child: LinearProgressIndicator(value: file.progress),
                          ),
                        if (file.errorMessage != null)
                          Text(
                            file.errorMessage!,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
                          ),
                      ],
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
