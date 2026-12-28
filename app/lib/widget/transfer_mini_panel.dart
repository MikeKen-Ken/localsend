import 'dart:async';

import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/util/ui/animations_status.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/session_peer_header.dart';

/// Compact transfer chrome on the previous page: peer, progress, tap to restore.
class TransferMiniPanel extends StatelessWidget {
  final String title;
  final Device? peerDevice;
  final String? peerName;
  final String statusLabel;
  final double progress;
  final Widget? progressContent;
  final int extraSessionCount;
  final VoidCallback? onShowSessions;
  final VoidCallback onRestore;
  final VoidCallback onCancelOrDone;
  final bool sending;
  final bool paused;
  final bool padBottomSafeArea;

  const TransferMiniPanel({
    super.key,
    required this.title,
    required this.peerDevice,
    required this.peerName,
    this.statusLabel = '',
    this.progress = 0.0,
    this.progressContent,
    this.extraSessionCount = 0,
    this.onShowSessions,
    required this.onRestore,
    required this.onCancelOrDone,
    required this.sending,
    this.paused = false,
    this.padBottomSafeArea = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final active = sending || paused;
    return SafeArea(
      top: false,
      bottom: padBottomSafeArea,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Material(
          elevation: 2,
          color: colorScheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onRestore,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            _BreathingStatusDot(sending: sending, paused: paused),
                            const SizedBox(width: 8),
                            Expanded(
                              child: peerDevice != null && peerName != null
                                  ? SessionPeerHeader(
                                      device: peerDevice!,
                                      displayName: peerName!,
                                      avatarSize: 32,
                                    )
                                  : Text(title, style: Theme.of(context).textTheme.titleMedium),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        progressContent ??
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  statusLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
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
                            ),
                      ],
                    ),
                  ),
                ),
                if (extraSessionCount > 0 && onShowSessions != null) ...[
                  const SizedBox(width: 4),
                  TextButton(
                    key: const Key('mini-bar-multi-switcher'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(36, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: colorScheme.secondaryContainer,
                      foregroundColor: colorScheme.onSecondaryContainer,
                    ),
                    onPressed: onShowSessions,
                    child: Text(
                      '+$extraSessionCount',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                IconButton(
                  tooltip: active ? t.general.cancel : t.general.done,
                  onPressed: onCancelOrDone,
                  icon: Icon(
                    active ? Icons.close_rounded : Icons.check_circle_rounded,
                    color: active ? colorScheme.onSurfaceVariant : colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BreathingStatusDot extends StatefulWidget {
  final bool sending;
  final bool paused;

  const _BreathingStatusDot({
    required this.sending,
    this.paused = false,
  });

  @override
  State<_BreathingStatusDot> createState() => _BreathingStatusDotState();
}

class _BreathingStatusDotState extends State<_BreathingStatusDot> with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _animating = false;

  void _syncAnimation(bool active) {
    if (active == _animating) {
      return;
    }
    _animating = active;
    if (active) {
      _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      );
      unawaited(_controller!.repeat(reverse: true));
    } else {
      _controller?.stop();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pulseTokens;
    final color = widget.sending
        ? Theme.of(context).colorScheme.primary
        : widget.paused
            ? tokens.warning
            : tokens.success;
    final animationsEnabled = widget.sending && tryWatchAnimationEnabled(context, fallback: false);
    _syncAnimation(animationsEnabled);

    if (!animationsEnabled || _controller == null) {
      return Container(
        key: const ValueKey('mini-panel-status-dot'),
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      );
    }

    return AnimatedBuilder(
      key: const ValueKey('mini-panel-status-dot'),
      animation: _controller!,
      builder: (context, _) {
        final tVal = Curves.easeInOut.transform(_controller!.value);
        final scale = 0.85 + tVal * 0.30;
        final alpha = 0.55 + tVal * 0.45;
        return Transform.scale(
          scale: scale,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color.withValues(alpha: alpha),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: tokens.accentCyan.withValues(alpha: 0.35 * tVal),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
