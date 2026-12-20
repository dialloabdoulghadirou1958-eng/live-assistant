import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;

/// Pastille d'état de la session : un mini-spectre lumineux (animé pendant
/// l'écoute et la parole) et un libellé lisible, dans une capsule en verre à
/// bordure prismatique.
class StatusLine extends StatefulWidget {
  const StatusLine({super.key, required this.state});

  final LiveSessionUiState state;

  @override
  State<StatusLine> createState() => _StatusLineState();
}

class _StatusLineState extends State<StatusLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(covariant StatusLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _sync();
  }

  bool _pulses(LiveSessionUiState state) => switch (state) {
    LiveSessionUiState.connecting ||
    LiveSessionUiState.listening ||
    LiveSessionUiState.modelSpeaking => true,
    LiveSessionUiState.disconnected || LiveSessionUiState.error => false,
  };

  void _sync() {
    final run = _pulses(widget.state) && !_reduced;
    if (run) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0.25;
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
    final (label, accentColor, textColor) = _resolve(colors);
    final pulsing = _pulses(widget.state) && !_reduced;

    return Semantics(
      liveRegion: true,
      label: 'État de la session : $label',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(1.0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(
              colors: [
                colors.borderStrong,
                accentColor.withValues(alpha: 0.50),
                colors.border,
              ],
            ),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: colors.surfaceGlass,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 18,
                  height: 14,
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, _) {
                      final wave = _pulse.value * math.pi * 2;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Container(
                              width: 3,
                              height: pulsing
                                  ? 4.5 +
                                        8.5 *
                                            (0.5 +
                                                0.5 *
                                                    math.sin(
                                                      wave * 1.35 + i * 1.45,
                                                    ))
                                  : (i == 1 ? 9.0 : 5.5),
                              decoration: BoxDecoration(
                                color: accentColor.withValues(
                                  alpha: pulsing ? 0.95 : 0.75,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: AppText.eyebrow.copyWith(
                    color: textColor,
                    fontSize: 10.5,
                    letterSpacing: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  (String, Color, Color) _resolve(AppColors colors) => switch (widget.state) {
    LiveSessionUiState.disconnected => (
      'Prêt à démarrer',
      colors.inkMuted,
      colors.inkSoft,
    ),
    LiveSessionUiState.connecting => (
      'Connexion…',
      colors.spectrumMid,
      colors.ink,
    ),
    LiveSessionUiState.listening => (
      'En écoute',
      colors.accentBright,
      colors.ink,
    ),
    LiveSessionUiState.modelSpeaking => (
      'Gemini répond',
      colors.gold,
      colors.ink,
    ),
    LiveSessionUiState.error => (
      'Connexion interrompue',
      colors.error,
      colors.error,
    ),
  };
}
