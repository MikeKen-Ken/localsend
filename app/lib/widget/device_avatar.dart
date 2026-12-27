import 'dart:async';

import 'package:common/model/device.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/features/avatar/avatar_provider.dart';
import 'package:localsend_app/features/avatar/avatar_service.dart';
import 'package:localsend_app/util/device_type_ext.dart';
import 'package:refena_flutter/refena_flutter.dart';

class DeviceAvatar extends StatelessWidget {
  final Device device;
  final double size;
  final bool useLocalAvatarFile;
  final bool isHero;

  /// 保留以兼容调用方；本地预览实际由 [avatarLocalBytesProvider] 驱动。
  final int localAvatarRevision;

  const DeviceAvatar({
    super.key,
    required this.device,
    this.size = 46,
    this.useLocalAvatarFile = false,
    this.localAvatarRevision = 0,
    this.isHero = false,
  });

  @override
  Widget build(BuildContext context) {
    final fallbackBadge = _GradientDeviceBadge(
      device: device,
      size: size,
      isHero: isHero,
    );

    if (useLocalAvatarFile) {
      final bytes = context.ref.watch(avatarLocalBytesProvider);
      if (bytes != null) {
        return _LocalAvatarImage(
          bytes: bytes,
          size: size,
          fallback: fallbackBadge,
        );
      }
      // Local avatar is loading from disk — avoid HTTP fetch + spinner for own device.
      return fallbackBadge;
    }

    return _PeerAvatarImage(
      device: device,
      size: size,
      fallback: fallbackBadge,
    );
  }
}

class _GradientDeviceBadge extends StatelessWidget {
  final Device device;
  final double size;
  final bool isHero;

  const _GradientDeviceBadge({
    required this.device,
    required this.size,
    required this.isHero,
  });

  static const _palettes = <List<Color>>[
    [Color(0xFF4338CA), Color(0xFF2563EB)],
    [Color(0xFF2563EB), Color(0xFF06B6D4)],
    [Color(0xFF1D4ED8), Color(0xFF0EA5E9)],
    [Color(0xFF3730A3), Color(0xFF3B82F6)],
    [Color(0xFF0284C7), Color(0xFF22D3EE)],
    [Color(0xFF4F46E5), Color(0xFF06B6D4)],
  ];

  static int _paletteIndexForKey(String key) {
    var hash = 2166136261;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return hash % _palettes.length;
  }

  @override
  Widget build(BuildContext context) {
    final key = device.fingerprint.trim().isNotEmpty ? device.fingerprint.trim() : device.alias;
    final palette = _palettes[_paletteIndexForKey(key)];

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: palette,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (isHero) ...[
              Container(
                width: size * 0.88,
                height: size * 0.88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                    width: 1.5,
                  ),
                ),
              ),
              Container(
                width: size * 0.72,
                height: size * 0.72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 1.2,
                  ),
                ),
              ),
            ],
            Icon(
              device.deviceType.icon,
              size: size * 0.52,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows a peer avatar from fingerprint cache first, then refreshes from the network.
class _PeerAvatarImage extends StatefulWidget {
  final Device device;
  final double size;
  final Widget fallback;

  const _PeerAvatarImage({
    required this.device,
    required this.size,
    required this.fallback,
  });

  @override
  State<_PeerAvatarImage> createState() => _PeerAvatarImageState();
}

class _PeerAvatarImageState extends State<_PeerAvatarImage> {
  static const _retryDelays = <Duration>[
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  Uint8List? _bytes;
  bool _loading = false;
  Timer? _retryTimer;
  int _retryAttempt = 0;
  String? _fetchUrl;

  String get _fingerprint => widget.device.fingerprint.trim();

  @override
  void initState() {
    super.initState();
    _primeFromCache();
    _startLoad();
  }

  @override
  void didUpdateWidget(_PeerAvatarImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldUrl = AvatarService.resolveFetchUrl(oldWidget.device);
    final newUrl = AvatarService.resolveFetchUrl(widget.device);
    final fingerprintChanged = oldWidget.device.fingerprint != widget.device.fingerprint;
    if (fingerprintChanged) {
      _cancelRetry();
      _retryAttempt = 0;
      _primeFromCache();
      _startLoad();
      return;
    }
    if (oldUrl != newUrl) {
      _cancelRetry();
      _retryAttempt = 0;
      _startLoad();
    }
  }

  @override
  void dispose() {
    _cancelRetry();
    super.dispose();
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _primeFromCache() {
    _fetchUrl = AvatarService.resolveFetchUrl(widget.device);
    _bytes = AvatarService.getCachedPeerAvatarBytes(_fingerprint) ??
        (_fetchUrl == null ? null : AvatarService.getCachedRemoteAvatarBytes(_fetchUrl!));
    _loading = _bytes == null && _fetchUrl != null;
  }

  void _startLoad() {
    _fetchUrl = AvatarService.resolveFetchUrl(widget.device);
    unawaited(_loadDiskThenNetwork());
  }

  Future<void> _loadDiskThenNetwork() async {
    if (_bytes == null && _fingerprint.isNotEmpty) {
      final disk = await AvatarService.loadPeerAvatarBytes(_fingerprint);
      if (!mounted) {
        return;
      }
      if (disk != null && _bytes == null) {
        setState(() {
          _bytes = disk;
          _loading = false;
        });
      }
    }

    final url = _fetchUrl;
    if (url == null) {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
      return;
    }
    await _load(url);
  }

  void _scheduleRetry(String url) {
    _cancelRetry();
    if (!mounted || url != _fetchUrl) {
      return;
    }

    final delay = _retryDelays[_retryAttempt.clamp(0, _retryDelays.length - 1)];
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      if (!mounted || url != _fetchUrl) {
        return;
      }
      unawaited(_load(url));
    });
  }

  Future<void> _load(String url) async {
    if (_bytes == null && mounted) {
      setState(() => _loading = true);
    }

    Uint8List? bytes;
    for (var attempt = 0; attempt < 3; attempt++) {
      bytes = await AvatarService.fetchUrlImageBytes(url);
      if (bytes != null || !mounted || url != _fetchUrl) {
        break;
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
      }
    }

    if (!mounted || url != _fetchUrl) {
      return;
    }

    if (bytes != null) {
      unawaited(AvatarService.savePeerAvatar(_fingerprint, bytes));
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
      _retryAttempt = 0;
      _cancelRetry();
      return;
    }

    setState(() => _loading = false);
    if (_bytes == null) {
      _scheduleRetry(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_bytes != null) {
      final cacheWidth = (widget.size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
      return ClipOval(
        child: Image.memory(
          _bytes!,
          width: widget.size,
          height: widget.size,
          cacheWidth: cacheWidth,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => widget.fallback,
        ),
      );
    }

    if (_loading) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: SizedBox(
            width: widget.size * 0.4,
            height: widget.size * 0.4,
            child: const CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    return widget.fallback;
  }
}

/// 独立 StatefulWidget，避免父级重建时丢弃已解码的 [Image.memory]。
class _LocalAvatarImage extends StatefulWidget {
  final Uint8List bytes;
  final double size;
  final Widget fallback;

  const _LocalAvatarImage({
    required this.bytes,
    required this.size,
    required this.fallback,
  });

  @override
  State<_LocalAvatarImage> createState() => _LocalAvatarImageState();
}

class _LocalAvatarImageState extends State<_LocalAvatarImage> {
  late Uint8List _displayedBytes;

  @override
  void initState() {
    super.initState();
    _displayedBytes = widget.bytes;
  }

  @override
  void didUpdateWidget(_LocalAvatarImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_bytesEqual(oldWidget.bytes, widget.bytes)) {
      _displayedBytes = widget.bytes;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (widget.size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
    return ClipOval(
      child: Image.memory(
        _displayedBytes,
        width: widget.size,
        height: widget.size,
        cacheWidth: cacheWidth,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => widget.fallback,
      ),
    );
  }

  bool _bytesEqual(Uint8List a, Uint8List b) {
    return identical(a, b) || listEquals(a, b);
  }
}
