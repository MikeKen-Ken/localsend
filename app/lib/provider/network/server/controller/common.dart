import 'dart:io';

import 'package:localsend_app/provider/network/server/server_utils.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/util/simple_server.dart';

const int _maxPinAttemptRecords = 512;

void _evictPinAttemptIfFull(Map<String, int> attemptsMap, String newKey) {
  if (attemptsMap.length < _maxPinAttemptRecords || attemptsMap.containsKey(newKey)) {
    return;
  }
  String? evictKey;
  for (final entry in attemptsMap.entries) {
    if (entry.value < 3) {
      evictKey = entry.key;
      break;
    }
  }
  attemptsMap.remove(evictKey ?? attemptsMap.keys.first);
}

/// Responds with 401 or 429 if the pin is invalid or too many attempts.
/// Returns true if the pin is correct, or if no pin is set.
Future<bool> checkPin({
  required ServerUtils server,
  required String? pin,
  required Map<String, int> pinAttempts,
  required HttpRequest request,
}) async {
  if (pin != null) {
    final key = rateLimitKeyForIp(request.ip);
    final attempts = pinAttempts[key] ?? 0;
    if (attempts >= 3) {
      await request.respondJson(429, message: 'Too many attempts.');
      return false;
    }

    final requestPin = request.uri.queryParameters['pin'];
    if (requestPin != pin) {
      if (requestPin?.isNotEmpty ?? false) {
        _evictPinAttemptIfFull(pinAttempts, key);
        pinAttempts[key] = attempts + 1;

        if (attempts == 2) {
          // it was 2 before incrementing
          await request.respondJson(429, message: 'Too many attempts.');
          return false;
        }
      }
      await request.respondJson(401, message: 'Invalid pin.');
      return false;
    }
  }

  return true;
}

/// Atomically reads & updates [pinAttempts] around PIN verification so concurrent
/// requests cannot lose failed-attempt increments, and enforces lockouts even if
/// a subsequent request supplies the matching PIN.
Future<bool> checkPinWithAtomicUpdate({
  required String? pin,
  required Map<String, int> Function() readPinAttempts,
  required void Function(Map<String, int> Function(Map<String, int> latest) updater) updatePinAttempts,
  required HttpRequest request,
}) async {
  if (pin == null) {
    return true;
  }
  final key = rateLimitKeyForIp(request.ip);
  final currentAttempts = readPinAttempts()[key] ?? 0;
  if (currentAttempts >= 3) {
    await request.respondJson(429, message: 'Too many attempts.');
    return false;
  }

  final requestPin = request.uri.queryParameters['pin'];
  if (requestPin != pin) {
    var shouldRateLimit = false;
    if (requestPin?.isNotEmpty ?? false) {
      updatePinAttempts((latest) {
        final next = Map<String, int>.from(latest);
        final latestAttempts = next[key] ?? 0;
        if (latestAttempts >= 3) {
          shouldRateLimit = true;
          return next;
        }
        _evictPinAttemptIfFull(next, key);
        next[key] = latestAttempts + 1;
        if (latestAttempts >= 2) {
          shouldRateLimit = true;
        }
        return next;
      });
    }
    if (shouldRateLimit) {
      await request.respondJson(429, message: 'Too many attempts.');
      return false;
    }
    await request.respondJson(401, message: 'Invalid pin.');
    return false;
  }

  return true;
}
