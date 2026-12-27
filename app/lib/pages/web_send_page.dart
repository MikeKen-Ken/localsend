import 'package:common/util/sleep.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/dialogs/qr_dialog.dart';
import 'package:localsend_app/widget/dialogs/zoom_dialog.dart';
import 'package:localsend_app/widget/local_ip_selector.dart';
import 'package:localsend_app/widget/pulse_qr_card.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_app/widget/short_code_entry_card.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum _ServerState { initializing, running, error, stopping }

class WebSendPage extends StatefulWidget {
  final List<CrossFile> files;

  const WebSendPage(this.files);

  @override
  State<WebSendPage> createState() => _WebSendPageState();
}

class _WebSendPageState extends State<WebSendPage> with Refena {
  _ServerState _stateEnum = _ServerState.initializing;
  bool _encrypted = false;
  bool _didRestartServer = false;
  String? _initializedError;
  int _selectedIpIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _init(encrypted: false);
    });
  }

  void _init({required bool encrypted}) async {
    final settings = ref.read(settingsProvider);
    final (beforeAutoAccept, beforePin) = ref.read(serverProvider.select((state) => (state?.webSendState?.autoAccept, state?.webSendState?.pin)));
    setState(() {
      _stateEnum = _ServerState.initializing;
      _encrypted = encrypted;
      _initializedError = null;
    });
    await sleepAsync(500);
    try {
      final currentServer = ref.read(serverProvider);
      final canReuseRunningServer = currentServer != null && (currentServer.dualProtocolEnabled || currentServer.https == _encrypted);
      if (!canReuseRunningServer) {
        await ref
            .notifier(serverProvider)
            .restartServer(
              alias: settings.alias,
              port: settings.port,
              https: _encrypted,
            );
        _didRestartServer = true;
      }
      await ref.notifier(serverProvider).initializeWebSend(widget.files);
      if (beforeAutoAccept != null) {
        ref.notifier(serverProvider).setWebSendAutoAccept(beforeAutoAccept);
      }
      ref.notifier(serverProvider).setWebSendPin(beforePin);
      setState(() {
        _stateEnum = _ServerState.running;
      });
    } catch (e) {
      if (context.mounted) {
        setState(() {
          _stateEnum = _ServerState.error;
          _initializedError = e.toString();
        });
      }
    }
  }

  /// Web share uses unencrypted http, so we need to revert to the previous state
  /// only when this page restarted the server.
  Future<void> _revertServerState() async {
    if (_didRestartServer) {
      await ref.notifier(serverProvider).restartServerFromSettings();
    } else {
      ref.notifier(serverProvider).clearWebSend();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (_, __) async {
        if (_stateEnum != _ServerState.running) {
          return;
        }

        setState(() {
          _stateEnum = _ServerState.stopping;
        });
        await sleepAsync(250);
        await _revertServerState();
        await sleepAsync(250);

        if (context.mounted) {
          context.pop();
        }
      },
      canPop: false,
      child: Scaffold(
        appBar: basicLocalSendAppbar(t.webSharePage.title),
        body: Builder(
          builder: (context) {
            if (_stateEnum != _ServerState.running) {
              return Column(
                mainAxisSize: MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_stateEnum == _ServerState.initializing || _stateEnum == _ServerState.stopping) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        _stateEnum == _ServerState.initializing ? t.webSharePage.loading : t.webSharePage.stopping,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ] else if (_initializedError != null) ...[
                    Icon(Icons.error_outline, size: 48, color: context.pulseTokens.danger),
                    const SizedBox(height: 10),
                    Center(
                      child: Text(t.webSharePage.error, style: Theme.of(context).textTheme.titleLarge),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: SelectableText(_initializedError!, style: Theme.of(context).textTheme.bodyMedium),
                    ),
                  ],
                ],
              );
            }

            final serverState = context.watch(serverProvider)!;
            final webSendState = serverState.webSendState!;
            final networkState = context.watch(localIpProvider);
            final localIps = networkState.localIps;
            final safeIpIndex = localIps.isEmpty ? 0 : _selectedIpIndex.clamp(0, localIps.length - 1);
            final selectedIp = localIps.isEmpty ? null : localIps[safeIpIndex];
            final colorScheme = Theme.of(context).colorScheme;
            final tokens = context.pulseTokens;

            String buildUrlForIp(String ip, {bool includeAuth = false}) {
              final base = '${_encrypted ? 'https' : 'http'}://${formatHostPort(ip, serverState.port)}';
              if (!includeAuth) {
                return base;
              }
              final queryParams = <String, String>{
                if (webSendState.shareToken != null) 'token': webSendState.shareToken!,
                if (webSendState.pin != null) 'pin': webSendState.pin!,
              };
              return queryParams.isEmpty ? base : Uri.parse(base).replace(queryParameters: queryParams).toString();
            }

            final primaryUrlWithPin = selectedIp != null ? buildUrlForIp(selectedIp, includeAuth: true) : null;
            final shortAddress = selectedIp == null
                ? null
                : (_encrypted ? 'https://${formatHostPort(selectedIp, serverState.port)}' : formatHostPort(selectedIp, serverState.port));

            return ResponsiveListView(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 20),
              children: [
                if (primaryUrlWithPin != null) ...[
                  Center(
                    child: PulseQrCard(
                      data: primaryUrlWithPin,
                      size: 180,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (localIps.length > 1) ...[
                  LocalIpSelector(
                    dropdownKey: const ValueKey('web-send-ip-selector'),
                    localIps: localIps,
                    selectedIpIndex: safeIpIndex,
                    onSelectIp: (idx) => setState(() => _selectedIpIndex = idx),
                  ),
                  const SizedBox(height: 12),
                ],
                if (shortAddress != null && webSendState.shortCode != null && webSendState.shortCode!.isNotEmpty) ...[
                  ShortCodeEntryCard(
                    cardKey: const ValueKey('web-send-short-code-card'),
                    shortAddress: shortAddress,
                    shortCode: webSendState.shortCode!,
                    guardState: webSendState.shortCodeGuard,
                    isSingleUse: webSendState.maxUses == 1,
                    onRotateShortCode: () {
                      ref.notifier(serverProvider).regenerateWebSendShortCode();
                      context.showSnackBar(t.dialogs.shortCodeConnect.codeRotatedToast);
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                Text(t.webSharePage.openLink(n: localIps.length), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                Card(
                  color: colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ...localIps.map((ip) {
                          final url = buildUrlForIp(ip);
                          final urlWithPin = buildUrlForIp(ip, includeAuth: true);
                          return Padding(
                            padding: const EdgeInsets.all(5),
                            child: Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: SelectableText(
                                      url,
                                      maxLines: 1,
                                      style: Theme.of(context).textTheme.bodyMedium,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                InkWell(
                                  onTap: () async {
                                    await Clipboard.setData(ClipboardData(text: url));
                                    if (context.mounted && checkPlatformIsDesktop()) {
                                      context.showSnackBar(t.general.copiedToClipboard);
                                    }
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    child: Icon(Icons.content_copy, size: 16),
                                  ),
                                ),
                                InkWell(
                                  onTap: () async {
                                    await showDialog(
                                      context: context,
                                      builder: (_) => QrDialog(
                                        data: urlWithPin,
                                        label: url,
                                        listenIncomingWebSendRequests: true,
                                        pin: webSendState.pin,
                                      ),
                                    );
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    child: Icon(Icons.qr_code, size: 16),
                                  ),
                                ),
                                InkWell(
                                  onTap: () async {
                                    await showDialog(
                                      context: context,
                                      builder: (_) => ZoomDialog(
                                        label: url,
                                        pin: webSendState.pin,
                                        listenIncomingWebSendRequests: true,
                                      ),
                                    );
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    child: Icon(Icons.tv, size: 16),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(t.webSharePage.sharedFiles, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: webSendState.files.entries.map((entry) {
                      final count = webSendState.downloadCounts[entry.key] ?? 0;
                      return ListTile(
                        dense: true,
                        title: Text(entry.value.file.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: Text(
                          t.webSharePage.downloadedCount(n: count),
                          style: PulseTypography.tabular(Theme.of(context).textTheme.bodySmall ?? const TextStyle()),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 20),
                Text(t.webSharePage.requests, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                if (webSendState.sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Text(
                      t.webSharePage.noRequests,
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
                ...webSendState.sessions.entries.map((entry) {
                  final session = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    session.deviceInfo,
                                    style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                                      color: session.responseHandler != null ? tokens.warning : null,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    session.ip,
                                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: colorScheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            if (session.responseHandler != null) ...[
                              TextButton(
                                onPressed: () {
                                  ref.notifier(serverProvider).declineWebSendRequest(session.sessionId);
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: colorScheme.error,
                                ),
                                child: const Icon(Icons.close),
                              ),
                              TextButton(
                                onPressed: () {
                                  ref.notifier(serverProvider).acceptWebSendRequest(session.sessionId);
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: tokens.success,
                                ),
                                child: const Icon(Icons.check_circle),
                              ),
                            ] else
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                child: Text(
                                  t.general.accepted,
                                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(t.webSharePage.encryption, style: Theme.of(context).textTheme.titleMedium),
                          subtitle: _encrypted
                              ? Text(
                                  t.webSharePage.encryptionHint,
                                  style: TextStyle(color: tokens.warning),
                                )
                              : null,
                          value: _encrypted,
                          onChanged: (value) {
                            _init(encrypted: value);
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(t.webSharePage.autoAccept, style: Theme.of(context).textTheme.titleMedium),
                          value: webSendState.autoAccept,
                          onChanged: (value) {
                            ref.notifier(serverProvider).setWebSendAutoAccept(value);
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(t.webSharePage.requirePin, style: Theme.of(context).textTheme.titleMedium),
                          subtitle: webSendState.pin != null
                              ? Text(
                                  t.webSharePage.pinHint(pin: webSendState.pin!),
                                  style: TextStyle(color: tokens.warning),
                                )
                              : null,
                          value: webSendState.pin != null,
                          onChanged: (value) async {
                            final currentPIN = webSendState.pin;
                            if (currentPIN != null) {
                              ref.notifier(serverProvider).setWebSendPin(null);
                            } else {
                              final String? newPin = await showDialog<String>(
                                context: context,
                                builder: (_) => const PinDialog(
                                  obscureText: false,
                                  generateRandom: true,
                                ),
                              );

                              if (newPin != null && newPin.isNotEmpty) {
                                ref.notifier(serverProvider).setWebSendPin(newPin);
                              }
                            }
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          t.dialogs.qr.useLimitLabel,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: <int?>[1, 3, 5, null].map((limit) {
                            final label = switch (limit) {
                              1 => t.dialogs.qr.useLimitSingle,
                              3 => t.dialogs.qr.useLimitTriple,
                              5 => t.dialogs.qr.useLimitFive,
                              _ => t.dialogs.qr.useLimitUnlimited,
                            };
                            return ChoiceChip(
                              label: Text(label),
                              selected: webSendState.maxUses == limit,
                              onSelected: (_) {
                                ref.notifier(serverProvider).setWebSendMaxUses(limit);
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
