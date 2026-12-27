import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/dynamic_colors.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:yaru/yaru.dart' as yaru;

final _borderRadius = BorderRadius.circular(12);
final _cardBorderRadius = BorderRadius.circular(16);
const _brandSeedColor = Color(0xFF2563EB);

@immutable
class PulseTokens extends ThemeExtension<PulseTokens> {
  final List<Color> brandGradientColors;
  final Color accentCyan;
  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color danger;
  final Color onDanger;
  final Color dangerContainer;
  final Color onDangerContainer;
  final double radiusSm;
  final double radiusMd;
  final double radiusLg;
  final double radiusXl;
  final double radiusPill;

  const PulseTokens({
    required this.brandGradientColors,
    required this.accentCyan,
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.danger,
    required this.onDanger,
    required this.dangerContainer,
    required this.onDangerContainer,
    this.radiusSm = 8.0,
    this.radiusMd = 12.0,
    this.radiusLg = 16.0,
    this.radiusXl = 20.0,
    this.radiusPill = 999.0,
  });

  static const PulseTokens light = PulseTokens(
    brandGradientColors: [
      Color(0xFF4338CA),
      Color(0xFF2563EB),
      Color(0xFF06B6D4),
    ],
    accentCyan: Color(0xFF06B6D4),
    success: Color(0xFF15803D),
    onSuccess: Color(0xFFFFFFFF),
    successContainer: Color(0xFFDCFCE7),
    onSuccessContainer: Color(0xFF14532D),
    warning: Color(0xFFB45309),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFEF3C7),
    onWarningContainer: Color(0xFF78350F),
    danger: Color(0xFFDC2626),
    onDanger: Color(0xFFFFFFFF),
    dangerContainer: Color(0xFFFEF2F2),
    onDangerContainer: Color(0xFF7F1D1D),
  );

  static const PulseTokens dark = PulseTokens(
    brandGradientColors: [
      Color(0xFF4338CA),
      Color(0xFF2563EB),
      Color(0xFF06B6D4),
    ],
    accentCyan: Color(0xFF22D3EE),
    success: Color(0xFF4ADE80),
    onSuccess: Color(0xFF052E16),
    successContainer: Color(0xFF113222),
    onSuccessContainer: Color(0xFFBBF7D0),
    warning: Color(0xFFFBBF24),
    onWarning: Color(0xFF2E1A04),
    warningContainer: Color(0xFF36270E),
    onWarningContainer: Color(0xFFFDE68A),
    danger: Color(0xFFF87171),
    onDanger: Color(0xFF450A0A),
    dangerContainer: Color(0xFF3B1419),
    onDangerContainer: Color(0xFFFECACA),
  );

  factory PulseTokens.fallback(Brightness brightness) {
    return brightness == Brightness.dark ? dark : light;
  }

  LinearGradient get brandGradient => LinearGradient(
        colors: brandGradientColors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  @override
  PulseTokens copyWith({
    List<Color>? brandGradientColors,
    Color? accentCyan,
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? danger,
    Color? onDanger,
    Color? dangerContainer,
    Color? onDangerContainer,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? radiusXl,
    double? radiusPill,
  }) {
    return PulseTokens(
      brandGradientColors: brandGradientColors ?? this.brandGradientColors,
      accentCyan: accentCyan ?? this.accentCyan,
      success: success ?? this.success,
      onSuccess: onSuccess ?? this.onSuccess,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      danger: danger ?? this.danger,
      onDanger: onDanger ?? this.onDanger,
      dangerContainer: dangerContainer ?? this.dangerContainer,
      onDangerContainer: onDangerContainer ?? this.onDangerContainer,
      radiusSm: radiusSm ?? this.radiusSm,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      radiusXl: radiusXl ?? this.radiusXl,
      radiusPill: radiusPill ?? this.radiusPill,
    );
  }

  @override
  PulseTokens lerp(ThemeExtension<PulseTokens>? other, double t) {
    if (other is! PulseTokens) {
      return this;
    }
    final count = brandGradientColors.length < other.brandGradientColors.length
        ? brandGradientColors.length
        : other.brandGradientColors.length;
    final lerpedGradient = <Color>[
      for (var i = 0; i < count; i++)
        Color.lerp(brandGradientColors[i], other.brandGradientColors[i], t) ?? brandGradientColors[i],
    ];
    return PulseTokens(
      brandGradientColors: lerpedGradient.isEmpty ? brandGradientColors : lerpedGradient,
      accentCyan: Color.lerp(accentCyan, other.accentCyan, t) ?? accentCyan,
      success: Color.lerp(success, other.success, t) ?? success,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t) ?? onSuccess,
      successContainer: Color.lerp(successContainer, other.successContainer, t) ?? successContainer,
      onSuccessContainer: Color.lerp(onSuccessContainer, other.onSuccessContainer, t) ?? onSuccessContainer,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      onWarning: Color.lerp(onWarning, other.onWarning, t) ?? onWarning,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t) ?? warningContainer,
      onWarningContainer: Color.lerp(onWarningContainer, other.onWarningContainer, t) ?? onWarningContainer,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      onDanger: Color.lerp(onDanger, other.onDanger, t) ?? onDanger,
      dangerContainer: Color.lerp(dangerContainer, other.dangerContainer, t) ?? dangerContainer,
      onDangerContainer: Color.lerp(onDangerContainer, other.onDangerContainer, t) ?? onDangerContainer,
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t),
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t),
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t),
      radiusXl: lerpDouble(radiusXl, other.radiusXl, t),
      radiusPill: lerpDouble(radiusPill, other.radiusPill, t),
    );
  }

  static double lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

extension PulseTokensContextExt on BuildContext {
  PulseTokens get pulseTokens {
    final theme = Theme.of(this);
    return theme.extension<PulseTokens>() ?? PulseTokens.fallback(theme.brightness);
  }
}

class PulseTypography {
  const PulseTypography._();

  static TextStyle tabular(TextStyle base) {
    final existing = base.fontFeatures ?? const <FontFeature>[];
    final hasTabular = existing.any((f) => f.feature == 'tnum' && f.value == 1);
    return base.copyWith(
      fontFeatures: hasTabular ? existing : [...existing, const FontFeature.tabularFigures()],
    );
  }

  static TextStyle mono(TextStyle base) {
    final primaryFont = kIsWeb
        ? 'monospace'
        : switch (defaultTargetPlatform) {
            TargetPlatform.macOS || TargetPlatform.iOS => 'SF Mono',
            TargetPlatform.windows => 'Cascadia Mono',
            _ => 'monospace',
          };
    final existing = base.fontFeatures ?? const <FontFeature>[];
    final hasTabular = existing.any((f) => f.feature == 'tnum' && f.value == 1);
    return base.copyWith(
      fontFamily: primaryFont,
      fontFamilyFallback: const [
        'Cascadia Code',
        'Consolas',
        'SF Mono',
        'Menlo',
        'JetBrains Mono',
        'DejaVu Sans Mono',
        'monospace',
      ],
      fontFeatures: hasTabular ? existing : [...existing, const FontFeature.tabularFigures()],
    );
  }
}

/// On desktop, we need to add additional padding to achieve the same visual appearance as on mobile
double get desktopPaddingFix => checkPlatformIsDesktop() ? 8 : 0;

ThemeData getTheme(ColorMode colorMode, Brightness brightness, DynamicColors? dynamicColors) {
  if (colorMode == ColorMode.yaru) {
    return _getYaruTheme(brightness);
  }

  final colorScheme = _determineColorScheme(colorMode, brightness, dynamicColors);
  final tokens = PulseTokens.fallback(colorScheme.brightness);

  final lightInputBorder = OutlineInputBorder(
    borderSide: BorderSide(color: colorScheme.secondaryContainer),
    borderRadius: _borderRadius,
  );

  final darkInputBorder = OutlineInputBorder(
    borderSide: BorderSide(color: colorScheme.outlineVariant),
    borderRadius: _borderRadius,
  );

  // https://github.com/localsend/localsend/issues/52
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  if (checkPlatform([TargetPlatform.windows])) {
    fontFamily = switch (LocaleSettings.currentLocale) {
      AppLocale.ja => 'Yu Gothic UI',
      AppLocale.ko => 'Malgun Gothic',
      AppLocale.zhCn => 'Microsoft YaHei UI',
      AppLocale.zhHk || AppLocale.zhTw => 'Microsoft JhengHei UI',
      _ => 'Segoe UI Variable Display',
    };
    fontFamilyFallback = const [
      'Segoe UI Variable Display',
      'Segoe UI',
      'Microsoft YaHei UI',
      'sans-serif',
    ];
  } else if (checkPlatform([TargetPlatform.linux])) {
    fontFamily = switch (LocaleSettings.currentLocale) {
      AppLocale.ja => 'Noto Sans CJK JP',
      AppLocale.ko => 'Noto Sans CJK KR',
      AppLocale.zhCn => 'Noto Sans CJK SC',
      AppLocale.zhHk || AppLocale.zhTw => 'Noto Sans CJK TC',
      _ => 'Noto Sans',
    };
    fontFamilyFallback = const ['Noto Sans', 'Roboto', 'sans-serif'];
  } else {
    fontFamily = null;
    fontFamilyFallback = null;
  }

  final buttonPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 8 + desktopPaddingFix);
  final buttonMinSize = Size(64, 42 + desktopPaddingFix);

  final baseTheme = ThemeData(
    colorScheme: colorScheme,
    useMaterial3: true,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
  );
  final textTheme = _buildTextTheme(baseTheme.textTheme, colorScheme, fontFamily, fontFamilyFallback);

  return baseTheme.copyWith(
    textTheme: textTheme,
    cardTheme: CardThemeData(
      elevation: 0,
      color: colorScheme.brightness == Brightness.light ? colorScheme.surfaceContainerLow : colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: _cardBorderRadius,
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: colorScheme.brightness == Brightness.light ? 0.55 : 0.65),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      elevation: 0,
      backgroundColor: colorScheme.brightness == Brightness.dark ? colorScheme.surfaceContainer : colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusXl),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: colorScheme.brightness == Brightness.light ? 0.45 : 0.7),
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      elevation: 0,
      showDragHandle: true,
      backgroundColor: colorScheme.brightness == Brightness.dark ? colorScheme.surfaceContainer : colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 2,
      backgroundColor: colorScheme.brightness == Brightness.dark ? colorScheme.surfaceContainerHighest : colorScheme.inverseSurface,
      contentTextStyle: textTheme.bodyMedium?.copyWith(
        color: colorScheme.brightness == Brightness.dark ? colorScheme.onSurface : colorScheme.onInverseSurface,
      ),
      actionTextColor: colorScheme.brightness == Brightness.dark ? tokens.accentCyan : colorScheme.inversePrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusPill),
        side: colorScheme.brightness == Brightness.dark
            ? BorderSide(color: colorScheme.outline.withValues(alpha: 0.45))
            : BorderSide.none,
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
      ),
      side: BorderSide(
        color: colorScheme.outlineVariant.withValues(alpha: colorScheme.brightness == Brightness.light ? 0.55 : 0.75),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: colorScheme.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(color: colorScheme.onPrimaryContainer);
        }
        return IconThemeData(color: colorScheme.onSurfaceVariant);
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      indicatorColor: colorScheme.primaryContainer,
      selectedIconTheme: IconThemeData(color: colorScheme.onPrimaryContainer),
      unselectedIconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
      selectedLabelTextStyle: TextStyle(
        color: colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colorScheme.brightness == Brightness.light
          ? colorScheme.secondaryContainer.withValues(alpha: 0.55)
          : colorScheme.surfaceContainerHigh.withValues(alpha: 0.72),
      border: colorScheme.brightness == Brightness.light ? lightInputBorder : darkInputBorder,
      focusedBorder: OutlineInputBorder(
        borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        borderRadius: _borderRadius,
      ),
      enabledBorder: colorScheme.brightness == Brightness.light ? lightInputBorder : darkInputBorder,
      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        foregroundColor: colorScheme.brightness == Brightness.dark ? Colors.white : null,
        shape: RoundedRectangleBorder(borderRadius: _borderRadius),
        padding: buttonPadding,
        minimumSize: buttonMinSize,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: _borderRadius),
        padding: buttonPadding,
        minimumSize: buttonMinSize,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: _borderRadius),
        padding: buttonPadding,
        minimumSize: buttonMinSize,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: _borderRadius),
        padding: buttonPadding,
        minimumSize: buttonMinSize,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: _borderRadius),
        selectedBackgroundColor: colorScheme.primaryContainer,
        selectedForegroundColor: colorScheme.onPrimaryContainer,
      ),
    ),
    extensions: [
      tokens,
    ],
  );
}

TextTheme _buildTextTheme(
  TextTheme base,
  ColorScheme colorScheme,
  String? fontFamily,
  List<String>? fontFamilyFallback,
) {
  TextStyle? style(TextStyle? s, {FontWeight? weight, double? size, double? height, double? letterSpacing}) {
    if (s == null) return null;
    return s.copyWith(
      fontFamily: fontFamily ?? s.fontFamily,
      fontFamilyFallback: fontFamilyFallback ?? s.fontFamilyFallback,
      fontWeight: weight ?? s.fontWeight,
      fontSize: size ?? s.fontSize,
      height: height ?? s.height,
      letterSpacing: letterSpacing ?? s.letterSpacing,
    );
  }

  return base.copyWith(
    headlineSmall: style(base.headlineSmall, weight: FontWeight.w700, height: 1.25),
    titleLarge: style(base.titleLarge, weight: FontWeight.w600, height: 1.25),
    titleMedium: style(base.titleMedium, weight: FontWeight.w600, height: 1.3),
    titleSmall: style(base.titleSmall, weight: FontWeight.w600, height: 1.35),
    bodyLarge: style(base.bodyLarge, height: 1.45),
    bodyMedium: style(base.bodyMedium, height: 1.45),
    bodySmall: style(base.bodySmall, height: 1.4)?.copyWith(color: colorScheme.onSurfaceVariant),
    labelLarge: style(base.labelLarge, weight: FontWeight.w600, height: 1.25),
    labelMedium: style(base.labelMedium, weight: FontWeight.w500, height: 1.25),
    labelSmall: style(base.labelSmall, weight: FontWeight.w500, height: 1.2),
  );
}

Future<void> updateSystemOverlayStyle(BuildContext context) async {
  final brightness = Theme.of(context).brightness;
  await updateSystemOverlayStyleWithBrightness(brightness);
}

Future<void> updateSystemOverlayStyleWithBrightness(Brightness brightness) async {
  if (checkPlatform([TargetPlatform.android])) {
    // See https://github.com/flutter/flutter/issues/90098
    final darkMode = brightness == Brightness.dark;
    final androidSdkInt = RefenaScope.defaultRef.read(deviceInfoProvider).androidSdkInt ?? 0;
    final bool edgeToEdge = androidSdkInt >= 29;

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge); // ignore: unawaited_futures

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: brightness == Brightness.light ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: edgeToEdge ? Colors.transparent : (darkMode ? Colors.black : Colors.white),
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: darkMode ? Brightness.light : Brightness.dark,
      ),
    );
  } else {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarBrightness: brightness, // iOS
        statusBarColor: Colors.transparent, // Not relevant to this issue
      ),
    );
  }
}

extension ThemeDataExt on ThemeData {
  /// This is the actual [cardColor] being used.
  Color get cardColorWithElevation {
    return ElevationOverlay.applySurfaceTint(cardColor, colorScheme.surfaceTint, 1);
  }
}

extension ColorSchemeExt on ColorScheme {
  Color get warning {
    return brightness == Brightness.dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);
  }

  Color? get secondaryContainerIfDark {
    return brightness == Brightness.dark ? secondaryContainer : null;
  }

  Color? get onSecondaryContainerIfDark {
    return brightness == Brightness.dark ? onSecondaryContainer : null;
  }
}

extension InputDecorationThemeExt on InputDecorationThemeData {
  BorderRadius get borderRadius => _borderRadius;
}

ColorScheme _determineColorScheme(ColorMode mode, Brightness brightness, DynamicColors? dynamicColors) {
  final defaultColorScheme = ColorScheme.fromSeed(
    seedColor: _brandSeedColor,
    brightness: brightness,
  );

  final calibratedDefault = brightness == Brightness.dark && mode == ColorMode.localsend
      ? defaultColorScheme.copyWith(
          surface: const Color(0xFF0B1120),
          surfaceContainerLowest: const Color(0xFF080D1A),
          surfaceContainerLow: const Color(0xFF0F172A),
          surfaceContainer: const Color(0xFF111C33),
          surfaceContainerHigh: const Color(0xFF162646),
          surfaceContainerHighest: const Color(0xFF233354),
          outlineVariant: const Color(0xFF233354),
          outline: const Color(0xFF33476D),
        )
      : defaultColorScheme;

  final colorScheme = switch (mode) {
    ColorMode.system => brightness == Brightness.light ? dynamicColors?.light : dynamicColors?.dark,
    ColorMode.localsend => calibratedDefault,
    ColorMode.oled => (dynamicColors?.dark ?? defaultColorScheme).copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF070B14),
      surfaceContainer: const Color(0xFF0C1322),
      surfaceContainerHigh: const Color(0xFF121C30),
      surfaceContainerHighest: const Color(0xFF1A2640),
      outlineVariant: const Color(0xFF1A2640),
      outline: const Color(0xFF2C3E5F),
    ),
    ColorMode.yaru => throw 'Should reach here',
  };

  return colorScheme ?? calibratedDefault;
}

ThemeData _getYaruTheme(Brightness brightness) {
  final baseTheme = brightness == Brightness.light ? yaru.yaruLight : yaru.yaruDark;
  final colorScheme = baseTheme.colorScheme;
  final tokens = PulseTokens.fallback(colorScheme.brightness);

  final lightInputBorder = OutlineInputBorder(
    borderSide: BorderSide(color: colorScheme.secondaryContainer),
    borderRadius: _borderRadius,
  );

  final darkInputBorder = OutlineInputBorder(
    borderSide: BorderSide(color: colorScheme.secondaryContainer),
    borderRadius: _borderRadius,
  );

  return baseTheme.copyWith(
    navigationBarTheme: colorScheme.brightness == Brightness.dark
        ? NavigationBarThemeData(
            iconTheme: WidgetStateProperty.all(const IconThemeData(color: Colors.white)),
          )
        : null,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colorScheme.secondaryContainer,
      border: colorScheme.brightness == Brightness.light ? lightInputBorder : darkInputBorder,
      focusedBorder: colorScheme.brightness == Brightness.light ? lightInputBorder : darkInputBorder,
      enabledBorder: colorScheme.brightness == Brightness.light ? lightInputBorder : darkInputBorder,
      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 10),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        foregroundColor: colorScheme.brightness == Brightness.dark ? Colors.white : null,
        padding: checkPlatformIsDesktop() ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        padding: checkPlatformIsDesktop() ? const EdgeInsets.all(16) : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
    ),
    extensions: [
      ...baseTheme.extensions.values,
      tokens,
    ],
  );
}
