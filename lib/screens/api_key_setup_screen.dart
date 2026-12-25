import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_connect_config.dart';
import '../services/user_settings.dart';
import '../widgets/voice_orb.dart';
import 'settings_screen.dart';

/// Bespoke, fluidly animated first-run connection screen for Live Assistant.
///
/// Features a serene drifting acoustic wave horizon, choreographed
/// Cormorant Garamond calligraphic typography with a subtle optical sheen,
/// and a unified floating command capsule — zero generic login box clutter.
class ApiKeySetupScreen extends StatefulWidget {
  const ApiKeySetupScreen({super.key, required this.settings});

  final UserSettings settings;

  @override
  State<ApiKeySetupScreen> createState() => _ApiKeySetupScreenState();
}

class _ApiKeySetupScreenState extends State<ApiKeySetupScreen>
    with TickerProviderStateMixin {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  late final AnimationController _introController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  late final AnimationController _ambientController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  );

  bool _obscure = true;
  bool _testing = false;
  bool _focused = false;
  bool _motionInitialized = false;
  String? _error;

  UserSettings get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (_focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_motionInitialized) return;
    _motionInitialized = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _introController.value = 1.0;
      _ambientController.value = 0.25;
    } else {
      _introController.forward();
      _ambientController.repeat();
    }
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    _controller.dispose();
    _introController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_testing) return;
    final key = _controller.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'Saisissez votre clé API Gemini.');
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
    });
    final ok = await settings.testApiKey(key);
    if (!mounted) return;
    if (ok) {
      await settings.setApiKey(key);
      if (mounted) setState(() => _testing = false);
    } else {
      setState(() {
        _testing = false;
        _error =
            'Clé invalide ou réseau indisponible. Vérifiez votre clé puis '
            'réessayez.';
      });
    }
  }

  void _openSettings() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(settings: widget.settings),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    final orbCurve = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.0, 0.55, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );
    final formCurve = CurvedAnimation(
      parent: _introController,
      curve: const Interval(0.45, 1.0, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );

    return Scaffold(
      backgroundColor: colors.isDark
          ? const Color(0xFF07080B)
          : colors.background,
      resizeToAvoidBottomInset: true,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Living whisper-thin acoustic horizon painted behind the stage.
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (_, _) => CustomPaint(
                    painter: _AcousticBackdropPainter(
                      phase: _ambientController.value * math.pi * 2,
                      isDark: colors.isDark,
                      accent: colors.accent,
                      focused: _focused,
                    ),
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 560;
                  final narrow = constraints.maxWidth < 360;
                  final compact = constraints.maxHeight < 680;
                  final veryCompact = constraints.maxHeight < 560;

                  final hPad = wide ? 32.0 : (narrow ? 18.0 : 24.0);
                  final vPad = veryCompact ? 12.0 : 24.0;
                  final orbSize = veryCompact
                      ? 66.0
                      : (compact ? 84.0 : (wide ? 104.0 : 92.0));
                  final titleSize = veryCompact
                      ? 40.0
                      : (narrow ? 44.0 : (wide ? 72.0 : 54.0));

                  return Stack(
                    children: [
                      // Single quiet top-right settings affordance.
                      Positioned(
                        top: 8,
                        right: wide ? 20 : 8,
                        child: FadeTransition(
                          opacity: orbCurve,
                          child: StudioIconButton(
                            icon: Icons.tune_rounded,
                            iconSize: 20,
                            foreground: colors.inkSoft,
                            tooltip: 'Paramètres',
                            semanticLabel: 'Paramètres',
                            onPressed: _openSettings,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: EdgeInsets.symmetric(
                            horizontal: hPad,
                            vertical: vPad,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: (constraints.maxHeight - vPad * 2)
                                  .clamp(0.0, double.infinity),
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: wide ? 540 : 420,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (!veryCompact)
                                      SizedBox(height: wide ? 12 : 24),
                                    // Breathing crystal glass orb anchor.
                                    FadeTransition(
                                      opacity: orbCurve,
                                      child: ScaleTransition(
                                        scale: Tween(
                                          begin: 0.88,
                                          end: 1.0,
                                        ).animate(orbCurve),
                                        child: Center(
                                          child: VoiceOrb(
                                            state:
                                                LiveSessionUiState.disconnected,
                                            size: orbSize,
                                            enableIdleMotion: true,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: veryCompact
                                          ? 14
                                          : (wide ? 28 : 22),
                                    ),
                                    // Fluid calligraphic title with sheen sweep.
                                    _FluidDisplayTitle(
                                      intro: _introController,
                                      ambient: _ambientController,
                                      fontSize: titleSize,
                                      colors: colors,
                                    ),
                                    SizedBox(height: veryCompact ? 8 : 12),
                                    // Fluid tracking-settle subtitle.
                                    _FluidSubtitle(
                                      intro: _introController,
                                      colors: colors,
                                    ),
                                    SizedBox(
                                      height: veryCompact
                                          ? 22
                                          : (compact ? 28 : (wide ? 42 : 34)),
                                    ),
                                    // Sculptural floating key capsule (zero generic box).
                                    FadeTransition(
                                      opacity: formCurve,
                                      child: SlideTransition(
                                        position: Tween(
                                          begin: const Offset(0, 0.14),
                                          end: Offset.zero,
                                        ).animate(formCurve),
                                        child: _OpticalKeyCapsule(
                                          controller: _controller,
                                          focusNode: _focusNode,
                                          focused: _focused,
                                          obscure: _obscure,
                                          testing: _testing,
                                          error: _error,
                                          unified: wide,
                                          ambient: _ambientController,
                                          onToggleObscure: () => setState(
                                            () => _obscure = !_obscure,
                                          ),
                                          onSubmit: _save,
                                        ),
                                      ),
                                    ),
                                    SizedBox(height: veryCompact ? 12 : 28),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whisper-thin harmonic ribbons and concentric resonance rings painted with
/// pure radial gradients and strokes (zero blur filters).
class _AcousticBackdropPainter extends CustomPainter {
  _AcousticBackdropPainter({
    required this.phase,
    required this.isDark,
    required this.accent,
    required this.focused,
  });

  final double phase;
  final bool isDark;
  final Color accent;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w * 0.5;
    final cy = h * 0.41;

    // 1. Deep matte base with subtle atmospheric glow centered behind the orb.
    final basePaint = Paint()
      ..color = isDark ? const Color(0xFF07080B) : const Color(0xFFF6F5F1);
    canvas.drawRect(Offset.zero & size, basePaint);

    final violetTint = isDark
        ? const Color(0xFF8B5CF6)
        : const Color(0xFF7C3AED);
    final haloRadius = math.max(w, h) * (0.58 + 0.03 * math.sin(phase));
    final haloAlpha = isDark ? (focused ? 0.17 : 0.12) : 0.07;

    // Use radius: 0.5 (edge of createShader rect) and drawRect so the fade
    // always reaches true zero with no circular clip boundary.
    final haloPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.5,
        colors: [
          violetTint.withValues(alpha: haloAlpha),
          accent.withValues(alpha: haloAlpha * 0.52),
          accent.withValues(alpha: haloAlpha * 0.14),
          accent.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.36, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: haloRadius));
    canvas.drawRect(Offset.zero & size, haloPaint);

    // Secondary soft cool offset glow for optical depth.
    final driftX = cx + math.cos(phase * 0.5) * w * 0.18;
    final driftY = cy + math.sin(phase * 0.5) * h * 0.07;
    final secondaryRadius = math.max(w, h) * 0.44;
    final secondaryPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.5,
        colors: [
          accent.withValues(alpha: isDark ? 0.085 : 0.045),
          accent.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 1.0],
      ).createShader(
        Rect.fromCircle(
          center: Offset(driftX, driftY),
          radius: secondaryRadius,
        ),
      );
    canvas.drawRect(Offset.zero & size, secondaryPaint);

    // 2. Two delicate concentric optical resonance arcs breathing slowly.
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    for (var i = 0; i < 2; i++) {
      final cycle = ((phase / (math.pi * 2)) + i * 0.5) % 1.0;
      final radius = 84.0 + cycle * math.min(w, h) * 0.32;
      final opacity = (1.0 - cycle) * (isDark ? 0.11 : 0.07);
      ringPaint.color = (i == 0 ? accent : violetTint).withValues(
        alpha: opacity,
      );
      canvas.drawCircle(Offset(cx, cy - h * 0.04), radius, ringPaint);
    }

    // 3. Three whisper-thin drifting acoustic horizon waves.
    const waves = 3;
    const steps = 64;
    final waveCenterY = h * 0.50;
    for (var j = 0; j < waves; j++) {
      final path = Path();
      final freq = 1.6 + j * 0.55;
      final amp = (15.0 + j * 11.0) * (focused ? 1.18 : 1.0);
      final speed = phase * (j.isEven ? 1.0 : -1.0) + j * 1.9;
      final yOffset = (j - 1) * 26.0;

      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final x = t * w;
        final envelope = math.sin(t * math.pi);
        final y =
            waveCenterY +
            yOffset +
            math.sin(t * math.pi * 2 * freq + speed) * amp * envelope +
            math.cos(t * math.pi * freq * 1.3 - speed * 0.6) *
                (amp * 0.38) *
                envelope;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      final strokeAlpha = isDark ? (0.125 - j * 0.024) : (0.09 - j * 0.016);
      final wavePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = j == 0 ? 1.25 : 0.9
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            accent.withValues(alpha: 0.0),
            (j == 1 ? violetTint : accent).withValues(alpha: strokeAlpha),
            (j == 0 ? accent : violetTint).withValues(alpha: strokeAlpha * 1.25),
            violetTint.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.28, 0.72, 1.0],
        ).createShader(Rect.fromLTWH(0, 0, w, h));
      canvas.drawPath(path, wavePaint);
    }
  }

  @override
  bool shouldRepaint(_AcousticBackdropPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.isDark != isDark ||
      oldDelegate.focused != focused ||
      oldDelegate.accent != accent;
}

/// Calligraphic Cormorant Garamond title with staggered baseline mask reveal
/// and a slow, liquid optical sheen gliding across the italic word "Assistant".
class _FluidDisplayTitle extends StatelessWidget {
  const _FluidDisplayTitle({
    required this.intro,
    required this.ambient,
    required this.fontSize,
    required this.colors,
  });

  final Animation<double> intro;
  final Animation<double> ambient;
  final double fontSize;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final firstReveal = CurvedAnimation(
      parent: intro,
      curve: const Interval(0.10, 0.62, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );
    final secondReveal = CurvedAnimation(
      parent: intro,
      curve: const Interval(0.22, 0.78, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );

    final liveText = ClipRect(
      child: AnimatedBuilder(
        animation: firstReveal,
        builder: (_, child) {
          final v = firstReveal.value;
          return Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(0, (1.0 - v) * 28.0),
              child: Text(
                'Live',
                style: TextStyle(
                  fontFamily: AppFonts.editorial,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w400,
                  height: 0.98,
                  letterSpacing: -1.4 + (1.0 - v) * 5.0,
                  color: colors.ink,
                ),
              ),
            ),
          );
        },
      ),
    );

    final assistantText = ClipRect(
      child: AnimatedBuilder(
        animation: Listenable.merge([secondReveal, ambient]),
        builder: (_, _) {
          final v = secondReveal.value;
          final shimmerPos = math.sin(ambient.value * math.pi * 2) * 0.9;
          final shimmerColors = colors.isDark
              ? const [
                  Color(0xFFEAE8E3),
                  Color(0xFF9DF2E4),
                  Color(0xFFCBBBFF),
                  Color(0xFFEAE8E3),
                ]
              : const [
                  Color(0xFF141518),
                  Color(0xFF0D7A6E),
                  Color(0xFF6247AA),
                  Color(0xFF141518),
                ];

          return Opacity(
            opacity: v,
            child: Transform.translate(
              offset: Offset(0, (1.0 - v) * 32.0),
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment(shimmerPos - 1.1, -0.2),
                  end: Alignment(shimmerPos + 0.9, 0.2),
                  colors: shimmerColors,
                  stops: const [0.0, 0.42, 0.62, 1.0],
                ).createShader(bounds),
                child: Text(
                  'Assistant',
                  style: TextStyle(
                    fontFamily: AppFonts.editorial,
                    fontSize: fontSize * 1.04,
                    fontWeight: FontWeight.w500,
                    fontStyle: FontStyle.italic,
                    height: 1.02,
                    letterSpacing: -0.6 + (1.0 - v) * 6.0,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          liveText,
          SizedBox(width: fontSize * 0.20),
          assistantText,
        ],
      ),
    );
  }
}

/// Delicate subtitle line gliding softly into place with letter-spacing settle.
class _FluidSubtitle extends StatelessWidget {
  const _FluidSubtitle({required this.intro, required this.colors});

  final Animation<double> intro;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(
      parent: intro,
      curve: const Interval(0.38, 0.90, curve: Cubic(0.16, 1.0, 0.3, 1.0)),
    );

    return AnimatedBuilder(
      animation: curve,
      builder: (_, _) {
        final v = curve.value;
        final tracking = 0.2 + (1.0 - v) * 3.0;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1.0 - v) * 10.0),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  'Clé API Gemini',
                  style: TextStyle(
                    fontFamily: AppFonts.sans,
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    letterSpacing: tracking,
                    color: colors.inkSoft,
                  ),
                ),
                Text(
                  '·',
                  style: TextStyle(
                    fontFamily: AppFonts.sans,
                    fontSize: 13,
                    color: colors.inkMuted,
                  ),
                ),
                Text(
                  geminiLiveModel,
                  style: TextStyle(
                    fontFamily: AppFonts.sans,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    letterSpacing: tracking,
                    color: colors.inkMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Sculptural floating acoustic capsule for entering and validating the key.
///
/// Renders as a single sleek horizontal command pill on tablet/desktop, and
/// gracefully splits into a pill input + pill trigger on narrow phones.
class _OpticalKeyCapsule extends StatelessWidget {
  const _OpticalKeyCapsule({
    required this.controller,
    required this.focusNode,
    required this.focused,
    required this.obscure,
    required this.testing,
    required this.error,
    required this.unified,
    required this.ambient,
    required this.onToggleObscure,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool focused;
  final bool obscure;
  final bool testing;
  final String? error;
  final bool unified;
  final Animation<double> ambient;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final fill = colors.isDark
        ? const Color(0xFF111319).withValues(alpha: 0.78)
        : Colors.white.withValues(alpha: 0.86);

    final rimColor = error != null
        ? colors.error.withValues(alpha: 0.65)
        : (focused
              ? colors.accent.withValues(alpha: 0.58)
              : colors.border.withValues(alpha: colors.isDark ? 0.85 : 0.95));

    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      obscureText: obscure,
      autofillHints: null,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      textCapitalization: TextCapitalization.none,
      textInputAction: TextInputAction.done,
      scrollPadding: const EdgeInsets.only(bottom: 140),
      style: AppText.input.copyWith(
        color: colors.ink,
        fontSize: 15,
        letterSpacing: obscure ? 1.6 : 0.1,
      ),
      cursorColor: colors.accent,
      onSubmitted: (_) {
        if (!testing) onSubmit();
      },
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: 'AIza…',
        hintStyle: AppText.input.copyWith(
          color: colors.inkMuted.withValues(alpha: 0.8),
          letterSpacing: 0.2,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
      ),
    );

    final eyeButton = IconButton(
      tooltip: obscure ? 'Afficher la clé' : 'Masquer la clé',
      onPressed: onToggleObscure,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      padding: EdgeInsets.zero,
      icon: Icon(
        obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 19,
        color: colors.inkSoft,
      ),
    );

    final keyIcon = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
      child: Icon(
        Icons.key_rounded,
        size: 18,
        color: focused ? colors.accent : colors.inkMuted,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          padding: EdgeInsets.only(left: 20, right: unified ? 6 : 6),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(AppRadius.full),
            border: Border.all(color: rimColor, width: focused ? 1.25 : 1.0),
            boxShadow: [
              BoxShadow(
                color: focused
                    ? colors.accent.withValues(
                        alpha: colors.isDark ? 0.14 : 0.10,
                      )
                    : colors.shadow.withValues(
                        alpha: colors.isDark ? 0.35 : 0.05,
                      ),
                blurRadius: focused ? 28 : 20,
                spreadRadius: -8,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              keyIcon,
              const SizedBox(width: 12),
              Expanded(child: field),
              eyeButton,
              if (unified) ...[
                const SizedBox(width: 4),
                _CapsuleSubmitButton(
                  label: 'Commencer',
                  loading: testing,
                  onPressed: testing ? null : onSubmit,
                  colors: colors,
                  compact: true,
                ),
              ],
            ],
          ),
        ),
        if (!unified) ...[
          const SizedBox(height: 12),
          _CapsuleSubmitButton(
            label: 'Commencer',
            loading: testing,
            onPressed: testing ? null : onSubmit,
            colors: colors,
            compact: false,
          ),
        ],
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: const Cubic(0.16, 1.0, 0.3, 1.0),
          alignment: Alignment.topCenter,
          child: error == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 12, left: 16, right: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: AppText.bodySmall.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Fluid pill action trigger with subtle hover shift and optical contrast.
class _CapsuleSubmitButton extends StatefulWidget {
  const _CapsuleSubmitButton({
    required this.label,
    required this.loading,
    required this.onPressed,
    required this.colors,
    required this.compact,
  });

  final String label;
  final bool loading;
  final VoidCallback? onPressed;
  final AppColors colors;
  final bool compact;

  @override
  State<_CapsuleSubmitButton> createState() => _CapsuleSubmitButtonState();
}

class _CapsuleSubmitButtonState extends State<_CapsuleSubmitButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final enabled = widget.onPressed != null && !widget.loading;
    final bg = c.isDark
        ? (_hovered ? const Color(0xFFFFFFFF) : const Color(0xFFF1F0EC))
        : (_hovered ? const Color(0xFF1E2228) : const Color(0xFF111316));
    final fg = c.isDark ? const Color(0xFF0A0B0E) : const Color(0xFFF8F7F4);

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: const Cubic(0.16, 1.0, 0.3, 1.0),
        child: Semantics(
          button: true,
          enabled: enabled,
          label: widget.loading ? '${widget.label}, chargement' : widget.label,
          excludeSemantics: true,
          onTap: enabled ? widget.onPressed : null,
          child: Material(
            color: enabled ? bg : c.surfaceRaised,
            borderRadius: BorderRadius.circular(AppRadius.full),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: enabled ? widget.onPressed : null,
              onHighlightChanged: (v) {
                if (_pressed != v) setState(() => _pressed = v);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: widget.compact ? 44 : 52,
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 22 : 24,
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: widget.compact
                      ? MainAxisSize.min
                      : MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppFonts.sans,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: enabled ? fg : c.inkMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (widget.loading)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: enabled ? fg : c.inkMuted,
                        ),
                      )
                    else
                      AnimatedSlide(
                        offset: _hovered
                            ? const Offset(0.18, 0)
                            : Offset.zero,
                        duration: const Duration(milliseconds: 180),
                        curve: const Cubic(0.16, 1.0, 0.3, 1.0),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: enabled ? fg : c.inkMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
