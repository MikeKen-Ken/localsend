import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';

void main() {
  group('PulseTokens', () {
    test('is registered in getTheme across ColorMode and Brightness variants', () {
      for (final mode in ColorMode.values) {
        for (final brightness in Brightness.values) {
          final theme = getTheme(mode, brightness, null);
          final tokens = theme.extension<PulseTokens>();
          expect(tokens, isNotNull, reason: 'Missing PulseTokens for $mode / $brightness');
          expect(tokens!.brandGradientColors, const [
            Color(0xFF4338CA),
            Color(0xFF2563EB),
            Color(0xFF06B6D4),
          ]);
          expect(tokens.radiusSm, 8.0);
          expect(tokens.radiusMd, 12.0);
          expect(tokens.radiusLg, 16.0);
          expect(tokens.radiusXl, 20.0);
          expect(tokens.radiusPill, 999.0);
        }
      }
    });

    test('calibrates dark ColorMode.localsend surface hierarchy', () {
      final theme = getTheme(ColorMode.localsend, Brightness.dark, null);
      final cs = theme.colorScheme;
      expect(cs.surface, const Color(0xFF0B1120));
      expect(cs.surfaceContainerLowest, const Color(0xFF080D1A));
      expect(cs.surfaceContainerLow, const Color(0xFF0F172A));
      expect(cs.surfaceContainer, const Color(0xFF111C33));
      expect(cs.surfaceContainerHigh, const Color(0xFF162646));
      expect(cs.surfaceContainerHighest, const Color(0xFF233354));
      expect(cs.outlineVariant, const Color(0xFF233354));
      expect(cs.outline, const Color(0xFF33476D));
    });

    test('calibrates ColorMode.oled card layers', () {
      final theme = getTheme(ColorMode.oled, Brightness.dark, null);
      final cs = theme.colorScheme;
      expect(cs.surface, Colors.black);
      expect(cs.surfaceContainerLowest, Colors.black);
      expect(cs.surfaceContainerLow, const Color(0xFF070B14));
      expect(cs.surfaceContainer, const Color(0xFF0C1322));
      expect(cs.surfaceContainerHigh, const Color(0xFF121C30));
      expect(cs.surfaceContainerHighest, const Color(0xFF1A2640));
    });

    test('copyWith and lerp preserve and interpolate token values', () {
      const a = PulseTokens.light;
      const b = PulseTokens.dark;
      final mid = a.lerp(b, 0.5);
      expect(mid.accentCyan, Color.lerp(a.accentCyan, b.accentCyan, 0.5));
      expect(mid.success, Color.lerp(a.success, b.success, 0.5));
      final copied = a.copyWith(radiusMd: 14.0);
      expect(copied.radiusMd, 14.0);
      expect(copied.radiusLg, a.radiusLg);
    });

    test('ColorSchemeExt.warning is brightness-aware', () {
      final light = getTheme(ColorMode.localsend, Brightness.light, null).colorScheme;
      final dark = getTheme(ColorMode.localsend, Brightness.dark, null).colorScheme;
      expect(light.warning, const Color(0xFFB45309));
      expect(dark.warning, const Color(0xFFFBBF24));
    });
  });

  group('PulseTypography', () {
    test('tabular adds FontFeature.tabularFigures without duplicating', () {
      final once = PulseTypography.tabular(const TextStyle(fontSize: 16));
      final twice = PulseTypography.tabular(once);
      expect(once.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(twice.fontFeatures!.where((f) => f.feature == 'tnum').length, 1);
    });

    test('mono sets platform-native monospace font stack and tabular figures', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final winStyle = PulseTypography.mono(const TextStyle(fontSize: 12));
        expect(winStyle.fontFamily, 'Cascadia Mono');
        expect(winStyle.fontFamilyFallback, containsAll(['Cascadia Code', 'Consolas', 'monospace']));
        expect(winStyle.fontFeatures, contains(const FontFeature.tabularFigures()));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        final macStyle = PulseTypography.mono(const TextStyle(fontSize: 12));
        expect(macStyle.fontFamily, 'SF Mono');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
