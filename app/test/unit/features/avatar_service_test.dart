import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:common/model/device.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';

final Uint8List _validPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
]);

final Uint8List _validJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

final Uint8List _validWebp = Uint8List.fromList([
  0x52, 0x49, 0x46, 0x46, 0x10, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
]);

Device _device({
  String? ip = '192.168.1.42',
  String? avatarUrl,
  int port = 53317,
  bool https = true,
}) {
  return Device(
    signalingId: null,
    ip: ip,
    version: '2.1',
    port: port,
    https: https,
    fingerprint: 'fp',
    alias: 'Test',
    deviceModel: null,
    avatarUrl: avatarUrl,
    deviceType: DeviceType.mobile,
    download: false,
    discoveryMethods: const {},
  );
}

void main() {
  setUp(() {
    AvatarService.debugResetCaches();
    AvatarService.debugApplicationSupportDirectory = null;
  });

  tearDown(() {
    AvatarService.debugResetCaches();
    AvatarService.debugApplicationSupportDirectory = null;
  });

  test('normalizeAvatarUrlForDevice rewrites local avatar host to discovered IP', () {
    final device = _device(
      ip: '192.168.1.42',
      avatarUrl: 'https://10.0.0.5:53317/api/localsend/v2/avatar?v=2',
    );

    expect(
      AvatarService.normalizeAvatarUrlForDevice(device.avatarUrl!, device),
      'https://192.168.1.42:53317/api/localsend/v2/avatar?v=2',
    );
  });

  test('normalizeAvatarUrlForDevice leaves external URLs unchanged', () {
    final device = _device(
      ip: '192.168.1.42',
      avatarUrl: 'https://example.com/avatar.png',
    );

    expect(
      AvatarService.normalizeAvatarUrlForDevice(device.avatarUrl!, device),
      'https://example.com/avatar.png',
    );
  });

  test('resolveFetchUrl returns null when device has no avatar', () {
    final device = _device(ip: '192.168.1.42');

    expect(AvatarService.resolveFetchUrl(device), isNull);
  });

  test('resolveFetchUrl skips local avatar URLs when the peer has no IP', () {
    final device = _device(
      ip: null,
      avatarUrl: 'https://192.168.1.10:53317/api/localsend/v2/avatar',
    );

    expect(AvatarService.resolveFetchUrl(device), isNull);
  });

  test('peerAvatarFileName strips Windows-illegal characters', () {
    expect(AvatarService.peerAvatarFileName('ab/c:d*?'), 'peer_ab_c_d__.png');
    expect(AvatarService.peerAvatarFileName('  '), 'peer_unknown.png');
    expect(AvatarService.peerAvatarFileName('abc-123'), 'peer_abc-123.png');
  });

  test('savePeerAvatar can be reloaded after a process-local cache clear', () async {
    final dir = await Directory.systemTemp.createTemp('localsend_peer_avatar_');
    addTearDown(() async {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });
    AvatarService.debugApplicationSupportDirectory = dir;
    final bytes = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));

    await AvatarService.savePeerAvatar('fp-device-1', bytes);
    expect(AvatarService.getCachedPeerAvatarBytes('fp-device-1'), bytes);

    AvatarService.debugResetCaches();
    expect(AvatarService.getCachedPeerAvatarBytes('fp-device-1'), isNull);

    final loaded = await AvatarService.loadPeerAvatarBytes('fp-device-1');
    expect(loaded, bytes);
    expect(AvatarService.getCachedPeerAvatarBytes('fp-device-1'), bytes);
  });

  group('AvatarService security & bounded cache hardening', () {
    test('resolveFetchUrl rejects external URLs, sub-path spoofing, and invalid ports', () {
      expect(
        AvatarService.resolveFetchUrl(_device(avatarUrl: 'https://evil.com/avatar.png')),
        isNull,
      );
      expect(
        AvatarService.resolveFetchUrl(_device(avatarUrl: 'https://192.168.1.42:53317/evil/api/localsend/v2/avatar')),
        isNull,
      );
      expect(
        AvatarService.resolveFetchUrl(_device(port: 0, avatarUrl: 'https://10.0.0.2:53317/api/localsend/v2/avatar')),
        isNull,
      );
      expect(
        AvatarService.resolveFetchUrl(_device(ip: '-', avatarUrl: 'https://10.0.0.2:53317/api/localsend/v2/avatar')),
        isNull,
      );
      expect(
        AvatarService.resolveFetchUrl(_device(
          ip: '192.168.1.42',
          port: 53317,
          https: true,
          avatarUrl: 'http://10.0.0.5:8080/api/localsend/v1/avatar?v=3',
        )),
        'https://192.168.1.42:53317/api/localsend/v1/avatar?v=3',
      );
      expect(
        AvatarService.resolveFetchUrl(_device(
          ip: '192.168.1.42',
          port: 53317,
          https: false,
          avatarUrl: 'https://10.0.0.5:8080/api/localsend/v2/avatar',
        )),
        'http://192.168.1.42:53317/api/localsend/v2/avatar',
      );
    });

    test('isValidAvatarImageBytes validates PNG, JPEG, WebP magic bytes and rejects non-images', () {
      expect(AvatarService.isValidAvatarImageBytes(_validPng), isTrue);
      expect(AvatarService.isValidAvatarImageBytes(_validJpeg), isTrue);
      expect(AvatarService.isValidAvatarImageBytes(_validWebp), isTrue);
      expect(AvatarService.isValidAvatarImageBytes(Uint8List(0)), isFalse);
      expect(AvatarService.isValidAvatarImageBytes(Uint8List.fromList(utf8.encode('<html><body>hi</body></html>'))), isFalse);
      expect(AvatarService.isValidAvatarImageBytes(Uint8List.fromList(utf8.encode('<svg></svg>'))), isFalse);
    });

    test('fetchUrlImageBytes rejects 3xx redirects, non-image payloads, and >512 KiB payloads (with or without Content-Length)', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        switch (req.uri.path) {
          case '/redirect':
            req.response.statusCode = HttpStatus.found;
            req.response.headers.set(HttpHeaders.locationHeader, '/api/localsend/v2/avatar');
            await req.response.close();
          case '/html':
            req.response.statusCode = HttpStatus.ok;
            req.response.headers.contentType = ContentType.html;
            req.response.write('<html>not an image</html>');
            await req.response.close();
          case '/too-big-cl':
            req.response.statusCode = HttpStatus.ok;
            final big = Uint8List(AvatarService.maxAvatarBytes + 64);
            big.setRange(0, _validPng.length, _validPng);
            req.response.contentLength = big.length;
            req.response.add(big);
            await req.response.close();
          case '/too-big-chunked':
            req.response.statusCode = HttpStatus.ok;
            final big = Uint8List(AvatarService.maxAvatarBytes + 128);
            big.setRange(0, _validPng.length, _validPng);
            req.response.add(big);
            await req.response.close();
          case '/api/localsend/v2/avatar':
            req.response.statusCode = HttpStatus.ok;
            req.response.add(_validPng);
            await req.response.close();
          case '/valid-webp':
            req.response.statusCode = HttpStatus.ok;
            req.response.add(_validWebp);
            await req.response.close();
          default:
            req.response.statusCode = HttpStatus.notFound;
            await req.response.close();
        }
      });

      final base = 'http://127.0.0.1:${server.port}';
      expect(await AvatarService.fetchUrlImageBytes('$base/redirect'), isNull);
      expect(await AvatarService.fetchUrlImageBytes('$base/html'), isNull);
      expect(await AvatarService.fetchUrlImageBytes('$base/too-big-cl'), isNull);
      expect(await AvatarService.fetchUrlImageBytes('$base/too-big-chunked'), isNull);

      expect(await AvatarService.fetchUrlImageBytes('$base/api/localsend/v2/avatar'), _validPng);
      expect(await AvatarService.fetchUrlImageBytes('$base/valid-webp'), _validWebp);
    });

    test('evicts oldest entries beyond 64-entry LRU bound in memory and on disk, and rejects oversized disk files', () async {
      final dir = await Directory.systemTemp.createTemp('localsend_avatar_lru_');
      addTearDown(() async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      });
      AvatarService.debugApplicationSupportDirectory = dir;

      for (var i = 0; i < 70; i++) {
        await AvatarService.savePeerAvatar('fp-$i', _validPng);
      }

      // Oldest entries (0..5) evicted from memory LRU; newest (6..69) retained
      expect(AvatarService.getCachedPeerAvatarBytes('fp-0'), isNull);
      expect(AvatarService.getCachedPeerAvatarBytes('fp-5'), isNull);
      expect(AvatarService.getCachedPeerAvatarBytes('fp-6'), _validPng);
      expect(AvatarService.getCachedPeerAvatarBytes('fp-69'), _validPng);

      // Disk directory bounded to 64 files
      final peerDir = Directory('${dir.path}/peer_avatars');
      final diskFiles = await peerDir.list().where((e) => e is File).toList();
      expect(diskFiles.length, lessThanOrEqualTo(AvatarService.maxCachedAvatars));

      // Oversized file on disk (> 512 KiB) is rejected by loadPeerAvatarBytes
      final oversizeFile = File('${peerDir.path}/${AvatarService.peerAvatarFileName('oversize-fp')}');
      await oversizeFile.writeAsBytes(Uint8List(AvatarService.maxAvatarBytes + 1));
      expect(await AvatarService.loadPeerAvatarBytes('oversize-fp'), isNull);
    });

    test('remote avatar memory cache evicts least-recently-used beyond 64 entries', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response.statusCode = HttpStatus.ok;
        req.response.add(_validJpeg);
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      for (var i = 0; i < 65; i++) {
        if (i == 64) {
          // Touch entry 0 right before inserting the 65th entry so entry 1 is LRU
          expect(AvatarService.getCachedRemoteAvatarBytes('$base/u0'), _validJpeg);
        }
        final res = await AvatarService.fetchUrlImageBytes('$base/u$i');
        expect(res, _validJpeg);
      }

      expect(AvatarService.getCachedRemoteAvatarBytes('$base/u0'), _validJpeg);
      expect(AvatarService.getCachedRemoteAvatarBytes('$base/u1'), isNull);
      expect(AvatarService.getCachedRemoteAvatarBytes('$base/u64'), _validJpeg);
    });
  });
}
