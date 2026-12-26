import 'dart:io';

import 'package:collection/collection.dart';

extension StringIpExt on String {
  String get visualId {
    if (contains(':')) {
      final clean = stripIpv6ZoneId(this);
      final nonEmpty = clean.split(':').where((part) => part.isNotEmpty).toList();
      if (nonEmpty.isNotEmpty) {
        return nonEmpty.last;
      }
      return clean;
    }
    return split('.').last;
  }
}

/// Formats local [localIps] into concise `#visualId` labels for header pills and receive status.
///
/// Prefers IPv4 addresses when present so multiple global IPv6 privacy addresses do not flood
/// narrow mobile headers, and caps the displayed count with a `+N` suffix.
String formatLocalVisualIds(List<String> localIps, {int maxCount = 2}) {
  if (localIps.isEmpty || maxCount <= 0) {
    return '';
  }

  final ipv4 = localIps.where((ip) => !isIpv6Address(ip)).toList();
  final useIpv4 = ipv4.isNotEmpty;
  final source = useIpv4 ? ipv4 : localIps;
  final effectiveMax = useIpv4 ? maxCount : 1;

  final uniqueIds = source.map((ip) => '#${ip.visualId}').toSet().toList();
  if (uniqueIds.length <= effectiveMax) {
    return uniqueIds.join(' ');
  }
  return '${uniqueIds.take(effectiveMax).join(' ')} +${uniqueIds.length - effectiveMax}';
}

/// Strips optional `%zoneId` from an IPv6 literal (e.g. `fe80::1%12` -> `fe80::1`).
String stripIpv6ZoneId(String ip) {
  final zoneIdx = ip.indexOf('%');
  return zoneIdx >= 0 ? ip.substring(0, zoneIdx) : ip;
}

bool isIpv6Address(String ip) => ip.contains(':');

/// Formats [ip] for URI host interpolation (brackets IPv6 and strips zone IDs per RFC 3986).
String formatHostForUrl(String ip) {
  final clean = stripIpv6ZoneId(ip.trim());
  if (clean.contains(':')) {
    if (clean.startsWith('[') && clean.endsWith(']')) {
      return clean;
    }
    return '[$clean]';
  }
  return clean;
}

/// Formats `host:port` or `[ipv6]:port` per RFC 3986.
String formatHostPort(String ip, int port) {
  return '${formatHostForUrl(ip)}:$port';
}

/// Returns true for global unicast IPv6 (`2000::/3`), excluding Teredo (`2001:0::/32`),
/// 6to4 (`2002::/16`), link-local (`fe80::/10`), ULA (`fc00::/7`), loopback (`::1`),
/// multicast (`ff00::/8`), and IPv4-mapped (`::ffff:0:0/96`) addresses.
bool isGlobalUnicastIpv6(String rawIp) {
  final clean = stripIpv6ZoneId(rawIp.trim());
  if (!clean.contains(':')) {
    return false;
  }

  final parsed = InternetAddress.tryParse(clean);
  if (parsed == null || parsed.type != InternetAddressType.IPv6) {
    return false;
  }

  final bytes = parsed.rawAddress;
  if (bytes.length != 16) {
    return false;
  }

  final firstHextet = (bytes[0] << 8) | bytes[1];
  final secondHextet = (bytes[2] << 8) | bytes[3];

  // Must fall in 2000::/3 (top 3 bits == 001 => 0x2000..0x3FFF)
  if ((firstHextet & 0xE000) != 0x2000) {
    return false;
  }

  // Exclude Teredo (2001:0000::/32)
  if (firstHextet == 0x2001 && secondHextet == 0x0000) {
    return false;
  }

  // Exclude 6to4 (2002::/16)
  if (firstHextet == 0x2002) {
    return false;
  }

  return true;
}

/// Returns true if [rawIp] is a loopback, link-local, RFC 1918 LAN, CGNAT/Tailscale,
/// or IPv6 ULA/link-local address; returns false for external public IPv4/IPv6 addresses.
bool isPrivateOrLanIp(String rawIp) {
  final clean = stripIpv6ZoneId(rawIp.trim());
  final parsed = InternetAddress.tryParse(clean);
  if (parsed == null) {
    return false;
  }

  final bytes = parsed.rawAddress;
  if (parsed.type == InternetAddressType.IPv4 && bytes.length == 4) {
    final a = bytes[0];
    final b = bytes[1];
    if (a == 127) return true; // Loopback
    if (a == 10) return true; // RFC 1918
    if (a == 172 && b >= 16 && b <= 31) return true; // RFC 1918
    if (a == 192 && b == 168) return true; // RFC 1918
    if (a == 169 && b == 254) return true; // Link-local
    if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT / Tailscale
    if (a == 0) return true; // Unspecified
    return false;
  }

  if (parsed.type == InternetAddressType.IPv6 && bytes.length == 16) {
    if (parsed.isLoopback || parsed.isLinkLocal || parsed.isMulticast) {
      return true;
    }

    // Handle IPv4-mapped IPv6 ::ffff:a.b.c.d
    final isV4Mapped = bytes.sublist(0, 10).every((b) => b == 0) && bytes[10] == 0xFF && bytes[11] == 0xFF;
    if (isV4Mapped) {
      return isPrivateOrLanIp('${bytes[12]}.${bytes[13]}.${bytes[14]}.${bytes[15]}');
    }

    final firstByte = bytes[0];
    // ULA fc00::/7
    if ((firstByte & 0xFE) == 0xFC) {
      return true;
    }
    // Link-local fe80::/10
    final firstHextet = (bytes[0] << 8) | bytes[1];
    if ((firstHextet & 0xFFC0) == 0xFE80) {
      return true;
    }
    return false;
  }

  return false;
}

/// Normalizes [rawIp] into a rate-limit bucket key.
///
/// External public IPv6 addresses are grouped by `/64` prefix so rotating interface
/// identifiers within the same allocation cannot bypass per-client rate limiting.
String rateLimitKeyForIp(String rawIp) {
  final clean = stripIpv6ZoneId(rawIp.trim());
  final parsed = InternetAddress.tryParse(clean);
  if (parsed == null) {
    return clean;
  }

  final bytes = parsed.rawAddress;
  if (parsed.type == InternetAddressType.IPv6 && bytes.length == 16) {
    final isV4Mapped = bytes.sublist(0, 10).every((b) => b == 0) && bytes[10] == 0xFF && bytes[11] == 0xFF;
    if (isV4Mapped) {
      return '${bytes[12]}.${bytes[13]}.${bytes[14]}.${bytes[15]}';
    }
    if (!isPrivateOrLanIp(clean)) {
      String hextet(int offset) => ((bytes[offset] << 8) | bytes[offset + 1]).toRadixString(16).padLeft(4, '0');
      return '${hextet(0)}:${hextet(2)}:${hextet(4)}:${hextet(6)}::/64';
    }
  }

  return clean;
}

class IpHelper {
  /// Sorts Ip addresses with first being the most likely primary local address
  /// Currently,
  /// - sorts ending with ".1" last
  /// - primary is always first
  static List<String> rankIpAddresses(List<String> addresses, String primary) {
    return addresses.sorted((a, b) {
      int scoreA = a == primary ? 10 : (a.endsWith('.1') ? 0 : 1);
      int scoreB = b == primary ? 10 : (b.endsWith('.1') ? 0 : 1);
      return scoreB.compareTo(scoreA);
    });
  }
}
