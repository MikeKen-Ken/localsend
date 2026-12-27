import 'dart:io';

import 'package:common/model/device.dart';
import 'package:common/model/file_type.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/receive_history_entry.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/receive_page.dart';
import 'package:localsend_app/provider/receive_history_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/device_resolver.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/util/native/directories.dart';
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/nav_bar_padding.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/dialogs/file_info_dialog.dart';
import 'package:localsend_app/widget/dialogs/history_clear_dialog.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:path/path.dart' as path;
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum _EntryOption {
  open,
  showInFolder,
  info,
  delete;

  String get label {
    return switch (this) {
      _EntryOption.open => t.receiveHistoryPage.entryActions.open,
      _EntryOption.showInFolder => t.receiveHistoryPage.entryActions.showInFolder,
      _EntryOption.info => t.receiveHistoryPage.entryActions.info,
      _EntryOption.delete => t.receiveHistoryPage.entryActions.deleteFromHistory,
    };
  }
}

enum _HistoryFilter {
  all,
  received,
  sent,
  images,
  videos,
  text,
  files;

  String get label {
    return switch (this) {
      _HistoryFilter.all => t.receiveHistoryPage.filterAll,
      _HistoryFilter.received => t.receiveHistoryPage.filterReceived,
      _HistoryFilter.sent => t.receiveHistoryPage.filterSent,
      _HistoryFilter.images => t.receiveHistoryPage.filterImages,
      _HistoryFilter.videos => t.receiveHistoryPage.filterVideos,
      _HistoryFilter.text => t.receiveHistoryPage.filterText,
      _HistoryFilter.files => t.receiveHistoryPage.filterFiles,
    };
  }
}

sealed class _HistoryListItem {
  const _HistoryListItem();
}

class _DateHeaderItem extends _HistoryListItem {
  final String label;
  const _DateHeaderItem(this.label);
}

class _EntryItem extends _HistoryListItem {
  final ReceiveHistoryEntry entry;
  const _EntryItem(this.entry);
}

const _optionsAll = _EntryOption.values;
final _optionsWithoutOpen = [_EntryOption.info, _EntryOption.delete];

class ReceiveHistoryPage extends StatefulWidget {
  const ReceiveHistoryPage({super.key});

  @override
  State<ReceiveHistoryPage> createState() => _ReceiveHistoryPageState();
}

class _ReceiveHistoryPageState extends State<ReceiveHistoryPage> with Refena {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openFile(
    BuildContext context,
    ReceiveHistoryEntry entry,
    Dispatcher<ReceiveHistoryService, List<ReceiveHistoryEntry>> dispatcher,
  ) async {
    if (entry.path != null) {
      await openFile(
        context,
        entry.fileType,
        entry.path!,
        onDeleteTap: () => dispatcher.dispatchAsync(RemoveHistoryEntryAction(entry.id)),
      );
    }
  }

  Future<void> _resendEntry(BuildContext context, ReceiveHistoryEntry entry) async {
    if (entry.isMessage) {
      ref.redux(selectedSendingFilesProvider).dispatch(AddMessageAction(message: entry.fileName));
    } else if (entry.path != null) {
      final filePath = entry.path!;
      final isContentUri = filePath.startsWith('content://');
      if (!isContentUri && !File(filePath).existsSync()) {
        if (context.mounted) {
          context.showSnackBar(t.dialogs.cannotOpenFile.content(file: entry.fileName));
        }
        return;
      }
      if (isContentUri) {
        await ref.redux(selectedSendingFilesProvider).dispatchAsync(
              AddFilesAction<ReceiveHistoryEntry>(
                files: [entry],
                converter: (e) async => CrossFile(
                  name: e.fileName,
                  fileType: e.fileType,
                  size: e.fileSize,
                  thumbnail: null,
                  asset: null,
                  path: e.path,
                  bytes: null,
                  lastModified: null,
                  lastAccessed: null,
                ),
              ),
            );
      } else {
        await ref.redux(selectedSendingFilesProvider).dispatchAsync(
              AddFilesAction<File>(
                files: [File(filePath)],
                converter: CrossFileConverters.convertFile,
              ),
            );
      }
    } else {
      if (context.mounted) {
        context.showSnackBar(t.dialogs.cannotOpenFile.content(file: entry.fileName));
      }
      return;
    }

    if (!context.mounted) {
      return;
    }
    context.showSnackBar(t.receiveHistoryPage.addedToSendQueue);
    if (ref.read(homePageControllerProvider).controller.hasClients) {
      ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(HomeTab.send));
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    }
  }

  bool _matchesFilter(ReceiveHistoryEntry entry) {
    final filterMatch = switch (_filter) {
      _HistoryFilter.all => true,
      _HistoryFilter.received => !entry.isOutgoing,
      _HistoryFilter.sent => entry.isOutgoing,
      _HistoryFilter.images => entry.fileType == FileType.image,
      _HistoryFilter.videos => entry.fileType == FileType.video,
      _HistoryFilter.text => entry.isMessage || entry.fileType == FileType.text,
      _HistoryFilter.files => !entry.isMessage &&
          entry.fileType != FileType.image &&
          entry.fileType != FileType.video &&
          entry.fileType != FileType.text,
    };
    if (!filterMatch) {
      return false;
    }
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) {
      return true;
    }
    return entry.fileName.toLowerCase().contains(q) || entry.senderAlias.toLowerCase().contains(q);
  }

  List<_HistoryListItem> _buildGroupedItems(List<ReceiveHistoryEntry> entries) {
    final filtered = entries.where(_matchesFilter).toList();
    if (filtered.isEmpty) {
      return const [];
    }
    final nowLocal = DateTime.now();
    final todayDate = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final yesterdayDate = todayDate.subtract(const Duration(days: 1));
    final languageTag = LocaleSettings.currentLocale.languageTag;

    final items = <_HistoryListItem>[];
    String? currentGroupLabel;
    for (final entry in filtered) {
      final local = entry.timestamp.toLocal();
      final entryDate = DateTime(local.year, local.month, local.day);
      final String groupLabel;
      if (entryDate == todayDate) {
        groupLabel = t.receiveHistoryPage.today;
      } else if (entryDate == yesterdayDate) {
        groupLabel = t.receiveHistoryPage.yesterday;
      } else {
        groupLabel = DateFormat.yMMMd(languageTag).format(entryDate);
      }
      if (groupLabel != currentGroupLabel) {
        currentGroupLabel = groupLabel;
        items.add(_DateHeaderItem(groupLabel));
      }
      items.add(_EntryItem(entry));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final entries = context.watch(receiveHistoryProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final items = _buildGroupedItems(entries);

    return Scaffold(
      appBar: basicLocalSendAppbar(t.receiveHistoryPage.title),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: ResponsiveListView.defaultMaxWidth),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 16, 15, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: checkPlatform([TargetPlatform.iOS])
                                  ? null
                                  : () async {
                                      // ignore: use_build_context_synchronously
                                      final destination =
                                          context.read(settingsProvider).destination ?? await getDefaultDestinationDirectory();
                                      await openFolder(folderPath: destination);
                                    },
                              icon: const Icon(Icons.folder_outlined),
                              label: Text(t.receiveHistoryPage.openFolder),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton.icon(
                              onPressed: entries.isEmpty
                                  ? null
                                  : () async {
                                      final result = await showDialog(
                                        context: context,
                                        builder: (_) => const HistoryClearDialog(),
                                      );

                                      if (context.mounted && result == true) {
                                        await context.redux(receiveHistoryProvider).dispatchAsync(RemoveAllHistoryEntriesAction());
                                      }
                                    },
                              icon: const Icon(Icons.delete_outline),
                              label: Text(t.receiveHistoryPage.deleteHistory),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('history-search-field'),
                        controller: _searchController,
                        onChanged: (value) => setState(() => _searchQuery = value),
                        decoration: InputDecoration(
                          hintText: t.receiveHistoryPage.searchHint,
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                  icon: const Icon(Icons.clear),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _HistoryFilter.values.map((f) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                key: ValueKey('history-filter-${f.name}'),
                                label: Text(f.label),
                                selected: _filter == f,
                                onSelected: (_) => setState(() => _filter = f),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                      child: Text(
                        t.receiveHistoryPage.empty,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: colorScheme.onSurfaceVariant),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    if (item is _DateHeaderItem) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(15, 14, 15, 4),
                        child: Text(
                          item.label,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      );
                    }

                    final entry = (item as _EntryItem).entry;
                    return _HistoryEntryTile(
                      entry: entry,
                      onTap: entry.path != null || entry.isMessage
                          ? () async {
                              if (entry.isMessage) {
                                final vm = ViewProvider((ref) {
                                  return ReceivePageVm(
                                    status: SessionStatus.waiting,
                                    sender: Device(
                                      signalingId: null,
                                      ip: '0.0.0.0',
                                      version: '1.0.0',
                                      port: 8080,
                                      https: false,
                                      fingerprint: entry.senderFingerprint ?? 'fingerprint',
                                      alias: entry.senderAlias,
                                      deviceModel: 'deviceModel',
                                      avatarUrl: entry.senderAvatarUrl,
                                      deviceType: entry.senderDeviceType ?? DeviceType.web,
                                      download: true,
                                      discoveryMethods: const {},
                                    ),
                                    showSenderInfo: false,
                                    files: [],
                                    message: entry.fileName,
                                    onAccept: () {},
                                    onDecline: () {},
                                    onClose: () {},
                                  );
                                });

                                // ignore: unawaited_futures
                                context.push(() => ReceivePage(vm));
                                return;
                              }

                              await _openFile(context, entry, context.redux(receiveHistoryProvider));
                            }
                          : null,
                      onOpenFile: () => _openFile(context, entry, context.redux(receiveHistoryProvider)),
                      onResend: () => _resendEntry(context, entry),
                      onDelete: () => context.redux(receiveHistoryProvider).dispatchAsync(RemoveHistoryEntryAction(entry.id)),
                    );
                  },
                ),
              SliverToBoxAdapter(
                child: SizedBox(height: 20 + getNavBarPadding(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryEntryTile extends StatelessWidget {
  final ReceiveHistoryEntry entry;
  final VoidCallback? onTap;
  final Future<void> Function() onOpenFile;
  final Future<void> Function() onResend;
  final Future<void> Function() onDelete;

  const _HistoryEntryTile({
    required this.entry,
    required this.onTap,
    required this.onOpenFile,
    required this.onResend,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final canResend = entry.isMessage || entry.path != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Consumer(
            builder: (context, ref) {
              final peerDevice = DeviceResolver.deviceForHistoryEntry(ref, entry);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          top: 0,
                          child: SmartFileThumbnail(
                            bytes: null,
                            asset: null,
                            path: entry.isMessage ? null : entry.path,
                            fileType: entry.fileType,
                            fileName: entry.fileName,
                            size: 52,
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: colorScheme.surface,
                              shape: BoxShape.circle,
                            ),
                            child: DeviceAvatar(
                              key: ValueKey('history-avatar-${peerDevice.fingerprint}'),
                              device: peerDevice,
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.fileName,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${entry.timestampString} · ${entry.fileSize.asReadableFileSize} · ${entry.isOutgoing ? t.receiveHistoryPage.sentTo(alias: entry.senderAlias) : entry.senderAlias}',
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          style: PulseTypography.tabular(
                            Theme.of(context).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant) ??
                                TextStyle(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                        if (entry.sha256 != null && entry.sha256!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () async {
                                await Clipboard.setData(ClipboardData(text: entry.sha256!));
                                if (context.mounted) {
                                  context.showSnackBar(t.receiveHistoryPage.sha256Copied);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'SHA-256: ${entry.sha256!.length > 8 ? '${entry.sha256!.substring(0, 8)}…' : entry.sha256!}',
                                  style: PulseTypography.mono(Theme.of(context).textTheme.labelSmall ?? const TextStyle()),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (entry.isMessage)
                    IconButton(
                      key: ValueKey('history-copy-${entry.id}'),
                      tooltip: t.general.copy,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.content_copy_rounded, size: 18),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: entry.fileName));
                        if (context.mounted) {
                          context.showSnackBar(t.general.copiedToClipboard);
                        }
                      },
                    ),
                  if (canResend)
                    IconButton(
                      key: ValueKey('history-resend-${entry.id}'),
                      tooltip: t.receiveHistoryPage.resend,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.forward_to_inbox_rounded, size: 19),
                      onPressed: onResend,
                    ),
                  PopupMenuButton<_EntryOption>(
                    onSelected: (_EntryOption item) async {
                      switch (item) {
                        case _EntryOption.open:
                          await onOpenFile();
                          break;
                        case _EntryOption.showInFolder:
                          if (entry.path != null) {
                            await openFolder(
                              folderPath: File(entry.path!).parent.path,
                              fileName: path.basename(entry.path!),
                            );
                          }
                          break;
                        case _EntryOption.info:
                          await showDialog(
                            context: context,
                            builder: (_) => FileInfoDialog(entry: entry),
                          );
                          break;
                        case _EntryOption.delete:
                          await onDelete();
                          break;
                      }
                    },
                    itemBuilder: (BuildContext context) {
                      return (entry.path != null ? _optionsAll : _optionsWithoutOpen).map((e) {
                        return PopupMenuItem<_EntryOption>(
                          value: e,
                          child: Text(e.label),
                        );
                      }).toList();
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
