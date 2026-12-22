import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Déclencheur vocal « Éclat » : un mécanisme d'astrolabe lumineux.
///
/// Au repos, les graduations et les arcs prismatiques tournent lentement
/// autour d'un disque holographique. En session, la bague réagit à
/// l'amplitude réelle du micro, des ondes se propagent et le disque passe à
/// l'or. À l'appui, l'ensemble se rétracte légèrement.
class MicKey extends StatefulWidget {
  const MicKey({
    super.key,
    required this.onToggle,
    required this.isActive,
    required this.isConnecting,
    required this.amplitude,
    this.size = 72,
  });

  final VoidCallback onToggle;
  final bool isActive;
  final bool isConnecting;
  final ValueListenable<double> amplitude;
  final double size;

  @override
  State<MicKey> createState() => _MicKeyState();
}

class _MicKeyState extends State<MicKey> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  bool _pressed = false;
  bool _hovered = false;
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant MicKey oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive ||
        oldWidget.isConnecting != widget.isConnecting) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final live = widget.isActive || widget.isConnecting;
    if (_reduced) {
      _pulse
        ..stop()
        ..value = 0.18;
    } else if (live) {
      if (!_pulse.isAnimating) {
        _pulse.repeat();
      }
    } else {
      if (_pulse.isAnimating) {
        _pulse.stop();
      }
      _pulse.value = 0.0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final size = widget.size;
    final box = size + 32;
    final label = widget.isActive
        ? 'Arrêter la conversation'
        : widget.isConnecting
        ? 'Connexion en cours…'
        : 'Démarrer la conversation';

    return Semantics(
      button: true,
      enabled: !widget.isConnecting,
      label: label,
      onTap: widget.isConnecting ? null : widget.onToggle,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          excludeFromSemantics: true,
          child: MouseRegion(
            cursor: widget.isConnecting
                ? SystemMouseCursors.basic
                : SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() {
              _hovered = false;
              _pressed = false;
            }),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) {
                if (!widget.isConnecting) setState(() => _pressed = true);
              },
              onTapUp: (_) => setState(() => _pressed = false),
              onTapCancel: () => setState(() => _pressed = false),
              onTap: widget.isConnecting ? null : widget.onToggle,
              child: AnimatedScale(
                scale: _pressed
                    ? 0.92
                    : (_hovered && !widget.isConnecting ? 1.045 : 1.0),
                duration: AppMotion.micro,
                curve: AppMotion.emphasized,
                child: SizedBox(
                  width: box,
                  height: box,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_pulse, widget.amplitude]),
                    builder: (context, _) {
                      final level = widget.isActive
                          ? widget.amplitude.value.clamp(0.0, 1.0)
                          : 0.0;
                      return CustomPaint(
                        painter: _TriggerPainter(
                          colors: colors,
                          progress: _pulse.value,
                          level: level,
                          coreSize: size,
                          isActive: widget.isActive,
                          isConnecting: widget.isConnecting,
                        ),
                        child: Center(
                          child: widget.isConnecting
                              ? SizedBox(
                                  width: math.max(20, size * 0.30),
                                  height: math.max(20, size * 0.30),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: colors.onAccent,
                                  ),
                                )
                              : Icon(
                                  widget.isActive
                                      ? Icons.stop_rounded
                                      : Icons.mic_rounded,
                                  size: size * (widget.isActive ? 0.38 : 0.44),
                                  color: colors.onAccent,
                                ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TriggerPainter extends CustomPainter {
  const _TriggerPainter({
    required this.colors,
    required this.progress,
    required this.level,
    required this.coreSize,
    required this.isActive,
    required this.isConnecting,
  });

  final AppColors colors;
  final double progress;
  final double level;
  final double coreSize;
  final bool isActive;
  final bool isConnecting;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    if (s <= 0) return;
    final c = Offset(s / 2, s / 2);
    final coreR = coreSize / 2;
    final extra = (s - coreSize) / 2;
    final live = isActive || isConnecting;
    final turn = progress * math.pi * 2;

    final p0 = isActive ? colors.gold : colors.accentBright;
    final p1 = isActive ? const Color(0xFFFF8E72) : colors.spectrumMid;
    final p2 = colors.accentAlt;

    // Bloom arrière.
    final bloomR = s * 0.5;
    canvas.drawCircle(
      c,
      bloomR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            p1.withValues(alpha: live ? 0.42 : 0.26),
            p2.withValues(alpha: live ? 0.18 : 0.10),
            p2.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.56, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: bloomR)),
    );

    // Graduations de l'astrolabe.
    const tickCount = 40;
    final tickR = coreR + extra * 0.52;
    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < tickCount; i++) {
      final angle = i / tickCount * math.pi * 2 + turn * 0.24;
      final major = i % 5 == 0;
      final dir = Offset(math.cos(angle), math.sin(angle));
      final inner = tickR + (major ? 0 : extra * 0.055);
      final outer = tickR + extra * (major ? 0.30 : 0.18) + level * 2.2;
      tickPaint
        ..strokeWidth = major ? 1.3 : 0.9
        ..color = (major ? Color.lerp(p1, colors.ink, 0.25)! : colors.inkMuted)
            .withValues(alpha: (major ? 0.55 : 0.28) + level * 0.16);
      canvas.drawLine(c + dir * inner, c + dir * outer, tickPaint);
    }

    // Ondes concentriques quand la session est vivante.
    if (live) {
      for (var k = 0; k < 2; k++) {
        final phase = (progress + k * 0.5) % 1.0;
        final radius = coreR + 5 + phase * (extra * 0.82);
        final alpha = (1 - phase) * (1 - phase) * (isConnecting ? 0.42 : 0.34);
        canvas.drawCircle(
          c,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = (k == 0 ? p0 : p2).withValues(alpha: alpha),
        );
      }
    }

    // Deux arcs prismatiques contre-rotatifs.
    final arcR = coreR + extra * 0.80 + level * 2.0;
    final arcRect = Rect.fromCircle(center: c, radius: arcR);
    canvas.drawArc(
      arcRect,
      -math.pi / 2 + turn,
      1.25 + 0.35 * level,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..color = p0.withValues(alpha: 0.95),
    );
    canvas.drawArc(
      arcRect,
      -math.pi / 2 - turn * 0.72 + 2.2,
      0.78,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = p2.withValues(alpha: 0.88),
    );

    // Disque holographique central.
    final discRect = Rect.fromCircle(center: c, radius: coreR);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p0, p1, p2],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(discRect),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(discRect));
    // Reflet vitreux supérieur.
    canvas.drawCircle(
      Offset(c.dx - coreR * 0.26, c.dy - coreR * 0.36),
      coreR * 0.86,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.58),
                Colors.white.withValues(alpha: 0.0),
              ],
            ).createShader(
              Rect.fromCircle(
                center: Offset(c.dx - coreR * 0.26, c.dy - coreR * 0.36),
                radius: coreR * 0.86,
              ),
            ),
    );
    // Modelé inférieur.
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.5, 0.72),
          radius: 0.95,
          colors: [
            const Color(0xFF1A0B3A).withValues(alpha: 0.0),
            const Color(0xFF1A0B3A).withValues(alpha: 0.30),
          ],
          stops: const [0.42, 1.0],
        ).createShader(discRect),
    );
    canvas.restore();
    canvas.drawCircle(
      c,
      coreR - 0.7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.48),
    );
  }

  @override
  bool shouldRepaint(_TriggerPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.progress != progress ||
      oldDelegate.level != level ||
      oldDelegate.coreSize != coreSize ||
      oldDelegate.isActive != isActive ||
      oldDelegate.isConnecting != isConnecting;
}
