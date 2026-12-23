import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Luminous dark-glass circular microphone button with a razor-sharp white
/// ring and chromatic cyan/turquoise outer aura.
///
/// Built procedurally with [CustomPainter] for zero raster artifacts, crisp
/// rendering at every DPI, and fluid real-time audio reactivity:
/// - **Idle**: deep midnight-obsidian glass disc encircled by a glowing white
///   ring with a subtle rotating cyan/turquoise chromatic rim and crisp
///   outlined microphone glyph.
/// - **Connecting**: animated cyan/violet sweep arc with cancel icon.
/// - **Active (live)**: shifts gracefully to a luminous coral/white ring with a
///   perimeter pulse reacting directly to real `amplitude`.
class MicKey extends StatefulWidget {
  const MicKey({
    super.key,
    required this.onToggle,
    required this.isActive,
    required this.isConnecting,
    required this.amplitude,
    this.hasError = false,
    this.size = 68,
  });

  final VoidCallback onToggle;
  final bool isActive;
  final bool isConnecting;
  final bool hasError;
  final ValueListenable<double> amplitude;
  final double size;

  @override
  State<MicKey> createState() => _MicKeyState();
}

class _MicKeyState extends State<MicKey> with SingleTickerProviderStateMixin {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );
  bool _reduced = false;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant MicKey oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isConnecting != widget.isConnecting ||
        oldWidget.isActive != widget.isActive) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (_reduced || !_tickerEnabled) {
      if (_sheen.isAnimating) _sheen.stop();
      return;
    }
    _sheen.duration = widget.isConnecting
        ? const Duration(milliseconds: 1400)
        : widget.isActive
        ? const Duration(milliseconds: 2600)
        : const Duration(milliseconds: 6000);
    if (!_sheen.isAnimating) _sheen.repeat();
  }

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final size = widget.size < 52 ? 52.0 : widget.size;
    final outerSize = size + 22;

    final label = widget.isActive
        ? 'Arrêter la conversation'
        : widget.isConnecting
        ? 'Annuler la connexion'
        : 'Démarrer la conversation';

    return Semantics(
      button: true,
      enabled: true,
      label: label,
      excludeSemantics: true,
      onTap: () {
        HapticFeedback.mediumImpact();
        widget.onToggle();
      },
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: AnimatedScale(
            scale: _pressed ? 0.92 : (_hovered ? 1.05 : 1.0),
            duration: reduced ? Duration.zero : AppMotion.micro,
            curve: AppMotion.emphasized,
            child: SizedBox(
              width: outerSize,
              height: outerSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Procedural luminous glass ring + chromatic cyan aura.
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([
                          _sheen,
                          widget.amplitude,
                        ]),
                        builder: (context, _) {
                          return CustomPaint(
                            size: Size.square(outerSize),
                            painter: _LuminousMicRingPainter(
                              discSize: size,
                              phase: reduced ? 0.2 : _sheen.value,
                              amplitude: widget.isActive
                                  ? widget.amplitude.value.clamp(0.0, 1.0)
                                  : 0.0,
                              isActive: widget.isActive,
                              isConnecting: widget.isConnecting,
                              hasError: widget.hasError,
                              isHovered: _hovered,
                              isFocused: _focused,
                              isDark: colors.isDark,
                              errorColor: colors.error,
                              accentColor: colors.accent,
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  // Interactive tap surface strictly matching the circular disc.
                  Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      splashColor:
                          (widget.isActive ? colors.error : colors.accent)
                              .withValues(alpha: 0.22),
                      highlightColor: Colors.white.withValues(alpha: 0.06),
                      onTap: () {
                        HapticFeedback.mediumImpact();
                        widget.onToggle();
                      },
                      onFocusChange: (value) {
                        if (_focused != value) setState(() => _focused = value);
                      },
                      onHighlightChanged: (value) {
                        if (_pressed != value) setState(() => _pressed = value);
                      },
                      child: SizedBox(
                        width: size,
                        height: size,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: reduced ? Duration.zero : AppMotion.micro,
                            child: widget.isActive
                                ? Icon(
                                    Icons.stop_rounded,
                                    key: const ValueKey('stop'),
                                    size: size * 0.38,
                                    color: Colors.white,
                                  )
                                : widget.isConnecting
                                ? Icon(
                                    Icons.close_rounded,
                                    key: const ValueKey('cancel'),
                                    size: size * 0.36,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  )
                                : CustomPaint(
                                    key: const ValueKey('mic'),
                                    size: Size.square(size * 0.44),
                                    painter: _OutlinedMicGlyphPainter(
                                      color: _hovered
                                          ? Colors.white
                                          : const Color(0xFFD6DAE2),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LuminousMicRingPainter extends CustomPainter {
  const _LuminousMicRingPainter({
    required this.discSize,
    required this.phase,
    required this.amplitude,
    required this.isActive,
    required this.isConnecting,
    required this.hasError,
    required this.isHovered,
    required this.isFocused,
    required this.isDark,
    required this.errorColor,
    required this.accentColor,
  });

  final double discSize;
  final double phase;
  final double amplitude;
  final bool isActive;
  final bool isConnecting;
  final bool hasError;
  final bool isHovered;
  final bool isFocused;
  final bool isDark;
  final Color errorColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = discSize / 2;
    final rect = Rect.fromCircle(center: center, radius: r);
    final angle = phase * math.pi * 2;

    const cyanBright = Color(0xFF2FF0FF);
    const violetGlint = Color(0xFFA855F7);
    const roseTint = Color(0xFFFB7185);

    final glowColor = isActive
        ? errorColor
        : isConnecting
        ? cyanBright
        : hasError
        ? roseTint
        : accentColor;

    // 0. Subtle ambient lift shadow in light mode so the glass disc floats naturally.
    if (!isDark) {
      final shadowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF0A0C16).withValues(alpha: isHovered ? 0.22 : 0.16),
            const Color(0xFF0A0C16).withValues(alpha: 0.06),
            Colors.transparent,
          ],
          stops: const [0.42, 0.72, 1.0],
        ).createShader(
          Rect.fromCircle(
            center: center.translate(0, 6),
            radius: r + 14.0,
          ),
        );
      canvas.drawCircle(center.translate(0, 6), r + 14.0, shadowPaint);
    }

    // 1. Soft radial outer aura (expands live with mic amplitude when active).
    final haloBoost = isActive ? amplitude * 9.0 : (isHovered ? 3.5 : 0.0);
    final haloR = r + 10.0 + haloBoost;
    final haloAlpha = isActive
        ? 0.28 + amplitude * 0.28
        : (isHovered ? 0.28 : 0.17);
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          glowColor.withValues(alpha: haloAlpha),
          Colors.white.withValues(alpha: haloAlpha * 0.35),
          Colors.transparent,
        ],
        stops: const [0.64, 0.80, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: haloR));
    canvas.drawCircle(center, haloR, haloPaint);

    // 2. Dark translucent midnight-obsidian glass disc interior.
    final discPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.2, -0.35),
        radius: 1.12,
        colors: isActive
            ? [
                Color.lerp(const Color(0xFF1F0C12), errorColor, 0.28)!,
                const Color(0xFF0A060B),
              ]
            : isDark
            ? [const Color(0xFF101522), const Color(0xFF04060E)]
            : [const Color(0xFF1B2030), const Color(0xFF0A0C16)],
        stops: const [0.0, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, r - 0.6, discPaint);

    // Subtle internal rim vignette tying disc interior to the glowing cyan ring.
    final innerEdgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..color = glowColor.withValues(alpha: isActive ? 0.22 : 0.14);
    canvas.drawCircle(center, r - 2.2, innerEdgePaint);

    // 3. Outer cyan chromatic halo stroke (matches reference ring cyan fringe).
    final chromaPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isHovered ? 5.8 : 4.8
      ..shader = SweepGradient(
        transform: GradientRotation(angle),
        colors: isActive
            ? [
                errorColor.withValues(alpha: 0.72),
                Colors.white.withValues(alpha: 0.35),
                errorColor.withValues(alpha: 0.88),
                errorColor.withValues(alpha: 0.72),
              ]
            : hasError
            ? [
                roseTint.withValues(alpha: 0.65),
                const Color(0xFFFDA4AF).withValues(alpha: 0.38),
                violetGlint.withValues(alpha: 0.30),
                roseTint.withValues(alpha: 0.78),
                roseTint.withValues(alpha: 0.65),
              ]
            : [
                cyanBright.withValues(alpha: 0.68),
                accentColor.withValues(alpha: 0.38),
                violetGlint.withValues(alpha: 0.34),
                cyanBright.withValues(alpha: 0.82),
                cyanBright.withValues(alpha: 0.68),
              ],
      ).createShader(rect);
    canvas.drawCircle(center, r, chromaPaint);

    // 4. Razor-sharp luminous white core ring (signature of the user image).
    final coreRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isHovered ? 2.4 : 2.1
      ..shader = SweepGradient(
        transform: GradientRotation(angle),
        colors: isActive
            ? [
                Colors.white.withValues(alpha: 0.96),
                errorColor.withValues(alpha: 0.92),
                Colors.white.withValues(alpha: 0.96),
              ]
            : hasError
            ? [
                Colors.white.withValues(alpha: 0.96),
                const Color(0xFFFDA4AF),
                roseTint.withValues(alpha: 0.88),
                Colors.white.withValues(alpha: 0.96),
              ]
            : [
                Colors.white.withValues(alpha: 0.98),
                const Color(0xFFE6FFFE),
                cyanBright.withValues(alpha: 0.92),
                Colors.white.withValues(alpha: 0.96),
                Colors.white.withValues(alpha: 0.98),
              ],
      ).createShader(rect);
    canvas.drawCircle(center, r, coreRingPaint);

    // 5. Amplitude-reactive outer ripple ring when live.
    if (isActive && amplitude > 0.04) {
      final ampPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = errorColor.withValues(alpha: 0.22 + amplitude * 0.45);
      canvas.drawCircle(center, r + 4.5 + amplitude * 5.0, ampPaint);
    }

    // 6. Crisp rotating sweep indicator when connecting.
    if (isConnecting) {
      final sweepPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.6
        ..color = cyanBright;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r + 5.0),
        angle - math.pi / 2,
        1.45,
        false,
        sweepPaint,
      );
    }

    // 7. Accessible keyboard focus indicator.
    if (isFocused) {
      final focusPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = cyanBright.withValues(alpha: 0.85);
      canvas.drawCircle(center, r + 7.5, focusPaint);
    }
  }

  @override
  bool shouldRepaint(_LuminousMicRingPainter oldDelegate) =>
      oldDelegate.discSize != discSize ||
      oldDelegate.phase != phase ||
      oldDelegate.amplitude != amplitude ||
      oldDelegate.isActive != isActive ||
      oldDelegate.isConnecting != isConnecting ||
      oldDelegate.hasError != hasError ||
      oldDelegate.isHovered != isHovered ||
      oldDelegate.isFocused != isFocused ||
      oldDelegate.isDark != isDark ||
      oldDelegate.errorColor != errorColor ||
      oldDelegate.accentColor != accentColor;
}

/// Crisp minimalist outlined microphone glyph matching the user's reference
/// button (rounded capsule, smooth U-cradle, centered stand stem).
class _OutlinedMicGlyphPainter extends CustomPainter {
  const _OutlinedMicGlyphPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final sw = math.max(1.75, w * 0.088);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    // Capsule body.
    final capW = w * 0.34;
    final capH = h * 0.50;
    final capTop = h * 0.08;
    final capRect = Rect.fromLTWH(cx - capW / 2, capTop, capW, capH);
    canvas.drawRRect(
      RRect.fromRectAndRadius(capRect, Radius.circular(capW / 2)),
      paint,
    );

    // Smooth U-shaped acoustic cradle.
    final cradleR = w * 0.30;
    final cradleCenterY = capTop + capH * 0.68;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cradleCenterY), radius: cradleR),
      0.0,
      math.pi,
      false,
      paint,
    );

    // Short crisp stand stem underneath cradle.
    final stemTop = cradleCenterY + cradleR;
    final stemBottom = (stemTop + h * 0.16).clamp(stemTop, h * 0.94);
    canvas.drawLine(Offset(cx, stemTop), Offset(cx, stemBottom), paint);
  }

  @override
  bool shouldRepaint(_OutlinedMicGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}
