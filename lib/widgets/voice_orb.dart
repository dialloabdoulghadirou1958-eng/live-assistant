import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;

/// Signature 7-state crystal glass acoustic sphere for Live Assistant.
///
/// Inspired by optical blown glass enclosing a living 3D ribbon waveform mesh
/// transitioning between electric cyan/turquoise and luminous violet/amethyst.
/// Built purely with native `CustomPainter` + `Ticker` inside a
/// [RepaintBoundary] (zero `MaskFilter.blur`, zero image boxing) for fluid
/// 60 fps real-time audio reactivity on mobile and Web:
/// 1. **disconnected**: translucent glass sphere with calm breathing cyan/violet
///    wave ribbons, subtle floating micro-particles, and soft floor reflection.
/// 2. **connecting**: dual luminous cyan & violet waves sweeping toward the core
///    with an animated specular rim highlight.
/// 3. **listening**: lifted, crisp cyan-forward ribbon spectrum reacting
///    directly to real `micAmplitude`.
/// 4. **thinking**: braided amethyst & cyan phase ribbons orbiting inside glass.
/// 5. **modelSpeaking**: vibrant high-amplitude dual-crest ribbon dance driven
///    by real `outputAmplitude` with glowing core filament.
/// 6. **interruption**: damped optical shockwave ring triggered on real
///    barge-in rising edge ([interruptionPulse]).
/// 7. **reconnecting / error**: calm amber/violet recovery sweep or subdued
///    static coral waveform.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    required this.state,
    this.size = 220,
    this.micAmplitude,
    this.outputAmplitude,
    this.interruptionPulse,
    this.enableIdleMotion = true,
  });

  final LiveSessionUiState state;
  final double size;
  final ValueListenable<double>? micAmplitude;
  final ValueListenable<double>? outputAmplitude;
  final ValueListenable<int>? interruptionPulse;

  /// Allows compact secondary instances (e.g. setup hero) to keep a calm,
  /// ultra-subtle wave motion without competing with the main voice stage.
  final bool enableIdleMotion;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

/// Smooth, phase-continuous animation state for [VoiceOrb].
///
/// Exposed for unit testing so we can guarantee mathematically continuous
/// motion across state transitions even after long idle sessions.
class OrbFrame extends ChangeNotifier {
  double time = 1.6;
  double _last = 0;
  double raw = 0;
  double _levelStage1 = 0;
  double level = 0;

  // Cumulative phases integrated by `dt * speed` so changing states never
  // causes a phase jump proportional to elapsed session time.
  double breathPhase = 1.2;
  double wavePhase = 1.6;
  double dualPeakPhase = 0.9;
  double secondaryPhase = -1.2;
  double foldPhase = 0.8;
  double corePhase = 1.6;
  double coreSubPhase = -0.85;
  double braidPhase = 0.0;
  double particlePhase = 0.0;
  double particlePulsePhase = 0.0;
  double rimAngle = -0.7;
  double sweepAngle = 0.0;

  double listenTarget = 0;
  double listenMix = 0;
  double thinkingTarget = 0;
  double thinkingMix = 0;
  double speakingTarget = 0;
  double speakingMix = 0;
  double connectingTarget = 0;
  double connectingMix = 0;
  double reconnectTarget = 0;
  double reconnectMix = 0;
  double errorTarget = 0;
  double errorMix = 0;
  double interruptRipple = 0; // 1.0 -> 0.0 damped on barge-in

  bool get isSettled =>
      (raw - level).abs() < 0.002 &&
      (raw - _levelStage1).abs() < 0.002 &&
      (listenTarget - listenMix).abs() < 0.002 &&
      (thinkingTarget - thinkingMix).abs() < 0.002 &&
      (speakingTarget - speakingMix).abs() < 0.002 &&
      (connectingTarget - connectingMix).abs() < 0.002 &&
      (reconnectTarget - reconnectMix).abs() < 0.002 &&
      (errorTarget - errorMix).abs() < 0.002 &&
      interruptRipple < 0.004;

  void resetClock() {
    _last = 0;
  }

  void triggerInterruption() {
    interruptRipple = 1.0;
  }

  /// Effective continuous wave speed derived strictly from smoothed mixes.
  double get waveSpeed {
    final activeBoost =
        0.30 * listenMix +
        0.44 * speakingMix +
        0.34 * thinkingMix +
        0.54 * connectingMix +
        0.20 * reconnectMix;
    final audioLift = 0.16 * level * (listenMix + speakingMix);
    return (0.76 + activeBoost + audioLift) * (1.0 - 0.50 * errorMix);
  }

  void advance(double seconds) {
    final rawDt = _last == 0 ? 0.016 : (seconds - _last).clamp(0.0, 0.05);
    _last = seconds;
    final dt = rawDt <= 0 ? 0.016 : rawDt;
    time += dt;

    final clampedRaw = raw.clamp(0.0, 1.0);
    // Two-stage softly damped acoustic envelope eliminates harsh syllable snaps
    // while keeping speech onset clearly alive and responsive.
    final stage1Rate = clampedRaw > _levelStage1 ? 8.2 : 4.2;
    final stage1Lerp = 1.0 - math.exp(-dt * stage1Rate);
    _levelStage1 += (clampedRaw - _levelStage1) * stage1Lerp;

    final stage2Rate = _levelStage1 > level ? 6.4 : 3.2;
    final stage2Lerp = 1.0 - math.exp(-dt * stage2Rate);
    level += (_levelStage1 - level) * stage2Lerp;

    if (clampedRaw < 0.002 && _levelStage1 < 0.002 && level < 0.002) {
      _levelStage1 = 0;
      level = 0;
    }

    // Velvety state crossfade (~350-550ms settling instead of sharp snap).
    final mixLerp = 1.0 - math.exp(-dt * 3.4);
    listenMix += (listenTarget - listenMix) * mixLerp;
    thinkingMix += (thinkingTarget - thinkingMix) * mixLerp;
    speakingMix += (speakingTarget - speakingMix) * mixLerp;
    connectingMix += (connectingTarget - connectingMix) * mixLerp;
    reconnectMix += (reconnectTarget - reconnectMix) * mixLerp;
    errorMix += (errorTarget - errorMix) * mixLerp;

    // Integrate continuous phases from smoothed speed so transitions are C1.
    final speed = waveSpeed;
    breathPhase += dt * 0.92;
    wavePhase += dt * speed;
    dualPeakPhase += dt * speed * 0.50;
    secondaryPhase += dt * speed * 0.70;
    foldPhase += dt * speed * 0.46;
    corePhase += dt * speed * 0.90;
    coreSubPhase += dt * speed * 0.44;
    braidPhase += dt * (0.95 + 0.35 * thinkingMix);
    particlePhase += dt * (0.14 + 0.08 * (listenMix + speakingMix));
    particlePulsePhase += dt * 1.15;

    final rimSpeed =
        0.06 +
        0.10 * listenMix +
        0.16 * speakingMix +
        0.55 * thinkingMix +
        1.15 * connectingMix +
        0.30 * reconnectMix;
    rimAngle += dt * rimSpeed;
    sweepAngle += dt * 1.55;

    if (interruptRipple > 0) {
      interruptRipple *= math.exp(-dt * 3.2);
      if (interruptRipple < 0.004) interruptRipple = 0;
    }

    notifyListeners();
  }

  void snap() {
    final clampedRaw = raw.clamp(0.0, 1.0);
    _levelStage1 = clampedRaw;
    level = clampedRaw;
    listenMix = listenTarget;
    thinkingMix = thinkingTarget;
    speakingMix = speakingTarget;
    connectingMix = connectingTarget;
    reconnectMix = reconnectTarget;
    errorMix = errorTarget;
    interruptRipple = 0;
    notifyListeners();
  }
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  final OrbFrame _frame = OrbFrame();
  late final Ticker _ticker;
  bool _reduced = false;
  bool _tickerEnabled = true;

  bool get _needsContinuousTicker {
    if (widget.state == LiveSessionUiState.disconnected ||
        widget.state == LiveSessionUiState.error) {
      return widget.enableIdleMotion;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      _frame.advance(elapsed.inMicroseconds / 1000000.0);
      if (!_needsContinuousTicker && _frame.isSettled && _ticker.isActive) {
        _frame.snap();
        _ticker.stop();
        _frame.resetClock();
      }
    });
    _attach();
    _syncTargets(snapImmediately: true);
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
        oldWidget.outputAmplitude != widget.outputAmplitude ||
        oldWidget.interruptionPulse != widget.interruptionPulse) {
      _detach(oldWidget);
      _attach();
    }
    if (oldWidget.state != widget.state ||
        oldWidget.enableIdleMotion != widget.enableIdleMotion ||
        oldWidget.micAmplitude != widget.micAmplitude ||
        oldWidget.outputAmplitude != widget.outputAmplitude) {
      _syncTargets(snapImmediately: _reduced);
      _ensureTickerState();
    }
  }

  void _attach() {
    widget.micAmplitude?.addListener(_onAmplitude);
    widget.outputAmplitude?.addListener(_onAmplitude);
    widget.interruptionPulse?.addListener(_onInterruption);
  }

  void _detach(VoiceOrb oldWidget) {
    oldWidget.micAmplitude?.removeListener(_onAmplitude);
    oldWidget.outputAmplitude?.removeListener(_onAmplitude);
    oldWidget.interruptionPulse?.removeListener(_onInterruption);
  }

  double _readLevel() {
    final mic = (widget.micAmplitude?.value ?? 0).clamp(0.0, 1.0);
    final out = (widget.outputAmplitude?.value ?? 0).clamp(0.0, 1.0);
    // Soft-knee acoustic scaling prevents normal speech from slamming to 1.0.
    double shape(double v, double gain) =>
        (math.pow(v, 0.92).toDouble() * gain).clamp(0.0, 1.0);
    return switch (widget.state) {
      LiveSessionUiState.listening => shape(mic, 1.05),
      LiveSessionUiState.modelSpeaking => shape(
        math.max(out, mic * 0.08),
        1.02,
      ),
      LiveSessionUiState.thinking => 0.24,
      LiveSessionUiState.connecting => 0.20,
      LiveSessionUiState.reconnecting => 0.18,
      LiveSessionUiState.disconnected || LiveSessionUiState.error => 0.0,
    };
  }

  void _syncTargets({bool snapImmediately = false}) {
    _frame.raw = _readLevel();
    _frame.listenTarget = widget.state == LiveSessionUiState.listening
        ? 1.0
        : 0.0;
    _frame.thinkingTarget = widget.state == LiveSessionUiState.thinking
        ? 1.0
        : 0.0;
    _frame.speakingTarget = widget.state == LiveSessionUiState.modelSpeaking
        ? 1.0
        : 0.0;
    _frame.connectingTarget = widget.state == LiveSessionUiState.connecting
        ? 1.0
        : 0.0;
    _frame.reconnectTarget = widget.state == LiveSessionUiState.reconnecting
        ? 1.0
        : 0.0;
    _frame.errorTarget = widget.state == LiveSessionUiState.error ? 1.0 : 0.0;
    if (snapImmediately) _frame.snap();
  }

  void _onAmplitude() {
    _frame.raw = _readLevel();
    if (_reduced || !_tickerEnabled) {
      _frame.snap();
    } else if (!_ticker.isActive &&
        widget.state != LiveSessionUiState.disconnected &&
        widget.state != LiveSessionUiState.error) {
      _frame.resetClock();
      _ticker.start();
    }
  }

  void _onInterruption() {
    if (_reduced || !_tickerEnabled) return;
    _frame.triggerInterruption();
    if (!_ticker.isActive) {
      _frame.resetClock();
      _ticker.start();
    }
  }

  void _ensureTickerState() {
    if (_reduced || !_tickerEnabled) {
      if (_ticker.isActive) _ticker.stop();
      _frame.snap();
      return;
    }
    final needsTick = _needsContinuousTicker || !_frame.isSettled;
    if (needsTick && !_ticker.isActive) {
      _frame.resetClock();
      _ticker.start();
    } else if (!needsTick && _ticker.isActive) {
      _frame.snap();
      _ticker.stop();
      _frame.resetClock();
    }
  }

  void _syncTicker() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final changed = reduced != _reduced || tickerEnabled != _tickerEnabled;
    _reduced = reduced;
    _tickerEnabled = tickerEnabled;
    _ensureTickerState();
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
      LiveSessionUiState.disconnected => 'Visualiseur vocal, prêt à écouter',
      LiveSessionUiState.connecting => 'Visualiseur vocal, connexion en cours',
      LiveSessionUiState.listening => 'Visualiseur vocal, en écoute',
      LiveSessionUiState.thinking => 'Visualiseur vocal, traitement en cours',
      LiveSessionUiState.modelSpeaking => 'Visualiseur vocal, Gemini répond',
      LiveSessionUiState.reconnecting =>
        'Visualiseur vocal, reconnexion en cours',
      LiveSessionUiState.error => 'Visualiseur vocal, connexion interrompue',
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
              painter: _CrystalSpherePainter(
                frame: _frame,
                state: widget.state,
                colors: colors,
                reducedMotion: _reduced,
                idleMotion: widget.enableIdleMotion,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Particle {
  const _Particle(this.angle, this.dist, this.phase, this.radius, this.isCyan);
  final double angle;
  final double dist;
  final double phase;
  final double radius;
  final bool isCyan;
}

class _CrystalSpherePainter extends CustomPainter {
  _CrystalSpherePainter({
    required this.frame,
    required this.state,
    required this.colors,
    required this.reducedMotion,
    required this.idleMotion,
  }) : super(repaint: frame);

  final OrbFrame frame;
  final LiveSessionUiState state;
  final AppColors colors;
  final bool reducedMotion;
  final bool idleMotion;

  static const int _ribbonCount = 11;
  static const int _samples = 34;

  static final List<double> _rimTapers = List<double>.generate(
    _samples + 1,
    (i) {
      final xNorm = (i / _samples) * 2.0 - 1.0;
      return math.pow((1.0 - xNorm * xNorm).clamp(0.0, 1.0), 0.38).toDouble();
    },
    growable: false,
  );
  static final List<double> _coreRimTapers = List<double>.generate(
    _samples + 1,
    (i) {
      final xNorm = (i / _samples) * 2.0 - 1.0;
      return math.pow((1.0 - xNorm * xNorm).clamp(0.0, 1.0), 0.34).toDouble();
    },
    growable: false,
  );

  // Deterministic luminous micro-specks drifting inside the lower/mid sphere.
  static final List<_Particle> _particles = List<_Particle>.generate(26, (i) {
    final seed = i * 2.3999632; // golden angle dispersion
    final dist = 0.18 + ((i * 37) % 100) / 145.0;
    return _Particle(
      seed,
      dist.clamp(0.16, 0.84),
      i * 0.71,
      0.7 + ((i * 19) % 10) / 10.0,
      i % 3 == 0,
    );
  }, growable: false);

  // Reusable Paint & Path objects to avoid per-frame allocations.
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
    final unit = s / 220.0;
    final breathPhase = reducedMotion ? 1.2 : frame.breathPhase;
    final wavePhase = reducedMotion ? 1.6 : frame.wavePhase;
    final dualPeakPhase = reducedMotion ? 0.9 : frame.dualPeakPhase;
    final secondaryPhase = reducedMotion ? -1.2 : frame.secondaryPhase;
    final foldPhase = reducedMotion ? 0.8 : frame.foldPhase;
    final corePhase = reducedMotion ? 1.6 : frame.corePhase;
    final coreSubPhase = reducedMotion ? -0.85 : frame.coreSubPhase;
    final braidPhase = reducedMotion ? 0.0 : frame.braidPhase;
    final particlePhase = reducedMotion ? 0.0 : frame.particlePhase;
    final particlePulsePhase = reducedMotion ? 0.0 : frame.particlePulsePhase;
    final rimAngle = reducedMotion ? -0.7 : frame.rimAngle;
    final sweepAngle = reducedMotion ? 0.0 : frame.sweepAngle;

    final listenMix = frame.listenMix.clamp(0.0, 1.0);
    final thinkingMix = frame.thinkingMix.clamp(0.0, 1.0);
    final speakingMix = frame.speakingMix.clamp(0.0, 1.0);
    final connectingMix = frame.connectingMix.clamp(0.0, 1.0);
    final reconnectMix = frame.reconnectMix.clamp(0.0, 1.0);
    final errorMix = frame.errorMix.clamp(0.0, 1.0);
    final interrupt = frame.interruptRipple.clamp(0.0, 1.0);
    final level = frame.level.clamp(0.0, 1.0);

    final activeMix = [
      listenMix,
      thinkingMix,
      speakingMix,
      connectingMix,
      reconnectMix,
    ].reduce(math.max);

    final idleBreath =
        (!reducedMotion && idleMotion && activeMix < 0.05 && errorMix < 0.05)
        ? 0.5 + 0.5 * math.sin(breathPhase)
        : 0.45;

    // Slight vertical offset leaves room for the grounded floor reflection.
    final sphereR =
        s * (0.405 + 0.007 * idleBreath * (1 - activeMix) + 0.012 * level);
    final center = Offset(size.width / 2, size.height * 0.465);
    final sphereRect = Rect.fromCircle(center: center, radius: sphereR);

    // Reference palette: electric cyan core + vivid violet/amethyst ribbons.
    Color cyanCore = const Color(0xFF2FF0FF);
    Color violetPeak = const Color(0xFFA855F7);
    Color magentaGlow = const Color(0xFFE879F9);
    Color indigoDeep = const Color(0xFF6366F1);

    // Semantic modulation by real voice state.
    cyanCore = Color.lerp(cyanCore, const Color(0xFF2DD4BF), listenMix * 0.4)!;
    violetPeak = Color.lerp(
      violetPeak,
      const Color(0xFF7C3AED),
      thinkingMix * 0.65,
    )!;
    cyanCore = Color.lerp(
      cyanCore,
      const Color(0xFF67E8F9),
      speakingMix * 0.45,
    )!;
    magentaGlow = Color.lerp(
      magentaGlow,
      const Color(0xFFF0ABFC),
      speakingMix * 0.55,
    )!;
    cyanCore = Color.lerp(cyanCore, colors.speaking, reconnectMix * 0.72)!;
    violetPeak = Color.lerp(violetPeak, colors.speaking, reconnectMix * 0.45)!;
    cyanCore = Color.lerp(cyanCore, const Color(0xFFFB7185), errorMix * 0.85)!;
    violetPeak = Color.lerp(
      violetPeak,
      const Color(0xFFE11D48),
      errorMix * 0.65,
    )!;
    magentaGlow = Color.lerp(
      magentaGlow,
      const Color(0xFFFDA4AF),
      errorMix * 0.78,
    )!;

    // ------------------------------------------------------------------
    // 1. Grounded floor reflection shadow beneath the glass sphere
    // ------------------------------------------------------------------
    final shadowCenter = Offset(center.dx, center.dy + sphereR * 1.19);
    final shadowRx = sphereR * (0.78 + 0.08 * level);
    final shadowRy = sphereR * 0.21;
    canvas.save();
    canvas.translate(shadowCenter.dx, shadowCenter.dy);
    canvas.scale(1.0, shadowRy / shadowRx);
    final reflAlpha = colors.isDark
        ? (0.34 + 0.14 * activeMix + 0.1 * level)
        : 0.20;
    _fillPaint
      ..color = const Color(0xFFFFFFFF)
      ..shader = RadialGradient(
        colors: [
          violetPeak.withValues(alpha: reflAlpha),
          indigoDeep.withValues(alpha: reflAlpha * 0.42),
          Colors.transparent,
        ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(Rect.fromCircle(center: Offset.zero, radius: shadowRx));
    canvas.drawCircle(Offset.zero, shadowRx, _fillPaint);
    canvas.restore();
    _fillPaint.shader = null;

    // ------------------------------------------------------------------
    // 2. Soft ambient outer optical bloom hugging the sphere
    // ------------------------------------------------------------------
    final bloomR = sphereR * (1.28 + 0.07 * level * activeMix);
    final bloomAlpha =
        (colors.isDark ? 0.18 : 0.11) +
        0.16 * activeMix * (0.4 + 0.6 * level) +
        0.18 * interrupt;
    _fillPaint.shader = RadialGradient(
      colors: [
        violetPeak.withValues(alpha: bloomAlpha * 0.55),
        cyanCore.withValues(alpha: bloomAlpha * 0.30),
        Colors.transparent,
      ],
      stops: const [0.45, 0.78, 1.0],
    ).createShader(Rect.fromCircle(center: center, radius: bloomR));
    canvas.drawCircle(center, bloomR, _fillPaint);
    _fillPaint.shader = null;

    // ------------------------------------------------------------------
    // 3. Barge-in interruption shockwave ring
    // ------------------------------------------------------------------
    if (interrupt > 0.01) {
      final p = 1.0 - interrupt;
      final rippleR = sphereR * (1.02 + 0.32 * p);
      _strokePaint
        ..shader = null
        ..strokeWidth = math.max(1.2, (1.4 + 2.2 * interrupt) * unit)
        ..color = cyanCore.withValues(alpha: interrupt * 0.82);
      canvas.drawCircle(center, rippleR, _strokePaint);
    }

    // ------------------------------------------------------------------
    // 4. Translucent obsidian/midnight glass sphere base
    // ------------------------------------------------------------------
    _fillPaint
      ..color = const Color(0xFFFFFFFF)
      ..shader = RadialGradient(
        center: const Alignment(-0.22, -0.32),
        radius: 1.08,
        colors: [
          Color.lerp(
            colors.isDark ? const Color(0xFF1A1432) : const Color(0xFF1E1738),
            violetPeak,
            0.16,
          )!,
          colors.isDark ? const Color(0xFF0A0716) : const Color(0xFF0C091B),
          colors.isDark ? const Color(0xFF040309) : const Color(0xFF05040B),
        ],
        stops: const [0.0, 0.58, 1.0],
      ).createShader(sphereRect);
    canvas.drawCircle(center, sphereR, _fillPaint);
    _fillPaint.shader = null;

    // Clip all interior light phenomena strictly inside the glass sphere.
    canvas.save();
    _clipPath
      ..reset()
      ..addOval(sphereRect);
    canvas.clipPath(_clipPath);

    // Subtle internal bottom violet caustic bounce (as in reference photo).
    final bounceCenter = Offset(center.dx, center.dy + sphereR * 0.72);
    _fillPaint.shader =
        RadialGradient(
          radius: 0.85,
          colors: [
            magentaGlow.withValues(alpha: 0.24 + 0.14 * activeMix),
            violetPeak.withValues(alpha: 0.16 + 0.1 * activeMix),
            Colors.transparent,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(
          Rect.fromCircle(center: bounceCenter, radius: sphereR * 0.92),
        );
    canvas.drawCircle(bounceCenter, sphereR * 0.92, _fillPaint);
    _fillPaint.shader = null;

    // Subtle internal upper-left violet lens reflection wash.
    final upperCenter = Offset(
      center.dx - sphereR * 0.15,
      center.dy - sphereR * 0.78,
    );
    _fillPaint.shader =
        RadialGradient(
          colors: [
            Colors.white.withValues(alpha: colors.isDark ? 0.18 : 0.12),
            violetPeak.withValues(alpha: 0.16),
            Colors.transparent,
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(
          Rect.fromCircle(center: upperCenter, radius: sphereR * 0.75),
        );
    canvas.drawCircle(upperCenter, sphereR * 0.75, _fillPaint);
    _fillPaint.shader = null;

    // ------------------------------------------------------------------
    // 5. Floating luminous micro-particles inside the glass
    // ------------------------------------------------------------------
    for (final pt in _particles) {
      final driftA = pt.angle + particlePhase * (pt.isCyan ? 1.0 : -0.78);
      final driftR =
          pt.dist + 0.025 * math.sin(particlePulsePhase * 0.85 + pt.phase);
      final pos = Offset(
        center.dx + math.cos(driftA) * sphereR * driftR,
        center.dy + sphereR * 0.15 + math.sin(driftA) * sphereR * driftR * 0.62,
      );
      final twinkle =
          0.35 + 0.65 * (0.5 + 0.5 * math.sin(particlePulsePhase + pt.phase));
      _fillPaint
        ..shader = null
        ..color = (pt.isCyan ? cyanCore : magentaGlow).withValues(
          alpha: (0.18 + 0.34 * twinkle) * (1.0 - errorMix * 0.7),
        );
      canvas.drawCircle(pos, pt.radius * unit, _fillPaint);
    }

    // ------------------------------------------------------------------
    // 6. Layered 3D cyan-to-violet audio waveform mesh / silk ribbons
    // ------------------------------------------------------------------
    final baseEnergy =
        0.50 +
        0.10 * idleBreath * (1 - activeMix) +
        0.30 * level * (listenMix + speakingMix) +
        0.14 * speakingMix +
        0.10 * thinkingMix +
        0.08 * connectingMix;
    final energy = baseEnergy * (1.0 - 0.40 * errorMix);

    final waveShader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        Colors.white.withValues(alpha: 0.9),
        cyanCore,
        indigoDeep,
        cyanCore,
        Colors.white.withValues(alpha: 0.9),
      ],
      stops: const [0.0, 0.22, 0.50, 0.78, 1.0],
    ).createShader(sphereRect);

    // Horizontal cyan/indigo/white gradient across core ribbons.

    // Draw back-to-front silk ribbon mesh producing the sculpted 3D fold.
    for (var j = 0; j < _ribbonCount; j++) {
      final f = j / (_ribbonCount - 1); // 0..1
      final centered = (f - 0.5) * 2.0; // -1..1
      final depthFade = 1.0 - centered.abs() * 0.52;

      _wavePath.reset();
      for (var i = 0; i <= _samples; i++) {
        final u = i / _samples; // 0..1
        final xNorm = u * 2.0 - 1.0; // -1..1

        // Dual-peak sculpted envelope matching the reference sphere:
        // pinched subtly near glass rim, dramatic left & right crests, elegant
        // dipped saddle in the center.
        final rimTaper = _rimTapers[i];
        final dualPeak =
            0.35 +
            0.80 *
                math.sin(u * math.pi * 2.0 + 0.15).abs() *
                (0.78 + 0.22 * math.cos(dualPeakPhase));

        final phaseShift = f * 1.45 - 0.72;
        final primary = math.sin(
          xNorm * math.pi * 2.15 + wavePhase + phaseShift,
        );
        final secondary = math.sin(
          xNorm * math.pi * 3.4 - secondaryPhase + f * 2.1,
        );
        final ribbonFold =
            math.cos(xNorm * math.pi * 1.4 + foldPhase) * centered * 0.36;

        final thinkBraid =
            thinkingMix *
            math.sin(xNorm * math.pi * 3.0 + braidPhase + f * math.pi * 2) *
            0.20;

        final yWave =
            (primary * 0.52 + secondary * 0.25 + ribbonFold + thinkBraid) *
            dualPeak *
            rimTaper *
            energy;

        final x = center.dx + xNorm * sphereR * 0.99;
        final y = center.dy + yWave * sphereR * 0.72;

        if (i == 0) {
          _wavePath.moveTo(x, y);
        } else {
          _wavePath.lineTo(x, y);
        }
      }

      // Outer ribbon strands lean violet/magenta; middle strands gleam cyan.
      final strandAlpha =
          (0.18 + 0.52 * depthFade) * (errorMix > 0.3 ? 0.55 : 1.0);
      _strokePaint.strokeWidth = math.max(
        0.85,
        (1.0 + (1.0 - centered.abs()) * 1.15) * unit,
      );
      if (centered.abs() > 0.26) {
        _strokePaint
          ..shader = null
          ..color = Color.lerp(
            violetPeak,
            magentaGlow,
            (centered.abs() - 0.26) / 0.74,
          )!.withValues(alpha: strandAlpha * 0.85);
      } else {
        _strokePaint
          ..shader = waveShader
          ..color = Colors.white.withValues(alpha: strandAlpha);
      }
      canvas.drawPath(_wavePath, _strokePaint);
    }

    // Incandescent electric-cyan core filament tracing the primary crest.
    _wavePath.reset();
    for (var i = 0; i <= _samples; i++) {
      final u = i / _samples;
      final xNorm = u * 2.0 - 1.0;
      final rimTaper = _coreRimTapers[i];
      final coreWave =
          (math.sin(xNorm * math.pi * 2.15 + corePhase) * 0.42 +
              math.sin(xNorm * math.pi * 1.1 - coreSubPhase) * 0.22) *
          rimTaper *
          (0.28 + 0.30 * energy) *
          (1.0 - 0.28 * errorMix);
      final x = center.dx + xNorm * sphereR * 0.99;
      final y = center.dy + coreWave * sphereR * 0.62;
      if (i == 0) {
        _wavePath.moveTo(x, y);
      } else {
        _wavePath.lineTo(x, y);
      }
    }

    // Outer glow pass (no MaskFilter.blur needed).
    _strokePaint
      ..shader = null
      ..strokeWidth = math.max(5.5, 9.0 * unit)
      ..color = cyanCore.withValues(
        alpha: 0.20 + 0.16 * level - 0.04 * errorMix,
      );
    canvas.drawPath(_wavePath, _strokePaint);

    // Mid luminous pass.
    _strokePaint
      ..strokeWidth = math.max(2.6, 4.0 * unit)
      ..color = cyanCore.withValues(alpha: 0.72 - 0.16 * errorMix);
    canvas.drawPath(_wavePath, _strokePaint);

    // Razor-sharp incandescent inner filament.
    _strokePaint
      ..strokeWidth = math.max(1.2, 1.7 * unit)
      ..color = Colors.white.withValues(alpha: 0.92 - 0.18 * errorMix);
    canvas.drawPath(_wavePath, _strokePaint);

    // ------------------------------------------------------------------
    // 7. Glass sphere internal rim reflections (top-left & bottom-right)
    // ------------------------------------------------------------------
    final innerRimRect = Rect.fromCircle(
      center: center,
      radius: sphereR * 0.945,
    );
    _strokePaint
      ..shader = null
      ..strokeWidth = math.max(1.6, 2.8 * unit)
      ..color = Colors.white.withValues(alpha: 0.42);
    canvas.drawArc(innerRimRect, -2.55, 1.05, false, _strokePaint);

    _strokePaint
      ..strokeWidth = math.max(1.2, 2.2 * unit)
      ..color = magentaGlow.withValues(alpha: 0.38);
    canvas.drawArc(innerRimRect, 0.35, 1.25, false, _strokePaint);

    // Subtle crisp inner glass specular crescent (top-left).
    _strokePaint
      ..strokeWidth = math.max(2.0, 4.2 * unit)
      ..color = Colors.white.withValues(alpha: 0.16);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: sphereR * 0.87),
      -2.38,
      0.68,
      false,
      _strokePaint,
    );

    canvas.restore(); // end sphere clip

    // ------------------------------------------------------------------
    // 8. Razor-sharp crystal glass rim (lavender / white / cyan glint)
    // ------------------------------------------------------------------
    final rimShader = SweepGradient(
      transform: GradientRotation(rimAngle),
      colors: errorMix > 0.35
          ? [
              colors.error.withValues(alpha: 0.78),
              colors.errorSoft.withValues(alpha: 0.55),
              Colors.white.withValues(alpha: 0.55),
              colors.error.withValues(alpha: 0.78),
            ]
          : [
              const Color(0xFFF5D0FE).withValues(alpha: 0.90),
              Colors.white.withValues(alpha: 0.95),
              cyanCore.withValues(alpha: 0.82),
              violetPeak.withValues(alpha: 0.78),
              magentaGlow.withValues(alpha: 0.85),
              const Color(0xFFF5D0FE).withValues(alpha: 0.90),
            ],
    ).createShader(sphereRect);

    // Soft glass rim halo.
    _strokePaint
      ..shader = rimShader
      ..strokeWidth = math.max(2.6, 4.2 * unit)
      ..color = Colors.white.withValues(alpha: 0.30 + 0.18 * activeMix);
    canvas.drawCircle(center, sphereR, _strokePaint);

    // Crisp razor glass edge.
    _strokePaint
      ..shader = rimShader
      ..strokeWidth = math.max(1.2, 1.8 * unit)
      ..color = Colors.white.withValues(alpha: 0.95);
    canvas.drawCircle(center, sphereR, _strokePaint);
    _strokePaint.shader = null;

    // Connecting / reconnecting subtle outer orbiting arc indicator.
    final sweepMix = math.max(connectingMix, reconnectMix);
    if (sweepMix > 0.03) {
      final arcColor = connectingMix > reconnectMix
          ? cyanCore
          : colors.speaking;
      _strokePaint
        ..strokeWidth = math.max(1.8, 2.4 * unit)
        ..color = arcColor.withValues(alpha: sweepMix * 0.9);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: sphereR * 1.07),
        sweepAngle - math.pi / 2,
        1.35,
        false,
        _strokePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_CrystalSpherePainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.colors != colors ||
      oldDelegate.reducedMotion != reducedMotion ||
      oldDelegate.idleMotion != idleMotion;
}
