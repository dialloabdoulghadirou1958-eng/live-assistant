import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Signature de marque « Éclat » : une étoile à quatre branches sertie dans
/// un anneau prismatique, avec son satellite en orbite.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _BrandMarkPainter(colors),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter(this.colors);

  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (s <= 0) return;
    final c = Offset(s / 2, s / 2);
    final dark = colors.isDark;

    // Lueur prismatique derrière le médaillon.
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          colors.spectrumMid.withValues(alpha: dark ? 0.55 : 0.34),
          colors.accentAlt.withValues(alpha: dark ? 0.18 : 0.12),
          colors.accentAlt.withValues(alpha: 0),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: s * 0.56));
    canvas.drawCircle(c, s * 0.56, glowPaint);

    // Anneau prismatique.
    final ringRect = Rect.fromCircle(center: c, radius: s * 0.435);
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.15, s * 0.06)
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [
          colors.accentBright,
          colors.spectrumMid,
          colors.accentAlt,
          colors.gold,
          colors.accentBright,
        ],
        stops: const [0.0, 0.28, 0.55, 0.8, 1.0],
        transform: const GradientRotation(-0.8),
      ).createShader(ringRect);
    canvas.drawArc(ringRect, -1.15, 5.0, false, ringPaint);

    // Éclat orbital.
    final orbitDot = Offset(
      c.dx + math.cos(-0.95) * s * 0.435,
      c.dy + math.sin(-0.95) * s * 0.435,
    );
    canvas.drawCircle(
      orbitDot,
      math.max(1.4, s * 0.072),
      Paint()..color = colors.gold,
    );
    canvas.drawCircle(
      orbitDot,
      math.max(2.4, s * 0.13),
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.gold.withValues(alpha: 0.55),
            colors.gold.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: orbitDot, radius: s * 0.13)),
    );

    // Étoile à quatre branches aux flancs concaves.
    final r = s * 0.30;
    final inner = r * 0.24;
    final star = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + inner, c.dy - inner, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + inner, c.dy + inner, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - inner, c.dy + inner, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - inner, c.dy - inner, c.dx, c.dy - r)
      ..close();
    final starRect = Rect.fromCircle(center: c, radius: r * 1.15);
    final starPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [
          Color(0xFFFFFFFF),
          Color(0xFFB9F7FF),
          Color(0xFFB7B4FF),
          Color(0xFFFFC4E9),
        ],
        stops: const [0.0, 0.28, 0.62, 1.0],
      ).createShader(starRect);
    canvas.drawPath(star, starPaint);

    // Cœur lumineux.
    canvas.drawCircle(
      c,
      math.max(1.0, s * 0.052),
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) =>
      oldDelegate.colors != colors;
}
