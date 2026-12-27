import 'dart:async';

import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/pages/receive_options_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/selection/selected_receiving_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/favorites.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/taskbar_helper.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/device_bage.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:url_launcher/url_launcher.dart';

class ReceivePageVm {
  final SessionStatus? status;
  final Device sender;

  /// Show hashtag and device model.
  final bool showSenderInfo;
  final List<FileDto> files;
  final String? message;
  final bool isLink;
  final void Function() onAccept;
  final void Function() onDecline;
  final void Function() onClose;

  ReceivePageVm({
    required this.status,
    required this.sender,
    required this.showSenderInfo,
    required this.files,
    required this.message,
    required this.onAccept,
    required this.onDecline,
    required this.onClose,
  }) : isLink = message != null && !message.trim().contains(RegExp(r'\s')) && (Uri.tryParse(message.trim())?.isAbsolute ?? false);
}

class ReceivePage extends StatefulWidget {
  final ViewProvider<ReceivePageVm> vm;

  const ReceivePage(this.vm);

  @override
  State<ReceivePage> createState() => _ReceivePageState();
}

class _ReceivePageState extends State<ReceivePage> with Refena {
  bool _showFullIp = false;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch(
      widget.vm,
      listener: (prev, next) {
        if (prev.status != next.status) {
          // ignore: discarded_futures
          TaskbarHelper.visualizeStatus(next.status);
        }
      },
    );

    if (vm.status == null && vm.message == null) {
      return const Scaffold(
        body: SizedBox(),
      );
    }

    final senderFavoriteEntry = ref.watch(favoritesProvider.select((state) => state.findDevice(vm.sender)));
    final sessionDest = ref.watch(serverProvider.select((s) => s?.session?.destinationDirectory));
    final settingsDest = ref.watch(settingsProvider.select((s) => s.destination));

    return ViewModelBuilder(
      provider: (ref) => widget.vm,
      onFirstFrame: (context, vm) {
        ref.notifier(selectedReceivingFilesProvider).setFiles(vm.files);
      },
      dispose: (ref) {
        ref.dispose(widget.vm);
        unawaited(TaskbarHelper.clearProgressBar());
      },
      builder: (context, vm) {
        return PopScope(
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) {
              vm.onDecline();
            }
          },
          canPop: true,
          child: Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: ResponsiveListView.defaultMaxWidth),
                  child: Builder(
                    builder: (context) {
                      final height = MediaQuery.of(context).size.height;
                      final smallUi = vm.message != null && height < 600;
                      final colorScheme = Theme.of(context).colorScheme;
                      final totalBytes = vm.files.fold<int>(0, (sum, f) => sum + f.size);
                      final savePath = checkPlatformWithFileSystem()
                          ? (sessionDest ?? settingsDest ?? t.settingsTab.receive.downloads)
                          : t.receiveOptionsPage.appDirectory;
                      return Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20, vertical: smallUi ? 20 : 30),
                        child: Column(
                          children: [
                            Expanded(
                              child: Center(
                                child: SingleChildScrollView(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (vm.showSenderInfo && !smallUi)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 10),
                                          child: DeviceAvatar(device: vm.sender, size: 64),
                                        ),
                                      Builder(
                                        builder: (context) {
                                          final alias = senderFavoriteEntry?.alias ?? vm.sender.alias;
                                          if (alias.isEmpty) {
                                            return Text('', style: TextStyle(fontSize: smallUi ? 32 : 48));
                                          }
                                          return FittedBox(
                                            child: Text(
                                              alias,
                                              style: TextStyle(fontSize: smallUi ? 32 : 48),
                                              textAlign: TextAlign.center,
                                            ),
                                          );
                                        },
                                      ),
                                      if (vm.showSenderInfo) ...[
                                        const SizedBox(height: 10),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            InkWell(
                                              onTap: () {
                                                setState(() {
                                                  _showFullIp = !_showFullIp;
                                                });
                                              },
                                              child: DeviceBadge(
                                                backgroundColor: colorScheme.secondaryContainer,
                                                foregroundColor: colorScheme.onSecondaryContainer,
                                                label: switch (vm.sender.ip) {
                                                  String ip => _showFullIp ? ip : '#${ip.visualId}',
                                                  null => 'WebRTC',
                                                },
                                              ),
                                            ),
                                            if (vm.sender.deviceModel != null) ...[
                                              const SizedBox(width: 10),
                                              DeviceBadge(
                                                backgroundColor: colorScheme.secondaryContainer,
                                                foregroundColor: colorScheme.onSecondaryContainer,
                                                label: vm.sender.deviceModel!,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 28),
                                      Text(
                                        vm.message != null
                                            ? (vm.isLink ? t.receivePage.subTitleLink : t.receivePage.subTitleMessage)
                                            : t.receivePage.subTitle(n: vm.files.length),
                                        style: smallUi ? null : Theme.of(context).textTheme.titleLarge,
                                        textAlign: TextAlign.center,
                                      ),
                                      if (vm.message == null && vm.files.isNotEmpty) ...[
                                        const SizedBox(height: 12),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                          decoration: BoxDecoration(
                                            color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                                            borderRadius: BorderRadius.circular(context.pulseTokens.radiusPill),
                                          ),
                                          child: Text(
                                            t.receivePage.totalSize(size: totalBytes.asReadableFileSize),
                                            style: PulseTypography.tabular(
                                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                                    color: colorScheme.onPrimaryContainer,
                                                  ) ??
                                                  TextStyle(color: colorScheme.onPrimaryContainer),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Card(
                                          key: const ValueKey('receive-files-preview-card'),
                                          child: Padding(
                                            padding: const EdgeInsets.all(12),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.stretch,
                                              children: [
                                                for (final file in vm.files.take(3))
                                                  Padding(
                                                    padding: const EdgeInsets.symmetric(vertical: 4),
                                                    child: Row(
                                                      children: [
                                                        SmartFileThumbnail(
                                                          bytes: null,
                                                          asset: null,
                                                          path: null,
                                                          fileType: file.fileType,
                                                          fileName: file.fileName,
                                                          size: 36,
                                                        ),
                                                        const SizedBox(width: 10),
                                                        Expanded(
                                                          child: Text(
                                                            file.fileName,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 8),
                                                        Text(
                                                          file.size.asReadableFileSize,
                                                          style: PulseTypography.tabular(
                                                            Theme.of(context).textTheme.bodySmall?.copyWith(
                                                                  color: colorScheme.onSurfaceVariant,
                                                                ) ??
                                                                TextStyle(color: colorScheme.onSurfaceVariant),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                if (vm.files.length > 3)
                                                  Padding(
                                                    padding: const EdgeInsets.only(top: 6),
                                                    child: Text(
                                                      t.receivePage.moreFiles(n: vm.files.length - 3),
                                                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                                            color: colorScheme.primary,
                                                          ),
                                                      textAlign: TextAlign.center,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          t.receivePage.saveTo(path: savePath),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                                color: colorScheme.onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                      if (vm.message != null)
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(top: 20),
                                              child: SizedBox(
                                                height: 100,
                                                child: Card(
                                                  child: SingleChildScrollView(
                                                    child: Padding(
                                                      padding: const EdgeInsets.all(10),
                                                      child: SelectableText(
                                                        vm.message!,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              children: [
                                                OutlinedButton(
                                                  onPressed: () {
                                                    unawaited(
                                                      Clipboard.setData(ClipboardData(text: vm.message!)),
                                                    );
                                                    if (checkPlatformIsDesktop()) {
                                                      context.showSnackBar(t.general.copiedToClipboard);
                                                    }
                                                    vm.onAccept();
                                                    context.pop();
                                                  },
                                                  child: Text(t.general.copy),
                                                ),
                                                if (vm.isLink)
                                                  Padding(
                                                    padding: const EdgeInsetsDirectional.only(start: 20),
                                                    child: FilledButton(
                                                      onPressed: () {
                                                        // ignore: discarded_futures
                                                        launchUrl(Uri.parse(vm.message!), mode: LaunchMode.externalApplication);
                                                        vm.onAccept();
                                                        context.pop();
                                                      },
                                                      child: Text(t.general.open),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            _Actions(vm),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Actions extends StatelessWidget {
  final ReceivePageVm vm;

  const _Actions(this.vm);

  @override
  Widget build(BuildContext context) {
    final selectedFiles = context.watch(selectedReceivingFilesProvider);
    final colorMode = context.watch(settingsProvider.select((state) => state.colorMode));

    if (vm.message != null) {
      return Center(
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          onPressed: () {
            vm.onAccept();
            context.pop();
          },
          icon: const Icon(Icons.close),
          label: Text(t.general.close),
        ),
      );
    }

    if (vm.status == SessionStatus.canceledBySender) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Text(
              t.receivePage.canceled,
              style: TextStyle(color: Theme.of(context).colorScheme.warning),
              textAlign: TextAlign.center,
            ),
          ),
          Center(
            child: FilledButton.icon(
              onPressed: () {
                vm.onClose();
                context.pop();
              },
              icon: const Icon(Icons.check_circle),
              label: Text(t.general.close),
            ),
          ),
        ],
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurface,
            ),
            onPressed: () async {
              await context.push(() => ReceiveOptionsPage(vm));
            },
            icon: const Icon(Icons.settings),
            label: Text(t.receiveOptionsPage.title),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: colorMode == ColorMode.yaru ? colorScheme.onSurface : colorScheme.error,
                side: BorderSide(
                  color: (colorMode == ColorMode.yaru ? colorScheme.outline : colorScheme.error).withValues(alpha: 0.55),
                ),
              ),
              onPressed: () {
                vm.onDecline();
                context.pop();
              },
              icon: const Icon(Icons.close),
              label: Text(t.general.decline),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              onPressed: selectedFiles.isEmpty ? null : () => vm.onAccept(),
              icon: const Icon(Icons.check_circle),
              label: Text(t.general.accept),
            ),
          ],
        ),
      ],
    );
  }
}
