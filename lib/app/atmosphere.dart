import 'dart:math' as math;
import 'dart:typed_data' show Float32List;
import 'dart:ui' show ImageFilter, PointMode;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

/// Fond « Éclat » : voile cosmique animé, rubans auroraux, poussière d'étoiles
/// et instruments orbitaux gravés dans la lumière.
///
/// Un seul [Ticker] anime le [CustomPaint] via un [ChangeNotifier] : aucun
/// widget n'est reconstruit à chaque image. En mode « animations réduites »,
/// le fond se fige sur une composition complète.
class AuroraBackdrop extends StatefulWidget {
  const AuroraBackdrop({super.key, required this.child, this.intensity = 1.0});

  final Widget child;

  /// Multiplie l'opacité des rubans (0 = fond uni, 1 = intensité normale).
  final double intensity;

  @override
  State<AuroraBackdrop> createState() => _AuroraBackdropState();
}

class _BackdropFrame extends ChangeNotifier {
  double time = 9.0;
  double _last = 0;

  void advance(double seconds) {
    final dt = (seconds - _last).clamp(0.0, 0.05);
    _last = seconds;
    time += dt == 0 ? 0.016 : dt;
    notifyListeners();
  }
}

class _AuroraBackdropState extends State<AuroraBackdrop>
    with SingleTickerProviderStateMixin {
  final _BackdropFrame _frame = _BackdropFrame();
  late final Ticker _ticker;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      _frame.advance(elapsed.inMicroseconds / 1000000.0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    _reduced = reduced;
    if (reduced) {
      if (_ticker.isActive) _ticker.stop();
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colors.background),
        RepaintBoundary(
          child: CustomPaint(
            painter: _AuroraBackdropPainter(
              frame: _frame,
              colors: colors,
              reducedMotion: _reduced,
              intensity: widget.intensity,
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AuroraBackdropPainter extends CustomPainter {
  _AuroraBackdropPainter({
    required this.frame,
    required this.colors,
    required this.reducedMotion,
    required this.intensity,
  }) : super(repaint: frame);

  final _BackdropFrame frame;
  final AppColors colors;
  final bool reducedMotion;
  final double intensity;

  static Size? _cachedGrainSize;
  static Float32List? _cachedGrainPoints;

  static Float32List _grainPointsFor(Size size) {
    if (_cachedGrainSize == size && _cachedGrainPoints != null) {
      return _cachedGrainPoints!;
    }
    const count = 420;
    final pts = Float32List(count * 2);
    final w = size.width;
    final h = size.height;
    for (var i = 0; i < count; i++) {
      pts[i * 2] = _frac(i * 0.7548776662466927) * w;
      pts[i * 2 + 1] = _frac(i * 0.5698402909980532 + 0.3) * h;
    }
    _cachedGrainSize = size;
    _cachedGrainPoints = pts;
    return pts;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final t = reducedMotion ? 9.0 : frame.time;
    final dark = colors.isDark;
    final gain = intensity.clamp(0.0, 1.5);

    // 1. Voile de fond : dégradé profond + deux halos lents.
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [colors.background, colors.backgroundAlt, colors.background],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), basePaint);

    _glow(
      canvas,
      Offset(
        w * (0.18 + 0.04 * math.sin(t * 0.11)),
        h * (0.16 + 0.03 * math.cos(t * 0.09)),
      ),
      math.max(w, h) * 0.62,
      colors.spectrumMid.withValues(alpha: (dark ? 0.20 : 0.13) * gain),
    );
    _glow(
      canvas,
      Offset(
        w * (0.86 + 0.03 * math.cos(t * 0.08)),
        h * (0.82 + 0.03 * math.sin(t * 0.1)),
      ),
      math.max(w, h) * 0.58,
      colors.accentAlt.withValues(alpha: (dark ? 0.14 : 0.12) * gain),
    );

    // 2. Instruments orbitaux gravés (très discrets, en rotation lente).
    _orbitalInstrument(
      canvas: canvas,
      center: Offset(w * 0.96, h * 0.04),
      radius: math.min(w, h) * 0.42,
      rotation: t * 0.035,
      paintColor: colors.ink,
      accent: colors.accentBright,
      alpha: dark ? 0.09 : 0.07,
      gain: gain,
    );
    _orbitalInstrument(
      canvas: canvas,
      center: Offset(w * 0.02, h * 0.94),
      radius: math.min(w, h) * 0.34,
      rotation: -t * 0.028 + 0.8,
      paintColor: colors.ink,
      accent: colors.spectrumMid,
      alpha: dark ? 0.08 : 0.06,
      gain: gain,
    );

    // 3. Rubans auroraux : trois voiles de lumière qui serpentent.
    _ribbon(
      canvas: canvas,
      size: size,
      t: t,
      yBase: 0.27,
      amp: 0.12,
      thickness: 0.10,
      speed: 1.0,
      phase: 0.2,
      slope: 1.15,
      colorsGradient: [
        colors.accentBright.withValues(alpha: (dark ? 0.40 : 0.26) * gain),
        colors.spectrumMid.withValues(alpha: (dark ? 0.34 : 0.20) * gain),
        colors.accentAlt.withValues(alpha: (dark ? 0.28 : 0.20) * gain),
      ],
      blurSigma: math.max(22.0, math.min(w, h) * 0.055),
    );
    _ribbon(
      canvas: canvas,
      size: size,
      t: t,
      yBase: 0.70,
      amp: 0.10,
      thickness: 0.085,
      speed: -0.78,
      phase: 2.1,
      slope: -0.85,
      colorsGradient: [
        colors.accentAlt.withValues(alpha: (dark ? 0.26 : 0.18) * gain),
        colors.gold.withValues(alpha: (dark ? 0.18 : 0.20) * gain),
        colors.accentBright.withValues(alpha: (dark ? 0.22 : 0.16) * gain),
      ],
      blurSigma: math.max(20.0, math.min(w, h) * 0.05),
    );
    _ribbon(
      canvas: canvas,
      size: size,
      t: t,
      yBase: 0.50,
      amp: 0.075,
      thickness: 0.055,
      speed: 0.55,
      phase: 4.4,
      slope: 0.65,
      colorsGradient: [
        colors.spectrumMid.withValues(alpha: (dark ? 0.18 : 0.10) * gain),
        colors.accentBright.withValues(alpha: (dark ? 0.16 : 0.12) * gain),
        colors.accentAlt.withValues(alpha: (dark ? 0.14 : 0.10) * gain),
      ],
      blurSigma: math.max(18.0, math.min(w, h) * 0.04),
    );

    // 4. Poussière d'étoiles et éclats à quatre branches.
    final starCount = (w * h / 26000).clamp(22, 54).toInt();
    final starPaint = Paint();
    for (var i = 0; i < starCount; i++) {
      final fx = _frac(i * 0.6180339887498949 + 0.13);
      final fy = _frac(i * 0.7548776662466927 + 0.41);
      final x = fx * w + math.sin(t * 0.07 + i) * 6;
      final y = (fy * h - t * (2.2 + (i % 5)) * 0.35) % h;
      final sway = 0.45 + 0.55 * math.sin(t * (0.5 + (i % 7) * 0.11) + i * 1.7);
      final bright = (dark ? 0.42 : 0.20) * sway * gain;
      final radius = (0.7 + (i % 4) * 0.42) * (dark ? 1.0 : 0.86);
      final starColor = switch (i % 5) {
        0 => colors.accentBright,
        1 => colors.accentAlt,
        2 => colors.gold,
        _ => colors.ink,
      };
      if (i % 11 == 0) {
        _sparkle(
          canvas,
          Offset(x, y),
          radius * 4.6,
          starColor.withValues(alpha: bright * 1.25),
        );
      } else {
        starPaint.color = starColor.withValues(alpha: bright);
        canvas.drawCircle(Offset(x, y), radius, starPaint);
      }
    }

    // 5. Grain photographique déterministe (1 seul drawRawPoints mis en cache).
    final grainPaint = Paint()
      ..strokeWidth = 1.05
      ..strokeCap = StrokeCap.round
      ..color = (dark ? Colors.white : colors.ink).withValues(
        alpha: dark ? 0.028 : 0.018,
      );
    canvas.drawRawPoints(PointMode.points, _grainPointsFor(size), grainPaint);
  }

  static double _frac(double value) => value - value.floorToDouble();

  void _glow(Canvas canvas, Offset center, double radius, Color color) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0), color.withValues(alpha: 0)],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  void _orbitalInstrument({
    required Canvas canvas,
    required Offset center,
    required double radius,
    required double rotation,
    required Color paintColor,
    required Color accent,
    required double alpha,
    required double gain,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = paintColor.withValues(alpha: alpha * gain);
    canvas.drawCircle(Offset.zero, radius, line);
    canvas.drawCircle(
      Offset.zero,
      radius * 0.78,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = paintColor.withValues(alpha: alpha * 0.65 * gain),
    );
    canvas.rotate(rotation);
    // Graduations d'astrolabe.
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 48; i++) {
      final angle = i / 48 * math.pi * 2;
      final major = i % 6 == 0;
      final inner = radius * (major ? 0.925 : 0.955);
      final outer = radius * 1.015;
      final dir = Offset(math.cos(angle), math.sin(angle));
      tickPaint
        ..strokeWidth = major ? 1.2 : 0.8
        ..color = (major ? accent : paintColor).withValues(
          alpha: alpha * (major ? 1.9 : 0.9) * gain,
        );
      canvas.drawLine(dir * inner, dir * outer, tickPaint);
    }
    // Arc lumineux tournant.
    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: radius),
      -0.4,
      1.25,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: alpha * 3.2 * gain),
    );
    // Petit satellite.
    final sat = Offset(math.cos(1.0) * radius, math.sin(1.0) * radius);
    canvas.drawCircle(
      sat,
      2.2,
      Paint()..color = accent.withValues(alpha: alpha * 4.0 * gain),
    );
    canvas.restore();
  }

  void _ribbon({
    required Canvas canvas,
    required Size size,
    required double t,
    required double yBase,
    required double amp,
    required double thickness,
    required double speed,
    required double phase,
    required double slope,
    required List<Color> colorsGradient,
    required double blurSigma,
  }) {
    final w = size.width;
    final h = size.height;
    const steps = 26;
    final top = <Offset>[];
    final bottom = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final u = i / steps;
      final x = (u * 1.3 - 0.15) * w;
      final wave =
          math.sin(u * 5.4 + t * 0.21 * speed + phase) * amp * h +
          math.sin(u * 2.6 - t * 0.14 * speed + phase * 1.7) * amp * 0.55 * h;
      final y = yBase * h + wave + (u - 0.5) * slope * 0.14 * h;
      final swell =
          0.55 +
          0.45 * math.sin(u * 4.1 + t * 0.17 * speed + phase * 0.8).abs();
      final half = thickness * h * swell * 0.5;
      top.add(Offset(x, y - half));
      bottom.add(Offset(x, y + half));
    }
    final path = Path()..moveTo(top.first.dx, top.first.dy);
    for (var i = 1; i < top.length; i++) {
      path.lineTo(top[i].dx, top[i].dy);
    }
    for (var i = bottom.length - 1; i >= 0; i--) {
      path.lineTo(bottom[i].dx, bottom[i].dy);
    }
    path.close();

    final shader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        colorsGradient[0].withValues(alpha: 0),
        colorsGradient[0],
        colorsGradient[1],
        colorsGradient[2],
        colorsGradient[2].withValues(alpha: 0),
      ],
      stops: const [0.0, 0.18, 0.48, 0.78, 1.0],
    ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawPath(
      path,
      Paint()
        ..shader = shader
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma),
    );
  }

  void _sparkle(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + radius * 0.12,
        center.dy - radius * 0.12,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + radius * 0.12,
        center.dy + radius * 0.12,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.12,
        center.dy + radius * 0.12,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.12,
        center.dy - radius * 0.12,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_AuroraBackdropPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.intensity != intensity;
}

/// Panneau « verre Éclat » : bordure en dégradé prisme, surface translucide,
/// ombre teintée et option de flou d'arrière-plan.
class AuroraPanel extends StatelessWidget {
  const AuroraPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 28,
    this.blurred = false,
    this.shadow = true,
    this.tint,
    this.glowColor,
    this.borderGradient,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool blurred;
  final bool shadow;
  final Color? tint;
  final Color? glowColor;
  final Gradient? borderGradient;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final borderRadius = BorderRadius.circular(radius);
    final innerRadius = BorderRadius.circular(math.max(0, radius - 1.1));
    final fill =
        tint ??
        (blurred
            ? colors.surfaceGlass
            : colors.surface.withValues(alpha: colors.isDark ? 0.84 : 0.88));
    final glow = glowColor ?? colors.spectrumMid;
    final border =
        borderGradient ??
        LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (colors.isDark ? Colors.white : Colors.white).withValues(
              alpha: colors.isDark ? 0.42 : 0.95,
            ),
            colors.spectrumMid.withValues(alpha: colors.isDark ? 0.32 : 0.22),
            colors.accentAlt.withValues(alpha: colors.isDark ? 0.26 : 0.20),
          ],
          stops: const [0.0, 0.55, 1.0],
        );

    Widget content = DecoratedBox(
      decoration: BoxDecoration(color: fill, borderRadius: innerRadius),
      child: Padding(padding: padding, child: child),
    );
    if (blurred) {
      content = ClipRRect(
        borderRadius: innerRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: content,
        ),
      );
    } else {
      content = ClipRRect(borderRadius: innerRadius, child: content);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          if (shadow)
            BoxShadow(
              color: colors.shadow.withValues(
                alpha: colors.isDark ? 0.42 : 0.11,
              ),
              blurRadius: 36,
              spreadRadius: -12,
              offset: const Offset(0, 18),
            ),
          if (glowColor != null)
            BoxShadow(
              color: glow.withValues(alpha: colors.isDark ? 0.24 : 0.16),
              blurRadius: 40,
              spreadRadius: -10,
              offset: const Offset(0, 10),
            ),
        ],
        gradient: border,
      ),
      child: Padding(padding: const EdgeInsets.all(1.1), child: content),
    );
  }
}

/// Filet horizontal de 1 px, en dégradé ou couleur unie.
class SoftDivider extends StatelessWidget {
  const SoftDivider({
    super.key,
    this.indent = 0,
    this.endIndent = 0,
    this.color,
  });

  final double indent;
  final double endIndent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent, right: endIndent),
      child: SizedBox(
        height: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                (color ?? colors.border).withValues(alpha: 0),
                color ?? colors.border,
                (color ?? colors.border).withValues(alpha: 0),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Texte rempli d'un dégradé (titres signature, chiffres, accents).
class GradientText extends StatelessWidget {
  const GradientText(
    this.text, {
    super.key,
    required this.style,
    this.gradient,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final Gradient? gradient;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shader = (gradient ?? colors.spectrumTextGradient);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => shader.createShader(bounds),
      child: Text(
        text,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: style.copyWith(color: Colors.white),
      ),
    );
  }
}

/// Bouton d'icône circulaire en verre Éclat, cible tactile de 44 px minimum.
class RoundIconButton extends StatefulWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 44,
    this.iconSize = 20,
    this.foreground,
    this.background,
    this.borderColor,
    this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? foreground;
  final Color? background;
  final Color? borderColor;
  final String? semanticLabel;

  @override
  State<RoundIconButton> createState() => _RoundIconButtonState();
}

class _RoundIconButtonState extends State<RoundIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onPressed != null;
    final size = widget.size;
    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: !enabled ? 1.0 : (_pressed ? 0.9 : (_hovered ? 1.06 : 1.0)),
        duration: AppMotion.micro,
        curve: AppMotion.emphasized,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (widget.borderColor ?? colors.borderStrong).withValues(
                  alpha: _hovered && enabled ? 1.0 : 0.9,
                ),
                colors.spectrumMid.withValues(
                  alpha: _hovered && enabled ? 0.7 : 0.32,
                ),
                (widget.borderColor ?? colors.accentAlt).withValues(
                  alpha: _hovered && enabled ? 0.7 : 0.28,
                ),
              ],
            ),
            boxShadow: [
              if (_hovered && enabled)
                BoxShadow(
                  color: colors.spectrumMid.withValues(alpha: 0.28),
                  blurRadius: 22,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
            ],
          ),
          padding: const EdgeInsets.all(1.2),
          child: ClipOval(
            child: Material(
              color: widget.background ?? colors.surfaceGlass,
              child: InkWell(
                onTap: widget.onPressed,
                onHighlightChanged: (value) {
                  if (_pressed != value) setState(() => _pressed = value);
                },
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: size - 2.4,
                  height: size - 2.4,
                  child: Icon(
                    widget.icon,
                    size: widget.iconSize,
                    color: enabled
                        ? (widget.foreground ?? colors.ink)
                        : colors.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Widget wrapped = widget.tooltip == null
        ? button
        : Tooltip(message: widget.tooltip!, child: button);
    if (widget.semanticLabel != null) {
      wrapped = Semantics(
        label: widget.semanticLabel,
        button: true,
        child: wrapped,
      );
    }
    return wrapped;
  }
}
