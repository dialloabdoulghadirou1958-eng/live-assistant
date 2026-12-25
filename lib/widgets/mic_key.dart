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
    this.embedded = false,
  });

  final VoidCallback onToggle;
  final bool isActive;
  final bool isConnecting;
  final bool hasError;
  final ValueListenable<double> amplitude;
  final double size;

  /// Compact optical styling when nested inside the floating live composer dock.
  final bool embedded;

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
  double _smoothAmp = 0.0;
  Duration? _lastTick;
  bool _reduced = false;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    _sheen.addListener(_onTick);
  }

  void _onTick() {
    if (!widget.isActive) {
      if (_smoothAmp != 0.0) _smoothAmp = 0.0;
      _lastTick = null;
      return;
    }
    final now = _sheen.lastElapsedDuration;
    final dt = (_lastTick == null || now == null)
        ? 0.016
        : ((now - _lastTick!).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastTick = now;
    final target = widget.amplitude.value.clamp(0.0, 1.0);
    final rate = target > _smoothAmp ? 6.5 : 3.2;
    final lerp = 1.0 - math.exp(-dt * rate);
    _smoothAmp += (target - _smoothAmp) * lerp;
    if (target < 0.005 && _smoothAmp < 0.005) _smoothAmp = 0.0;
  }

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
      if (!widget.isActive) {
        _smoothAmp = 0.0;
        _lastTick = null;
      }
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (_reduced || !_tickerEnabled) {
      if (_sheen.isAnimating) _sheen.stop();
      return;
    }
    _sheen.duration = widget.isConnecting
        ? const Duration(milliseconds: 1600)
        : widget.isActive
        ? const Duration(milliseconds: 4200)
        : const Duration(milliseconds: 6200);
    if (!_sheen.isAnimating) _sheen.repeat();
  }

  @override
  void dispose() {
    _sheen.removeListener(_onTick);
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final minSize = widget.embedded ? 44.0 : 52.0;
    final size = widget.size < minSize ? minSize : widget.size;
    final outerSize = widget.embedded ? math.max(size + 4.0, 48.0) : size + 22;

    final label = widget.isActive
        ? 'Arrêter la conversation'
        : widget.isConnecting
        ? 'Annuler la connexion'
        : 'Démarrer la conversation';

    final stopIconColor = widget.isActive
        ? (colors.isDark
              ? const Color(0xFFFFF1F2).withValues(alpha: 0.94)
              : const Color(0xFF9F1239))
        : Colors.white;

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
            scale: _pressed ? 0.93 : (_hovered ? 1.04 : 1.0),
            duration: reduced ? Duration.zero : AppMotion.micro,
            curve: AppMotion.emphasized,
            child: SizedBox(
              width: outerSize,
              height: outerSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _sheen,
                        builder: (context, _) {
                          return CustomPaint(
                            size: Size.square(outerSize),
                            painter: _LuminousMicRingPainter(
                              discSize: size,
                              phase: reduced ? 0.2 : _sheen.value,
                              amplitude: (widget.isActive && !reduced)
                                  ? _smoothAmp
                                  : 0.0,
                              isActive: widget.isActive,
                              isConnecting: widget.isConnecting,
                              hasError: widget.hasError,
                              embedded: widget.embedded,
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

                  Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      splashColor:
                          (widget.isActive
                                  ? (colors.isDark
                                        ? const Color(0xFFFB7185)
                                        : colors.error)
                                  : colors.accent)
                              .withValues(alpha: 0.20),
                      highlightColor: (colors.isDark ? Colors.white : colors.ink)
                          .withValues(alpha: 0.06),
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
                        width: widget.embedded ? outerSize : size,
                        height: widget.embedded ? outerSize : size,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: reduced ? Duration.zero : AppMotion.micro,
                            child: widget.isActive
                                ? Icon(
                                    Icons.stop_rounded,
                                    key: const ValueKey('stop'),
                                    size: size * (widget.embedded ? 0.44 : 0.36),
                                    color: stopIconColor,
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
    required this.embedded,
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
  final bool embedded;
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
    const roseMuted = Color(0xFFF08094);
    const roseSoft = Color(0xFFFDA4AF);
    const roseDeepLight = Color(0xFFBE123C);

    final activeTint = isDark ? roseMuted : roseDeepLight;
    final glowColor = isActive
        ? activeTint
        : isConnecting
        ? cyanBright
        : hasError
        ? roseMuted
        : accentColor;

    // 0. Subtle ambient lift shadow in light mode (standalone only).
    if (!isDark && !embedded) {
      final shadowPaint = Paint()
        ..shader =
            RadialGradient(
              colors: [
                const Color(0xFF0A0C16)
                    .withValues(alpha: isHovered ? 0.22 : 0.16),
                const Color(0xFF0A0C16).withValues(alpha: 0.06),
                Colors.transparent,
              ],
              stops: const [0.42, 0.72, 1.0],
            ).createShader(
              Rect.fromCircle(center: center.translate(0, 6), radius: r + 14.0),
            );
      canvas.drawCircle(center.translate(0, 6), r + 14.0, shadowPaint);
    }

    // 1. Soft radial outer aura (restrained in active & embedded modes so it
    //    harmonizes calmly with VoiceOrb rather than screaming neon red).
    if (!embedded) {
      final haloBoost = isActive ? amplitude * 4.5 : (isHovered ? 3.5 : 0.0);
      final haloR = r + (isActive ? 8.5 : 10.0) + haloBoost;
      final haloAlpha = isActive
          ? (isDark ? 0.18 + amplitude * 0.14 : 0.12 + amplitude * 0.08)
          : (isHovered ? 0.28 : 0.17);
      final haloPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: haloAlpha),
            (isActive ? violetGlint : Colors.white).withValues(
              alpha: haloAlpha * 0.30,
            ),
            Colors.transparent,
          ],
          stops: const [0.62, 0.80, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: haloR));
      canvas.drawCircle(center, haloR, haloPaint);
    }

    // 2. Optical glass disc interior.
    final discPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.22, -0.32),
        radius: 1.12,
        colors: isActive
            ? (isDark
                  ? [
                      Color.lerp(
                        const Color(0xFF1A111A),
                        roseMuted,
                        (isHovered ? 0.22 : 0.14) + amplitude * 0.08,
                      )!,
                      const Color(0xFF0A0810),
                    ]
                  : [
                      isHovered
                          ? const Color(0xFFFCE2E6)
                          : const Color(0xFFFDF0F2),
                      const Color(0xFFF6D5DA),
                    ])
            : isDark
            ? [const Color(0xFF101522), const Color(0xFF04060E)]
            : [const Color(0xFF1B2030), const Color(0xFF0A0C16)],
        stops: const [0.0, 1.0],
      ).createShader(rect);
    canvas.drawCircle(center, r - 0.5, discPaint);

    // Subtle internal glass bounce glint on the upper-left curve.
    final innerEdgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isActive ? 1.8 : 3.2
      ..color = isActive
          ? (isDark
                ? Colors.white.withValues(alpha: 0.07 + amplitude * 0.05)
                : roseDeepLight.withValues(alpha: 0.08))
          : glowColor.withValues(alpha: 0.14);
    canvas.drawCircle(center, r - (isActive ? 1.4 : 2.2), innerEdgePaint);

    // 3. Soft chromatic fringe stroke (refined rose + violet whisper when live).
    if (!embedded || !isActive) {
      final chromaPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isActive
            ? (isHovered ? 3.2 : 2.6)
            : (isHovered ? 5.8 : 4.8)
        ..shader = SweepGradient(
          transform: GradientRotation(angle),
          colors: isActive
              ? [
                  activeTint.withValues(alpha: isDark ? 0.34 : 0.24),
                  violetGlint.withValues(alpha: isDark ? 0.20 : 0.10),
                  roseSoft.withValues(alpha: isDark ? 0.28 : 0.16),
                  activeTint.withValues(alpha: isDark ? 0.34 : 0.24),
                ]
              : hasError
              ? [
                  roseMuted.withValues(alpha: 0.65),
                  roseSoft.withValues(alpha: 0.38),
                  violetGlint.withValues(alpha: 0.30),
                  roseMuted.withValues(alpha: 0.78),
                  roseMuted.withValues(alpha: 0.65),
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
    }

    // 4. Crisp optical rim hairline.
    final coreRingPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isActive ? (embedded ? 1.2 : 1.35) : (isHovered ? 2.4 : 2.1)
      ..shader = SweepGradient(
        transform: GradientRotation(angle),
        colors: isActive
            ? (isDark
                  ? [
                      roseSoft.withValues(
                        alpha: (isHovered ? 0.78 : 0.56) + amplitude * 0.18,
                      ),
                      roseMuted.withValues(alpha: 0.42 + amplitude * 0.16),
                      violetGlint.withValues(alpha: 0.36),
                      roseSoft.withValues(
                        alpha: (isHovered ? 0.78 : 0.56) + amplitude * 0.18,
                      ),
                    ]
                  : [
                      roseDeepLight.withValues(alpha: isHovered ? 0.56 : 0.38),
                      roseDeepLight.withValues(alpha: 0.24),
                      roseDeepLight.withValues(alpha: isHovered ? 0.56 : 0.38),
                    ])
            : hasError
            ? [
                Colors.white.withValues(alpha: 0.96),
                roseSoft,
                roseMuted.withValues(alpha: 0.88),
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
    canvas.drawCircle(center, r - (embedded ? 0.6 : 0.0), coreRingPaint);

    // 5. Delicate smooth breathing ring on standalone live mode.
    if (isActive && !embedded && amplitude > 0.05) {
      final ampPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = activeTint.withValues(alpha: 0.14 + amplitude * 0.24);
      canvas.drawCircle(center, r + 4.0 + amplitude * 3.5, ampPaint);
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
        ..strokeWidth = 1.6
        ..color = (isActive ? activeTint : cyanBright).withValues(alpha: 0.80);
      canvas.drawCircle(center, r + (embedded ? 2.5 : 7.5), focusPaint);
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
      oldDelegate.embedded != embedded ||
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
