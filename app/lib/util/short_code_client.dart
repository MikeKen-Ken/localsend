import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:common/constants.dart';
import 'package:common/model/device.dart';
import 'package:localsend_app/provider/network/server/controller/short_code_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/short_code_guard.dart';

enum ShortCodeTargetMode {
  send,
  receive,
  workspace,
}

enum ShortCodeResolveStatus {
  matched,
  notFound,
  invalidCode,
  cooldown,
  ipBlocked,
  expired,
  consumed,
  networkError,
}

class ParsedDirectLink {
  final ShortCodeTargetMode mode;
  final String scheme;
  final String host;
  final int port;
  final String token;
  final String? pin;

  const ParsedDirectLink({
    required this.mode,
    required this.scheme,
    required this.host,
    required this.port,
    required this.token,
    this.pin,
  });
}

class ShortCodeResolveResult {
  final ShortCodeResolveStatus status;
  final ShortCodeTargetMode? mode;
  final String? scheme;
  final String? host;
  final int? port;
  final int? httpPort;
  final String? token;
  final bool requirePin;
  final String? alias;
  final int? remainingAttempts;
  final bool isPostCooldown;
  final int? retryAfterSeconds;
  final String? message;

  const ShortCodeResolveResult({
    required this.status,
    this.mode,
    this.scheme,
    this.host,
    this.port,
    this.httpPort,
    this.token,
    this.requirePin = false,
    this.alias,
    this.remainingAttempts,
    this.isPostCooldown = false,
    this.retryAfterSeconds,
    this.message,
  });
}

class _Endpoint {
  final String scheme;
  final String host;
  final int port;

  const _Endpoint(this.scheme, this.host, this.port);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _Endpoint && scheme == other.scheme && host == other.host && port == other.port;

  @override
  int get hashCode => Object.hash(scheme, host, port);
}

class _InfoProbeResult {
  final _Endpoint endpoint;
  final bool active;
  final String? reason;
  final bool networkError;

  const _InfoProbeResult({
    required this.endpoint,
    required this.active,
    this.reason,
    this.networkError = false,
  });
}

class ShortCodeClient {
  HttpClient _createClient(String scheme, Duration timeout) {
    final client = HttpClient()..connectionTimeout = timeout;
    if (scheme == 'https') {
      client.badCertificateCallback = (_, __, ___) => true;
    }
    return client;
  }

  /// Parses either a Web Share URL (`/?token=...`) or a Web Receive URL (`/web-receive?token=...`).
  static ParsedDirectLink? tryParseDirectLink(String input) {
    try {
      final uri = Uri.parse(input.trim());
      if (uri.scheme != 'http' && uri.scheme != 'https') {
        return null;
      }
      if (uri.host.isEmpty) {
        return null;
      }
      final token = uri.queryParameters['token'];
      if (token == null || token.isEmpty) {
        return null;
      }

      final port = uri.hasPort ? uri.port : defaultPort;
      final pin = uri.queryParameters['pin'];
      if (uri.path == webReceivePageRoute) {
        return ParsedDirectLink(
          mode: ShortCodeTargetMode.receive,
          scheme: uri.scheme,
          host: uri.host,
          port: port,
          token: token,
          pin: pin,
        );
      }
      if (uri.path == webWorkspacePageRoute) {
        return ParsedDirectLink(
          mode: ShortCodeTargetMode.workspace,
          scheme: uri.scheme,
          host: uri.host,
          port: port,
          token: token,
          pin: pin,
        );
      }
      if (uri.path.isEmpty || uri.path == '/') {
        return ParsedDirectLink(
          mode: ShortCodeTargetMode.send,
          scheme: uri.scheme,
          host: uri.host,
          port: port,
          token: token,
          pin: pin,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<_InfoProbeResult> _probeInfo(
    _Endpoint endpoint, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final client = _createClient(endpoint.scheme, timeout);
    try {
      final cleanHost = _cleanUriHost(endpoint.host);
      final uri = Uri(
        scheme: endpoint.scheme,
        host: cleanHost,
        port: endpoint.port,
        path: shortCodeInfoRoute,
      );
      final req = await client.getUrl(uri).timeout(timeout);
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final json = _tryDecodeMap(body);
      if (res.statusCode == 200 && json?['active'] == true) {
        return _InfoProbeResult(endpoint: endpoint, active: true);
      }
      return _InfoProbeResult(
        endpoint: endpoint,
        active: false,
        reason: json?['reason'] as String?,
      );
    } on TimeoutException {
      return _InfoProbeResult(endpoint: endpoint, active: false, networkError: true);
    } on SocketException {
      return _InfoProbeResult(endpoint: endpoint, active: false, networkError: true);
    } on HttpException {
      return _InfoProbeResult(endpoint: endpoint, active: false, networkError: true);
    } catch (_) {
      return _InfoProbeResult(endpoint: endpoint, active: false, networkError: true);
    } finally {
      client.close(force: true);
    }
  }

  /// Resolves a 6-digit [code] against a specific `(scheme, host, port)`.
  Future<ShortCodeResolveResult> resolveOnHost({
    required String scheme,
    required String host,
    required int port,
    required String code,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final normalized = normalizeShortCode(code) ?? code.trim();
    final client = _createClient(scheme, timeout);
    try {
      final cleanHost = _cleanUriHost(host);
      final uri = Uri(
        scheme: scheme,
        host: cleanHost,
        port: port,
        path: shortCodeResolveRoute,
      );
      final req = await client.postUrl(uri).timeout(timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'code': normalized}));
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      final json = _tryDecodeMap(body) ?? const <String, dynamic>{};

      if (res.statusCode == 200) {
        final modeStr = json['mode'] as String?;
        final mode = switch (modeStr) {
          'receive' => ShortCodeTargetMode.receive,
          'workspace' => ShortCodeTargetMode.workspace,
          _ => ShortCodeTargetMode.send,
        };
        return ShortCodeResolveResult(
          status: ShortCodeResolveStatus.matched,
          mode: mode,
          scheme: scheme,
          host: host,
          port: port,
          httpPort: (json['httpPort'] as num?)?.toInt(),
          token: json['token'] as String?,
          requirePin: json['requirePin'] == true,
          alias: json['alias'] as String?,
        );
      }

      final reason = json['reason'] as String?;
      final message = json['message'] as String?;

      if (res.statusCode == 401) {
        return ShortCodeResolveResult(
          status: ShortCodeResolveStatus.invalidCode,
          scheme: scheme,
          host: host,
          port: port,
          remainingAttempts: (json['remainingAttempts'] as num?)?.toInt(),
          isPostCooldown: json['isPostCooldown'] == true,
          message: message,
        );
      }

      if (res.statusCode == 429) {
        if (reason == 'ip_blocked') {
          return ShortCodeResolveResult(
            status: ShortCodeResolveStatus.ipBlocked,
            scheme: scheme,
            host: host,
            port: port,
            message: message,
          );
        }
        return ShortCodeResolveResult(
          status: ShortCodeResolveStatus.cooldown,
          scheme: scheme,
          host: host,
          port: port,
          retryAfterSeconds: (json['retryAfterSeconds'] as num?)?.toInt() ?? kShortCodeCooldownDuration.inSeconds,
          message: message,
        );
      }

      if (res.statusCode == 403) {
        if (reason == 'expired') {
          return ShortCodeResolveResult(status: ShortCodeResolveStatus.expired, message: message);
        }
        if (reason == 'consumed') {
          return ShortCodeResolveResult(status: ShortCodeResolveStatus.consumed, message: message);
        }
      }

      return ShortCodeResolveResult(
        status: ShortCodeResolveStatus.notFound,
        message: message,
      );
    } on TimeoutException catch (e) {
      return ShortCodeResolveResult(status: ShortCodeResolveStatus.networkError, message: e.message);
    } on SocketException catch (e) {
      return ShortCodeResolveResult(status: ShortCodeResolveStatus.networkError, message: e.message);
    } on HttpException catch (e) {
      return ShortCodeResolveResult(status: ShortCodeResolveStatus.networkError, message: e.message);
    } finally {
      client.close(force: true);
    }
  }

  /// Discovers active short-code hosts among [devices] (via read-only info probe first),
  /// then submits [code] to active hosts to avoid false failures on idle devices.
  Future<ShortCodeResolveResult> resolveAcrossDevices({
    required List<Device> devices,
    required String code,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final seenFingerprints = <String>{};
    final endpoints = <_Endpoint>[];
    for (final device in devices) {
      final ip = device.ip;
      if (ip == null || ip.isEmpty || device.port <= 0) {
        continue;
      }
      final key = device.fingerprint.isNotEmpty ? device.fingerprint : '$ip:${device.port}';
      if (seenFingerprints.add(key)) {
        endpoints.add(_Endpoint(device.https ? 'https' : 'http', ip, device.port));
      }
    }

    if (endpoints.isEmpty) {
      return const ShortCodeResolveResult(status: ShortCodeResolveStatus.notFound);
    }

    return _probeAndResolveEndpoints(endpoints: endpoints, code: code, timeout: timeout);
  }

  /// Resolves [code] against a user-entered [targetInput] such as `#105`, `105`,
  /// `192.168.1.105`, `192.168.1.105:53318`, or `http(s)://host:port`.
  Future<ShortCodeResolveResult> resolveManualTarget({
    required String targetInput,
    required List<String> localIps,
    required int defaultServerPort,
    required bool defaultHttps,
    required String code,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final endpoints = _buildManualEndpoints(
      targetInput: targetInput,
      localIps: localIps,
      defaultServerPort: defaultServerPort,
      defaultHttps: defaultHttps,
    );

    if (endpoints.isEmpty) {
      return const ShortCodeResolveResult(status: ShortCodeResolveStatus.notFound);
    }

    return _probeAndResolveEndpoints(endpoints: endpoints, code: code, timeout: timeout);
  }

  Future<ShortCodeResolveResult> _probeAndResolveEndpoints({
    required List<_Endpoint> endpoints,
    required String code,
    required Duration timeout,
  }) async {
    final infoResults = await Future.wait(
      endpoints.map((ep) => _probeInfo(ep, timeout: timeout)),
    );

    final activeEndpoints = infoResults.where((r) => r.active).map((r) => r.endpoint).toList();
    if (activeEndpoints.isEmpty) {
      if (infoResults.any((r) => r.reason == 'expired')) {
        return const ShortCodeResolveResult(status: ShortCodeResolveStatus.expired);
      }
      if (infoResults.any((r) => r.reason == 'consumed')) {
        return const ShortCodeResolveResult(status: ShortCodeResolveStatus.consumed);
      }
      if (infoResults.every((r) => r.networkError)) {
        return const ShortCodeResolveResult(status: ShortCodeResolveStatus.networkError);
      }
      return const ShortCodeResolveResult(status: ShortCodeResolveStatus.notFound);
    }

    final resolveResults = await Future.wait(
      activeEndpoints.map(
        (ep) => resolveOnHost(
          scheme: ep.scheme,
          host: ep.host,
          port: ep.port,
          code: code,
          timeout: timeout,
        ),
      ),
    );

    return _pickBestResolveResult(resolveResults);
  }

  ShortCodeResolveResult _pickBestResolveResult(List<ShortCodeResolveResult> results) {
    for (final res in results) {
      if (res.status == ShortCodeResolveStatus.matched) {
        return res;
      }
    }

    int priority(ShortCodeResolveStatus status) {
      return switch (status) {
        ShortCodeResolveStatus.matched => 7,
        ShortCodeResolveStatus.cooldown => 6,
        ShortCodeResolveStatus.ipBlocked => 5,
        ShortCodeResolveStatus.invalidCode => 4,
        ShortCodeResolveStatus.expired => 3,
        ShortCodeResolveStatus.consumed => 2,
        ShortCodeResolveStatus.notFound => 1,
        ShortCodeResolveStatus.networkError => 0,
      };
    }

    results.sort((a, b) => priority(b.status).compareTo(priority(a.status)));
    return results.first;
  }

  List<_Endpoint> _buildManualEndpoints({
    required String targetInput,
    required List<String> localIps,
    required int defaultServerPort,
    required bool defaultHttps,
  }) {
    final trimmed = targetInput.trim();
    if (trimmed.isEmpty) {
      return const [];
    }

    final endpoints = <_Endpoint>[];
    void addUnique(String scheme, String host, int port) {
      final ep = _Endpoint(scheme, host, port);
      if (!endpoints.contains(ep)) {
        endpoints.add(ep);
      }
    }

    final tailMatch = RegExp(r'^#?(\d{1,3})$').firstMatch(trimmed);
    if (tailMatch != null) {
      final tail = int.tryParse(tailMatch.group(1)!);
      if (tail == null || tail < 0 || tail > 255) {
        return const [];
      }
      final prefixes = localIps
          .where((ip) => ip.contains('.') && !ip.contains(':'))
          .map((ip) => ip.split('.').take(3).join('.'))
          .toSet();
      for (final prefix in prefixes) {
        final host = '$prefix.$tail';
        _appendDefaultPortCandidates(addUnique, host, defaultServerPort, defaultHttps);
      }
      return endpoints;
    }

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || uri.host.isEmpty) {
        return const [];
      }
      if (uri.hasPort) {
        addUnique(uri.scheme, uri.host, uri.port);
      } else {
        addUnique(uri.scheme, uri.host, defaultServerPort);
        if (uri.scheme == 'http') {
          addUnique('http', uri.host, defaultServerPort + 1);
        }
      }
      return endpoints;
    }

    final bareIp = stripIpv6ZoneId(trimmed);
    if (bareIp.contains(':') && !bareIp.startsWith('[') && InternetAddress.tryParse(bareIp)?.type == InternetAddressType.IPv6) {
      _appendDefaultPortCandidates(addUnique, bareIp, defaultServerPort, defaultHttps);
      return endpoints;
    }

    final hostPortUri = Uri.tryParse('http://$trimmed');
    if (hostPortUri == null || hostPortUri.host.isEmpty) {
      return const [];
    }

    final parsedHost = _cleanUriHost(hostPortUri.host);
    if (hostPortUri.hasPort) {
      addUnique('http', parsedHost, hostPortUri.port);
      if (defaultHttps) {
        addUnique('https', parsedHost, hostPortUri.port);
      }
    } else {
      _appendDefaultPortCandidates(addUnique, parsedHost, defaultServerPort, defaultHttps);
    }

    return endpoints;
  }

  String _cleanUriHost(String rawHost) {
    var clean = stripIpv6ZoneId(rawHost.trim());
    if (clean.startsWith('[') && clean.endsWith(']') && clean.length >= 2) {
      clean = clean.substring(1, clean.length - 1);
    }
    return stripIpv6ZoneId(clean);
  }

  void _appendDefaultPortCandidates(
    void Function(String scheme, String host, int port) addUnique,
    String host,
    int defaultServerPort,
    bool defaultHttps,
  ) {
    if (defaultHttps) {
      addUnique('https', host, defaultServerPort);
      if (defaultServerPort + 1 <= 65535) {
        addUnique('http', host, defaultServerPort + 1);
      }
      addUnique('http', host, defaultServerPort);
    } else {
      addUnique('http', host, defaultServerPort);
      if (defaultServerPort + 1 <= 65535) {
        addUnique('http', host, defaultServerPort + 1);
      }
    }
  }

  Map<String, dynamic>? _tryDecodeMap(String body) {
    if (body.trim().isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
