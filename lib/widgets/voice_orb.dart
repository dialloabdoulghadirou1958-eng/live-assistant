import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;

/// Orbe vocale « Éclat » : un sphère de lumière liquide sertie dans un
/// astrolabe vivant.
///
/// - Au repos : respiration lente, anneaux de graduation, poussière d'étoiles
///   et mini-spectre endormi.
/// - En écoute : le prisme cyan/périanthère s'ouvre avec l'amplitude réelle du
///   micro, les comètes orbitales accélèrent, des ondes se propagent.
/// - Quand Gemini parle : la palette bascule vers l'or et l'abricot, le
///   spectre suit l'amplitude de sortie.
///
/// Un seul [Ticker] anime le [CustomPaint] via un [ChangeNotifier] : aucun
/// rebuild du widget. En mode « animations réduites », l'orbe se fige sur une
/// composition complète et ne réagit qu'aux changements de niveau.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    required this.state,
    this.size = 220,
    this.micAmplitude,
    this.outputAmplitude,
  });

  final LiveSessionUiState state;

  /// Diamètre visuel total (lueur comprise).
  final double size;

  final ValueListenable<double>? micAmplitude;
  final ValueListenable<double>? outputAmplitude;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _OrbFrame extends ChangeNotifier {
  double time = 3.6;
  double _last = 0;
  double _lastPaint = 0;
  double raw = 0;
  double level = 0;
  double speakingTarget = 0;
  double speakingMix = 0;
  double connectingTarget = 0;
  double connectingMix = 0;
  double errorTarget = 0;
  double errorMix = 0;

  void resetClock() {
    _last = 0;
    _lastPaint = 0;
  }

  void advance(double seconds) {
    // 30 fps is enough for an audio-reactive indicator; repainting at
    // 60/120 Hz uses GPU time without adding meaningful feedback.
    if (seconds - _lastPaint < 1 / 30) return;
    _lastPaint = seconds;
    final rawDt = (seconds - _last).clamp(0.0, 0.05);
    _last = seconds;
    final dt = rawDt == 0 ? 0.016 : rawDt;
    time += dt;
    level += (raw.clamp(0.0, 1.0) - level) * (1 - math.exp(-dt * 11.0));
    if (raw < 0.002 && level < 0.002) level = 0;
    speakingMix += (speakingTarget - speakingMix) * (1 - math.exp(-dt * 5.5));
    connectingMix +=
        (connectingTarget - connectingMix) * (1 - math.exp(-dt * 6.0));
    errorMix += (errorTarget - errorMix) * (1 - math.exp(-dt * 6.0));
    notifyListeners();
  }

  void snap() {
    level = raw.clamp(0.0, 1.0);
    speakingMix = speakingTarget;
    connectingMix = connectingTarget;
    errorMix = errorTarget;
    notifyListeners();
  }
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  final _OrbFrame _frame = _OrbFrame();
  late final Ticker _ticker;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      _frame.advance(elapsed.inMicroseconds / 1000000.0);
    });
    _attach();
    _syncTargets();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant VoiceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.micAmplitude != widget.micAmplitude ||
        oldWidget.outputAmplitude != widget.outputAmplitude) {
      _detach(oldWidget);
      _attach();
    }
    if (oldWidget.state != widget.state ||
        oldWidget.micAmplitude != widget.micAmplitude ||
        oldWidget.outputAmplitude != widget.outputAmplitude) {
      _syncTargets();
      if (oldWidget.state != widget.state) _syncTicker();
    }
  }

  void _attach() {
    widget.micAmplitude?.addListener(_onAmplitude);
    widget.outputAmplitude?.addListener(_onAmplitude);
  }

  void _detach(VoiceOrb oldWidget) {
    oldWidget.micAmplitude?.removeListener(_onAmplitude);
    oldWidget.outputAmplitude?.removeListener(_onAmplitude);
  }

  double _readLevel() {
    final mic = (widget.micAmplitude?.value ?? 0).clamp(0.0, 1.0);
    final out = (widget.outputAmplitude?.value ?? 0).clamp(0.0, 1.0);
    return switch (widget.state) {
      LiveSessionUiState.listening => (mic * 1.18).clamp(0.0, 1.0),
      LiveSessionUiState.modelSpeaking =>
        (math.max(out, mic * 0.22) * 1.15).clamp(0.0, 1.0),
      LiveSessionUiState.connecting => 0.16,
      LiveSessionUiState.disconnected || LiveSessionUiState.error => 0.0,
    };
  }

  void _syncTargets() {
    _frame.raw = _readLevel();
    _frame.speakingTarget = widget.state == LiveSessionUiState.modelSpeaking
        ? 1.0
        : 0.0;
    _frame.connectingTarget = widget.state == LiveSessionUiState.connecting
        ? 1.0
        : 0.0;
    _frame.errorTarget = widget.state == LiveSessionUiState.error ? 1.0 : 0.0;
    if (_reduced) _frame.snap();
  }

  void _onAmplitude() {
    _frame.raw = _readLevel();
    if (_reduced) _frame.snap();
  }

  void _syncTicker() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = widget.state == LiveSessionUiState.connecting ||
        widget.state == LiveSessionUiState.listening ||
        widget.state == LiveSessionUiState.modelSpeaking;
    final changed = reduced != _reduced;
    _reduced = reduced;

    // Keep the idle/error orb still; animate only during an active session.
    if (reduced || !active) {
      if (_ticker.isActive) _ticker.stop();
      _frame.snap();
    } else if (!_ticker.isActive) {
      _frame.resetClock();
      _ticker.start();
    }
    if (changed && mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    _detach(widget);
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = switch (widget.state) {
      LiveSessionUiState.disconnected => 'Orbe vocale, prête à écouter',
      LiveSessionUiState.connecting => 'Orbe vocale, connexion en cours',
      LiveSessionUiState.listening => 'Orbe vocale, en écoute',
      LiveSessionUiState.modelSpeaking => 'Orbe vocale, Gemini répond',
      LiveSessionUiState.error => 'Orbe vocale, erreur de session',
    };
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _EclatOrbPainter(
                frame: _frame,
                state: widget.state,
                colors: colors,
                reducedMotion: _reduced,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EclatOrbPainter extends CustomPainter {
  _EclatOrbPainter({
    required this.frame,
    required this.state,
    required this.colors,
    required this.reducedMotion,
  }) : super(repaint: frame);

  final _OrbFrame frame;
  final LiveSessionUiState state;
  final AppColors colors;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    if (s <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final r = s / 2;
    final unit = s / 244.0;
    final t = reducedMotion ? 3.6 : frame.time;
    final dark = colors.isDark;

    final listening = state == LiveSessionUiState.listening;
    final speaking = state == LiveSessionUiState.modelSpeaking;
    final connecting = state == LiveSessionUiState.connecting;
    final failed = state == LiveSessionUiState.error;
    final active = listening || speaking || connecting;
    final level = frame.level.clamp(0.0, 1.0);
    final energy = active ? (0.18 + 0.82 * level) : 0.0;
    final speakingMix = frame.speakingMix.clamp(0.0, 1.0);
    final connectingMix = frame.connectingMix.clamp(0.0, 1.0);
    final errorMix = frame.errorMix.clamp(0.0, 1.0);

    final breath = 0.5 + 0.5 * math.sin(t * 1.25);
    final pulse = 0.5 + 0.5 * math.sin(t * 2.15);

    Color blend(Color cool, Color warm, Color error) =>
        Color.lerp(Color.lerp(cool, warm, speakingMix)!, error, errorMix)!;

    final p0 = blend(colors.accentBright, colors.gold, colors.error);
    final p1 = blend(colors.spectrumMid, const Color(0xFFFF8E72), colors.error);
    final p2 = blend(colors.accentAlt, const Color(0xFFFFC08A), colors.error);

    Color mix3(double v) {
      final x = v.clamp(0.0, 1.0);
      return x < 0.5
          ? Color.lerp(p0, p1, x * 2)!
          : Color.lerp(p1, p2, (x - 0.5) * 2)!;
    }

    // ---------------------------------------------------------------------
    // 1. Bloom ambiant
    // ---------------------------------------------------------------------
    final bloomRadius = r * (1.0 + 0.025 * breath + 0.035 * energy);
    canvas.drawCircle(
      c,
      bloomRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            p0.withValues(alpha: dark ? 0.40 : 0.25),
            p1.withValues(alpha: dark ? 0.24 : 0.14),
            p2.withValues(alpha: dark ? 0.10 : 0.07),
            p2.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.42, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: bloomRadius)),
    );

    // ---------------------------------------------------------------------
    // 2. Orbites et comètes
    // ---------------------------------------------------------------------
    final orbitBase = Color.lerp(colors.ink, p1, 0.25)!;
    final spinFactor = connecting
        ? 1.0
        : (speaking ? 0.72 : (listening ? 0.58 : 0.28));
    final orbitEnergy = energy + connectingMix * 0.28;

    _paintOrbit(
      canvas: canvas,
      center: c,
      semiMajor: r * (0.925 + 0.012 * orbitEnergy),
      semiMinor: r * (0.405 + 0.02 * orbitEnergy),
      rotation: -0.46 + math.sin(t * 0.23) * 0.08,
      start: t * 0.46 * spinFactor + 0.35,
      sweep: 0.72 + 0.48 * orbitEnergy,
      baseColor: orbitBase.withValues(
        alpha: failed ? 0.07 : (dark ? 0.17 : 0.13),
      ),
      arcColor: p0,
      arcColor2: p1,
      strokeWidth: math.max(1.0, 1.2 * unit),
      dotRadius: math.max(2.2, (2.6 + 1.5 * orbitEnergy) * unit),
      glowColor: p0,
    );
    _paintOrbit(
      canvas: canvas,
      center: c,
      semiMajor: r * (0.86 + 0.008 * orbitEnergy),
      semiMinor: r * (0.505 + 0.015 * orbitEnergy),
      rotation: 0.57 - math.sin(t * 0.19) * 0.06,
      start: -t * 0.37 * spinFactor + 2.3,
      sweep: 0.52 + 0.32 * orbitEnergy,
      baseColor: orbitBase.withValues(
        alpha: failed ? 0.05 : (dark ? 0.12 : 0.10),
      ),
      arcColor: p2,
      arcColor2: p1,
      strokeWidth: math.max(0.9, 1.0 * unit),
      dotRadius: math.max(1.8, (2.0 + 1.2 * orbitEnergy) * unit),
      glowColor: p2,
    );

    // ---------------------------------------------------------------------
    // 3. Couronne de graduation (astrolabe)
    // ---------------------------------------------------------------------
    const tickCount = 32;
    final tickRadius = r * 0.855;
    final tickRotation = t * 0.028;
    final tickBase = dark ? Colors.white : colors.ink;
    for (var i = 0; i < tickCount; i++) {
      final angle = i / tickCount * math.pi * 2 + tickRotation;
      final major = i % 6 == 0;
      final dir = Offset(math.cos(angle), math.sin(angle));
      final inner = tickRadius + (major ? r * 0.0 : r * 0.012);
      final outer =
          tickRadius + r * (major ? 0.036 : 0.018) * (1 + 0.12 * energy);
      canvas.drawLine(
        c + dir * inner,
        c + dir * outer,
        Paint()
          ..strokeWidth = math.max(0.8, (major ? 1.35 : 0.9) * unit)
          ..strokeCap = StrokeCap.round
          ..color = (major ? mix3(0.45) : tickBase).withValues(
            alpha:
                (major ? 0.42 : 0.16) * (1 - 0.35 * errorMix) + energy * 0.08,
          ),
      );
    }

    // ---------------------------------------------------------------------
    // 4. Couronne spectrale (barres radiales réactives)
    // ---------------------------------------------------------------------
    const barCount = 32;
    final barBase = r * 0.70;
    final maxBar = r * 0.112;
    final barWidth = math.max(1.45, 2.15 * unit);
    final barSpin = t * (active ? 0.06 : 0.022);
    for (var i = 0; i < barCount; i++) {
      final angle = i / barCount * math.pi * 2 - math.pi / 2 + barSpin;
      final waveA =
          0.5 +
          0.5 *
              math.sin(
                angle * 3 - t * 2.15 + math.sin(angle * 2 + t * 0.8) * 1.15,
              );
      final waveB = 0.5 + 0.5 * math.sin(angle * 5 + t * 1.35 + 0.7);
      final shape = (0.25 + 0.75 * waveA) * (0.55 + 0.45 * waveB);
      double len;
      double alpha;
      if (active) {
        final shimmer =
            connectingMix *
            (0.09 + 0.08 * pulse * math.sin(angle * 4 + t * 3.1).abs());
        final amplitude = (level + shimmer).clamp(0.0, 1.0);
        len =
            r * 0.009 +
            maxBar * math.pow(amplitude, 0.82) * (0.35 + 0.65 * shape);
        alpha = (dark ? 0.86 : 0.9) * (0.35 + 0.65 * amplitude);
      } else {
        len =
            r * 0.006 +
            r * 0.019 * (0.35 + 0.65 * shape) * (0.6 + 0.4 * breath);
        alpha = (dark ? 0.42 : 0.46) * (0.55 + 0.45 * shape);
      }
      final dir = Offset(math.cos(angle), math.sin(angle));
      final mix = (0.5 + 0.5 * math.sin(angle * 2 + t * 0.45 + i * 0.22)).clamp(
        0.0,
        1.0,
      );
      final barColor = mix3(mix);
      canvas.drawLine(
        c + dir * barBase,
        c + dir * (barBase + len),
        Paint()
          ..color = barColor.withValues(alpha: alpha.clamp(0.0, 1.0))
          ..strokeWidth = barWidth
          ..strokeCap = StrokeCap.round,
      );
    }

    // Couronne interne et arcs tournants.
    final coreR =
        r *
        (0.505 +
            0.016 * breath * (1 - level) +
            0.048 * level +
            (connecting ? 0.014 * math.sin(t * 3.4) : 0.0));
    final crownR = coreR * 1.155;
    canvas.drawCircle(
      c,
      crownR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 1.05 * unit)
        ..color = p1.withValues(alpha: dark ? 0.24 : 0.18),
    );
    final crownRect = Rect.fromCircle(center: c, radius: crownR);
    final crownSweep = 0.85 + 0.65 * energy;
    final crownStart = t * (0.42 + orbitEnergy * 0.5);
    canvas.drawArc(
      crownRect,
      crownStart,
      crownSweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.3, 1.7 * unit)
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: [
            p0.withValues(alpha: 0.0),
            p0,
            p1,
            p0.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.25, 0.75, 1.0],
          transform: GradientRotation(crownStart),
        ).createShader(crownRect),
    );
    canvas.drawArc(
      crownRect,
      crownStart + math.pi + 0.3,
      0.42 + 0.25 * energy,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, 1.2 * unit)
        ..strokeCap = StrokeCap.round
        ..color = p2.withValues(alpha: 0.65),
    );

    // ---------------------------------------------------------------------
    // 5. Ondes de propagation (états actifs)
    // ---------------------------------------------------------------------
    if (active && errorMix < 0.5) {
      for (var k = 0; k < 2; k++) {
        final raw = (t * 0.27 + k * 0.5) % 1.0;
        final radius = coreR * (1.28 + raw * 0.78);
        final alpha =
            (1 - raw) *
            (1 - raw) *
            0.25 *
            (0.45 + 0.55 * energy) *
            (1 - errorMix);
        canvas.drawCircle(
          c,
          radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.9, 1.15 * unit)
            ..color = mix3(k == 0 ? 0.2 : 0.8).withValues(alpha: alpha),
        );
      }
    }

    // ---------------------------------------------------------------------
    // 6. Bloom puis sphère de lumière liquide
    // ---------------------------------------------------------------------
    final sphereBloomRadius = coreR * 1.56;
    canvas.drawCircle(
      c,
      sphereBloomRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            (speakingMix > 0.5 ? p0 : p1).withValues(
              alpha: (dark ? 0.45 : 0.28) + 0.06 * energy,
            ),
            p1.withValues(alpha: dark ? 0.16 : 0.08),
            p1.withValues(alpha: 0),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: sphereBloomRadius)),
    );

    final List<Color> cool = dark
        ? const [
            Color(0xFFFFFFFF),
            Color(0xFFBDF7FF),
            Color(0xFF7F95FF),
            Color(0xFF5646DB),
            Color(0xFF1D1466),
          ]
        : const [
            Color(0xFFFFFFFF),
            Color(0xFFD3FAFF),
            Color(0xFF8E9CFF),
            Color(0xFF6758EE),
            Color(0xFF3A29A8),
          ];
    final List<Color> warm = dark
        ? const [
            Color(0xFFFFFDF4),
            Color(0xFFFFE9B5),
            Color(0xFFFFBA7D),
            Color(0xFFF47E86),
            Color(0xFF7C2358),
          ]
        : const [
            Color(0xFFFFFFFF),
            Color(0xFFFFF0CC),
            Color(0xFFFFC08B),
            Color(0xFFF28391),
            Color(0xFF8E2B61),
          ];
    final List<Color> failure = dark
        ? const [
            Color(0xFFFFF0F4),
            Color(0xFFFFB8CC),
            Color(0xFFE1698F),
            Color(0xFF8D3354),
            Color(0xFF3D1527),
          ]
        : const [
            Color(0xFFFFFFFF),
            Color(0xFFFFD3DF),
            Color(0xFFF291AC),
            Color(0xFFB54767),
            Color(0xFF5F2038),
          ];
    final coreColors = List<Color>.generate(
      5,
      (i) => Color.lerp(
        Color.lerp(cool[i], warm[i], speakingMix)!,
        failure[i],
        errorMix,
      )!,
    );

    final coreCircle = Path()
      ..addOval(Rect.fromCircle(center: c, radius: coreR));
    canvas.save();
    canvas.clipPath(coreCircle);

    // Base sphérique.
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.42, -0.46),
          radius: 1.34,
          colors: coreColors,
          stops: const [0.0, 0.22, 0.48, 0.76, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: coreR * 1.3)),
    );

    // Marbrures liquides : trois nappes de lumière dérivent dans la sphère.
    for (var k = 0; k < 3; k++) {
      final angle = t * (0.32 + k * 0.07) + k * 2.1;
      final dist = coreR * (0.34 + 0.10 * math.sin(t * 0.48 + k * 1.7));
      final center =
          c + Offset(math.cos(angle) * dist, math.sin(angle) * dist * 0.82);
      final radius = coreR * (0.64 - k * 0.08);
      final plume = k == 0 ? p0 : (k == 1 ? p2 : p1);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              plume.withValues(alpha: dark ? 0.46 : 0.34),
              plume.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    // Méridiens et parallèles : globe énergétique en rotation.
    final wire = Colors.white.withValues(alpha: dark ? 0.15 : 0.24);
    for (var k = 0; k < 4; k++) {
      final phase = t * 0.24 + k * math.pi / 4;
      final rx = coreR * (0.14 + 0.86 * math.cos(phase).abs());
      final alpha = (0.07 + 0.10 * math.sin(phase).abs()) * (dark ? 1.0 : 0.85);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: rx * 2, height: coreR * 2.02),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.75, 0.95 * unit)
          ..color = wire.withValues(alpha: alpha),
      );
    }
    for (final lat in const [-0.46, 0.0, 0.46]) {
      final half = coreR * math.sqrt(1 - lat * lat) * 0.94;
      final y = c.dy + lat * coreR * math.cos(t * 0.18);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(c.dx, y),
          width: half * 2,
          height: coreR * (lat == 0 ? 0.30 : 0.21),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.75, 0.9 * unit)
          ..color = wire.withValues(alpha: lat == 0 ? 0.15 : 0.10),
      );
    }

    // Reflet spéculaire diffus en haut à gauche.
    final highlightCenter = Offset(c.dx - coreR * 0.31, c.dy - coreR * 0.38);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader =
            RadialGradient(
              center: const Alignment(-0.5, -0.62),
              radius: 0.82,
              colors: [
                Colors.white.withValues(alpha: dark ? 0.68 : 0.72),
                Colors.white.withValues(alpha: 0.14),
                Colors.white.withValues(alpha: 0),
              ],
              stops: const [0.0, 0.42, 1.0],
            ).createShader(
              Rect.fromCircle(center: highlightCenter, radius: coreR * 0.78),
            ),
    );

    // Ombre portée en bas à droite (modelé).
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.6, 0.68),
          radius: 1.1,
          colors: [
            const Color(0xFF090620).withValues(alpha: 0),
            const Color(0xFF090620).withValues(alpha: dark ? 0.44 : 0.26),
          ],
          stops: const [0.36, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: coreR)),
    );
    canvas.restore();

    // Petit point de lumière net.
    canvas.drawCircle(
      Offset(c.dx - coreR * 0.29, c.dy - coreR * 0.41),
      math.max(1.6, coreR * 0.052),
      Paint()..color = Colors.white.withValues(alpha: dark ? 0.9 : 0.85),
    );

    // Liseré prismatique tournant autour de la sphère.
    final rimRect = Rect.fromCircle(center: c, radius: coreR * 0.985);
    canvas.drawCircle(
      c,
      coreR * 0.985,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, 1.5 * unit)
        ..shader = SweepGradient(
          colors: [
            Colors.white.withValues(alpha: dark ? 0.55 : 0.75),
            p0.withValues(alpha: 0.85),
            p1.withValues(alpha: 0.25),
            p2.withValues(alpha: 0.8),
            Colors.white.withValues(alpha: dark ? 0.55 : 0.75),
          ],
          stops: const [0.0, 0.22, 0.5, 0.78, 1.0],
          transform: GradientRotation(t * 0.28),
        ).createShader(rimRect),
    );

    // ---------------------------------------------------------------------
    // 7. Éclats suspendus
    // ---------------------------------------------------------------------
    const sparks = <List<double>>[
      [0.13, 0.24, 1.0],
      [0.88, 0.19, 0.82],
      [0.94, 0.63, 0.72],
      [0.08, 0.67, 0.86],
      [0.77, 0.91, 0.62],
      [0.22, 0.91, 0.68],
      [0.5, 0.035, 0.58],
    ];
    for (var i = 0; i < sparks.length; i++) {
      final sp = sparks[i];
      final twinkle =
          0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * (1.05 + i * 0.21) + i * 1.8));
      final pos = Offset(size.width * sp[0], size.height * sp[1]);
      final sparkSize =
          (2.4 + (i % 3) * 1.1) * unit * sp[2] * (0.82 + 0.3 * twinkle);
      final color = i % 3 == 0 ? p0 : (i % 3 == 1 ? p2 : colors.gold);
      _paintSparkle(
        canvas,
        pos,
        sparkSize,
        color.withValues(
          alpha: (dark ? 0.82 : 0.62) * twinkle * (1 - 0.6 * errorMix),
        ),
      );
    }
  }

  void _paintOrbit({
    required Canvas canvas,
    required Offset center,
    required double semiMajor,
    required double semiMinor,
    required double rotation,
    required double start,
    required double sweep,
    required Color baseColor,
    required Color arcColor,
    required Color arcColor2,
    required double strokeWidth,
    required double dotRadius,
    required Color glowColor,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotation);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: semiMajor * 2,
      height: semiMinor * 2,
    );
    canvas.drawOval(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = baseColor,
    );

    // Arc lumineux principal.
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 1.45
        ..strokeCap = StrokeCap.round
        ..color = arcColor.withValues(alpha: 0.88),
    );

    // Traînée de comète derrière la tête.
    final endAngle = start + sweep;
    for (var k = 1; k <= 4; k++) {
      final seg = 0.10;
      canvas.drawArc(
        rect,
        endAngle - (k + 1) * seg * 0.55,
        seg * 0.62,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 1.2
          ..strokeCap = StrokeCap.round
          ..color = (k.isEven ? arcColor2 : arcColor).withValues(
            alpha: 0.42 * (1 - k / 6),
          ),
      );
    }

    final head = Offset(
      semiMajor * math.cos(endAngle),
      semiMinor * math.sin(endAngle),
    );
    final glowRect = Rect.fromCircle(center: head, radius: dotRadius * 3.4);
    canvas.drawCircle(
      head,
      dotRadius * 3.4,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: 0.55),
            glowColor.withValues(alpha: 0),
          ],
        ).createShader(glowRect),
    );
    canvas.drawCircle(head, dotRadius, Paint()..color = Colors.white);
    canvas.drawCircle(
      head,
      dotRadius * 0.6,
      Paint()..color = glowColor.withValues(alpha: 0.9),
    );
    canvas.restore();
  }

  void _paintSparkle(Canvas canvas, Offset center, double radius, Color color) {
    if (radius <= 0.1) return;
    final path = Path()
      ..moveTo(center.dx, center.dy - radius)
      ..quadraticBezierTo(
        center.dx + radius * 0.16,
        center.dy - radius * 0.16,
        center.dx + radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx + radius * 0.16,
        center.dy + radius * 0.16,
        center.dx,
        center.dy + radius,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.16,
        center.dy + radius * 0.16,
        center.dx - radius,
        center.dy,
      )
      ..quadraticBezierTo(
        center.dx - radius * 0.16,
        center.dy - radius * 0.16,
        center.dx,
        center.dy - radius,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_EclatOrbPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.colors != colors ||
      oldDelegate.reducedMotion != reducedMotion;
}
