import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:localsend_app/features/avatar/avatar_server_helper.dart';
import 'package:localsend_app/gen/assets.gen.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/server/controller/send_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_receive_controller.dart';
import 'package:localsend_app/provider/network/server/controller/web_workspace_controller.dart';
import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/util/short_code_guard.dart';
import 'package:localsend_app/util/simple_server.dart';

const shortCodeInfoRoute = '/api/localsend/v2/short-code/info';
const shortCodeResolveRoute = '/api/localsend/v2/short-code/resolve';
const webCodePageAsset = 'assets/web/code.html';

enum ShortCodeScope {
  all,
  sendOnly,
  receiveOnly,
  workspaceOnly,
}

final _shortPathRegex = RegExp(r'^/(\d{3}-?\d{3})/?$');

enum _TargetKind { send, receive, workspace }

class _ActiveTargets {
  final bool sendActive;
  final bool receiveActive;
  final bool workspaceActive;
  final String? inactiveReason; // 'expired' | 'consumed' | 'inactive'

  const _ActiveTargets({
    required this.sendActive,
    required this.receiveActive,
    this.workspaceActive = false,
    this.inactiveReason,
  });

  bool get hasAnyActive => sendActive || receiveActive || workspaceActive;
}

/// Handles short-code browser entry (`GET /`, `GET /<6-digit>`) and JSON resolution
/// for both Web Share (send) and Web Receive sessions.
class ShortCodeController {
  final ServerUtils server;
  final Future<String> Function(String assetPath)? _loadAsset;
  final Future<Uint8List> Function(String assetPath)? _loadBinaryAsset;
  final int? Function()? _getHttpSharePort;
  final int? Function()? _getHttpReceivePort;
  final int? Function()? _getHttpWorkspacePort;
  final DateTime Function() _nowProvider;

  ShortCodeController(
    this.server, {
    Future<String> Function(String assetPath)? loadAsset,
    Future<Uint8List> Function(String assetPath)? loadBinaryAsset,
    int? Function()? getHttpSharePort,
    int? Function()? getHttpReceivePort,
    int? Function()? getHttpWorkspacePort,
    DateTime Function()? nowProvider,
  })  : _loadAsset = loadAsset,
        _loadBinaryAsset = loadBinaryAsset,
        _getHttpSharePort = getHttpSharePort,
        _getHttpReceivePort = getHttpReceivePort,
        _getHttpWorkspacePort = getHttpWorkspacePort,
        _nowProvider = nowProvider ?? DateTime.now;

  static Future<Uint8List> _defaultLoadBinaryAsset(String assetPath) async {
    final data = await rootBundle.load(assetPath);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> _handleFaviconGet(HttpRequest request) async {
    final loader = _loadBinaryAsset ?? _defaultLoadBinaryAsset;
    try {
      final bytes = await loader(Assets.img.logo);
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType('image', 'x-icon')
        ..headers.set('cache-control', 'public, max-age=86400')
        ..add(bytes);
      await request.response.close();
    } catch (_) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    }
  }

  Future<void> _respondAsset(
    HttpRequest request,
    int statusCode,
    String assetPath, [
    String contentType = 'text/html; charset=utf-8',
  ]) async {
    final loader = _loadAsset ?? rootBundle.loadString;
    final body = await loader(assetPath);
    final parsedType = ContentType.parse(contentType);
    if (parsedType.mimeType == 'text/html') {
      await respondHtmlWithSecurityHeaders(request, statusCode, body, noStore: true);
      return;
    }
    request.response
      ..statusCode = statusCode
      ..headers.contentType = parsedType
      ..headers.set('cache-control', 'no-store')
      ..write(body);
    await request.response.close();
  }

  _ActiveTargets _inspectTargets(ShortCodeScope scope) {
    final state = server.getStateOrNull();
    final sendState = (scope == ShortCodeScope.all || scope == ShortCodeScope.sendOnly) ? state?.webSendState : null;
    final receiveState = (scope == ShortCodeScope.all || scope == ShortCodeScope.receiveOnly) ? state?.webReceiveState : null;
    final workspaceState = (scope == ShortCodeScope.all || scope == ShortCodeScope.workspaceOnly) ? state?.webWorkspaceState : null;

    final sendActive = sendState != null &&
        !sendState.isInvalid &&
        sendState.shareToken != null &&
        (sendState.shortCode?.isNotEmpty ?? false);
    final receiveActive = receiveState != null &&
        receiveState.isAcceptingNewRequests &&
        receiveState.shortCode.isNotEmpty;
    final workspaceActive = workspaceState != null &&
        workspaceState.isAcceptingRequests &&
        workspaceState.shortCode.isNotEmpty;

    if (sendActive || receiveActive || workspaceActive) {
      return _ActiveTargets(
        sendActive: sendActive,
        receiveActive: receiveActive,
        workspaceActive: workspaceActive,
      );
    }

    final isExpired = (sendState != null && sendState.isExpired) ||
        (receiveState != null && receiveState.isExpired) ||
        (workspaceState != null && workspaceState.isExpired);
    if (isExpired) {
      return const _ActiveTargets(
        sendActive: false,
        receiveActive: false,
        workspaceActive: false,
        inactiveReason: 'expired',
      );
    }

    final isConsumed =
        (sendState != null && sendState.isUsesExhausted) || (receiveState != null && receiveState.isUsesExhausted);
    if (isConsumed) {
      return const _ActiveTargets(
        sendActive: false,
        receiveActive: false,
        workspaceActive: false,
        inactiveReason: 'consumed',
      );
    }

    return const _ActiveTargets(
      sendActive: false,
      receiveActive: false,
      workspaceActive: false,
      inactiveReason: 'inactive',
    );
  }

  void installRoutes({
    required SimpleServerRouteBuilder router,
    required String alias,
    ShortCodeScope scope = ShortCodeScope.all,
  }) {
    router.get('/', (HttpRequest request) async {
      await _handleRootGet(request, scope);
    });

    router.get('/favicon.ico', (HttpRequest request) async {
      await _handleFaviconGet(request);
    });

    router.get(shortCodeInfoRoute, (HttpRequest request) async {
      await _handleInfo(request, alias, scope);
    });

    router.postJson(shortCodeResolveRoute, (HttpRequest request) async {
      await _handleResolvePost(request, alias, scope);
    });

    router.fallbackGet((HttpRequest request) async {
      final match = _shortPathRegex.firstMatch(request.uri.path);
      if (match == null) {
        request.response
          ..statusCode = HttpStatus.notFound
          ..write('Not found');
        await request.response.close();
        return;
      }

      await _handleShortPathGet(request, match.group(1)!, scope);
    });
  }

  Future<void> _handleRootGet(HttpRequest request, ShortCodeScope scope) async {
    final state = server.getStateOrNull();
    final sendState = (scope == ShortCodeScope.all || scope == ShortCodeScope.sendOnly) ? state?.webSendState : null;
    final receiveState = (scope == ShortCodeScope.all || scope == ShortCodeScope.receiveOnly) ? state?.webReceiveState : null;
    final workspaceState = (scope == ShortCodeScope.all || scope == ShortCodeScope.workspaceOnly) ? state?.webWorkspaceState : null;

    if (sendState != null && !sendState.isInvalid) {
      if (sendState.shareToken == null) {
        if (isPublicClassicShareBlocked(sendState, request)) {
          await _respondAsset(request, 403, Assets.web.error403);
          return;
        }
        // Classic "Share via link" mode without token protection.
        await _respondAsset(request, 200, Assets.web.index);
        return;
      }

      final requestToken = request.uri.queryParameters['token'];
      if (requestToken == sendState.shareToken) {
        await _respondAsset(request, 200, Assets.web.index);
        return;
      }

      if (requestToken == null) {
        await _respondAsset(request, 200, webCodePageAsset);
        return;
      }

      await _respondAsset(request, 403, Assets.web.error403);
      return;
    }

    if ((receiveState != null && receiveState.isAcceptingNewRequests) ||
        (workspaceState != null && workspaceState.isAcceptingRequests)) {
      await _respondAsset(request, 200, webCodePageAsset);
      return;
    }

    await _respondAsset(request, 403, Assets.web.error403);
  }

  Future<void> _handleInfo(HttpRequest request, String alias, ShortCodeScope scope) async {
    final targets = _inspectTargets(scope);
    final i18n = _buildWebCodeI18n();

    if (!targets.hasAnyActive) {
      final reason = targets.inactiveReason ?? 'inactive';
      final statusCode = reason == 'inactive' ? HttpStatus.notFound : HttpStatus.forbidden;
      await request.respondJson(
        statusCode,
        body: {
          'active': false,
          'reason': reason,
          'i18n': i18n,
        },
      );
      return;
    }

    final activeCount = (targets.sendActive ? 1 : 0) + (targets.receiveActive ? 1 : 0) + (targets.workspaceActive ? 1 : 0);
    final mode = activeCount > 1
        ? 'both'
        : (targets.sendActive ? 'send' : (targets.receiveActive ? 'receive' : 'workspace'));

    await request.respondJson(
      200,
      body: {
        'active': true,
        'mode': mode,
        'alias': alias,
        'avatarUrl': resolveAvatarUrlForRequest(server, request),
        'i18n': i18n,
      },
    );
  }

  Map<String, String> _buildWebCodeI18n() {
    final codeT = t.webCodePage;
    return {
      'title': codeT.title,
      'sendModeSubtitle': codeT.sendModeSubtitle,
      'receiveModeSubtitle': codeT.receiveModeSubtitle,
      'bothModeSubtitle': codeT.bothModeSubtitle,
      'workspaceModeSubtitle': codeT.workspaceModeSubtitle,
      'inputLabel': codeT.inputLabel,
      'inputHint': codeT.inputHint,
      'submitButton': codeT.submitButton,
      'incompleteCode': codeT.incompleteCode,
      'invalidCode': codeT.invalidCode(n: '{n}'),
      'invalidCodeFinalWarning': codeT.invalidCodeFinalWarning(n: '{n}'),
      'cooldown': codeT.cooldown(seconds: '{seconds}'),
      'ipBlocked': codeT.ipBlocked,
      'expiredError': codeT.expiredError,
      'consumedError': codeT.consumedError,
      'inactiveError': codeT.inactiveError,
    };
  }

  Future<void> _handleResolvePost(HttpRequest request, String alias, ShortCodeScope scope) async {
    if (isCrossSiteFetchRequest(request)) {
      await request.respondJson(HttpStatus.forbidden, message: 'Cross-site request blocked.');
      return;
    }

    String? submittedCode = request.uri.queryParameters['code'];
    final rawBody = await request.readStringBoundedOrRespond413(16 * 1024);
    if (rawBody == null) {
      return;
    }
    try {
      if (rawBody.trim().isNotEmpty) {
        final decoded = jsonDecode(rawBody);
        if (decoded is Map && decoded['code'] != null) {
          submittedCode = decoded['code'].toString();
        }
      }
    } catch (_) {
      // Ignore malformed body and fall back to query param / empty string.
    }

    final outcome = _verifySubmission(
      ip: request.ip,
      submittedCode: submittedCode,
      scope: scope,
    );

    if (outcome.inactiveReason != null) {
      final reason = outcome.inactiveReason!;
      final statusCode = reason == 'inactive' ? HttpStatus.notFound : HttpStatus.forbidden;
      final message = switch (reason) {
        'expired' => 'Share session has expired.',
        'consumed' => 'Share session has reached its usage limit.',
        _ => 'No active short-code session.',
      };
      await request.respondJson(
        statusCode,
        body: {
          'reason': reason,
          'message': message,
        },
      );
      return;
    }

    if (outcome.matchedKind == _TargetKind.send) {
      final token = outcome.token!;
      await request.respondJson(
        200,
        body: {
          'mode': 'send',
          'token': token,
          'redirectPath': '/?token=${Uri.encodeQueryComponent(token)}',
          'requirePin': outcome.requirePin,
          'alias': alias,
          'httpPort': _getHttpSharePort?.call(),
        },
      );
      return;
    }

    if (outcome.matchedKind == _TargetKind.receive) {
      final token = outcome.token!;
      await request.respondJson(
        200,
        body: {
          'mode': 'receive',
          'token': token,
          'redirectPath': '$webReceivePageRoute?token=${Uri.encodeQueryComponent(token)}',
          'requirePin': outcome.requirePin,
          'alias': alias,
          'httpPort': _getHttpReceivePort?.call(),
        },
      );
      return;
    }

    if (outcome.matchedKind == _TargetKind.workspace) {
      final token = outcome.token!;
      await request.respondJson(
        200,
        body: {
          'mode': 'workspace',
          'token': token,
          'redirectPath': '$webWorkspacePageRoute?token=${Uri.encodeQueryComponent(token)}',
          'requirePin': outcome.requirePin,
          'alias': alias,
          'httpPort': _getHttpWorkspacePort?.call(),
        },
      );
      return;
    }

    final verifyResult = outcome.verifyResult!;
    switch (verifyResult.status) {
      case ShortCodeVerifyStatus.invalid:
        await request.respondJson(
          HttpStatus.unauthorized,
          body: {
            'reason': 'invalid_code',
            'message': 'Invalid access code.',
            'remainingAttempts': verifyResult.remainingAttempts,
            'isPostCooldown': verifyResult.isPostCooldown,
          },
        );
        return;
      case ShortCodeVerifyStatus.cooldown:
        await request.respondJson(
          HttpStatus.tooManyRequests,
          body: {
            'reason': 'cooldown',
            'message': 'Too many attempts. Please wait.',
            'retryAfterSeconds': verifyResult.retryAfterSeconds,
          },
        );
        return;
      case ShortCodeVerifyStatus.blocked:
        await request.respondJson(
          HttpStatus.tooManyRequests,
          body: {
            'reason': 'ip_blocked',
            'message': 'This device is blocked for this session.',
          },
        );
        return;
      case ShortCodeVerifyStatus.matched:
        return;
    }
  }

  Future<void> _handleShortPathGet(HttpRequest request, String rawCode, ShortCodeScope scope) async {
    final fetchDestTokens = parseHeaderTokens(request, 'sec-fetch-dest');
    if (fetchDestTokens.any((t) => t != 'document' && t != 'navigate')) {
      request.response
        ..statusCode = HttpStatus.forbidden
        ..write('Forbidden');
      await request.response.close();
      return;
    }

    final outcome = _verifySubmission(
      ip: request.ip,
      submittedCode: rawCode,
      scope: scope,
    );

    if (outcome.inactiveReason != null) {
      await _respondAsset(request, HttpStatus.forbidden, Assets.web.error403);
      return;
    }

    if (outcome.matchedKind == _TargetKind.send) {
      final location = Uri(
        path: '/',
        queryParameters: {'token': outcome.token!},
      ).toString();
      await _redirect(request, location);
      return;
    }

    if (outcome.matchedKind == _TargetKind.receive) {
      final location = Uri(
        path: webReceivePageRoute,
        queryParameters: {'token': outcome.token!},
      ).toString();
      await _redirect(request, location);
      return;
    }

    if (outcome.matchedKind == _TargetKind.workspace) {
      final location = Uri(
        path: webWorkspacePageRoute,
        queryParameters: {'token': outcome.token!},
      ).toString();
      await _redirect(request, location);
      return;
    }

    final verifyResult = outcome.verifyResult!;
    final query = switch (verifyResult.status) {
      ShortCodeVerifyStatus.invalid => {
          'codeError': 'invalid_code',
          'remaining': verifyResult.remainingAttempts.toString(),
          'postCooldown': verifyResult.isPostCooldown ? '1' : '0',
        },
      ShortCodeVerifyStatus.cooldown => {
          'codeError': 'cooldown',
          'retryAfter': verifyResult.retryAfterSeconds.toString(),
        },
      ShortCodeVerifyStatus.blocked => {
          'codeError': 'ip_blocked',
        },
      ShortCodeVerifyStatus.matched => <String, String>{},
    };
    await _redirect(request, Uri(path: '/', queryParameters: query).toString());
  }

  Future<void> _redirect(HttpRequest request, String location) async {
    request.response
      ..statusCode = HttpStatus.found
      ..headers.set(HttpHeaders.locationHeader, location)
      ..headers.set('cache-control', 'no-store');
    await request.response.close();
  }

  _ResolveOutcome _verifySubmission({
    required String ip,
    required String? submittedCode,
    required ShortCodeScope scope,
  }) {
    final targets = _inspectTargets(scope);
    if (!targets.hasAnyActive) {
      return _ResolveOutcome(inactiveReason: targets.inactiveReason ?? 'inactive');
    }

    final now = _nowProvider();
    final state = server.getStateOrNull()!;
    final sendState = targets.sendActive ? state.webSendState! : null;
    final receiveState = targets.receiveActive ? state.webReceiveState! : null;
    final workspaceState = targets.workspaceActive ? state.webWorkspaceState! : null;

    final entries = <({
      _TargetKind kind,
      String code,
      String token,
      bool requirePin,
      ShortCodeGuardState guard,
      void Function(ShortCodeGuardState) saveGuard,
    })>[
      if (sendState != null)
        (
          kind: _TargetKind.send,
          code: sendState.shortCode!,
          token: sendState.shareToken!,
          requirePin: sendState.pin != null,
          guard: sendState.shortCodeGuard,
          saveGuard: (g) => server.setState((old) => old?.copyWith(webSendState: old.webSendState?.copyWith(shortCodeGuard: g))),
        ),
      if (receiveState != null)
        (
          kind: _TargetKind.receive,
          code: receiveState.shortCode,
          token: receiveState.shareToken,
          requirePin: receiveState.pin != null,
          guard: receiveState.shortCodeGuard,
          saveGuard: (g) => server.setState((old) => old?.copyWith(webReceiveState: old.webReceiveState?.copyWith(shortCodeGuard: g))),
        ),
      if (workspaceState != null)
        (
          kind: _TargetKind.workspace,
          code: workspaceState.shortCode,
          token: workspaceState.shareToken,
          requirePin: workspaceState.pin != null,
          guard: workspaceState.shortCodeGuard,
          saveGuard: (g) => server.setState((old) => old?.copyWith(webWorkspaceState: old.webWorkspaceState?.copyWith(shortCodeGuard: g))),
        ),
    ];

    if (entries.length == 1) {
      final e = entries.single;
      final result = e.guard.verify(ip: ip, submittedCode: submittedCode, expectedCode: e.code, now: now);
      e.saveGuard(result.state);
      if (result.isMatched) {
        return _ResolveOutcome(matchedKind: e.kind, token: e.token, requirePin: e.requirePin);
      }
      return _ResolveOutcome(verifyResult: result);
    }

    final normalized = normalizeShortCode(submittedCode ?? '');
    if (normalized != null) {
      for (final e in entries) {
        if (normalized == e.code && e.guard.checkAccess(ip: ip, now: now) == null) {
          final result = e.guard.verify(ip: ip, submittedCode: submittedCode, expectedCode: e.code, now: now);
          e.saveGuard(result.state);
          return _ResolveOutcome(matchedKind: e.kind, token: e.token, requirePin: e.requirePin);
        }
      }
    }

    // When multiple short-code modes are active concurrently, penalize only the
    // primary active guard (or return the strictest existing lockout without
    // incrementing unrelated modes).
    for (final e in entries) {
      final lockout = e.guard.checkAccess(ip: ip, now: now);
      if (lockout != null) {
        return _ResolveOutcome(verifyResult: lockout);
      }
    }
    final primary = entries.first;
    final result = primary.guard.verify(ip: ip, submittedCode: submittedCode, expectedCode: primary.code, now: now);
    primary.saveGuard(result.state);
    return _ResolveOutcome(verifyResult: result);
  }
}

class _ResolveOutcome {
  final String? inactiveReason;
  final _TargetKind? matchedKind;
  final String? token;
  final bool requirePin;
  final ShortCodeVerifyResult? verifyResult;

  const _ResolveOutcome({
    this.inactiveReason,
    this.matchedKind,
    this.token,
    this.requirePin = false,
    this.verifyResult,
  });
}
