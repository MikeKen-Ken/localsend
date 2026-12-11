import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/session_peer_header.dart';

/// Compact transfer chrome on the previous page: peer, progress, tap to restore.
class TransferMiniPanel extends StatelessWidget {
  final String title;
  final Device? peerDevice;
  final String? peerName;
  final String statusLabel;
  final double progress;
  final VoidCallback onRestore;
  final VoidCallback onCancelOrDone;
  final bool sending;
  final bool padBottomSafeArea;

  const TransferMiniPanel({
    super.key,
    required this.title,
    required this.peerDevice,
    required this.peerName,
    required this.statusLabel,
    required this.progress,
    required this.onRestore,
    required this.onCancelOrDone,
    required this.sending,
    this.padBottomSafeArea = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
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
                        peerDevice != null && peerName != null
                            ? SessionPeerHeader(
                                device: peerDevice!,
                                displayName: peerName!,
                                avatarSize: 32,
                              )
                            : Text(title, style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 4),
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
                        CustomProgressBar(progress: progress, borderRadius: 999, minHeight: 7),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: sending ? t.general.cancel : t.general.done,
                  onPressed: onCancelOrDone,
                  icon: Icon(
                    sending ? Icons.close_rounded : Icons.check_circle_rounded,
                    color: sending ? colorScheme.onSurfaceVariant : colorScheme.primary,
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
