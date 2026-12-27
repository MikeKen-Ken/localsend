import 'dart:async';
import 'dart:collection';
import 'dart:io' show Directory, File, HttpClient, HttpClientResponse, HttpStatus;
import 'dart:typed_data';

import 'package:common/api_route_builder.dart';
import 'package:common/model/device.dart';
import 'package:flutter/foundation.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:path_provider/path_provider.dart';

const _avatarFileName = 'avatar.png';
const _peerAvatarDirName = 'peer_avatars';
const _remoteAvatarTimeout = Duration(seconds: 3);
const _httpIdleTimeout = Duration(seconds: 5);

/// 本地头像的存储、读取与 URL 解析。
abstract final class AvatarService {
  static const int maxAvatarBytes = 512 * 1024;
  static const int maxCachedAvatars = 64;

  static final LinkedHashMap<String, Uint8List> _remoteAvatarCache = LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _remoteAvatarInFlight = {};
  static final LinkedHashMap<String, Uint8List> _peerAvatarByFingerprint = LinkedHashMap<String, Uint8List>();

  static HttpClient? _localAvatarHttpClient;
  static HttpClient? _externalAvatarHttpClient;

  /// Tests can point avatar IO at a temp directory.
  @visibleForTesting
  static Directory? debugApplicationSupportDirectory;

  static HttpClient _getHttpClient({required bool isLocal}) {
    if (isLocal) {
      return _localAvatarHttpClient ??= (HttpClient()
        ..connectionTimeout = _remoteAvatarTimeout
        ..idleTimeout = _httpIdleTimeout
        ..badCertificateCallback = (_, __, ___) => true);
    }
    return _externalAvatarHttpClient ??= (HttpClient()
      ..connectionTimeout = _remoteAvatarTimeout
      ..idleTimeout = _httpIdleTimeout);
  }

  static Uint8List? _getLru(LinkedHashMap<String, Uint8List> map, String key) {
    final value = map.remove(key);
    if (value != null) {
      map[key] = value;
    }
    return value;
  }

  static void _putLru(LinkedHashMap<String, Uint8List> map, String key, Uint8List value) {
    map.remove(key);
    map[key] = value;
    while (map.length > maxCachedAvatars) {
      map.remove(map.keys.first);
    }
  }

  static Future<Directory> get _supportDir async {
    return debugApplicationSupportDirectory ?? await getApplicationSupportDirectory();
  }

  static Future<File> get _avatarFile async {
    final dir = await _supportDir;
    return File('${dir.path}/$_avatarFileName');
  }

  static Future<Directory> get _peerAvatarDir async {
    final dir = await _supportDir;
    return Directory('${dir.path}/$_peerAvatarDirName');
  }

  /// Safe file name for a peer fingerprint (Windows-illegal chars stripped).
  @visibleForTesting
  static String peerAvatarFileName(String fingerprint) {
    final sanitized = fingerprint.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (sanitized.isEmpty) {
      return 'peer_unknown.png';
    }
    return 'peer_$sanitized.png';
  }

  /// Validates PNG, JPEG, or WebP magic bytes.
  @visibleForTesting
  static bool isValidAvatarImageBytes(Uint8List bytes) {
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return true;
    }

    // JPEG: FF D8 FF
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }

    // WebP: RIFF....WEBP
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }

    return false;
  }

  static Future<bool> hasLocalAvatar() async {
    return (await _avatarFile).existsSync();
  }

  static Future<Uint8List?> readLocalAvatarBytes() async {
    final file = await _avatarFile;
    if (!file.existsSync()) {
      return null;
    }
    return file.readAsBytes();
  }

  static Future<File?> getLocalAvatarFile() async {
    final file = await _avatarFile;
    if (!file.existsSync()) {
      return null;
    }
    return file;
  }

  static Future<void> saveCroppedAvatar(Uint8List pngBytes) async {
    final file = await _avatarFile;
    await file.writeAsBytes(pngBytes, flush: true);
  }

  static Future<void> clearLocalAvatar() async {
    final file = await _avatarFile;
    if (file.existsSync()) {
      await file.delete();
    }
  }

  static Uint8List? getCachedPeerAvatarBytes(String fingerprint) {
    final key = fingerprint.trim();
    if (key.isEmpty) {
      return null;
    }
    return _getLru(_peerAvatarByFingerprint, key);
  }

  static Future<Uint8List?> loadPeerAvatarBytes(String fingerprint) async {
    final key = fingerprint.trim();
    if (key.isEmpty) {
      return null;
    }
    final cached = _getLru(_peerAvatarByFingerprint, key);
    if (cached != null) {
      return cached;
    }
    final dir = await _peerAvatarDir;
    final file = File('${dir.path}/${peerAvatarFileName(key)}');
    if (!file.existsSync()) {
      return null;
    }
    final length = await file.length();
    if (length <= 0 || length > maxAvatarBytes) {
      return null;
    }
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty || bytes.length > maxAvatarBytes) {
      return null;
    }
    _putLru(_peerAvatarByFingerprint, key, bytes);
    return bytes;
  }

  static Future<void> savePeerAvatar(String fingerprint, Uint8List pngBytes) async {
    final key = fingerprint.trim();
    if (key.isEmpty || pngBytes.isEmpty || pngBytes.length > maxAvatarBytes) {
      return;
    }
    _putLru(_peerAvatarByFingerprint, key, pngBytes);
    final dir = await _peerAvatarDir;
    await dir.create(recursive: true);
    await File('${dir.path}/${peerAvatarFileName(key)}').writeAsBytes(pngBytes, flush: true);
    await _prunePeerAvatarDir(dir);
  }

  static Future<void> _prunePeerAvatarDir(Directory dir) async {
    try {
      final files = await dir.list().where((e) => e is File).cast<File>().toList();
      if (files.length <= maxCachedAvatars) {
        return;
      }
      final entries = await Future.wait(
        files.map((f) async {
          try {
            final stat = await f.stat();
            return (file: f, modified: stat.modified);
          } catch (_) {
            return (file: f, modified: DateTime.fromMillisecondsSinceEpoch(0));
          }
        }),
      );
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      final excess = entries.length - maxCachedAvatars;
      for (var i = 0; i < excess; i++) {
        try {
          await entries[i].file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Fetches and stores a peer avatar so history can show it after the LAN URL dies.
  static Future<void> persistDeviceAvatar(Device device) async {
    final fingerprint = device.fingerprint.trim();
    if (fingerprint.isEmpty || getCachedPeerAvatarBytes(fingerprint) != null) {
      return;
    }
    final url = resolveFetchUrl(device);
    if (url == null) {
      return;
    }
    final bytes = await fetchUrlImageBytes(url);
    if (bytes != null) {
      await savePeerAvatar(fingerprint, bytes);
    }
  }

  @visibleForTesting
  static void debugResetCaches() {
    _remoteAvatarCache.clear();
    _remoteAvatarInFlight.clear();
    _peerAvatarByFingerprint.clear();
    _localAvatarHttpClient?.close(force: true);
    _localAvatarHttpClient = null;
    _externalAvatarHttpClient?.close(force: true);
    _externalAvatarHttpClient = null;
  }

  static Future<Uint8List?> fetchUrlImageBytes(String url, {bool forceRefresh = false}) async {
    final normalizedUrl = url.trim();
    if (!forceRefresh) {
      final cached = _getLru(_remoteAvatarCache, normalizedUrl);
      if (cached != null) {
        return cached;
      }

      final inFlight = _remoteAvatarInFlight[normalizedUrl];
      if (inFlight != null) {
        return inFlight;
      }
    }

    final future = _fetchUrlImageBytesUncached(normalizedUrl);
    _remoteAvatarInFlight[normalizedUrl] = future;
    try {
      final bytes = await future;
      if (bytes != null) {
        _putLru(_remoteAvatarCache, normalizedUrl, bytes);
      }
      return bytes;
    } finally {
      // Map.remove returns the stored Future; we only need to drop the in-flight slot.
      // ignore: unawaited_futures
      _remoteAvatarInFlight.remove(normalizedUrl);
    }
  }

  static Uint8List? getCachedRemoteAvatarBytes(String url) {
    return _getLru(_remoteAvatarCache, url.trim());
  }

  static void evictRemoteAvatar(String url) {
    _remoteAvatarCache.remove(url.trim());
  }

  static Future<Uint8List?> _readResponseBytesBounded(HttpClientResponse response, int maxBytes) async {
    if (response.contentLength > maxBytes) {
      final sub = response.listen((_) {});
      await sub.cancel();
      return null;
    }

    final builder = BytesBuilder(copy: false);
    var total = 0;
    final completer = Completer<Uint8List?>();
    late final StreamSubscription<List<int>> sub;

    sub = response.listen(
      (chunk) {
        total += chunk.length;
        if (total > maxBytes) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
          unawaited(sub.cancel());
          return;
        }
        builder.add(chunk);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(builder.takeBytes());
        }
      },
      onError: (Object _, StackTrace __) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      },
      cancelOnError: true,
    );

    return completer.future.timeout(
      _remoteAvatarTimeout,
      onTimeout: () {
        unawaited(sub.cancel());
        return null;
      },
    );
  }

  static Future<Uint8List?> _fetchUrlImageBytesUncached(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }

    final client = _getHttpClient(isLocal: isLocalServeUrl(uri));
    try {
      final request = await client.getUrl(uri).timeout(_remoteAvatarTimeout);
      request.followRedirects = false;
      request.maxRedirects = 0;
      final response = await request.close().timeout(_remoteAvatarTimeout);
      if (response.statusCode != HttpStatus.ok) {
        final sub = response.listen((_) {});
        await sub.cancel();
        return null;
      }
      final bytes = await _readResponseBytesBounded(response, maxAvatarBytes);
      if (bytes == null || !isValidAvatarImageBytes(bytes)) {
        return null;
      }
      return bytes;
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// LocalSend serves avatars from the device HTTP(S) server (self-signed TLS).
  static bool isLocalServeUrl(Uri uri) {
    return uri.path == ApiRoute.avatar.v2 || uri.path == ApiRoute.avatar.v1;
  }

  /// Resolves the URL used to fetch a peer avatar.
  ///
  /// Announcements may embed [Device.ip] from another interface (VPN/TUN, multi-NIC).
  /// Rewrite local avatar URLs to the IP we actually use to reach the device, and
  /// reject external/arbitrary URLs in automatic peer fetching.
  static String? resolveFetchUrl(Device device) {
    final raw = device.avatarUrl?.trim();
    if (raw == null || raw.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || !isLocalServeUrl(uri)) {
      return null;
    }
    final ip = device.ip;
    if (ip == null || ip.isEmpty || ip == '-' || device.port <= 0) {
      return null;
    }
    return normalizeAvatarUrlForDevice(raw, device);
  }

  static String normalizeAvatarUrlForDevice(String avatarUrl, Device device) {
    final uri = Uri.tryParse(avatarUrl.trim());
    if (uri == null || !isLocalServeUrl(uri)) {
      return avatarUrl.trim();
    }

    final ip = device.ip;
    if (ip == null || ip.isEmpty || ip == '-') {
      return avatarUrl.trim();
    }

    final cleanIp = stripIpv6ZoneId(ip);
    final port = device.port > 0 ? device.port : uri.port;
    final scheme = device.https ? 'https' : 'http';

    return Uri(
      scheme: scheme,
      host: cleanIp,
      port: port,
      path: uri.path,
      query: uri.hasQuery ? uri.query : null,
    ).toString();
  }

  static String buildServeUrl({
    required String ip,
    required int port,
    required bool https,
    int? revision,
  }) {
    final scheme = https ? 'https' : 'http';
    final url = '$scheme://${formatHostPort(ip, port)}${ApiRoute.avatar.v2}';
    if (revision != null && revision > 0) {
      return '$url?v=$revision';
    }
    return url;
  }

  static String? resolveAvatarUrl({
    required String? externalAvatarUrl,
    required bool hasLocalAvatar,
    required String? localIp,
    required int? port,
    required bool https,
    int localAvatarRevision = 0,
  }) {
    if (hasLocalAvatar && localIp != null && port != null && port > 0) {
      return buildServeUrl(ip: localIp, port: port, https: https, revision: localAvatarRevision);
    }

    final trimmed = externalAvatarUrl?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }
}
