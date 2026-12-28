import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:localsend_app/gen/strings.g.dart';
import 'package:routerino/routerino.dart';

class AvatarCropPage extends StatefulWidget with PopsWithResult<Uint8List?> {
  final Uint8List imageBytes;

  const AvatarCropPage({
    required this.imageBytes,
  });

  static Future<Uint8List?> open({
    required BuildContext context,
    required Uint8List imageBytes,
  }) {
    return context.pushWithResult<Uint8List?, AvatarCropPage>(
      () => AvatarCropPage(imageBytes: imageBytes),
    );
  }

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  late final img.Image _image;
  late final MemoryImage _imageProvider;
  late double _cropSize;
  late double _cropCenterX;
  late double _cropCenterY;

  double _minCropSize = 1;
  double _maxCropSize = 1;

  @override
  void initState() {
    super.initState();
    final decoded = img.decodeImage(widget.imageBytes);
    if (decoded == null) {
      throw Exception('Failed to decode image');
    }
    _image = decoded;
    _imageProvider = MemoryImage(widget.imageBytes);
    _maxCropSize = min(_image.width, _image.height).toDouble();
    _minCropSize = max(32, _maxCropSize * 0.1);
    _cropSize = _maxCropSize * 0.8;
    _cropCenterX = _image.width / 2;
    _cropCenterY = _image.height / 2;
    _clampCropCenter();
  }

  void _clampCropCenter() {
    final half = _cropSize / 2;
    _cropCenterX = _cropCenterX.clamp(half, _image.width - half);
    _cropCenterY = _cropCenterY.clamp(half, _image.height - half);
  }

  void _onCropSizeChanged(double value) {
    setState(() {
      _cropSize = value;
      _clampCropCenter();
    });
  }

  void _onCropDrag(Offset delta, double scale) {
    setState(() {
      _cropCenterX += delta.dx / scale;
      _cropCenterY += delta.dy / scale;
      _clampCropCenter();
    });
  }

  Uint8List? _cropImage() {
    final half = _cropSize / 2;
    final left = (_cropCenterX - half).round().clamp(0, _image.width - 1);
    final top = (_cropCenterY - half).round().clamp(0, _image.height - 1);
    final maxSize = min<int>(_image.width - left, _image.height - top);
    final size = _cropSize.round().clamp(1, maxSize);
    final cropped = img.copyCrop(_image, x: left, y: top, width: size, height: size);
    return Uint8List.fromList(img.encodePng(cropped));
  }

  Widget _buildCircularPreview(double previewSize, {required Key key}) {
    final half = _cropSize / 2;
    final cropLeft = _cropCenterX - half;
    final cropTop = _cropCenterY - half;
    final scale = previewSize / _cropSize;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: key,
          width: previewSize,
          height: previewSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: colorScheme.primary.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: ClipOval(
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: -cropLeft * scale,
                  top: -cropTop * scale,
                  width: _image.width * scale,
                  height: _image.height * scale,
                  child: Image(
                    image: _imageProvider,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${previewSize.round()}px',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t.settingsTab.network.avatar.cropTitle),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final result = _cropImage();
              widget.popWithResult(context, result);
            },
            child: Text(t.settingsTab.network.avatar.confirm),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final areaWidth = constraints.maxWidth;
                final areaHeight = constraints.maxHeight;
                final scale = min(areaWidth / _image.width, areaHeight / _image.height);
                final displayWidth = _image.width * scale;
                final displayHeight = _image.height * scale;
                final offsetX = (areaWidth - displayWidth) / 2;
                final offsetY = (areaHeight - displayHeight) / 2;

                final half = _cropSize / 2;
                final cropRect = Rect.fromLTWH(
                  offsetX + (_cropCenterX - half) * scale,
                  offsetY + (_cropCenterY - half) * scale,
                  _cropSize * scale,
                  _cropSize * scale,
                );

                return GestureDetector(
                  onPanUpdate: (details) => _onCropDrag(details.delta, scale),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: SizedBox(
                          width: displayWidth,
                          height: displayHeight,
                          child: Image(
                            image: _imageProvider,
                            fit: BoxFit.fill,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                      CustomPaint(
                        key: const ValueKey('avatar-crop-overlay'),
                        painter: _CropOverlayPainter(cropRect: cropRect),
                        child: const SizedBox.expand(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _buildCircularPreview(64, key: const ValueKey('avatar-crop-preview-64')),
                    const SizedBox(width: 20),
                    _buildCircularPreview(32, key: const ValueKey('avatar-crop-preview-32')),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(t.settingsTab.network.avatar.cropSize),
                    Text(
                      t.settingsTab.network.avatar.cropSizePixels(size: _cropSize.round()),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
                Slider(
                  min: _minCropSize,
                  max: _maxCropSize,
                  value: _cropSize.clamp(_minCropSize, _maxCropSize),
                  onChanged: _onCropSizeChanged,
                ),
                Text(
                  t.settingsTab.network.avatar.cropSizeRangeHint(
                    min: _minCropSize.round(),
                    max: _maxCropSize.round(),
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CropOverlayPainter extends CustomPainter {
  final Rect cropRect;

  const _CropOverlayPainter({required this.cropRect});

  @override
  void paint(Canvas canvas, Size size) {
    final dimPaint = Paint()..color = const Color(0x99000000);
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(cropRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, dimPaint);

    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawOval(cropRect, borderPaint);

    final innerHairlinePaint = Paint()
      ..color = const Color(0x40000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawOval(cropRect.deflate(1.5), innerHairlinePaint);
  }

  @override
  bool shouldRepaint(covariant _CropOverlayPainter oldDelegate) {
    return oldDelegate.cropRect != cropRect;
  }
}
