import 'dart:async';
import 'dart:convert';
import 'dart:io';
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

      final handler = routes._routes[Route(method, request.uri.path)] ??
          (method == HttpMethod.get ? routes._fallbackGet : null);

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

class SimpleServerRouteBuilder {
  final Map<Route, HttpRequestHandler> _routes = {};
  HttpRequestHandler? _fallbackGet;

  void addRoute(HttpMethod method, String path, HttpRequestHandler handler) {
    _routes[Route(
          method,
          path,
        )] =
        handler;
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
    response
      ..statusCode = code
      ..headers.contentType = ContentType.parse(type)
      ..write(await rootBundle.loadString(asset));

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
