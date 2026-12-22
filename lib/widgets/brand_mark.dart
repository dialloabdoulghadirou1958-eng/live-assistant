import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Geometric brand mark for "Diapason": three balanced harmonic bars inscribed
/// inside a crisp open acoustic ring.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _DiapasonMarkPainter(
          ringColor: colors.ink,
          accentColor: colors.accent,
        ),
      ),
    );
  }
}

class _DiapasonMarkPainter extends CustomPainter {
  _DiapasonMarkPainter({
    required this.ringColor,
    required this.accentColor,
  }) : _ringPaint = Paint()
         ..style = PaintingStyle.stroke
         ..strokeCap = StrokeCap.round
         ..color = ringColor,
       _barPaint = Paint()
         ..style = PaintingStyle.stroke
         ..strokeCap = StrokeCap.round
         ..color = ringColor,
       _accentBarPaint = Paint()
         ..style = PaintingStyle.stroke
         ..strokeCap = StrokeCap.round
         ..color = accentColor;

  final Color ringColor;
  final Color accentColor;
  final Paint _ringPaint;
  final Paint _barPaint;
  final Paint _accentBarPaint;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    if (s <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final stroke = math.max(1.5, s * 0.085);

    _ringPaint.strokeWidth = stroke;
    _barPaint.strokeWidth = stroke;
    _accentBarPaint.strokeWidth = stroke;

    // Open acoustic aperture ring.
    final radius = s * 0.43;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: radius),
      -math.pi * 0.72,
      math.pi * 1.44,
      false,
      _ringPaint,
    );

    // Three harmonic tuning bars (center bar accented).
    final dx = s * 0.165;
    canvas.drawLine(
      Offset(c.dx - dx, c.dy - s * 0.10),
      Offset(c.dx - dx, c.dy + s * 0.10),
      _barPaint,
    );
    canvas.drawLine(
      Offset(c.dx, c.dy - s * 0.22),
      Offset(c.dx, c.dy + s * 0.22),
      _accentBarPaint,
    );
    canvas.drawLine(
      Offset(c.dx + dx, c.dy - s * 0.14),
      Offset(c.dx + dx, c.dy + s * 0.14),
      _barPaint,
    );
  }

  @override
  bool shouldRepaint(_DiapasonMarkPainter oldDelegate) =>
      oldDelegate.ringColor != ringColor ||
      oldDelegate.accentColor != accentColor;
}
