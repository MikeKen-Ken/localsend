import 'dart:async';

import 'package:common/model/device.dart';
import 'package:common/model/dto/file_dto.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/state/send/send_session_state.dart';
import 'package:localsend_app/model/state/server/receive_session_state.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/favorites.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/file_speed_helper.dart';
import 'package:localsend_app/util/transfer_overlay.dart';
import 'package:localsend_app/util/ui/animations_status.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/dialogs/cancel_session_dialog.dart';
import 'package:localsend_app/widget/transfer_mini_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// Compact transfer bar on the home page. Opened by the system back gesture.
class ActiveTransferMiniBar extends StatefulWidget {
  final bool padBottomSafeArea;

  const ActiveTransferMiniBar({super.key, this.padBottomSafeArea = false});

  @override
  State<ActiveTransferMiniBar> createState() => _ActiveTransferMiniBarState();
}

class _ActiveTransferMiniBarState extends State<ActiveTransferMiniBar> {
  String? _selectedSessionId;
  String? _cachedSessionId;
  SessionStatus? _cachedStatus;
  int _cachedFileCount = -1;
  List<FileDto> _cachedFiles = const [];
  int _cachedTotalBytes = 0;

  String? _lastSpeedSessionId;
  int _lastSampleMs = 0;
  int _lastSampleBytes = 0;
  int? _bytesPerSecond;

  void _resetSessionCaches() {
    _selectedSessionId = null;
    _cachedSessionId = null;
    _cachedStatus = null;
    _cachedFileCount = -1;
    _cachedFiles = const [];
    _cachedTotalBytes = 0;
    _lastSpeedSessionId = null;
    _lastSampleMs = 0;
    _lastSampleBytes = 0;
    _bytesPerSecond = null;
  }

  void _updateSpeedSample({
    required String sessionId,
    required SessionStatus status,
    required int currBytes,
  }) {
    if (status != SessionStatus.sending) {
      _lastSpeedSessionId = sessionId;
      _lastSampleMs = 0;
      _lastSampleBytes = 0;
      _bytesPerSecond = null;
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_lastSpeedSessionId != sessionId || currBytes < _lastSampleBytes || _lastSampleMs == 0) {
      _lastSpeedSessionId = sessionId;
      _lastSampleMs = nowMs;
      _lastSampleBytes = currBytes;
      _bytesPerSecond = null;
      return;
    }

    final elapsedMs = nowMs - _lastSampleMs;
    if (elapsedMs >= 450) {
      final deltaBytes = currBytes - _lastSampleBytes;
      _bytesPerSecond = deltaBytes > 0 ? getFileSpeed(start: _lastSampleMs, end: nowMs, bytes: deltaBytes) : 0;
      _lastSampleMs = nowMs;
      _lastSampleBytes = currBytes;
    }
  }

  String? _resolvePeerName(
    WatchableRef ref, {
    required TransferOverlayTarget target,
    required ReceiveSessionState? receiveSession,
    required Map<String, SendSessionState> sendSessions,
  }) {
    if (target.kind == TransferOverlayKind.receive) {
      return receiveSession?.senderAlias;
    }
    final peerDevice = sendSessions[target.sessionId]?.target;
    if (peerDevice == null) {
      return null;
    }
    return ref.watch(favoritesProvider.select((state) => state.findDevice(peerDevice)))?.alias ?? peerDevice.alias;
  }

  Future<void> _showSessionsSheet(
    BuildContext context, {
    required List<TransferOverlayTarget> targets,
    required TransferOverlayTarget currentTarget,
    required ReceiveSessionState? receiveSession,
    required Map<String, SendSessionState> sendSessions,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in targets)
              Builder(
                builder: (_) {
                  final isRecv = item.kind == TransferOverlayKind.receive;
                  final peerName = isRecv
                      ? (receiveSession?.senderAlias ?? t.progressPage.titleReceiving)
                      : (sendSessions[item.sessionId]?.target.alias ?? t.progressPage.titleSending);
                  final directionLabel = isRecv ? t.progressPage.titleReceiving : t.progressPage.titleSending;
                  final statusText = switch (item.status) {
                    SessionStatus.sending => t.webReceivePage.statusSending,
                    SessionStatus.paused => t.progressPage.paused,
                    SessionStatus.finished => t.general.finished,
                    SessionStatus.finishedWithErrors => t.progressPage.total.title.finishedError,
                    _ => item.status.name,
                  };
                  return ListTile(
                    selected: item.sessionId == currentTarget.sessionId,
                    leading: Icon(
                      isRecv ? Icons.download_rounded : Icons.upload_rounded,
                      color: item.status == SessionStatus.finishedWithErrors
                          ? Theme.of(sheetContext).colorScheme.error
                          : null,
                    ),
                    title: Text(peerName, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('$directionLabel · $statusText'),
                    trailing: IconButton(
                      tooltip: t.progressPage.restoreWindow,
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        unawaited(_restore(context, item));
                      },
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      if (mounted && _selectedSessionId != item.sessionId) {
                        setState(() => _selectedSessionId = item.sessionId);
                      }
                    },
                  );
                },
              ),
          ],
        ),
      ),
    );
    // Keep analyzer happy if ref isn't read directly inside sheet.
  }

  @override
  Widget build(BuildContext context) {
    final ref = context.ref;
    final animationsEnabled = tryWatchAnimationEnabled(context, fallback: false);
    final receiveSession = ref.watch(serverProvider.select((s) => s?.session));
    final sendSessions = ref.watch(sendProvider);
    final targets = listTransferOverlayTargets(
      receiveSessionId: receiveSession?.sessionId,
      receiveStatus: receiveSession?.status,
      sendSessions: sendSessions.values.map((s) => (sessionId: s.sessionId, status: s.status)).toList(),
    );

    final Widget panel;
    if (targets.isEmpty) {
      _resetSessionCaches();
      panel = const SizedBox.shrink(key: ValueKey('mini-bar-empty'));
    } else {
      final TransferOverlayTarget target;
      if (_selectedSessionId != null) {
        final matched = targets.where((t) => t.sessionId == _selectedSessionId).firstOrNull;
        if (matched != null) {
          target = matched;
        } else {
          _selectedSessionId = null;
          target = targets.first;
        }
      } else {
        target = targets.first;
      }

      final isReceive = target.kind == TransferOverlayKind.receive;
      final sendSession = isReceive ? null : sendSessions[target.sessionId];
      final Device? peerDevice = isReceive ? receiveSession?.sender : sendSession?.target;
      final peerName = _resolvePeerName(
        ref,
        target: target,
        receiveSession: receiveSession,
        sendSessions: sendSessions,
      );

      final rawFileCount = isReceive ? (receiveSession?.files.length ?? 0) : (sendSession?.files.length ?? 0);
      final sendTotalBytes = sendSession?.totalBytes ?? 0;
      if (_cachedSessionId != target.sessionId || _cachedStatus != target.status || _cachedFileCount != rawFileCount) {
        _cachedSessionId = target.sessionId;
        _cachedStatus = target.status;
        _cachedFileCount = rawFileCount;
        _cachedFiles = isReceive
            ? receiveSession?.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file).toList() ?? const []
            : sendSession?.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file).toList() ?? const [];
        _cachedTotalBytes = sendTotalBytes > 0 ? sendTotalBytes : _cachedFiles.fold<int>(0, (prev, curr) => prev + curr.size);
      }

      final files = _cachedFiles;
      final totalBytes = _cachedTotalBytes;
      final sending = target.status == SessionStatus.sending;
      final paused = target.status == SessionStatus.paused;
      final active = sending || paused;
      final title = isReceive ? t.progressPage.titleReceiving : t.progressPage.titleSending;

      panel = TransferMiniPanel(
        key: const ValueKey('mini-bar-panel'),
        title: title,
        peerDevice: peerDevice,
        peerName: peerName,
        extraSessionCount: targets.length >= 2 ? targets.length - 1 : 0,
        onShowSessions: targets.length >= 2
            ? () => _showSessionsSheet(
                context,
                targets: targets,
                currentTarget: target,
                receiveSession: receiveSession,
                sendSessions: sendSessions,
              )
            : null,
        progressContent: Consumer(
          builder: (context, ref) {
            final progressNotifier = ref.watch(progressProvider);
            final currBytes = progressNotifier.getTotalTransferredBytes(
              sessionId: target.sessionId,
              files: files,
            );
            final progress = target.status == SessionStatus.finished && currBytes == 0
                ? 1.0
                : (totalBytes == 0 ? 0.0 : (currBytes / totalBytes).clamp(0.0, 1.0));
            _updateSpeedSample(
              sessionId: target.sessionId,
              status: target.status,
              currBytes: currBytes,
            );
            final statusLabel = formatTransferMiniStatus(
              status: target.status,
              currBytes: currBytes,
              totalBytes: totalBytes,
              bytesPerSecond: _bytesPerSecond,
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PulseTypography.tabular(
                    (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                CustomProgressBar(
                  progress: progress,
                  borderRadius: 999,
                  minHeight: 7,
                  useBrandGradient: true,
                  showShimmer: sending,
                ),
              ],
            );
          },
        ),
        sending: sending,
        paused: paused,
        padBottomSafeArea: widget.padBottomSafeArea,
        onRestore: () => _restore(context, target),
        onCancelOrDone: () => _cancelOrDone(context, target, sending: active),
      );
    }

    if (!animationsEnabled) {
      return panel;
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: slide,
            child: child,
          ),
        );
      },
      child: panel,
    );
  }
}

/// 格式化主页悬浮迷你传输条的进度与速率状态文案。
String formatTransferMiniStatus({
  required SessionStatus status,
  required int currBytes,
  required int totalBytes,
  int? bytesPerSecond,
}) {
  switch (status) {
    case SessionStatus.sending:
      final percent = totalBytes <= 0 ? 0 : ((currBytes * 100) ~/ totalBytes).clamp(0, 100);
      final base = '$percent% · ${currBytes.asReadableFileSize} / ${totalBytes.asReadableFileSize}';
      if (bytesPerSecond != null && bytesPerSecond > 0) {
        return '$base · ${bytesPerSecond.asReadableFileSize}/s';
      }
      return base;
    case SessionStatus.paused:
      if (totalBytes <= 0) {
        return t.progressPage.paused;
      }
      final percent = ((currBytes * 100) ~/ totalBytes).clamp(0, 100);
      return '${t.progressPage.paused} · $percent% · ${currBytes.asReadableFileSize} / ${totalBytes.asReadableFileSize}';
    case SessionStatus.finished:
      return t.general.finished;
    case SessionStatus.finishedWithErrors:
      return t.progressPage.total.title.finishedError;
    default:
      return '';
  }
}

Future<void> _restore(BuildContext context, TransferOverlayTarget target) async {
  final ref = context.ref;
  if (target.kind == TransferOverlayKind.send) {
    ref.notifier(sendProvider).setBackground(target.sessionId, false);
  }
  await context.push(
    () => ProgressPage(
      showAppBar: true,
      closeSessionOnClose: false,
      sessionId: target.sessionId,
    ),
  );
  if (!context.mounted) {
    return;
  }
  if (target.kind == TransferOverlayKind.send) {
    ref.notifier(sendProvider).setBackground(target.sessionId, true);
  }
}

Future<void> _cancelOrDone(BuildContext context, TransferOverlayTarget target, {required bool sending}) async {
  final ref = context.ref;
  if (sending) {
    final confirmed = (await context.pushBottomSheet(() => const CancelSessionDialog())) == true;
    if (!confirmed) {
      return;
    }
    if (target.kind == TransferOverlayKind.receive) {
      ref.notifier(serverProvider).cancelSession();
    } else {
      ref.notifier(sendProvider).cancelSession(target.sessionId);
    }
    return;
  }

  if (target.kind == TransferOverlayKind.receive) {
    ref.notifier(serverProvider).closeSession();
  } else {
    ref.notifier(sendProvider).closeSession(target.sessionId);
  }
}
