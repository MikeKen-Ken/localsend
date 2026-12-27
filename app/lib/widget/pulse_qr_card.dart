import 'package:flutter/material.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

class PulseQrCard extends StatefulWidget {
  final String data;
  final double size;
  final double quietZonePadding;
  final double borderRadius;
  final int errorCorrectLevel;
  final VoidCallback? onTap;
  final String? caption;

  const PulseQrCard({
    super.key,
    required this.data,
    this.size = 200.0,
    this.quietZonePadding = 12.0,
    this.borderRadius = 16.0,
    this.errorCorrectLevel = QrErrorCorrectLevel.Q,
    this.onTap,
    this.caption,
  });

  @override
  State<PulseQrCard> createState() => _PulseQrCardState();
}

class _PulseQrCardState extends State<PulseQrCard> {
  late Widget _qrView;

  @override
  void initState() {
    super.initState();
    _qrView = _buildQrView();
  }

  @override
  void didUpdateWidget(PulseQrCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.size != widget.size ||
        oldWidget.errorCorrectLevel != widget.errorCorrectLevel) {
      _qrView = _buildQrView();
    }
  }

  Widget _buildQrView() {
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: PrettyQrView.data(
          errorCorrectLevel: widget.errorCorrectLevel,
          data: widget.data,
          decoration: const PrettyQrDecoration(
            shape: PrettyQrSmoothSymbol(
              roundFactor: 0,
              color: Colors.black,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effectiveQuietZone = widget.quietZonePadding < 12.0 ? 12.0 : widget.quietZonePadding;
    final radius = BorderRadius.circular(widget.borderRadius);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : colorScheme.outlineVariant;

    final content = Padding(
      padding: EdgeInsets.all(effectiveQuietZone),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _qrView,
          if (widget.caption != null && widget.caption!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.caption!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.black87,
                  ),
            ),
          ],
        ],
      ),
    );

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.onTap != null
          ? InkWell(
              onTap: widget.onTap,
              borderRadius: radius,
              child: content,
            )
          : content,
    );
  }
}
