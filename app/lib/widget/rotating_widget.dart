import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/util/ui/animations_status.dart';

class RotatingWidget extends StatefulWidget {
  final Duration duration;
  final bool spinning;
  final bool reverse;
  final Widget child;

  const RotatingWidget({
    required this.duration,
    this.spinning = true,
    this.reverse = false,
    required this.child,
    super.key,
  });

  @override
  State<RotatingWidget> createState() => RotatingWidgetState();
}

class RotatingWidgetState extends State<RotatingWidget> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _turnsAnimation;
  bool _isSpinning = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _updateTurnsAnimation();
  }

  void _updateTurnsAnimation() {
    _turnsAnimation = Tween<double>(
      begin: 0,
      end: widget.reverse ? -1.0 : 1.0,
    ).animate(_controller);
  }

  void _syncSpinning(bool shouldSpin) {
    if (shouldSpin == _isSpinning) {
      return;
    }
    _isSpinning = shouldSpin;
    if (shouldSpin) {
      unawaited(_controller.repeat());
    } else {
      _controller.stop();
    }
  }

  @override
  void didUpdateWidget(covariant RotatingWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
      if (_isSpinning) {
        unawaited(_controller.repeat());
      }
    }
    if (widget.reverse != oldWidget.reverse) {
      _updateTurnsAnimation();
    }
    if (!widget.spinning && _isSpinning) {
      _syncSpinning(false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animationsEnabled = tryWatchAnimationEnabled(context, fallback: true);
    _syncSpinning(widget.spinning && animationsEnabled);

    return RotationTransition(
      turns: _turnsAnimation,
      child: widget.child,
    );
  }
}
