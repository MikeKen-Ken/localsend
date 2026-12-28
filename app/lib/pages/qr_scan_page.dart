import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/util/direct_link_router.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/util/ui/animations_status.dart';
import 'package:localsend_app/util/ui/snackbar.dart';
import 'package:localsend_app/widget/custom_basic_appbar.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class QrScanPage extends StatefulWidget {
  const QrScanPage();

  static Future<void> open(BuildContext context) async {
    if (checkPlatform([TargetPlatform.android, TargetPlatform.iOS])) {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        if (!context.mounted) {
          return;
        }

        if (status.isPermanentlyDenied) {
          await showDialog(
            context: context,
            builder: (_) => AlertDialog(
              title: Text(t.dialogs.qr.cameraPermissionTitle),
              content: Text(t.dialogs.qr.cameraPermissionDenied),
              actions: [
                TextButton(
                  onPressed: () => context.pop(),
                  child: Text(t.general.close),
                ),
                TextButton(
                  onPressed: () async {
                    context.pop();
                    await openAppSettings();
                  },
                  child: Text(t.dialogs.qr.openSettings),
                ),
              ],
            ),
          );
        } else {
          context.showSnackBar(t.dialogs.qr.cameraRequired);
        }
        return;
      }
    }

    if (context.mounted) {
      await context.push(() => const QrScanPage());
    }
  }

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> with Refena {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
  );
  bool _handled = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handled) {
      return;
    }

    final rawValue = capture.barcodes.firstOrNull?.rawValue;
    if (rawValue == null) {
      return;
    }

    final target = DirectLinkRouter.tryParse(rawValue);
    if (target == null) {
      context.showSnackBar(t.dialogs.qr.invalidCode);
      return;
    }

    _handled = true;
    await _controller.stop();
    if (!mounted) {
      return;
    }
    final files = ref.read(selectedSendingFilesProvider);
    await DirectLinkRouter.navigate(
      context: context,
      target: target,
      initialFiles: files,
    );
    if (mounted) {
      _handled = false;
      await _controller.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: basicLocalSendAppbar(t.dialogs.qr.scanTitle),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                ),
                const Positioned.fill(
                  child: IgnorePointer(
                    child: QrScannerOverlay(),
                  ),
                ),
                if (checkPlatform([TargetPlatform.android]))
                  Positioned(
                    bottom: 16,
                    right: 16,
                    child: IconButton.filled(
                      onPressed: () => _controller.toggleTorch(),
                      icon: const Icon(Icons.flash_on),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              t.dialogs.qr.scanHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

@visibleForTesting
class QrScannerOverlay extends StatefulWidget {
  final double scanSize;
  final double borderRadius;

  const QrScannerOverlay({
    super.key,
    this.scanSize = 250,
    this.borderRadius = 20,
  });

  @override
  State<QrScannerOverlay> createState() => _QrScannerOverlayState();
}

class _QrScannerOverlayState extends State<QrScannerOverlay> with SingleTickerProviderStateMixin {
  AnimationController? _beamController;
  bool _animating = false;

  void _syncBeam(bool active) {
    if (active == _animating) {
      return;
    }
    _animating = active;
    if (active) {
      _beamController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 2000),
      );
      unawaited(_beamController!.repeat(reverse: true));
    } else {
      _beamController?.stop();
    }
  }

  @override
  void dispose() {
    _beamController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animationsEnabled = tryWatchAnimationEnabled(context, fallback: false);
    _syncBeam(animationsEnabled);
    final tokens = context.pulseTokens;

    if (!animationsEnabled || _beamController == null) {
      return CustomPaint(
        key: const ValueKey('qr-scanner-overlay'),
        painter: _ScannerOverlayPainter(
          scanSize: widget.scanSize,
          borderRadius: widget.borderRadius,
          beamProgress: null,
          gradientColors: tokens.brandGradientColors,
        ),
        child: const SizedBox.expand(),
      );
    }

    return AnimatedBuilder(
      key: const ValueKey('qr-scanner-overlay'),
      animation: _beamController!,
      builder: (context, _) {
        return CustomPaint(
          painter: _ScannerOverlayPainter(
            scanSize: widget.scanSize,
            borderRadius: widget.borderRadius,
            beamProgress: Curves.easeInOut.transform(_beamController!.value),
            gradientColors: tokens.brandGradientColors,
          ),
          child: const SizedBox.expand(),
        );
      },
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  final double scanSize;
  final double borderRadius;
  final double? beamProgress;
  final List<Color> gradientColors;

  const _ScannerOverlayPainter({
    required this.scanSize,
    required this.borderRadius,
    required this.beamProgress,
    required this.gradientColors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final effectiveSize = scanSize.clamp(0.0, size.shortestSide);
    final cutoutRect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: effectiveSize,
      height: effectiveSize,
    );
    final cutoutRRect = RRect.fromRectAndRadius(cutoutRect, Radius.circular(borderRadius));

    final scrimPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(cutoutRRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(scrimPath, Paint()..color = const Color(0x99000000));

    final subtleBorderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(cutoutRRect, subtleBorderPaint);

    if (beamProgress != null) {
      canvas.save();
      canvas.clipRRect(cutoutRRect);
      final beamY = cutoutRect.top + 16 + beamProgress! * (cutoutRect.height - 32).clamp(0.0, cutoutRect.height);
      final glowRect = Rect.fromLTRB(cutoutRect.left, beamY - 14, cutoutRect.right, beamY + 14);
      final cyanColor = gradientColors.isNotEmpty ? gradientColors.last : const Color(0xFF06B6D4);
      final glowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            cyanColor.withValues(alpha: 0.0),
            cyanColor.withValues(alpha: 0.28),
            cyanColor.withValues(alpha: 0.0),
          ],
        ).createShader(glowRect);
      canvas.drawRect(glowRect, glowPaint);

      final linePaint = Paint()
        ..shader = LinearGradient(
          colors: [
            cyanColor.withValues(alpha: 0.0),
            cyanColor.withValues(alpha: 0.9),
            Colors.white.withValues(alpha: 0.95),
            cyanColor.withValues(alpha: 0.9),
            cyanColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(cutoutRect.left, beamY - 1, cutoutRect.width, 2))
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(cutoutRect.left + 8, beamY),
        Offset(cutoutRect.right - 8, beamY),
        linePaint,
      );
      canvas.restore();
    }

    final bracketPaint = Paint()
      ..shader = LinearGradient(
        colors: gradientColors.length >= 2
            ? gradientColors
            : const [Color(0xFF2563EB), Color(0xFF06B6D4)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(cutoutRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const arm = 26.0;
    final r = borderRadius.clamp(0.0, effectiveSize / 2);
    final l = cutoutRect.left;
    final t = cutoutRect.top;
    final ri = cutoutRect.right;
    final b = cutoutRect.bottom;

    final brackets = Path()
      // Top-left
      ..moveTo(l, t + r + arm)
      ..lineTo(l, t + r)
      ..arcToPoint(Offset(l + r, t), radius: Radius.circular(r), clockwise: true)
      ..lineTo(l + r + arm, t)
      // Top-right
      ..moveTo(ri - r - arm, t)
      ..lineTo(ri - r, t)
      ..arcToPoint(Offset(ri, t + r), radius: Radius.circular(r), clockwise: true)
      ..lineTo(ri, t + r + arm)
      // Bottom-right
      ..moveTo(ri, b - r - arm)
      ..lineTo(ri, b - r)
      ..arcToPoint(Offset(ri - r, b), radius: Radius.circular(r), clockwise: true)
      ..lineTo(ri - r - arm, b)
      // Bottom-left
      ..moveTo(l + r + arm, b)
      ..lineTo(l + r, b)
      ..arcToPoint(Offset(l, b - r), radius: Radius.circular(r), clockwise: true)
      ..lineTo(l, b - r - arm);

    canvas.drawPath(brackets, bracketPaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) {
    return oldDelegate.scanSize != scanSize ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.beamProgress != beamProgress ||
        oldDelegate.gradientColors != gradientColors;
  }
}
