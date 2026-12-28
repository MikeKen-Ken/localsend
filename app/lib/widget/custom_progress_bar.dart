import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/util/ui/animations_status.dart';

class CustomProgressBar extends StatefulWidget {
  final double? progress;
  final double borderRadius;
  final Color? color;
  final double minHeight;
  final bool useBrandGradient;
  final bool showShimmer;

  const CustomProgressBar({
    super.key,
    required this.progress,
    this.borderRadius = 10,
    this.color,
    this.minHeight = 8,
    this.useBrandGradient = false,
    this.showShimmer = false,
  });

  @override
  State<CustomProgressBar> createState() => _CustomProgressBarState();
}

class _CustomProgressBarState extends State<CustomProgressBar> with SingleTickerProviderStateMixin {
  AnimationController? _shimmerController;
  bool _shimmerActive = false;

  void _syncShimmer(bool active) {
    if (active == _shimmerActive) {
      return;
    }
    _shimmerActive = active;
    if (active) {
      _shimmerController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      );
      unawaited(_shimmerController!.repeat());
    } else {
      _shimmerController?.stop();
    }
  }

  @override
  void dispose() {
    _shimmerController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final targetColor = widget.color ?? Theme.of(context).colorScheme.primary;
    final trackColor = Theme.of(context).colorScheme.surfaceContainerHighest;
    final radius = BorderRadius.circular(widget.borderRadius);

    if (widget.progress == null) {
      _syncShimmer(false);
      return ClipRRect(
        borderRadius: radius,
        child: LinearProgressIndicator(
          value: null,
          color: targetColor,
          backgroundColor: trackColor,
          minHeight: widget.minHeight,
        ),
      );
    }

    final clamped = widget.progress!.clamp(0.0, 1.0);
    final animationsEnabled = widget.showShimmer && tryWatchAnimationEnabled(context, fallback: false);
    final showShimmer = widget.showShimmer && animationsEnabled && clamped > 0.0;
    _syncShimmer(showShimmer);

    final fillDecoration = BoxDecoration(
      color: widget.useBrandGradient ? null : targetColor,
      gradient: widget.useBrandGradient ? context.pulseTokens.brandGradient : null,
      borderRadius: radius,
    );

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: widget.minHeight,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(color: trackColor),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: clamped,
              heightFactor: 1.0,
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    DecoratedBox(decoration: fillDecoration),
                    if (showShimmer && _shimmerController != null)
                      AnimatedBuilder(
                        animation: _shimmerController!,
                        builder: (context, _) {
                          final sweep = -1.6 + _shimmerController!.value * 3.2;
                          return DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment(sweep - 0.6, -0.3),
                                end: Alignment(sweep + 0.6, 0.3),
                                colors: [
                                  Colors.white.withValues(alpha: 0.0),
                                  Colors.white.withValues(alpha: 0.34),
                                  Colors.white.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
