import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ChangeNotifier, ValueListenable;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;

/// Signature acoustic centerpiece for "Diapason".
///
/// Designed as a calm, precision instrument instead of a decorative cosmic orb:
/// - **Disconnected**: static architectural dial with 12 cardinal ticks, dormant
///   36-bar harmonic collar, and matte satin core. **Zero active [Ticker].**
/// - **Connecting**: single precision sweep arc rotating around the collar with
///   a soft phase ripple.
/// - **Listening**: shifts to acoustic jade (`AppColors.accent`). The 36
///   harmonic bars expand symmetrically from real `micAmplitude`.
/// - **Model speaking**: crossfades to warm studio amber (`AppColors.speaking`)
///   with a flowing wave envelope driven by real `outputAmplitude`.
/// - **Error**: calm static vermilion ring break (zero panic flashing).
///
/// All `Paint` objects are pre-allocated and isolated in a [RepaintBoundary] so
/// visual feedback never competes with real-time PCM audio stability.
class VoiceOrb extends StatefulWidget {
  const VoiceOrb({
    super.key,
    required this.state,
    this.size = 220,
    this.micAmplitude,
    this.outputAmplitude,
  });

  final LiveSessionUiState state;
  final double size;
  final ValueListenable<double>? micAmplitude;
  final ValueListenable<double>? outputAmplitude;

  @override
  State<VoiceOrb> createState() => _VoiceOrbState();
}

class _AcousticFrame extends ChangeNotifier {
  double time = 1.4;
  double _last = 0;
  double raw = 0;
  double level = 0;
  double listenTarget = 0;
  double listenMix = 0;
  double speakingTarget = 0;
  double speakingMix = 0;
  double connectingTarget = 0;
  double connectingMix = 0;
  double errorTarget = 0;
  double errorMix = 0;

  bool get isSettled =>
      (raw - level).abs() < 0.002 &&
      (listenTarget - listenMix).abs() < 0.002 &&
      (speakingTarget - speakingMix).abs() < 0.002 &&
      (connectingTarget - connectingMix).abs() < 0.002 &&
      (errorTarget - errorMix).abs() < 0.002;

  void resetClock() {
    _last = 0;
  }

  void advance(double seconds) {
    final rawDt = _last == 0 ? 0.016 : (seconds - _last).clamp(0.0, 0.05);
    _last = seconds;
    final dt = rawDt <= 0 ? 0.016 : rawDt;
    time += dt;

    final fastLerp = 1.0 - math.exp(-dt * 12.0);
    final mixLerp = 1.0 - math.exp(-dt * 6.5);

    level += (raw.clamp(0.0, 1.0) - level) * fastLerp;
    if (raw < 0.002 && level < 0.002) level = 0;
    listenMix += (listenTarget - listenMix) * mixLerp;
    speakingMix += (speakingTarget - speakingMix) * mixLerp;
    connectingMix += (connectingTarget - connectingMix) * mixLerp;
    errorMix += (errorTarget - errorMix) * mixLerp;
    notifyListeners();
  }

  void snap() {
    level = raw.clamp(0.0, 1.0);
    listenMix = listenTarget;
    speakingMix = speakingTarget;
    connectingMix = connectingTarget;
    errorMix = errorTarget;
    notifyListeners();
  }
}

class _VoiceOrbState extends State<VoiceOrb>
    with SingleTickerProviderStateMixin {
  final _AcousticFrame _frame = _AcousticFrame();
  late final Ticker _ticker;
  bool _reduced = false;

  bool get _isLiveState =>
      widget.state == LiveSessionUiState.connecting ||
      widget.state == LiveSessionUiState.listening ||
      widget.state == LiveSessionUiState.modelSpeaking;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      _frame.advance(elapsed.inMicroseconds / 1000000.0);
      if (!_isLiveState && _frame.isSettled && _ticker.isActive) {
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
        oldWidget.outputAmplitude != widget.outputAmplitude) {
      _detach(oldWidget);
      _attach();
    }
    if (oldWidget.state != widget.state ||
        oldWidget.micAmplitude != widget.micAmplitude ||
        oldWidget.outputAmplitude != widget.outputAmplitude) {
      _syncTargets(snapImmediately: _reduced);
      _ensureTickerState();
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
      LiveSessionUiState.listening => (mic * 1.25).clamp(0.0, 1.0),
      LiveSessionUiState.modelSpeaking =>
        (math.max(out, mic * 0.15) * 1.2).clamp(0.0, 1.0),
      LiveSessionUiState.connecting => 0.12,
      LiveSessionUiState.disconnected || LiveSessionUiState.error => 0.0,
    };
  }

  void _syncTargets({bool snapImmediately = false}) {
    _frame.raw = _readLevel();
    _frame.listenTarget = widget.state == LiveSessionUiState.listening
        ? 1.0
        : 0.0;
    _frame.speakingTarget = widget.state == LiveSessionUiState.modelSpeaking
        ? 1.0
        : 0.0;
    _frame.connectingTarget = widget.state == LiveSessionUiState.connecting
        ? 1.0
        : 0.0;
    _frame.errorTarget = widget.state == LiveSessionUiState.error ? 1.0 : 0.0;
    if (snapImmediately) _frame.snap();
  }

  void _onAmplitude() {
    _frame.raw = _readLevel();
    if (_reduced) {
      _frame.snap();
    } else if (!_ticker.isActive && _isLiveState) {
      _frame.resetClock();
      _ticker.start();
    }
  }

  void _ensureTickerState() {
    if (_reduced) {
      if (_ticker.isActive) _ticker.stop();
      _frame.snap();
      return;
    }
    final needsTick = _isLiveState || !_frame.isSettled;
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
    final changed = reduced != _reduced;
    _reduced = reduced;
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
      LiveSessionUiState.disconnected => 'Indicateur vocal, prêt à écouter',
      LiveSessionUiState.connecting => 'Indicateur vocal, connexion en cours',
      LiveSessionUiState.listening => 'Indicateur vocal, en écoute',
      LiveSessionUiState.modelSpeaking => 'Indicateur vocal, Gemini répond',
      LiveSessionUiState.error => 'Indicateur vocal, connexion interrompue',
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
              painter: _DiapasonCorePainter(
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

class _DiapasonCorePainter extends CustomPainter {
  _DiapasonCorePainter({
    required this.frame,
    required this.state,
    required this.colors,
    required this.reducedMotion,
  }) : super(repaint: frame);

  final _AcousticFrame frame;
  final LiveSessionUiState state;
  final AppColors colors;
  final bool reducedMotion;

  // Precomputed unit direction vectors (12 ticks, 36 bars) to avoid 96
  // trigonometric calls and 48 Offset allocations per frame at 60 fps.
  static const int _tickCount = 12;
  static const int _barCount = 36;
  static final List<Offset> _tickDirs = List<Offset>.generate(_tickCount, (i) {
    final angle = i / _tickCount * math.pi * 2 - math.pi / 2;
    return Offset(math.cos(angle), math.sin(angle));
  }, growable: false);
  static final List<double> _barAngles = List<double>.generate(
    _barCount,
    (i) => i / _barCount * math.pi * 2 - math.pi / 2,
    growable: false,
  );
  static final List<Offset> _barDirs = List<Offset>.generate(_barCount, (i) {
    final angle = _barAngles[i];
    return Offset(math.cos(angle), math.sin(angle));
  }, growable: false);

  // Pre-allocated paints reused across frames to avoid GC churn.
  final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;
  final Paint _tickPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _barPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _arcPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  final Paint _glyphPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    if (s <= 0) return;
    final c = Offset(size.width / 2, size.height / 2);
    final r = s / 2;
    final unit = s / 240.0;
    final t = reducedMotion ? 1.4 : frame.time;

    final listenMix = frame.listenMix.clamp(0.0, 1.0);
    final speakingMix = frame.speakingMix.clamp(0.0, 1.0);
    final connectingMix = frame.connectingMix.clamp(0.0, 1.0);
    final errorMix = frame.errorMix.clamp(0.0, 1.0);
    final activeMix = math.max(listenMix, math.max(speakingMix, connectingMix));
    final level = frame.level.clamp(0.0, 1.0);

    // Semantic state accent interpolation (calm mineral -> jade -> amber / error).
    Color activeColor = colors.inkMuted;
    activeColor = Color.lerp(activeColor, colors.accent, listenMix)!;
    activeColor = Color.lerp(activeColor, colors.accent, connectingMix * 0.85)!;
    activeColor = Color.lerp(activeColor, colors.speaking, speakingMix)!;
    activeColor = Color.lerp(activeColor, colors.error, errorMix)!;

    // ------------------------------------------------------------------
    // 1. Whisper-thin outer precision dial & 12 cardinal ticks
    // ------------------------------------------------------------------
    final outerDialR = r * 0.94;
    _ringPaint
      ..strokeWidth = math.max(1.0, 1.1 * unit)
      ..color = Color.lerp(
        colors.border,
        activeColor.withValues(alpha: 0.35),
        activeMix * 0.7 + errorMix * 0.9,
      )!;

    if (errorMix > 0.25) {
      // Calm broken arc communicates disconnected/error state cleanly.
      const gap = 0.28;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: outerDialR),
        gap,
        math.pi - gap * 2,
        false,
        _ringPaint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: outerDialR),
        math.pi + gap,
        math.pi - gap * 2,
        false,
        _ringPaint,
      );
    } else {
      canvas.drawCircle(c, outerDialR, _ringPaint);
    }

    for (var i = 0; i < _tickCount; i++) {
      final isCardinal = i % 3 == 0;
      final inner = outerDialR - r * (isCardinal ? 0.048 : 0.025);
      final dir = _tickDirs[i];
      _tickPaint
        ..strokeWidth = math.max(1.0, (isCardinal ? 1.5 : 1.0) * unit)
        ..color = (isCardinal ? colors.inkSoft : colors.borderStrong)
            .withValues(alpha: isCardinal ? 0.55 : 0.65);
      canvas.drawLine(c + dir * inner, c + dir * outerDialR, _tickPaint);
    }

    // ------------------------------------------------------------------
    // 2. Soft tonal resonance halo (only during active audio/speech)
    // ------------------------------------------------------------------
    if (activeMix > 0.02) {
      final haloR = r * (0.76 + 0.16 * level * activeMix);
      _fillPaint
        ..shader = null
        ..color = activeColor.withValues(
          alpha:
              (colors.isDark ? 0.12 : 0.08) * activeMix * (0.55 + 0.45 * level),
        );
      canvas.drawCircle(c, haloR, _fillPaint);
    }

    // ------------------------------------------------------------------
    // 3. Connecting sweep arc (clean, unmistakable progress cue)
    // ------------------------------------------------------------------
    if (connectingMix > 0.02) {
      final sweepR = r * 0.85;
      _arcPaint
        ..strokeWidth = math.max(1.8, 2.2 * unit)
        ..color = colors.accent.withValues(alpha: connectingMix * 0.9);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: sweepR),
        t * 2.2 - math.pi / 2,
        1.15,
        false,
        _arcPaint,
      );
      _arcPaint
        ..strokeWidth = math.max(1.2, 1.4 * unit)
        ..color = colors.accent.withValues(alpha: connectingMix * 0.35);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: sweepR),
        t * 2.2 + math.pi - math.pi / 2,
        0.55,
        false,
        _arcPaint,
      );
    }

    // ------------------------------------------------------------------
    // 4. 36-bar radial harmonic collar (reacts directly to real PCM)
    // ------------------------------------------------------------------
    final collarBase = r * 0.62;
    final maxBarLen = r * 0.21;
    final restingLen = r * 0.032;
    _barPaint.strokeWidth = math.max(2.0, 2.8 * unit);

    for (var i = 0; i < _barCount; i++) {
      final angle = _barAngles[i];
      final dir = _barDirs[i];

      // Symmetric acoustic harmonic modulation.
      final sym = math.cos(angle * 3 - t * 2.4);
      final secondary = math.sin(angle * 5 + t * 1.6);
      final listenShape =
          0.42 +
          0.58 * (0.5 + 0.5 * sym) * (0.65 + 0.35 * (0.5 + 0.5 * secondary));

      // Smooth flowing wave envelope when Gemini speaks.
      final speakWave =
          0.5 + 0.5 * math.sin(angle * 2 - t * 3.1 + 0.4 * math.sin(t * 1.4));
      final speakShape = 0.35 + 0.65 * speakWave;

      // Subtle traveling pulse while connecting.
      final connectWave = 0.5 + 0.5 * math.sin(angle - t * 2.8);

      double dynamicLen = restingLen;
      if (activeMix > 0.005) {
        final voiceAmp = math.pow(level, 0.78).toDouble();
        final listenTargetLen =
            restingLen + maxBarLen * (0.14 + 0.86 * voiceAmp) * listenShape;
        final speakTargetLen =
            restingLen + maxBarLen * (0.20 + 0.80 * voiceAmp) * speakShape;
        final connectTargetLen = restingLen + maxBarLen * 0.24 * connectWave;

        final blend =
            listenTargetLen * listenMix +
            speakTargetLen * speakingMix +
            connectTargetLen * connectingMix;
        final weight = (listenMix + speakingMix + connectingMix).clamp(
          0.001,
          1.0,
        );
        dynamicLen =
            restingLen * (1 - activeMix) + (blend / weight) * activeMix;
      }

      final barAlpha = errorMix > 0.2
          ? 0.42
          : (0.28 + 0.62 * activeMix * (0.45 + 0.55 * level));
      _barPaint.color = Color.lerp(
        colors.borderStrong,
        activeColor,
        activeMix * 0.95 + errorMix * 0.85,
      )!.withValues(alpha: barAlpha.clamp(0.0, 1.0));

      final startR = collarBase;
      final endR = collarBase + dynamicLen;
      canvas.drawLine(c + dir * startR, c + dir * endR, _barPaint);
    }

    // ------------------------------------------------------------------
    // 5. Monolithic matte-satin acoustic core
    // ------------------------------------------------------------------
    final coreR =
        r *
        (0.50 +
            0.022 * level * (listenMix + speakingMix) +
            0.008 * math.sin(t * 1.9) * activeMix);
    final coreRect = Rect.fromCircle(center: c, radius: coreR);

    Color coreFill = colors.surfaceRaised;
    coreFill = Color.lerp(coreFill, colors.accent, listenMix)!;
    coreFill = Color.lerp(coreFill, colors.accentSoft, connectingMix * 0.8)!;
    coreFill = Color.lerp(coreFill, colors.speaking, speakingMix)!;
    coreFill = Color.lerp(coreFill, colors.errorSoft, errorMix)!;

    // Subtle directional lighting for sculptural depth (zero neon blur).
    final topHighlight = Color.lerp(
      coreFill,
      Colors.white,
      colors.isDark ? 0.14 : 0.24,
    )!;
    final bottomShade = Color.lerp(
      coreFill,
      Colors.black,
      colors.isDark ? 0.22 : 0.10,
    )!;

    _fillPaint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [topHighlight, coreFill, bottomShade],
      stops: const [0.0, 0.55, 1.0],
    ).createShader(coreRect);
    canvas.drawCircle(c, coreR, _fillPaint);
    _fillPaint.shader = null;

    // Crisp inner rim.
    _ringPaint
      ..strokeWidth = math.max(1.0, 1.2 * unit)
      ..color = Color.lerp(
        colors.borderStrong,
        Colors.white.withValues(alpha: colors.isDark ? 0.24 : 0.42),
        listenMix + speakingMix,
      )!;
    canvas.drawCircle(c, coreR, _ringPaint);

    // ------------------------------------------------------------------
    // 6. Central harmonic glyph (5 balanced vertical resonance lines)
    // ------------------------------------------------------------------
    Color glyphColor = colors.inkSoft;
    glyphColor = Color.lerp(glyphColor, colors.onAccent, listenMix)!;
    glyphColor = Color.lerp(glyphColor, colors.accent, connectingMix * 0.9)!;
    glyphColor = Color.lerp(glyphColor, colors.onSpeaking, speakingMix)!;
    glyphColor = Color.lerp(glyphColor, colors.error, errorMix)!;

    const glyphBars = 5;
    final spacing = coreR * 0.185;
    _glyphPaint
      ..strokeWidth = math.max(2.2, 3.0 * unit)
      ..color = glyphColor;

    const baseWeights = [0.16, 0.28, 0.42, 0.28, 0.16];
    for (var i = 0; i < glyphBars; i++) {
      final idx = i - 2; // -2, -1, 0, 1, 2
      final x = c.dx + idx * spacing;
      final baseH = coreR * baseWeights[i];

      double heightFactor = 1.0;
      if (listenMix > 0.05 || speakingMix > 0.05) {
        final wave = math.sin(t * (speakingMix > 0.5 ? 5.4 : 4.2) + idx * 0.95);
        final dynamicBoost = 0.45 + 0.55 * (0.5 + 0.5 * wave);
        heightFactor =
            0.55 +
            (0.45 + 0.85 * level) *
                dynamicBoost *
                math.max(listenMix, speakingMix);
      } else if (connectingMix > 0.05) {
        final wave = 0.5 + 0.5 * math.sin(t * 3.8 - idx * 0.7);
        heightFactor = 0.65 + 0.45 * wave * connectingMix;
      }

      final half = (baseH * heightFactor).clamp(coreR * 0.07, coreR * 0.58);
      canvas.drawLine(
        Offset(x, c.dy - half),
        Offset(x, c.dy + half),
        _glyphPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_DiapasonCorePainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.colors != colors ||
      oldDelegate.reducedMotion != reducedMotion;
}
