import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';

extension SnackbarExt on BuildContext {
  void showSnackBar(String text) {
    final scaffold = ScaffoldMessenger.of(this);
    final tokens = pulseTokens;
    final colorScheme = Theme.of(this).colorScheme;
    final isDark = Theme.of(this).brightness == Brightness.dark;
    scaffold.removeCurrentSnackBar();
    scaffold.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: isDark ? colorScheme.surfaceContainerHighest : colorScheme.inverseSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusPill),
          side: isDark ? BorderSide(color: colorScheme.outline.withValues(alpha: 0.45)) : BorderSide.none,
        ),
        content: Text(
          text,
          style: TextStyle(
            color: isDark ? colorScheme.onSurface : colorScheme.onInverseSurface,
          ),
        ),
      ),
    );
  }
}
