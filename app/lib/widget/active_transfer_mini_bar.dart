import 'package:common/model/device.dart';
import 'package:common/model/file_status.dart';
import 'package:common/model/session_status.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/progress_provider.dart';
import 'package:localsend_app/util/favorites.dart';
import 'package:localsend_app/util/file_size_helper.dart';
import 'package:localsend_app/util/file_speed_helper.dart';
import 'package:localsend_app/util/transfer_overlay.dart';
import 'package:localsend_app/widget/dialogs/cancel_session_dialog.dart';
import 'package:localsend_app/widget/transfer_mini_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

/// Compact transfer bar on the home page. Opened by the system back gesture.
class ActiveTransferMiniBar extends StatefulWidget {
  final bool padBottomSafeArea;

  const ActiveTransferMiniBar({this.padBottomSafeArea = false});

  @override
  State<ActiveTransferMiniBar> createState() => _ActiveTransferMiniBarState();
}

class _ActiveTransferMiniBarState extends State<ActiveTransferMiniBar> {
  String? _lastSessionId;
  int _lastSampleMs = 0;
  int _lastSampleBytes = 0;
  int? _bytesPerSecond;

  void _updateSpeedSample({
    required String sessionId,
    required SessionStatus status,
    required int currBytes,
  }) {
    if (status != SessionStatus.sending) {
      _lastSessionId = sessionId;
      _lastSampleMs = 0;
      _lastSampleBytes = 0;
      _bytesPerSecond = null;
      return;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (_lastSessionId != sessionId || currBytes < _lastSampleBytes || _lastSampleMs == 0) {
      _lastSessionId = sessionId;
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

  @override
  Widget build(BuildContext context) {
    final ref = context.ref;
    final receiveSession = ref.watch(serverProvider.select((s) => s?.session));
    final sendSessions = ref.watch(sendProvider);
    final target = pickTransferOverlayTarget(
      receiveSessionId: receiveSession?.sessionId,
      receiveStatus: receiveSession?.status,
      sendSessions: sendSessions.values.map((s) => (sessionId: s.sessionId, status: s.status)).toList(),
    );
    if (target == null) {
      _lastSessionId = null;
      _lastSampleMs = 0;
      _lastSampleBytes = 0;
      _bytesPerSecond = null;
      return const SizedBox.shrink();
    }

    final isReceive = target.kind == TransferOverlayKind.receive;
    final sendSession = isReceive ? null : sendSessions[target.sessionId];
    final Device? peerDevice = isReceive ? receiveSession?.sender : sendSession?.target;
    final peerName = isReceive
        ? receiveSession?.senderAlias
        : peerDevice == null
        ? null
        : ref.watch(favoritesProvider.select((state) => state.findDevice(peerDevice)))?.alias ?? peerDevice.alias;
    final files = isReceive
        ? receiveSession?.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file).toList() ?? []
        : sendSession?.files.values.where((f) => f.status != FileStatus.skipped).map((f) => f.file).toList() ?? [];
    final progressNotifier = ref.watch(progressProvider);
    final currBytes = progressNotifier.getTotalTransferredBytes(
      sessionId: target.sessionId,
      files: files,
    );
    final totalBytes = files.fold<int>(0, (prev, curr) => prev + curr.size);
    final progress = totalBytes == 0 ? 0.0 : (currBytes / totalBytes).clamp(0.0, 1.0);
    final sending = target.status == SessionStatus.sending;
    final title = isReceive ? t.progressPage.titleReceiving : t.progressPage.titleSending;

    final capturedSessionId = target.sessionId;
    final capturedStatus = target.status;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final prevSpeed = _bytesPerSecond;
      _updateSpeedSample(
        sessionId: capturedSessionId,
        status: capturedStatus,
        currBytes: currBytes,
      );
      if (prevSpeed != _bytesPerSecond) {
        setState(() {});
      }
    });

    return TransferMiniPanel(
      title: title,
      peerDevice: peerDevice,
      peerName: peerName,
      statusLabel: formatTransferMiniStatus(
        status: target.status,
        currBytes: currBytes,
        totalBytes: totalBytes,
        bytesPerSecond: _bytesPerSecond,
      ),
      progress: progress,
      sending: sending,
      padBottomSafeArea: widget.padBottomSafeArea,
      onRestore: () => _restore(context, target),
      onCancelOrDone: () => _cancelOrDone(context, target, sending: sending),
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
