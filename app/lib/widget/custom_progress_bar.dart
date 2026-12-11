import 'package:flutter/material.dart';

class CustomProgressBar extends StatelessWidget {
  final double? progress;
  final double borderRadius;
  final Color? color;
  final double minHeight;

  const CustomProgressBar({
    required this.progress,
    this.borderRadius = 10,
    this.color,
    this.minHeight = 8,
  });

  @override
  Widget build(BuildContext context) {
    final targetColor = color ?? Theme.of(context).colorScheme.primary;
    final trackColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    if (progress == null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: LinearProgressIndicator(
          value: null,
          color: targetColor,
          backgroundColor: trackColor,
          minHeight: minHeight,
        ),
      );
    }

    final clamped = progress!.clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: clamped),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: LinearProgressIndicator(
            value: value,
            color: targetColor,
            backgroundColor: trackColor,
            minHeight: minHeight,
          ),
        );
      },
    );
  }
}
