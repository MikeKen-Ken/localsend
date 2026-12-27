import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common/model/file_status.dart';
import 'package:common/model/file_type.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart' show XFile, openFiles;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/state/server/web_workspace_state.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/determine_image_type.dart';
import 'package:localsend_app/util/file_path_helper.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/image_converter.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/pick_directory_path.dart';
import 'package:localsend_app/util/ui/nav_bar_padding.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/dialogs/qr_dialog.dart';
import 'package:localsend_app/widget/dialogs/zoom_dialog.dart';
import 'package:localsend_app/widget/local_ip_selector.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_app/widget/short_code_entry_card.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

const double kWebWorkspaceWideBreakpoint = 840;

enum _PageStatus { initializing, running, error, stopping }

class WebWorkspacePage extends StatefulWidget {
  const WebWorkspacePage({super.key});

  @override
  State<WebWorkspacePage> createState() => _WebWorkspacePageState();
}

class _WebWorkspacePageState extends State<WebWorkspacePage> with Refena {
  _PageStatus _pageStatus = _PageStatus.initializing;
  String? _error;
  int _selectedIpIndex = 0;
  final TextEditingController _clipController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _clipController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      if (ref.read(serverProvider) == null) {
        await ref.notifier(serverProvider).startServerFromSettings();
      }
      if (ref.read(serverProvider)?.webWorkspaceState == null) {
        await ref.notifier(serverProvider).initializeWebWorkspace();
      }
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

  Future<void> _stopAndClose() async {
    if (_pageStatus == _PageStatus.stopping) {
      return;
    }
    if (mounted) {
      setState(() => _pageStatus = _PageStatus.stopping);
    }
    await ref.notifier(serverProvider).clearWebWorkspace();
    if (mounted) {
      context.pop();
    }
  }

  Future<void> _handleBackNavigation() async {
    if (_pageStatus != _PageStatus.running) {
      if (mounted) {
        context.pop();
      }
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(t.webWorkspacePage.closeDialogTitle),
        content: Text(t.webWorkspacePage.closeDialogContent),
        actions: [
          TextButton(
            onPressed: () => context.pop('keep'),
            child: Text(t.webWorkspacePage.keepRunning),
          ),
          FilledButton(
            onPressed: () => context.pop('stop'),
            child: Text(t.webWorkspacePage.stopAndClose),
          ),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    if (choice == 'keep') {
      context.pop();
    } else if (choice == 'stop') {
      await _stopAndClose();
    }
  }

  Future<void> _pickFiles() async {
    final files = await openFiles();
    if (files.isEmpty) {
      return;
    }
    final converted = await Future.wait(files.map(CrossFileConverters.convertXFile));
    ref.notifier(serverProvider).addWebWorkspaceSharedFiles(converted);
  }

  Future<void> _pickFolder() async {
    final dirPath = await pickDirectoryPath();
    if (dirPath == null) {
      return;
    }
    final added = await _collectDirectoryFiles(dirPath);
    if (added.isNotEmpty) {
      ref.notifier(serverProvider).addWebWorkspaceSharedFiles(added);
    }
  }

  Future<List<CrossFile>> _collectDirectoryFiles(String directoryPath) async {
    final results = <CrossFile>[];
    final dirName = p.basename(directoryPath);
    try {
      await for (final entity in Directory(directoryPath).list(recursive: true, followLinks: false)) {
        if (entity is! File) {
          continue;
        }
        try {
          final inner = p.relative(entity.path, from: directoryPath).replaceAll('\\', '/');
          final relName = '$dirName/$inner';
          results.add(
            CrossFile(
              name: relName,
              fileType: relName.guessFileType(),
              size: await entity.length(),
              thumbnail: null,
              asset: null,
              path: entity.path,
              bytes: null,
              lastModified: (await entity.lastModified()).toUtc(),
              lastAccessed: (await entity.lastAccessed()).toUtc(),
            ),
          );
        } catch (_) {
          // Skip unreadable or transiently missing files instead of aborting the whole folder import.
        }
      }
    } catch (_) {
      // Skip unreadable root directories gracefully.
    }
    return results;
  }

  Future<void> _pasteClipboardToShare() async {
    final textData = await Clipboard.getData(Clipboard.kTextPlain);
    if (textData?.text != null && textData!.text!.trim().isNotEmpty) {
      final bytes = Uint8List.fromList(utf8.encode(textData.text!));
      ref.notifier(serverProvider).addWebWorkspaceSharedFiles([
        CrossFile(
          name: 'clipboard_${DateTime.now().millisecondsSinceEpoch}.txt',
          fileType: FileType.text,
          size: bytes.length,
          thumbnail: null,
          asset: null,
          path: null,
          bytes: bytes,
          lastModified: DateTime.now().toUtc(),
          lastAccessed: null,
        ),
      ]);
      if (mounted) {
        context.showSnackBar(t.webWorkspacePage.tabShare);
      }
      return;
    }

    final image = await Pasteboard.image;
    if (image != null) {
      var imgBytes = image;
      var ext = determineImageType(image);
      if (ext == 'bmp') {
        try {
          imgBytes = await convertBmpToPng(image);
          ext = 'png';
        } catch (_) {}
      }
      final fileName = 'screenshot_${DateTime.now().millisecondsSinceEpoch}.$ext';
      ref.notifier(serverProvider).addWebWorkspaceSharedFiles([
        CrossFile(
          name: fileName,
          fileType: FileType.image,
          size: imgBytes.length,
          thumbnail: imgBytes,
          asset: null,
          path: null,
          bytes: imgBytes,
          lastModified: DateTime.now().toUtc(),
          lastAccessed: null,
        ),
      ]);
      return;
    }

    final files = await Pasteboard.files();
    if (files.isNotEmpty) {
      final converted = await Future.wait(files.map((e) => CrossFileConverters.convertXFile(XFile(e))));
      ref.notifier(serverProvider).addWebWorkspaceSharedFiles(converted);
      return;
    }

    if (mounted) {
      context.showSnackBar(t.general.noItemInClipboard);
    }
  }

  Future<void> _pushHostClipboardNow() async {
    final textData = await Clipboard.getData(Clipboard.kTextPlain);
    final text = textData?.text;
    if (text != null && text.trim().isNotEmpty) {
      ref.notifier(serverProvider).pushWebWorkspaceClipboard(text);
    } else if (mounted) {
      context.showSnackBar(t.general.noItemInClipboard);
    }
  }

  Future<void> _handleDroppedFiles(List<XFile> files) async {
    final added = <CrossFile>[];
    for (final f in files) {
      if (!kIsWeb && Directory(f.path).existsSync()) {
        added.addAll(await _collectDirectoryFiles(f.path));
      } else {
        added.add(await CrossFileConverters.convertXFile(f));
      }
    }
    if (added.isNotEmpty) {
      ref.notifier(serverProvider).addWebWorkspaceSharedFiles(added);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): _pasteClipboardToShare,
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): _pasteClipboardToShare,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (didPop) return;
            await _handleBackNavigation();
          },
          child: Scaffold(
            appBar: basicLocalSendAppbar(t.webWorkspacePage.title),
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
                              _pageStatus == _PageStatus.initializing
                                  ? t.webWorkspacePage.loading
                                  : t.webSharePage.stopping,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ] else ...[
                            const Icon(Icons.error_outline, size: 48, color: Colors.red),
                            const SizedBox(height: 12),
                            Text(t.webWorkspacePage.error, style: Theme.of(context).textTheme.titleMedium),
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
                            webWorkspaceState: s.webWorkspaceState,
                          ),
                  ),
                );
                final ws = serverSnapshot?.webWorkspaceState;
                final localIps = context.watch(localIpProvider.select((s) => s.localIps));
                if (serverSnapshot == null || ws == null) {
                  return const Center(child: CircularProgressIndicator());
                }

                final httpWorkspacePort = ref.notifier(serverProvider).httpWorkspacePort;
                final useBrowserHttp = httpWorkspacePort != null || serverSnapshot.dualProtocolEnabled;
                final effectivePort = httpWorkspacePort ?? serverSnapshot.port;
                final effectiveHttps = useBrowserHttp ? false : serverSnapshot.https;

                return DropTarget(
                  onDragDone: (event) async {
                    await _handleDroppedFiles(event.files);
                  },
                  child: WebWorkspaceBody(
                    state: ws,
                    localIps: localIps,
                    selectedIpIndex: _selectedIpIndex,
                    effectivePort: effectivePort,
                    effectiveHttps: effectiveHttps,
                    serverHttpsWarning: serverSnapshot.https && !useBrowserHttp,
                    onExpired: () {
                      if (mounted) {
                        setState(() {});
                      }
                    },
                    clipboardController: _clipController,
                    onSelectIp: (idx) => setState(() => _selectedIpIndex = idx),
                    onRotateShortCode: () {
                      ref.notifier(serverProvider).regenerateWebWorkspaceShortCode();
                      context.showSnackBar(t.dialogs.shortCodeConnect.codeRotatedToast);
                    },
                    onResetLink: () async {
                      await ref.notifier(serverProvider).regenerateWebWorkspaceToken();
                      if (context.mounted) {
                        context.showSnackBar(t.webWorkspacePage.linkResetToast);
                      }
                    },
                    onStopWorkspace: _stopAndClose,
                    onTogglePin: (enabled) async {
                      if (!enabled) {
                        ref.notifier(serverProvider).setWebWorkspacePin(null);
                        return;
                      }
                      final newPin = await showDialog<String>(
                        context: context,
                        builder: (_) => const PinDialog(obscureText: false, generateRandom: true),
                      );
                      if (newPin != null && newPin.trim().isNotEmpty) {
                        ref.notifier(serverProvider).setWebWorkspacePin(newPin.trim());
                      }
                    },
                    onToggleAutoAcceptUploads: (v) => ref.notifier(serverProvider).setWebWorkspaceAutoAcceptUploads(v),
                    onToggleAutoCopyClipboard: (v) => ref.notifier(serverProvider).setWebWorkspaceAutoCopyClipboard(v),
                    onAddFiles: _pickFiles,
                    onAddFolder: _pickFolder,
                    onPasteShare: _pasteClipboardToShare,
                    onClearShared: () => ref.notifier(serverProvider).clearWebWorkspaceSharedFiles(),
                    onRemoveShared: (id) => ref.notifier(serverProvider).removeWebWorkspaceSharedFile(id),
                    onOpenReceiveFolder: () => openFolder(folderPath: ws.destinationDirectory),
                    onAcceptUpload: (id) => ref.notifier(serverProvider).acceptWebWorkspaceUpload(id),
                    onDeclineUpload: (id) => ref.notifier(serverProvider).declineWebWorkspaceUpload(id),
                    onPushCurrentClipboard: _pushHostClipboardNow,
                    onSendClipboardText: (txt) {
                      ref.notifier(serverProvider).pushWebWorkspaceClipboard(txt);
                      _clipController.clear();
                    },
                    onClearClipboard: () => ref.notifier(serverProvider).clearWebWorkspaceClipboard(),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class WebWorkspaceBody extends StatelessWidget {
  final WebWorkspaceState state;
  final List<String> localIps;
  final int selectedIpIndex;
  final int effectivePort;
  final bool effectiveHttps;
  final bool serverHttpsWarning;
  final VoidCallback? onExpired;
  final TextEditingController? clipboardController;
  final ValueChanged<int> onSelectIp;
  final VoidCallback onRotateShortCode;
  final VoidCallback onResetLink;
  final VoidCallback onStopWorkspace;
  final Future<void> Function(bool enabled) onTogglePin;
  final ValueChanged<bool> onToggleAutoAcceptUploads;
  final ValueChanged<bool> onToggleAutoCopyClipboard;
  final VoidCallback onAddFiles;
  final VoidCallback onAddFolder;
  final VoidCallback onPasteShare;
  final VoidCallback onClearShared;
  final ValueChanged<String> onRemoveShared;
  final VoidCallback onOpenReceiveFolder;
  final ValueChanged<String> onAcceptUpload;
  final ValueChanged<String> onDeclineUpload;
  final VoidCallback onPushCurrentClipboard;
  final ValueChanged<String> onSendClipboardText;
  final VoidCallback onClearClipboard;

  const WebWorkspaceBody({
    super.key,
    required this.state,
    required this.localIps,
    required this.selectedIpIndex,
    required this.effectivePort,
    required this.effectiveHttps,
    this.serverHttpsWarning = false,
    this.onExpired,
    this.clipboardController,
    required this.onSelectIp,
    required this.onRotateShortCode,
    required this.onResetLink,
    required this.onStopWorkspace,
    required this.onTogglePin,
    required this.onToggleAutoAcceptUploads,
    required this.onToggleAutoCopyClipboard,
    required this.onAddFiles,
    required this.onAddFolder,
    required this.onPasteShare,
    required this.onClearShared,
    required this.onRemoveShared,
    required this.onOpenReceiveFolder,
    required this.onAcceptUpload,
    required this.onDeclineUpload,
    required this.onPushCurrentClipboard,
    required this.onSendClipboardText,
    required this.onClearClipboard,
  });

  String _buildUrl(String ip) {
    return Uri(
      scheme: effectiveHttps ? 'https' : 'http',
      host: stripIpv6ZoneId(ip),
      port: effectivePort,
      path: webWorkspacePageRoute,
      queryParameters: {'token': state.shareToken},
    ).toString();
  }

  @override
  Widget build(BuildContext context) {
    final safeIdx = localIps.isEmpty ? 0 : selectedIpIndex.clamp(0, localIps.length - 1);
    final selectedIp = localIps.isEmpty ? null : localIps[safeIdx];
    final primaryUrl = selectedIp != null ? _buildUrl(selectedIp) : null;
    final hostPort = selectedIp == null ? null : formatHostPort(selectedIp, effectivePort);
    final shortAddress = hostPort == null
        ? null
        : (effectiveHttps ? 'https://$hostPort' : hostPort);

    final leftColumn = _ConnectionPanel(
      state: state,
      localIps: localIps,
      selectedIpIndex: safeIdx,
      primaryUrl: primaryUrl,
      shortAddress: shortAddress,
      serverHttpsWarning: serverHttpsWarning,
      onExpired: onExpired,
      onSelectIp: onSelectIp,
      onRotateShortCode: onRotateShortCode,
      onResetLink: onResetLink,
      onStopWorkspace: onStopWorkspace,
      onTogglePin: onTogglePin,
    );

    final rightTabs = _WorkspaceTabsPanel(
      state: state,
      clipboardController: clipboardController,
      onToggleAutoAcceptUploads: onToggleAutoAcceptUploads,
      onToggleAutoCopyClipboard: onToggleAutoCopyClipboard,
      onAddFiles: onAddFiles,
      onAddFolder: onAddFolder,
      onPasteShare: onPasteShare,
      onClearShared: onClearShared,
      onRemoveShared: onRemoveShared,
      onOpenReceiveFolder: onOpenReceiveFolder,
      onAcceptUpload: onAcceptUpload,
      onDeclineUpload: onDeclineUpload,
      onPushCurrentClipboard: onPushCurrentClipboard,
      onSendClipboardText: onSendClipboardText,
      onClearClipboard: onClearClipboard,
    );

    final bottomPad = 20 + getNavBarPadding(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= kWebWorkspaceWideBreakpoint) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 16, 24, bottomPad),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 380,
                      child: SingleChildScrollView(child: leftColumn),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: rightTabs),
                  ],
                ),
              ),
            ),
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(15, 16, 15, bottomPad),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: ResponsiveListView.defaultMaxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  leftColumn,
                  const SizedBox(height: 16),
                  SizedBox(height: 520, child: rightTabs),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ConnectionPanel extends StatelessWidget {
  final WebWorkspaceState state;
  final List<String> localIps;
  final int selectedIpIndex;
  final String? primaryUrl;
  final String? shortAddress;
  final bool serverHttpsWarning;
  final VoidCallback? onExpired;
  final ValueChanged<int> onSelectIp;
  final VoidCallback onRotateShortCode;
  final VoidCallback onResetLink;
  final VoidCallback onStopWorkspace;
  final Future<void> Function(bool enabled) onTogglePin;

  const _ConnectionPanel({
    required this.state,
    required this.localIps,
    required this.selectedIpIndex,
    required this.primaryUrl,
    required this.shortAddress,
    required this.serverHttpsWarning,
    this.onExpired,
    required this.onSelectIp,
    required this.onRotateShortCode,
    required this.onResetLink,
    required this.onStopWorkspace,
    required this.onTogglePin,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(
                  avatar: const Icon(Icons.devices, size: 16),
                  label: Text(t.webWorkspacePage.connectedCount(n: state.connectedClients.length)),
                  visualDensity: VisualDensity.compact,
                ),
                Chip(
                  label: Text(
                    t.webWorkspacePage.trafficStats(
                      up: state.totalBytesUp.asReadableFileSize,
                      down: state.totalBytesDown.asReadableFileSize,
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                if (state.expiresAt != null)
                  _WorkspaceExpiryChip(
                    expiresAt: state.expiresAt!,
                    onExpired: onExpired,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              t.webWorkspacePage.hint,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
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
                child: InkWell(
                  onTap: () async {
                    await showDialog(
                      context: context,
                      builder: (_) => QrDialog(
                        data: primaryUrl!,
                        label: primaryUrl!,
                        pin: state.pin,
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: _CachedQrView(
                      data: primaryUrl!,
                      size: 156,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (localIps.length > 1) ...[
              LocalIpSelector(
                dropdownKey: const ValueKey('workspace-ip-selector'),
                localIps: localIps,
                selectedIpIndex: selectedIpIndex,
                onSelectIp: onSelectIp,
              ),
              const SizedBox(height: 10),
            ],
            if (shortAddress != null && state.shortCode.isNotEmpty) ...[
              ShortCodeEntryCard(
                cardKey: const ValueKey('workspace-short-code-card'),
                shortAddress: shortAddress!,
                shortCode: state.shortCode,
                guardState: state.shortCodeGuard,
                isSingleUse: false,
                compact: true,
                onRotateShortCode: onRotateShortCode,
              ),
              const SizedBox(height: 10),
            ],
            if (primaryUrl != null)
              Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SelectableText(primaryUrl!, style: Theme.of(context).textTheme.bodySmall, maxLines: 1),
                      ),
                    ),
                    IconButton(
                      tooltip: t.general.copy,
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: primaryUrl!));
                        if (context.mounted) {
                          context.showSnackBar(t.general.copiedToClipboard);
                        }
                      },
                    ),
                    IconButton(
                      tooltip: t.dialogs.zoom.title,
                      icon: const Icon(Icons.tv, size: 18),
                      onPressed: () async {
                        await showDialog(
                          context: context,
                          builder: (_) => ZoomDialog(label: primaryUrl!, pin: state.pin),
                        );
                      },
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(t.webWorkspacePage.pinProtect),
              subtitle: state.pin != null ? Text(t.webSharePage.pinHint(pin: state.pin!)) : null,
              value: state.pin != null,
              onChanged: onTogglePin,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onResetLink,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(t.webWorkspacePage.resetLink),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('workspace-stop-btn'),
                  onPressed: onStopWorkspace,
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(t.webWorkspacePage.stopWorkspace),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceTabsPanel extends StatelessWidget {
  final WebWorkspaceState state;
  final TextEditingController? clipboardController;
  final ValueChanged<bool> onToggleAutoAcceptUploads;
  final ValueChanged<bool> onToggleAutoCopyClipboard;
  final VoidCallback onAddFiles;
  final VoidCallback onAddFolder;
  final VoidCallback onPasteShare;
  final VoidCallback onClearShared;
  final ValueChanged<String> onRemoveShared;
  final VoidCallback onOpenReceiveFolder;
  final ValueChanged<String> onAcceptUpload;
  final ValueChanged<String> onDeclineUpload;
  final VoidCallback onPushCurrentClipboard;
  final ValueChanged<String> onSendClipboardText;
  final VoidCallback onClearClipboard;

  const _WorkspaceTabsPanel({
    required this.state,
    this.clipboardController,
    required this.onToggleAutoAcceptUploads,
    required this.onToggleAutoCopyClipboard,
    required this.onAddFiles,
    required this.onAddFolder,
    required this.onPasteShare,
    required this.onClearShared,
    required this.onRemoveShared,
    required this.onOpenReceiveFolder,
    required this.onAcceptUpload,
    required this.onDeclineUpload,
    required this.onPushCurrentClipboard,
    required this.onSendClipboardText,
    required this.onClearClipboard,
  });

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            TabBar(
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              tabs: [
                _WorkspaceTab(label: '${t.webWorkspacePage.tabShare} (${state.sharedFiles.length})'),
                _WorkspaceTab(label: '${t.webWorkspacePage.tabReceived} (${state.receivedFiles.length})'),
                _WorkspaceTab(label: '${t.webWorkspacePage.tabClipboard} (${state.clipboardEntries.length})'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _SharedTab(
                    state: state,
                    onAddFiles: onAddFiles,
                    onAddFolder: onAddFolder,
                    onPasteShare: onPasteShare,
                    onClearShared: onClearShared,
                    onRemoveShared: onRemoveShared,
                  ),
                  _ReceivedTab(
                    state: state,
                    onToggleAutoAcceptUploads: onToggleAutoAcceptUploads,
                    onOpenReceiveFolder: onOpenReceiveFolder,
                    onAcceptUpload: onAcceptUpload,
                    onDeclineUpload: onDeclineUpload,
                  ),
                  _ClipboardTab(
                    state: state,
                    controller: clipboardController,
                    onToggleAutoCopyClipboard: onToggleAutoCopyClipboard,
                    onPushCurrentClipboard: onPushCurrentClipboard,
                    onSendClipboardText: onSendClipboardText,
                    onClearClipboard: onClearClipboard,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkspaceTab extends StatelessWidget {
  final String label;

  const _WorkspaceTab({required this.label});

  @override
  Widget build(BuildContext context) {
    return Tab(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1),
      ),
    );
  }
}

class _SharedTab extends StatelessWidget {
  final WebWorkspaceState state;
  final VoidCallback onAddFiles;
  final VoidCallback onAddFolder;
  final VoidCallback onPasteShare;
  final VoidCallback onClearShared;
  final ValueChanged<String> onRemoveShared;

  const _SharedTab({
    required this.state,
    required this.onAddFiles,
    required this.onAddFolder,
    required this.onPasteShare,
    required this.onClearShared,
    required this.onRemoveShared,
  });

  @override
  Widget build(BuildContext context) {
    final items = state.sharedFiles.values.toList();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: onAddFiles,
                icon: const Icon(Icons.add, size: 18),
                label: Text(t.webWorkspacePage.addFiles),
              ),
              OutlinedButton.icon(
                onPressed: onAddFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: Text(t.webWorkspacePage.addFolder),
              ),
              OutlinedButton.icon(
                onPressed: onPasteShare,
                icon: const Icon(Icons.paste, size: 18),
                label: Text(t.webWorkspacePage.pasteClipboard),
              ),
              if (items.isNotEmpty)
                TextButton(
                  onPressed: onClearShared,
                  child: Text(t.webWorkspacePage.clearList),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            t.webWorkspacePage.dropHint,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: items.isEmpty
                ? Center(child: Text(t.webWorkspacePage.noSharedFiles))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, idx) {
                      final item = items[idx];
                      return ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                        ),
                        title: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          '${item.size.asReadableFileSize} · ${t.webSharePage.downloadedCount(n: item.downloadCount)}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => onRemoveShared(item.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReceivedTab extends StatelessWidget {
  final WebWorkspaceState state;
  final ValueChanged<bool> onToggleAutoAcceptUploads;
  final VoidCallback onOpenReceiveFolder;
  final ValueChanged<String> onAcceptUpload;
  final ValueChanged<String> onDeclineUpload;

  const _ReceivedTab({
    required this.state,
    required this.onToggleAutoAcceptUploads,
    required this.onOpenReceiveFolder,
    required this.onAcceptUpload,
    required this.onDeclineUpload,
  });

  @override
  Widget build(BuildContext context) {
    final items = state.receivedFiles.values.toList().reversed.toList();
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: onOpenReceiveFolder,
                icon: const Icon(Icons.folder_open, size: 18),
                label: Text(t.webWorkspacePage.openReceiveFolder),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: state.autoAcceptUploads,
                    onChanged: (v) => onToggleAutoAcceptUploads(v == true),
                  ),
                  Flexible(
                    child: Text(
                      t.webWorkspacePage.autoAcceptUploads,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: items.isEmpty
                ? Center(child: Text(t.webWorkspacePage.noReceivedFiles))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final item = items[idx];
                      return Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(item.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ),
                                  Text(item.size.asReadableFileSize, style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.senderLabel} (${item.senderIp})',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey),
                              ),
                              if (item.status == FileStatus.sending) ...[
                                const SizedBox(height: 6),
                                Builder(
                                  builder: (context) {
                                    final hasRefenaScope = context.findAncestorWidgetOfExactType<RefenaScope>() != null;
                                    if (!hasRefenaScope) {
                                      return LinearProgressIndicator(value: item.progress);
                                    }
                                    return Consumer(
                                      builder: (context, ref) {
                                        final liveProgress = ref.watch(progressProvider).getProgress(
                                              sessionId: 'web_workspace',
                                              fileId: item.id,
                                            );
                                        final effectiveProgress = liveProgress > 0 ? liveProgress : item.progress;
                                        final displayedBytes = (item.size > 0 && effectiveProgress > 0)
                                            ? (effectiveProgress * item.size).round()
                                            : item.savedBytes;
                                        return Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            LinearProgressIndicator(value: effectiveProgress),
                                            const SizedBox(height: 4),
                                            Text(
                                              '${displayedBytes.asReadableFileSize} / ${item.size.asReadableFileSize}',
                                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                  ),
                                            ),
                                          ],
                                        );
                                      },
                                    );
                                  },
                                ),
                              ],
                              if (item.sha256 != null && item.sha256!.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                ActionChip(
                                  avatar: const Icon(Icons.verified_outlined, size: 14),
                                  label: Text(
                                    'SHA-256: ${item.sha256!.length > 8 ? '${item.sha256!.substring(0, 8)}…' : item.sha256!}',
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () async {
                                    await Clipboard.setData(ClipboardData(text: item.sha256!));
                                    if (context.mounted) {
                                      context.showSnackBar(t.receiveHistoryPage.sha256Copied);
                                    }
                                  },
                                ),
                              ],
                              if (item.approvalHandler != null) ...[
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton(
                                      onPressed: () => onDeclineUpload(item.id),
                                      child: Text(t.general.decline),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton(
                                      onPressed: () => onAcceptUpload(item.id),
                                      child: Text(t.general.accept),
                                    ),
                                  ],
                                ),
                              ] else if (item.status == FileStatus.finished && item.path != null) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    TextButton(
                                      onPressed: () => openFile(context, item.fileType, item.path!),
                                      child: Text(t.general.open),
                                    ),
                                    TextButton(
                                      onPressed: () => openFolder(
                                        folderPath: File(item.path!).parent.path,
                                        fileName: p.basename(item.path!),
                                      ),
                                      child: Text(t.receiveHistoryPage.entryActions.showInFolder),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ClipboardTab extends StatefulWidget {
  final WebWorkspaceState state;
  final TextEditingController? controller;
  final ValueChanged<bool> onToggleAutoCopyClipboard;
  final VoidCallback onPushCurrentClipboard;
  final ValueChanged<String> onSendClipboardText;
  final VoidCallback onClearClipboard;

  const _ClipboardTab({
    required this.state,
    this.controller,
    required this.onToggleAutoCopyClipboard,
    required this.onPushCurrentClipboard,
    required this.onSendClipboardText,
    required this.onClearClipboard,
  });

  @override
  State<_ClipboardTab> createState() => _ClipboardTabState();
}

class _ClipboardTabState extends State<_ClipboardTab> {
  late final TextEditingController _localController = widget.controller ?? TextEditingController();

  @override
  void dispose() {
    if (widget.controller == null) {
      _localController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.state.clipboardEntries;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: widget.onPushCurrentClipboard,
                icon: const Icon(Icons.content_paste_go, size: 18),
                label: Text(t.webWorkspacePage.pushCurrentClipboard),
              ),
              if (entries.isNotEmpty)
                TextButton(
                  onPressed: widget.onClearClipboard,
                  child: Text(t.webWorkspacePage.clearList),
                ),
            ],
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: widget.state.autoCopyClipboard,
            onChanged: (v) => widget.onToggleAutoCopyClipboard(v == true),
            title: Text(t.webWorkspacePage.autoCopyClipboard),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _localController,
                  onSubmitted: (text) {
                    if (text.trim().isNotEmpty) {
                      widget.onSendClipboardText(text);
                    }
                  },
                  decoration: InputDecoration(
                    hintText: t.webWorkspacePage.clipboardPlaceholder,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  final text = _localController.text;
                  if (text.trim().isNotEmpty) {
                    widget.onSendClipboardText(text);
                  }
                },
                child: Text(t.webWorkspacePage.sendClipboard),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: entries.isEmpty
                ? Center(child: Text(t.webWorkspacePage.noClipboardEntries))
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final e = entries[idx];
                      return Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${e.fromHost ? t.webWorkspacePage.fromHost : t.webWorkspacePage.fromPhone} · ${e.senderLabel}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.grey),
                                    ),
                                  ),
                                  if (e.isLink && WebWorkspaceClipboardEntry.isSafeHttpUrl(e.text))
                                    TextButton(
                                      onPressed: () => launchUrl(
                                        Uri.parse(e.text.trim()),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                      child: Text(t.webWorkspacePage.openLink),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.copy, size: 16),
                                    onPressed: () async {
                                      await Clipboard.setData(ClipboardData(text: e.text));
                                      if (context.mounted) {
                                        context.showSnackBar(t.general.copiedToClipboard);
                                      }
                                    },
                                  ),
                                ],
                              ),
                              SelectableText(e.text),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceExpiryChip extends StatefulWidget {
  final DateTime expiresAt;
  final VoidCallback? onExpired;

  const _WorkspaceExpiryChip({
    required this.expiresAt,
    this.onExpired,
  });

  @override
  State<_WorkspaceExpiryChip> createState() => _WorkspaceExpiryChipState();
}

class _WorkspaceExpiryChipState extends State<_WorkspaceExpiryChip> {
  Timer? _timer;
  bool _notifiedExpired = false;

  @override
  void initState() {
    super.initState();
    _configureTimer();
  }

  @override
  void didUpdateWidget(covariant _WorkspaceExpiryChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _notifiedExpired = false;
      _configureTimer();
    }
  }

  void _configureTimer() {
    _timer?.cancel();
    _timer = null;
    if (!DateTime.now().isBefore(widget.expiresAt)) {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) {
        return;
      }
      if (!DateTime.now().isBefore(widget.expiresAt) && !_notifiedExpired) {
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
    final remaining = widget.expiresAt.difference(DateTime.now());
    final isExpired = remaining.isNegative || remaining == Duration.zero;
    final colorScheme = Theme.of(context).colorScheme;
    final label = isExpired
        ? t.webReceivePage.statusExpired
        : t.webReceivePage.expiresIn(time: _formatRemaining(remaining));
    return Chip(
      avatar: Icon(
        Icons.schedule,
        size: 16,
        color: isExpired ? colorScheme.error : colorScheme.onSurfaceVariant,
      ),
      label: Text(
        label,
        style: isExpired ? TextStyle(color: colorScheme.error) : null,
      ),
      visualDensity: VisualDensity.compact,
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
            shape: PrettyQrSmoothSymbol(roundFactor: 0, color: Colors.black),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _qrWidget;
}
