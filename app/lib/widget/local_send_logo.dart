import 'package:flutter/material.dart';
import 'package:localsend_app/gen/assets.gen.dart';

class LocalSendLogo extends StatelessWidget {
  final bool withText;
  final double size;

  const LocalSendLogo({
    super.key,
    required this.withText,
    this.size = 200,
  });

  @override
  Widget build(BuildContext context) {
    final Widget logo;
    if (size <= 128) {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
      final cacheWidth = (size * dpr).round().clamp(1, 256);
      logo = Assets.img.logo128.image(
        width: size,
        height: size,
        cacheWidth: cacheWidth,
      );
    } else {
      logo = Assets.img.logo512.image(
        width: size,
        height: size,
      );
    }

    if (withText) {
      return Column(
        children: [
          logo,
          const SizedBox(height: 12),
          const Text(
            'PulseDrop',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.5),
            textAlign: TextAlign.center,
          ),
        ],
      );
    } else {
      return logo;
    }
  }
}
