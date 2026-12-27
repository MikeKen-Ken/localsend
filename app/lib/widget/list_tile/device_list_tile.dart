import 'package:common/model/device.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/widget/custom_progress_bar.dart';
import 'package:localsend_app/widget/device_avatar.dart';
import 'package:localsend_app/widget/device_bage.dart';
import 'package:localsend_app/widget/list_tile/custom_list_tile.dart';

class DeviceListTile extends StatelessWidget {
  final Device device;
  final bool isFavorite;

  /// If not null, this name is used instead of [Device.alias].
  /// This is the case when the device is marked as favorite.
  final String? nameOverride;

  final String? info;
  final double? progress;
  final VoidCallback? onTap;
  final VoidCallback? onFavoriteTap;
  final VoidCallback? onPasteSend;
  final bool useLocalAvatarFile;
  final int localAvatarRevision;

  const DeviceListTile({
    required this.device,
    this.isFavorite = false,
    this.nameOverride,
    this.info,
    this.progress,
    this.onTap,
    this.onFavoriteTap,
    this.onPasteSend,
    this.useLocalAvatarFile = false,
    this.localAvatarRevision = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final badgeBg = isLight ? colorScheme.primaryContainer.withValues(alpha: 0.65) : colorScheme.surfaceContainerHighest;
    final badgeFg = isLight ? colorScheme.onPrimaryContainer : colorScheme.onSurfaceVariant;
    final Widget? trailing;
    if (onPasteSend != null || onFavoriteTap != null) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onPasteSend != null)
            IconButton(
              key: ValueKey('device-paste-send-${device.fingerprint}'),
              tooltip: t.sendTab.quickPasteSend,
              icon: Icon(
                Icons.content_paste_go_rounded,
                color: colorScheme.primary,
              ),
              onPressed: onPasteSend,
            ),
          if (onFavoriteTap != null)
            IconButton(
              icon: Icon(
                isFavorite ? Icons.favorite : Icons.favorite_border,
                color: isFavorite ? colorScheme.primary : colorScheme.onSurfaceVariant,
              ),
              onPressed: onFavoriteTap,
            ),
        ],
      );
    } else {
      trailing = null;
    }

    return CustomListTile(
      icon: DeviceAvatar(
        key: ValueKey('avatar-${device.fingerprint}'),
        device: device,
        useLocalAvatarFile: useLocalAvatarFile,
        localAvatarRevision: localAvatarRevision,
      ),
      title: Text(nameOverride ?? device.alias, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      trailing: trailing,
      subTitle: Wrap(
        runSpacing: 8,
        spacing: 8,
        children: [
          if (info != null)
            Text(info!, style: TextStyle(color: colorScheme.onSurfaceVariant))
          else if (progress != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: CustomProgressBar(progress: progress!),
            )
          else ...[
            if (device.ip != null)
              DeviceBadge(
                backgroundColor: badgeBg,
                foregroundColor: badgeFg,
                label: 'LAN • HTTP',
              )
            else
              DeviceBadge(
                backgroundColor: badgeBg,
                foregroundColor: badgeFg,
                label: 'WebRTC',
              ),
            if (device.deviceModel != null)
              DeviceBadge(
                backgroundColor: badgeBg,
                foregroundColor: badgeFg,
                label: device.deviceModel!,
              ),
          ],
        ],
      ),
      onTap: onTap,
    );
  }
}
