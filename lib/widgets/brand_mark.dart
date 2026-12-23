import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';

/// Signature miniature crystal sphere brand mark matching the main [VoiceOrb]
/// and the application's launcher / favicon icon.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _OrbBrandMarkPainter(isDark: colors.isDark),
        ),
      ),
    );
  }
}

class _OrbBrandMarkPainter extends CustomPainter {
  _OrbBrandMarkPainter({required this.isDark});

  final bool isDark;

  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final Path _wavePath = Path();
  final Path _clipPath = Path();

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    if (s <= 0) return;

    final c = Offset(size.width / 2, size.height / 2);
    final r = s * 0.455;
    final rect = Rect.fromCircle(center: c, radius: r);
    final unit = s / 28.0;

    const cyanCore = Color(0xFF2FF0FF);
    const violetPeak = Color(0xFFA855F7);
    const magentaGlow = Color(0xFFE879F9);
    const indigoDeep = Color(0xFF6366F1);

    // 1. Subtle outer bloom so the crystal rim gleams cleanly on dark & light bars.
    _fillPaint
      ..color = const Color(0xFFFFFFFF)
      ..shader = RadialGradient(
        colors: [
          violetPeak.withValues(alpha: isDark ? 0.28 : 0.18),
          cyanCore.withValues(alpha: isDark ? 0.14 : 0.08),
          Colors.transparent,
        ],
        stops: const [0.55, 0.80, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: s * 0.50));
    canvas.drawCircle(c, s * 0.50, _fillPaint);
    _fillPaint.shader = null;

    // 2. Deep obsidian glass interior.
    _fillPaint
      ..color = const Color(0xFFFFFFFF)
      ..shader = RadialGradient(
        center: const Alignment(-0.22, -0.34),
        radius: 1.05,
        colors: const [Color(0xFF2B1F52), Color(0xFF0C091C), Color(0xFF04030A)],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(rect);
    canvas.drawCircle(c, r, _fillPaint);
    _fillPaint.shader = null;

    // Clip interior optical layers inside the glass globe.
    canvas.save();
    _clipPath
      ..reset()
      ..addOval(rect);
    canvas.clipPath(_clipPath);

    // Bottom violet bounce & upper specular tint.
    final bounceCenter = Offset(c.dx, c.dy + r * 0.72);
    _fillPaint.shader = RadialGradient(
      colors: [
        magentaGlow.withValues(alpha: 0.32),
        violetPeak.withValues(alpha: 0.14),
        Colors.transparent,
      ],
      stops: const [0.0, 0.52, 1.0],
    ).createShader(Rect.fromCircle(center: bounceCenter, radius: r * 0.90));
    canvas.drawCircle(bounceCenter, r * 0.90, _fillPaint);
    _fillPaint.shader = null;

    // Dual-peak violet/cyan ribbon silhouette legible even at 24-28 px.
    const samples = 24;
    const ribbonCount = 5;
    final waveShader = const LinearGradient(
      colors: [Colors.white, cyanCore, indigoDeep, cyanCore, Colors.white],
      stops: [0.0, 0.22, 0.50, 0.78, 1.0],
    ).createShader(rect);

    for (var j = 0; j < ribbonCount; j++) {
      final f = j / (ribbonCount - 1);
      final centered = (f - 0.5) * 2.0;

      _wavePath.reset();
      for (var i = 0; i <= samples; i++) {
        final u = i / samples;
        final xNorm = u * 2.0 - 1.0;
        final rimTaper = math.pow(
          (1.0 - xNorm * xNorm).clamp(0.0, 1.0),
          0.36,
        ).toDouble();
        final leftArch = math.exp(-math.pow((xNorm + 0.48) / 0.28, 2));
        final rightArch = math.exp(-math.pow((xNorm - 0.44) / 0.30, 2));
        final wingLift =
            -(leftArch * 0.86 + rightArch * 0.78) *
            (0.36 + math.max(0.0, centered) * 0.60);
        final frontRipple =
            math.sin(xNorm * math.pi * 2.35 + f * 1.15 - 0.55) * 0.22;
        final yWave =
            (wingLift + frontRipple * (1.0 - 0.3 * centered.abs())) * rimTaper;

        final x = c.dx + xNorm * r * 0.98;
        final y = c.dy + r * 0.06 + yWave * r * 0.76;
        if (i == 0) {
          _wavePath.moveTo(x, y);
        } else {
          _wavePath.lineTo(x, y);
        }
      }

      _strokePaint.strokeWidth = math.max(0.85, 1.05 * unit);
      if (centered > 0.1) {
        _strokePaint
          ..shader = null
          ..color = Color.lerp(
            violetPeak,
            magentaGlow,
            (centered - 0.1) / 0.9,
          )!.withValues(alpha: 0.75);
      } else {
        _strokePaint
          ..shader = waveShader
          ..color = Colors.white.withValues(alpha: 0.80);
      }
      canvas.drawPath(_wavePath, _strokePaint);
    }

    // Incandescent electric-cyan core filament.
    _wavePath.reset();
    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      final xNorm = u * 2.0 - 1.0;
      final rimTaper = math.pow(
        (1.0 - xNorm * xNorm).clamp(0.0, 1.0),
        0.32,
      ).toDouble();
      final coreWave =
          (math.sin(xNorm * math.pi * 2.15 - 0.25) * 0.16 +
              math.sin(xNorm * math.pi * 3.8 + 0.9) * 0.06) *
          rimTaper;
      final x = c.dx + xNorm * r * 0.98;
      final y = c.dy + r * 0.06 + coreWave * r * 0.65;
      if (i == 0) {
        _wavePath.moveTo(x, y);
      } else {
        _wavePath.lineTo(x, y);
      }
    }

    _strokePaint
      ..shader = null
      ..strokeWidth = math.max(1.8, 2.5 * unit)
      ..color = cyanCore.withValues(alpha: 0.72);
    canvas.drawPath(_wavePath, _strokePaint);

    _strokePaint
      ..strokeWidth = math.max(0.95, 1.15 * unit)
      ..color = Colors.white.withValues(alpha: 0.96);
    canvas.drawPath(_wavePath, _strokePaint);

    // Subtle upper specular highlight arc.
    _strokePaint
      ..strokeWidth = math.max(0.9, 1.2 * unit)
      ..color = Colors.white.withValues(alpha: 0.36);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.92),
      -2.35,
      1.35,
      false,
      _strokePaint,
    );

    canvas.restore();

    // 3. Iridescent crystal glass rim.
    final rimShader = const SweepGradient(
      transform: GradientRotation(-1.57),
      colors: [
        Colors.white,
        Color(0xFFF5D0FE),
        violetPeak,
        cyanCore,
        violetPeak,
        Color(0xFFF5D0FE),
        Colors.white,
      ],
    ).createShader(rect);

    _strokePaint
      ..shader = rimShader
      ..strokeWidth = math.max(1.05, 1.35 * unit)
      ..color = Colors.white.withValues(alpha: 0.96);
    canvas.drawCircle(c, r, _strokePaint);
    _strokePaint.shader = null;
  }

  @override
  bool shouldRepaint(_OrbBrandMarkPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
