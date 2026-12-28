import 'dart:async';

import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/model/state/server/receiving_file.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/favorites.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/file_speed_helper.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart' as android_channel;
import 'package:localsend_app/util/native/open_file.dart';
import 'package:localsend_app/util/native/open_folder.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/native/share_file.dart';
import 'package:localsend_app/util/native/taskbar_helper.dart';
import 'package:localsend_app/util/transfer_overlay.dart';
import 'package:localsend_app/util/ui/animations_status.dart';
import 'package:localsend_app/util/ui/nav_bar_padding.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/dialogs/cancel_session_dialog.dart';
import 'package:localsend_app/widget/dialogs/error_dialog.dart';
import 'package:localsend_app/widget/file_thumbnail.dart';
import 'package:localsend_app/widget/session_peer_header.dart';
import 'package:path/path.dart' as path;
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';

class ProgressPage extends StatefulWidget {
  final bool showAppBar;
  final bool closeSessionOnClose;
  final String sessionId;

  const ProgressPage({
    required this.showAppBar,
    required this.closeSessionOnClose,
    required this.sessionId,
  });

  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> with Refena {
  int _totalBytes = double.maxFinite.toInt();
  int _lastRemainingTimeUpdate = 0; // millis since epoch
  int _lastTaskbarUpdate = 0; // millis since epoch
  String? _remainingTime;
  List<FileDto> _files = []; // also contains declined files (files without token)
  Set<String> _selectedFiles = {};
  SessionStatus? _lastStatus;

  Timer? _wakelockPlusTimer;

  bool _advanced = false;

  @override
  void initState() {
    super.initState();

    // init
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        unawaited(WakelockPlus.enable());
      } catch (_) {}

      // Periodically call WakelockPlus.enable() to keep the screen awake
      _wakelockPlusTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
        final finished =
            ref.read(serverProvider)?.session?.files.values.map((e) => e.status).isFinishedOrSkipped ??
            ref.read(sendProvider)[widget.sessionId]?.files.values.map((e) => e.status).isFinishedOrSkipped ??
            true;
        if (finished) {
          timer.cancel();
          try {
            unawaited(WakelockPlus.disable());
          } catch (_) {}
        } else {
          try {
            unawaited(WakelockPlus.enable());
          } catch (_) {}
        }
      });

      setState(() {
        final receiveSession = ref.read(serverProvider)?.session;
        if (receiveSession != null) {
          _files = receiveSession.files.values.map((f) => f.file).toList();

          // We previously used f.token != null here, but this may not work on very fast networks.
          _selectedFiles = receiveSession.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file.id).toSet();
        } else {
          final sendSession = ref.read(sendProvider)[widget.sessionId];
          if (sendSession != null) {
            _files = sendSession.files.values.map((f) => f.file).toList();
            _selectedFiles = sendSession.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file.id).toSet();
          }
        }

        _totalBytes = _files.where((f) => _selectedFiles.contains(f.id)).fold(0, (prev, curr) => prev + curr.size);
      });
    });
  }

  void _exit({required bool closeSession}) async {
    final receiveSession = ref.read(serverProvider.select((s) => s?.session));
    final sendSession = ref.read(sendProvider)[widget.sessionId];
    final SessionStatus? status = receiveSession?.status ?? sendSession?.status;
    final keepSession = !closeSession && keepTransferAliveOnBack(status);
    final result = status == null || keepSession || await _askCancelConfirmation(status);

    if (result && mounted) {
      if (keepSession && sendSession != null) {
        ref.notifier(sendProvider).setBackground(widget.sessionId, true);
      }
      // ignore: unawaited_futures
      context.popUntilRoot();
    }
  }

  Future<bool> _askCancelConfirmation(SessionStatus status) async {
    final bool isActive = status == SessionStatus.sending || status == SessionStatus.paused;
    final bool result = switch (isActive) {
      true => (await context.pushBottomSheet(() => const CancelSessionDialog())) == true,
      false => true,
    };
    if (result) {
      final receiveSession = ref.read(serverProvider)?.session;
      final sendState = ref.read(sendProvider)[widget.sessionId];

      if (receiveSession != null) {
        if (receiveSession.status == SessionStatus.sending || receiveSession.status == SessionStatus.paused) {
          ref.notifier(serverProvider).cancelSession();
        } else {
          ref.notifier(serverProvider).closeSession();
        }
      } else if (sendState != null) {
        if (sendState.status == SessionStatus.sending || sendState.status == SessionStatus.paused) {
          ref.notifier(sendProvider).cancelSession(widget.sessionId);
        } else {
          ref.notifier(sendProvider).closeSession(widget.sessionId);
        }
      }
    }
    return result;
  }

  List<ReceivingFile> _finishedReceiveFiles(ReceiveSessionState session) {
    return session.files.values.where((f) => f.status == FileStatus.finished).toList();
  }

  bool _canOpenReceivedFile(List<ReceivingFile> files) {
    return files.any((f) => f.path != null || (f.savedToGallery && defaultTargetPlatform == TargetPlatform.android));
  }

  bool _canShareReceivedFiles(List<ReceivingFile> files) {
    return files.any((f) => f.path != null && f.path!.isNotEmpty);
  }

  Future<void> _openReceivedEntry(ReceivingFile entry) async {
    if (entry.savedToGallery && defaultTargetPlatform == TargetPlatform.android) {
      await android_channel.openGallery();
      return;
    }

    final filePath = entry.path;
    if (filePath != null && mounted) {
      await openFile(context, entry.file.fileType, filePath);
    }
  }

  Future<void> _openReceivedFiles(ReceiveSessionState session) async {
    final files = _finishedReceiveFiles(session);
    final openable = files.where((f) => f.path != null || (f.savedToGallery && defaultTargetPlatform == TargetPlatform.android)).toList();
    if (openable.isEmpty) {
      return;
    }

    if (openable.length == 1) {
      await _openReceivedEntry(openable.first);
      return;
    }

    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in openable)
              ListTile(
                title: Text(entry.desiredName ?? entry.file.fileName),
                onTap: () async {
                  Navigator.of(context).pop();
                  await _openReceivedEntry(entry);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openReceiveFolder(ReceiveSessionState session, {String? fileName}) async {
    await openFolder(
      folderPath: session.destinationDirectory,
      fileName: fileName,
    );
  }

  Future<void> _shareReceivedFiles(ReceiveSessionState session) async {
    final paths = _finishedReceiveFiles(session).map((f) => f.path).whereType<String>().where((p) => p.isNotEmpty).toList();
    if (paths.isEmpty) {
      return;
    }

    if (paths.length == 1) {
      await shareLocalFiles(paths);
      return;
    }

    if (!mounted) {
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(t.progressPage.actions.shareAll),
              onTap: () async {
                Navigator.of(context).pop();
                await shareLocalFiles(paths);
              },
            ),
            for (final entry in _finishedReceiveFiles(session).where((f) => f.path != null && f.path!.isNotEmpty))
              ListTile(
                title: Text(entry.desiredName ?? entry.file.fileName),
                onTap: () async {
                  Navigator.of(context).pop();
                  await shareLocalFiles([entry.path!]);
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    super.dispose();
    _wakelockPlusTimer?.cancel();
    TaskbarHelper.clearProgressBar(); // ignore: discarded_futures
    try {
      WakelockPlus.disable(); // ignore: discarded_futures
    } catch (_) {}
  }

  String _formatSummaryLine({
    required int finishedCount,
    required int totalCount,
    required int currBytes,
    required int totalBytes,
    required int? speedInBytes,
  }) {
    final totalText = totalBytes == double.maxFinite.toInt() ? '-' : totalBytes.asReadableFileSize;
    final base = '$finishedCount / $totalCount · ${currBytes.asReadableFileSize} / $totalText';
    if (speedInBytes != null) {
      return '$base · ${speedInBytes.asReadableFileSize}/s';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final receiveSession = ref.watch(serverProvider.select((s) => s?.session));
    final sendSession = ref.watch(sendProvider.select((s) => s[widget.sessionId]));

    final SessionState? commonSessionState = receiveSession ?? sendSession;

    if (commonSessionState == null) {
      return Scaffold(
        body: Container(),
      );
    }

    final status = commonSessionState.status;
    final title = receiveSession != null ? t.progressPage.titleReceiving : t.progressPage.titleSending;
    final startTime = commonSessionState.startTime;
    final endTime = commonSessionState.endTime;

    final int totalBytes = (sendSession != null && sendSession.totalBytes > 0) ? sendSession.totalBytes : _totalBytes;
    final int finishedCount;
    final bool hasFailedFiles;
    if (sendSession != null && sendSession.totalBytes > 0) {
      finishedCount = sendSession.finishedCount;
      hasFailedFiles = sendSession.failedCount > 0;
    } else if (receiveSession != null) {
      var finished = 0;
      for (final entry in receiveSession.files.values) {
        if (entry.status == FileStatus.finished) {
          finished++;
        }
      }
      finishedCount = finished;
      hasFailedFiles = false;
    } else if (sendSession != null) {
      var finished = 0;
      var failed = false;
      for (final entry in sendSession.files.values) {
        if (entry.status == FileStatus.finished) {
          finished++;
        } else if (entry.status == FileStatus.failed) {
          failed = true;
        }
      }
      finishedCount = finished;
      hasFailedFiles = failed;
    } else {
      finishedCount = 0;
      hasFailedFiles = false;
    }
    final isReceiveFinished =
        receiveSession != null && (status == SessionStatus.finished || status == SessionStatus.finishedWithErrors);
    final finishedReceiveFiles = isReceiveFinished ? _finishedReceiveFiles(receiveSession) : <ReceivingFile>[];
    final canOpenReceived = finishedReceiveFiles.isNotEmpty && _canOpenReceivedFile(finishedReceiveFiles);
    final canOpenReceiveFolder = isReceiveFinished && checkPlatformWithFileSystem() && !checkPlatform([TargetPlatform.iOS]);
    final canShareReceived = finishedReceiveFiles.isNotEmpty && _canShareReceivedFiles(finishedReceiveFiles);
    final singleReceiveFileName = finishedReceiveFiles.length == 1 && finishedReceiveFiles.first.path != null
        ? path.basename(finishedReceiveFiles.first.path!)
        : null;

    final peerDevice = receiveSession?.sender ?? sendSession?.target;
    final peerName = receiveSession != null
        ? receiveSession.senderAlias
        : peerDevice == null
        ? null
        : ref.watch(favoritesProvider.select((state) => state.findDevice(peerDevice)))?.alias ?? peerDevice.alias;
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          // Already popped.
          // Because the user cannot pop this page, we can safely assume that all sessions are closed if they should be.
          return;
        }
        _exit(closeSession: false);
      },
      canPop: false,
      child: Scaffold(
        appBar: widget.showAppBar ? basicLocalSendAppbar(title) : null,
        body: Stack(
          children: [
            ListView.builder(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 20,
                bottom: 150 + getNavBarPadding(context),
                left: 15,
                right: 30,
              ),
              itemCount: _files.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!widget.showAppBar)
                          Text(title, style: Theme.of(context).textTheme.titleLarge),
                        if (peerDevice != null && peerName != null)
                          SessionPeerHeader(device: peerDevice, displayName: peerName),
                        if (checkPlatformWithFileSystem() && receiveSession != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${t.settingsTab.receive.destination}: ',
                                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                  TextSpan(
                                    text: receiveSession.destinationDirectory,
                                    style: TextStyle(
                                      color: checkPlatform([TargetPlatform.iOS])
                                          ? Theme.of(context).colorScheme.onSurfaceVariant
                                          : Theme.of(context).colorScheme.primary,
                                    ),
                                    recognizer: checkPlatform([TargetPlatform.iOS])
                                        ? null
                                        : (TapGestureRecognizer()
                                            ..onTap = () async {
                                              await openFolder(folderPath: receiveSession.destinationDirectory);
                                            }),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                }

                if (index == 1) {
                  // error card
                  final errorMessage = sendSession?.errorMessage;
                  if (errorMessage == null) {
                    return Container();
                  }

                  return SelectableText(errorMessage, style: TextStyle(color: Theme.of(context).colorScheme.warning));
                }

                final file = _files[index - 2];
                final receiveEntry = receiveSession?.files[file.id];
                final sendEntry = sendSession?.files[file.id];
                final String fileName = receiveEntry?.desiredName ?? file.fileName;

                final fileStatus = receiveEntry?.status ?? sendEntry?.status ?? FileStatus.queue;
                final savedToGallery = receiveEntry?.savedToGallery ?? false;
                final isInstantSkipped = (receiveEntry?.instantSkipped ?? false) || (sendEntry?.instantSkipped ?? false);

                final String? filePath;
                if (receiveEntry != null && fileStatus == FileStatus.finished && !savedToGallery) {
                  filePath = receiveEntry.path;
                } else if (sendEntry != null) {
                  filePath = sendEntry.path;
                } else {
                  filePath = null;
                }

                final String? errorMessage = receiveEntry?.errorMessage ?? sendEntry?.errorMessage;

                final Uint8List? thumbnail = sendEntry?.thumbnail;
                final AssetEntity? asset = sendEntry?.asset;

                final canTapReceivedRow = receiveEntry != null &&
                    fileStatus == FileStatus.finished &&
                    (filePath != null || (savedToGallery && defaultTargetPlatform == TargetPlatform.android));

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: InkWell(
                    splashColor: Colors.transparent,
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.transparent,
                    hoverColor: Colors.transparent,
                    onTap: canTapReceivedRow ? () async => _openReceivedEntry(receiveEntry) : null,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SmartFileThumbnail(
                          bytes: thumbnail,
                          asset: asset,
                          path: filePath,
                          fileType: file.fileType,
                          fileName: file.fileName,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      fileName,
                                      style: const TextStyle(fontSize: 16, height: 1),
                                      maxLines: 1,
                                      overflow: TextOverflow.fade,
                                      softWrap: false,
                                    ),
                                  ),
                                  Text(
                                    ' (${file.size.asReadableFileSize})',
                                    style: PulseTypography.tabular(const TextStyle(fontSize: 16, height: 1)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              if (fileStatus == FileStatus.sending)
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Consumer(
                                    builder: (context, ref) => CustomProgressBar(
                                      progress: ref.watch(progressProvider).getProgress(sessionId: widget.sessionId, fileId: file.id),
                                      useBrandGradient: true,
                                      showShimmer: status == SessionStatus.sending,
                                    ),
                                  ),
                                )
                              else
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        savedToGallery
                                            ? t.progressPage.savedToGallery
                                            : (fileStatus == FileStatus.skipped && isInstantSkipped
                                                ? t.progressPage.instantSkipped
                                                : fileStatus.label),
                                        style: TextStyle(
                                          color: fileStatus == FileStatus.skipped && isInstantSkipped
                                              ? Theme.of(context).colorScheme.primary
                                              : fileStatus.getColor(context),
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                    if (errorMessage != null) ...[
                                      const SizedBox(width: 5),
                                      InkWell(
                                        onTap: () async {
                                          await showDialog(
                                            context: context,
                                            builder: (_) => ErrorDialog(
                                              error: errorMessage,
                                              onRetry: sendSession != null && sendEntry != null && fileStatus == FileStatus.failed
                                                  ? () async {
                                                      await ref
                                                          .notifier(sendProvider)
                                                          .sendFile(
                                                            sessionId: widget.sessionId,
                                                            isolateIndex: 0,
                                                            file: sendEntry,
                                                            isRetry: true,
                                                          );
                                                    }
                                                  : null,
                                            ),
                                          );
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 5),
                                          child: Icon(Icons.info, color: context.pulseTokens.warning, size: 20),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (sendSession != null && sendEntry != null && fileStatus == FileStatus.failed)
                          IconButton(
                            icon: const Icon(Icons.refresh),
                            onPressed: () async {
                              await ref
                                  .notifier(sendProvider)
                                  .sendFile(
                                    sessionId: widget.sessionId,
                                    isolateIndex: 0,
                                    file: sendEntry,
                                    isRetry: true,
                                  );
                            },
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 10, bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 15, right: 15, bottom: 5, top: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Consumer(
                            builder: (context, ref) {
                              final progressNotifier = ref.watch(progressProvider);
                              final currBytes = progressNotifier.getTotalTransferredBytes(
                                sessionId: widget.sessionId,
                                files: _files,
                              );

                              if (status == SessionStatus.sending) {
                                final nowMs = DateTime.now().millisecondsSinceEpoch;
                                if (nowMs - _lastTaskbarUpdate >= 100 || currBytes >= totalBytes) {
                                  _lastTaskbarUpdate = nowMs;
                                  // ignore: discarded_futures
                                  TaskbarHelper.setProgressBar(currBytes, totalBytes);
                                }
                              } else if (status != _lastStatus) {
                                _lastStatus = status;
                                // ignore: discarded_futures
                                TaskbarHelper.visualizeStatus(status);
                              }

                              final int? speedInBytes;
                              if (startTime != null && currBytes >= 500 * 1024) {
                                speedInBytes = getFileSpeed(
                                  start: startTime,
                                  end: endTime ?? DateTime.now().millisecondsSinceEpoch,
                                  bytes: currBytes,
                                );

                                final now = DateTime.now().millisecondsSinceEpoch;
                                if (now - _lastRemainingTimeUpdate >= 1000) {
                                  _remainingTime = getRemainingTime(
                                    bytesPerSeconds: speedInBytes,
                                    remainingBytes: (totalBytes - currBytes).clamp(0, totalBytes),
                                  );
                                  _lastRemainingTimeUpdate = now;
                                }
                              } else {
                                speedInBytes = null;
                              }

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      if (status == SessionStatus.finished) ...[
                                        const _CompletionPulseCheckmark(),
                                        const SizedBox(width: 8),
                                      ],
                                      Expanded(
                                        child: Text(
                                          status.getLabel(
                                            remainingTime: _remainingTime ?? '-',
                                          ),
                                          style: PulseTypography.tabular(const TextStyle(fontSize: 20)),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  CustomProgressBar(
                                    progress: totalBytes == 0 ? 0 : currBytes / totalBytes,
                                    borderRadius: 5,
                                    useBrandGradient: true,
                                    showShimmer: status == SessionStatus.sending,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _formatSummaryLine(
                                      finishedCount: finishedCount,
                                      totalCount: _selectedFiles.length,
                                      currBytes: currBytes,
                                      totalBytes: totalBytes,
                                      speedInBytes: speedInBytes,
                                    ),
                                    key: const ValueKey('progress-summary-line'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PulseTypography.tabular(
                                      (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  if ((receiveSession?.emptyDirectories.isNotEmpty ?? false) ||
                                      (sendSession?.emptyDirectories.isNotEmpty ?? false)) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      t.progressPage.emptyDirectoriesCount(
                                        n: receiveSession?.emptyDirectories.length ??
                                            sendSession?.emptyDirectories.length ??
                                            0,
                                      ),
                                      key: const ValueKey('progress-empty-dirs-label'),
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                  AnimatedCrossFade(
                                    crossFadeState: _advanced ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                                    duration: const Duration(milliseconds: 200),
                                    alignment: Alignment.topLeft,
                                    firstChild: Container(),
                                    secondChild: Padding(
                                      padding: const EdgeInsets.only(top: 10, bottom: 5),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            t.progressPage.total.count(
                                              curr: finishedCount,
                                              n: _selectedFiles.length,
                                            ),
                                            style: PulseTypography.tabular(Theme.of(context).textTheme.bodyMedium ?? const TextStyle()),
                                          ),
                                          Text(
                                            t.progressPage.total.size(
                                              curr: currBytes.asReadableFileSize,
                                              n: totalBytes == double.maxFinite.toInt() ? '-' : totalBytes.asReadableFileSize,
                                            ),
                                            style: PulseTypography.tabular(Theme.of(context).textTheme.bodyMedium ?? const TextStyle()),
                                          ),
                                          if (speedInBytes != null)
                                            Text(
                                              t.progressPage.total.speed(
                                                speed: speedInBytes.asReadableFileSize,
                                              ),
                                              style: PulseTypography.tabular(Theme.of(context).textTheme.bodyMedium ?? const TextStyle()),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                          if (isReceiveFinished) ...[
                            const SizedBox(height: 5),
                            Wrap(
                              alignment: WrapAlignment.end,
                              children: [
                                if (canOpenReceived)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () async => await _openReceivedFiles(receiveSession),
                                    icon: const Icon(Icons.open_in_new),
                                    label: Text(t.progressPage.actions.openFile),
                                  ),
                                if (canOpenReceiveFolder)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () async => await _openReceiveFolder(
                                      receiveSession,
                                      fileName: singleReceiveFileName,
                                    ),
                                    icon: const Icon(Icons.folder_open),
                                    label: Text(t.progressPage.actions.openFolder),
                                  ),
                                if (canShareReceived)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () async => await _shareReceivedFiles(receiveSession),
                                    icon: const Icon(Icons.share),
                                    label: Text(t.progressPage.actions.share),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 5),
                          SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              alignment: WrapAlignment.end,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                if (keepTransferAliveOnBack(status))
                                  TextButton.icon(
                                    key: const ValueKey('progress-minimize-btn'),
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () => _exit(closeSession: false),
                                    icon: const Icon(Icons.picture_in_picture_alt_outlined),
                                    label: Text(t.progressPage.minimizeWindow),
                                  ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                  onPressed: () {
                                    setState(() => _advanced = !_advanced);
                                  },
                                  icon: const Icon(Icons.info),
                                  label: Text(_advanced ? t.general.hide : t.general.advanced),
                                ),
                                if (sendSession != null && status == SessionStatus.sending)
                                  TextButton.icon(
                                    key: const ValueKey('progress-pause-btn'),
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () async {
                                      await ref.notifier(sendProvider).pauseSession(widget.sessionId);
                                    },
                                    icon: const Icon(Icons.pause_rounded),
                                    label: Text(t.general.pause),
                                  ),
                                if (sendSession != null && status == SessionStatus.paused)
                                  TextButton.icon(
                                    key: const ValueKey('progress-resume-btn'),
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.primary),
                                    onPressed: () async {
                                      await ref.notifier(sendProvider).resumeSession(widget.sessionId);
                                    },
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: Text(t.general.resume),
                                  ),
                                if (status == SessionStatus.finishedWithErrors && hasFailedFiles)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                    onPressed: () async {
                                      await ref.notifier(sendProvider).retryFailedFiles(widget.sessionId);
                                    },
                                    icon: const Icon(Icons.refresh),
                                    label: Text(t.general.retry),
                                  ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface),
                                  onPressed: () => _exit(closeSession: true),
                                  icon: Icon(
                                    (status == SessionStatus.sending || status == SessionStatus.paused)
                                        ? Icons.close
                                        : Icons.check_circle,
                                  ),
                                  label: Text(
                                    (status == SessionStatus.sending || status == SessionStatus.paused)
                                        ? t.general.cancel
                                        : t.general.done,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            checkPlatform([TargetPlatform.macOS])
                ? Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 40,
                    child: MoveWindow(),
                  )
                : SizedBox(),
          ],
        ),
      ),
    );
  }
}

extension on FileStatus {
  String get label {
    switch (this) {
      case FileStatus.queue:
        return t.general.queue;
      case FileStatus.skipped:
        return t.general.skipped;
      case FileStatus.sending:
        return ''; // progress bar will be showed here
      case FileStatus.failed:
        return t.general.error;
      case FileStatus.finished:
        return t.general.done;
    }
  }

  Color getColor(BuildContext context) {
    switch (this) {
      case FileStatus.queue:
        return Theme.of(context).colorScheme.primary;
      case FileStatus.skipped:
        return Theme.of(context).colorScheme.onSurfaceVariant;
      case FileStatus.sending:
        return Theme.of(context).colorScheme.primary;
      case FileStatus.failed:
        return context.pulseTokens.warning;
      case FileStatus.finished:
        return Theme.of(context).colorScheme.primary;
    }
  }
}

extension on SessionStatus {
  String getLabel({required String remainingTime}) {
    switch (this) {
      case SessionStatus.sending:
        return t.progressPage.total.title.sending(
          time: remainingTime,
        );
      case SessionStatus.paused:
        return t.progressPage.paused;
      case SessionStatus.finished:
        return t.general.finished;
      case SessionStatus.finishedWithErrors:
        return t.progressPage.total.title.finishedError;
      case SessionStatus.canceledBySender:
        return t.progressPage.total.title.canceledSender;
      case SessionStatus.canceledByReceiver:
        return t.progressPage.total.title.canceledReceiver;
      default:
        return '';
    }
  }
}

class _CompletionPulseCheckmark extends StatefulWidget {
  const _CompletionPulseCheckmark();

  @override
  State<_CompletionPulseCheckmark> createState() => _CompletionPulseCheckmarkState();
}

class _CompletionPulseCheckmarkState extends State<_CompletionPulseCheckmark> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _started = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pulseTokens;
    final animationsEnabled = tryWatchAnimationEnabled(context, fallback: false);

    if (animationsEnabled && !_started) {
      _started = true;
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 650),
      );
      unawaited(_controller!.forward());
    }

    final checkIcon = ShaderMask(
      shaderCallback: (bounds) => tokens.brandGradient.createShader(bounds),
      blendMode: BlendMode.srcIn,
      child: const Icon(
        Icons.check_circle_rounded,
        size: 26,
        color: Colors.white,
      ),
    );

    if (!animationsEnabled || _controller == null) {
      return SizedBox(
        key: const ValueKey('progress-completion-checkmark'),
        width: 28,
        height: 28,
        child: Center(child: checkIcon),
      );
    }

    return AnimatedBuilder(
      key: const ValueKey('progress-completion-checkmark'),
      animation: _controller!,
      builder: (context, child) {
        final v = _controller!.value;
        final ringScale = 0.8 + Curves.easeOutCubic.transform(v) * 0.75;
        final ringAlpha = (1.0 - Curves.easeOutCubic.transform(v)).clamp(0.0, 1.0) * 0.65;
        final iconScale = Curves.easeOutBack.transform(v.clamp(0.0, 1.0));
        return SizedBox(
          width: 28,
          height: 28,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Transform.scale(
                scale: ringScale,
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: tokens.accentCyan.withValues(alpha: ringAlpha),
                      width: 2.5,
                    ),
                  ),
                ),
              ),
              Transform.scale(
                scale: iconScale,
                child: child,
              ),
            ],
          ),
        );
      },
      child: checkIcon,
    );
  }
}
