import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/user_agent_analyzer.dart';
import 'package:logging/logging.dart';

final _serverLogger = Logger('SimpleServer');
final Expando<String> _trustedProxySecretByRequest = Expando<String>('trustedProxySecret');

const kProxySecretHeader = 'x-pulsedrop-proxy-secret';
const kProxyClientIpHeader = 'x-pulsedrop-client-ip';
const kProxyClientProtoHeader = 'x-pulsedrop-client-proto';

final Random _cspNonceRandom = Random.secure();
final RegExp _scriptTagRegex = RegExp(r'<script(?=[>\s])', caseSensitive: false);

String _generateCspNonce() {
  final bytes = Uint8List(16);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = _cspNonceRandom.nextInt(256);
  }
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// Splits multi-value / comma-joined HTTP header values into normalized lowercase tokens.
List<String> parseHeaderTokens(HttpRequest request, String headerName) {
  final rawValues = request.headers[headerName];
  if (rawValues == null || rawValues.isEmpty) {
    return const [];
  }
  final tokens = <String>[];
  for (final raw in rawValues) {
    for (final part in raw.split(',')) {
      final token = part.trim().toLowerCase();
      if (token.isNotEmpty) {
        tokens.add(token);
      }
    }
  }
  return tokens;
}

/// Returns true when `Sec-Fetch-Site` contains `cross-site` or any non-same-origin/site/none token.
bool isCrossSiteFetchRequest(HttpRequest request) {
  final tokens = parseHeaderTokens(request, 'sec-fetch-site');
  if (tokens.isEmpty) {
    return false;
  }
  if (tokens.contains('cross-site')) {
    return true;
  }
  const allowedTokens = {'same-origin', 'same-site', 'none'};
  return tokens.any((t) => !allowedTokens.contains(t));
}

/// Safely extracts a single `Content-Type` MIME type without throwing on duplicate or malformed headers.
({String? mimeType, bool invalidOrAmbiguous}) inspectRequestMimeType(HttpRequest request) {
  final rawValues = request.headers[HttpHeaders.contentTypeHeader];
  if (rawValues == null || rawValues.isEmpty) {
    return (mimeType: null, invalidOrAmbiguous: false);
  }
  if (rawValues.length > 1) {
    return (mimeType: null, invalidOrAmbiguous: true);
  }
  try {
    final parsed = ContentType.parse(rawValues.single);
    return (mimeType: parsed.mimeType.toLowerCase(), invalidOrAmbiguous: false);
  } catch (_) {
    return (mimeType: null, invalidOrAmbiguous: true);
  }
}

/// Applies baseline security headers to [response] and, when [isHtml] is true,
/// emits a strict Content-Security-Policy header.
void applySecurityHeaders(HttpResponse response, {bool isHtml = false, String? cspNonce}) {
  response.headers
    ..set('x-content-type-options', 'nosniff')
    ..set('referrer-policy', 'no-referrer')
    ..set('x-frame-options', 'DENY');
  if (isHtml) {
    final scriptSrc = cspNonce != null ? "'self' 'nonce-$cspNonce'" : "'self'";
    response.headers.set(
      'content-security-policy',
      "default-src 'self'; script-src $scriptSrc; style-src 'self' 'unsafe-inline'; img-src 'self' data: https:; connect-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self'",
    );
  }
}

/// Sends an HTML response with baseline security headers, a per-response CSP
/// nonce injected into inline `<script>` tags, and strict CSP.
Future<void> respondHtmlWithSecurityHeaders(
  HttpRequest request,
  int statusCode,
  String htmlBody, {
  bool noStore = true,
}) async {
  String? nonce;
  var bodyToWrite = htmlBody;
  if (_scriptTagRegex.hasMatch(htmlBody)) {
    nonce = _generateCspNonce();
    bodyToWrite = htmlBody.replaceAllMapped(
      _scriptTagRegex,
      (m) => '${m.group(0)} nonce="$nonce"',
    );
  }

  applySecurityHeaders(request.response, isHtml: true, cspNonce: nonce);
  request.response
    ..statusCode = statusCode
    ..headers.contentType = ContentType.html;
  if (noStore) {
    request.response.headers.set('cache-control', 'no-store');
  }
  request.response.write(bodyToWrite);
  await request.response.close();
}

/// Binds an [HttpServer] on IPv4+IPv6 dual-stack (`anyIPv6` with `v6Only: false`),
/// falling back cleanly to IPv4-only if the OS disables IPv6.
Future<HttpServer> bindDualStackHttpServer({
  required int port,
  SecurityContext? securityContext,
  InternetAddress? addressOverride,
}) async {
  if (addressOverride != null) {
    return securityContext == null
        ? HttpServer.bind(addressOverride, port)
        : HttpServer.bindSecure(addressOverride, port, securityContext);
  }

  try {
    return securityContext == null
        ? await HttpServer.bind(InternetAddress.anyIPv6, port, v6Only: false)
        : await HttpServer.bindSecure(InternetAddress.anyIPv6, port, securityContext, v6Only: false);
  } on SocketException catch (e) {
    _serverLogger.warning('Dual-stack IPv6 bind failed on port $port ($e); falling back to IPv4');
    return securityContext == null
        ? await HttpServer.bind(InternetAddress.anyIPv4, port)
        : await HttpServer.bindSecure(InternetAddress.anyIPv4, port, securityContext);
  }
}

/// A very light layer on top of the HttpServer class.
class SimpleServer {
  final HttpServer _server;

  SimpleServer.start({
    required HttpServer server,
    required SimpleServerRouteBuilder routes,
    String? trustedProxySecret,
  }) : _server = server {
    _server.listen((request) async {
      applySecurityHeaders(request.response);
      if (trustedProxySecret != null && trustedProxySecret.isNotEmpty) {
        _trustedProxySecretByRequest[request] = trustedProxySecret;
      }

      final method = HttpMethod.values.firstWhereOrNull((e) => e.methodName == request.method);
      if (method == null) {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        request.response.write('Method not allowed');
        await request.response.flush();
        await request.response.close();
        return;
      }

      final routeEntry = routes._routes[Route(method, request.uri.path)];

      if (method == HttpMethod.post) {
        try {
          if (isCrossSiteFetchRequest(request)) {
            await request.respondJson(HttpStatus.forbidden, message: 'Cross-site request blocked.');
            return;
          }

          final ct = inspectRequestMimeType(request);
          if (ct.invalidOrAmbiguous ||
              ct.mimeType == 'application/x-www-form-urlencoded' ||
              ct.mimeType == 'multipart/form-data' ||
              ct.mimeType == 'text/plain') {
            await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Unsupported Content-Type.');
            return;
          }

          if (routeEntry != null && routeEntry.requireJson && ct.mimeType != 'application/json') {
            await request.respondJson(HttpStatus.unsupportedMediaType, message: 'Content-Type must be application/json.');
            return;
          }
        } catch (e, st) {
          _serverLogger.warning('Rejected malformed POST headers for ${request.uri.path}', e, st);
          try {
            await request.respondJson(HttpStatus.badRequest, message: 'Malformed request headers.');
          } catch (_) {}
          return;
        }
      }

      final handler = routeEntry?.handler ?? (method == HttpMethod.get ? routes._fallbackGet : null);

      if (handler != null) {
        try {
          await handler.call(request);
        } catch (e, st) {
          _serverLogger.severe('Unhandled exception in route ${request.method} ${request.uri.path}', e, st);
          try {
            request.response.statusCode = HttpStatus.internalServerError;
            await request.response.close();
          } catch (_) {}
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('Not found');
        await request.response.flush();
        await request.response.close();
      }
    });
  }

  Future<void> close() async {
    await _server.close(force: true);
  }
}

typedef HttpRequestHandler = FutureOr<void> Function(HttpRequest request);

enum HttpMethod {
  get('GET'),
  head('HEAD'),
  post('POST');

  const HttpMethod(this.methodName);

  final String methodName;
}

class Route {
  final HttpMethod method;
  final String path;

  Route(this.method, this.path);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is Route && other.method == method && other.path == path;
  }

  @override
  int get hashCode => method.hashCode ^ path.hashCode;
}

class _RouteEntry {
  final HttpRequestHandler handler;
  final bool requireJson;

  const _RouteEntry(this.handler, {this.requireJson = false});
}

class SimpleServerRouteBuilder {
  final Map<Route, _RouteEntry> _routes = {};
  HttpRequestHandler? _fallbackGet;

  void addRoute(HttpMethod method, String path, HttpRequestHandler handler, {bool requireJson = false}) {
    _routes[Route(
          method,
          path,
        )] =
        _RouteEntry(handler, requireJson: requireJson);
  }

  void get(String path, HttpRequestHandler handler) {
    addRoute(HttpMethod.get, path, handler);
  }

  void head(String path, HttpRequestHandler handler) {
    addRoute(HttpMethod.head, path, handler);
  }

  void post(String path, HttpRequestHandler handler) {
    addRoute(HttpMethod.post, path, handler);
  }

  void postJson(String path, HttpRequestHandler handler) {
    addRoute(HttpMethod.post, path, handler, requireJson: true);
  }

  void fallbackGet(HttpRequestHandler handler) {
    _fallbackGet = handler;
  }
}

String _unwrapIpv4Mapped(String rawAddress) {
  const mappedPrefix = '::ffff:';
  final lower = rawAddress.toLowerCase();
  if (lower.startsWith(mappedPrefix)) {
    final v4Part = rawAddress.substring(mappedPrefix.length);
    if (InternetAddress.tryParse(v4Part)?.type == InternetAddressType.IPv4) {
      return v4Part;
    }
  }
  return rawAddress;
}

extension RequestExt on HttpRequest {
  Future<String> readAsString() async {
    return utf8.decodeStream(this);
  }

  /// Streams request body up to [maxBytes], immediately flushing a 413 response
  /// before canceling the request stream if the payload exceeds [maxBytes].
  Future<Uint8List?> readBytesBoundedOrRespond413(
    int maxBytes, {
    String? tooLargeMessage,
  }) async {
    Future<void> rejectTooLarge() async {
      response.persistentConnection = false;
      response.headers.set(HttpHeaders.connectionHeader, 'close');
      response.statusCode = HttpStatus.requestEntityTooLarge;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'message': tooLargeMessage ?? 'Chunk exceeds maximum size of $maxBytes bytes.',
        }),
      );
      await response.flush();
      await response.close();
    }

    if (contentLength > maxBytes) {
      await rejectTooLarge();
      return null;
    }

    final completer = Completer<Uint8List?>();
    final builder = BytesBuilder(copy: false);
    var total = 0;
    var rejected = false;
    late final StreamSubscription<Uint8List> sub;

    sub = listen(
      (chunk) async {
        if (rejected) {
          return;
        }
        total += chunk.length;
        if (total > maxBytes) {
          rejected = true;
          sub.pause();
          try {
            await rejectTooLarge();
          } catch (_) {}
          unawaited(sub.cancel());
          if (!completer.isCompleted) {
            completer.complete(null);
          }
          return;
        }
        builder.add(chunk);
      },
      onDone: () {
        if (!rejected && !completer.isCompleted) {
          completer.complete(builder.takeBytes());
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!rejected && !completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
      cancelOnError: true,
    );

    return completer.future;
  }

  /// Reads UTF-8 request body up to [maxBytes], returning `null` after sending 413 if exceeded.
  Future<String?> readStringBoundedOrRespond413(
    int maxBytes, {
    String? tooLargeMessage,
  }) async {
    final bytes = await readBytesBoundedOrRespond413(
      maxBytes,
      tooLargeMessage: tooLargeMessage ?? 'Request body exceeds maximum size of $maxBytes bytes.',
    );
    if (bytes == null) {
      return null;
    }
    return utf8.decode(bytes);
  }

  /// Syntax sugar for creating an API response.
  ///
  /// Usage:
  /// respondJson(200, message: 'Hello World')
  Future<void> respondJson(int code, {String? message, Map<String, dynamic>? body}) async {
    response
      ..statusCode = code
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(message != null ? {'message': message} : (body ?? {})));

    await response.close();
  }

  /// Syntax sugar for creating an HTML response.
  ///
  /// Usage:
  /// respondAsset(200, 'assets/web/index.html')
  Future<void> respondAsset(int code, String asset, [String type = 'text/html; charset=utf-8']) async {
    final contentType = ContentType.parse(type);
    final body = await rootBundle.loadString(asset);
    if (contentType.mimeType == 'text/html') {
      await respondHtmlWithSecurityHeaders(this, code, body, noStore: true);
      return;
    }

    response
      ..statusCode = code
      ..headers.contentType = contentType
      ..write(body);

    await response.close();
  }

  bool get _hasTrustedProxyHeaders {
    final expectedSecret = _trustedProxySecretByRequest[this];
    if (expectedSecret == null || expectedSecret.isEmpty) {
      return false;
    }
    final remoteAddr = connectionInfo?.remoteAddress;
    if (remoteAddr == null || !remoteAddr.isLoopback) {
      return false;
    }
    return headers[kProxySecretHeader]?.singleOrNull == expectedSecret;
  }

  /// The verified IP address of the client (supporting trusted loopback Rust proxy headers).
  String get ip {
    if (_hasTrustedProxyHeaders) {
      final forwarded = headers[kProxyClientIpHeader]?.singleOrNull?.trim();
      final normalized = forwarded != null ? stripIpv6ZoneId(forwarded) : '';
      if (normalized.isNotEmpty && InternetAddress.tryParse(normalized) != null) {
        return _unwrapIpv4Mapped(normalized);
      }
    }
    final raw = connectionInfo?.remoteAddress.address;
    if (raw == null || raw.isEmpty) {
      return '';
    }
    return _unwrapIpv4Mapped(stripIpv6ZoneId(raw));
  }

  /// True when the request arrived over HTTPS (either directly or via the Rust TLS terminator).
  bool get isSecureOrigin {
    if (_hasTrustedProxyHeaders) {
      return headers[kProxyClientProtoHeader]?.singleOrNull?.toLowerCase() == 'https';
    }
    return connectionInfo != null && requestedUri.scheme == 'https';
  }

  /// True when the client IP is an external public IPv4/IPv6 address (non-LAN / non-loopback).
  bool get isExternalPublicClient => !isPrivateOrLanIp(ip);

  /// Client's device info parsed from the user agent.
  String get deviceInfo {
    final userAgent = headers['user-agent']?.first;
    if (userAgent == null) {
      return 'Unknown';
    }

    final userAgentAnalyzer = UserAgentAnalyzer();
    final browser = userAgentAnalyzer.getBrowser(userAgent);
    final os = userAgentAnalyzer.getOS(userAgent);
    if (browser != null && os != null) {
      return '$browser ($os)';
    } else if (browser != null) {
      return browser;
    } else if (os != null) {
      return os;
    } else {
      return 'Unknown';
    }
  }
}
