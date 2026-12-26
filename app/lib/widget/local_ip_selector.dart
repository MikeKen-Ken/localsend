import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';

/// Formats a local IP address with an optional Hotspot or IPv6 tag.
String formatLocalIpLabel(String ip) {
  if (isWindowsHotspotIp(ip)) {
    return '$ip (${t.dialogs.qr.hotspotTag})';
  }
  if (isGlobalUnicastIpv6(ip)) {
    return '$ip (IPv6)';
  }
  return ip;
}

/// Adaptive IP selector that displays compact ChoiceChips for up to 3 short IPv4 addresses,
/// and falls back to a space-saving dropdown when many IPs or long IPv6 addresses are present.
class LocalIpSelector extends StatelessWidget {
  final List<String> localIps;
  final int selectedIpIndex;
  final ValueChanged<int> onSelectIp;
  final Key? dropdownKey;
  final bool forceDropdown;

  const LocalIpSelector({
    super.key,
    required this.localIps,
    required this.selectedIpIndex,
    required this.onSelectIp,
    this.dropdownKey,
    this.forceDropdown = false,
  });

  @override
  Widget build(BuildContext context) {
    if (localIps.length <= 1) {
      return const SizedBox.shrink();
    }

    final safeIdx = selectedIpIndex.clamp(0, localIps.length - 1);
    final useChips = !forceDropdown && localIps.length <= 3 && !localIps.any(isIpv6Address);

    if (useChips) {
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: localIps.asMap().entries.map((entry) {
          return ChoiceChip(
            label: Text(
              formatLocalIpLabel(entry.value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            selected: entry.key == safeIdx,
            onSelected: (_) => onSelectIp(entry.key),
          );
        }).toList(),
      );
    }

    return DropdownButtonFormField<int>(
      key: dropdownKey,
      initialValue: safeIdx,
      isDense: true,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: t.dialogs.qr.selectIp,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      items: [
        for (var i = 0; i < localIps.length; i++)
          DropdownMenuItem<int>(
            value: i,
            child: Text(
              formatLocalIpLabel(localIps[i]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        if (value != null && value != safeIdx) {
          onSelectIp(value);
        }
      },
    );
  }
}
