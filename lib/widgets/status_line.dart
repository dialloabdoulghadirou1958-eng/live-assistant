import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;

/// Unboxed typographic session status indicator with a subtle 3-bar harmonic
/// glyph that animates strictly while a session is active or recovering.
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
    duration: const Duration(milliseconds: 1200),
  );
  bool _reduced = false;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant StatusLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _sync();
  }

  bool _isActive(LiveSessionUiState state) => switch (state) {
    LiveSessionUiState.connecting ||
    LiveSessionUiState.listening ||
    LiveSessionUiState.thinking ||
    LiveSessionUiState.modelSpeaking ||
    LiveSessionUiState.reconnecting => true,
    LiveSessionUiState.disconnected || LiveSessionUiState.error => false,
  };

  void _sync() {
    if (_isActive(widget.state) && !_reduced && _tickerEnabled) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse
        ..stop()
        ..value = 0.2;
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
    final (label, glyphColor, textColor) = switch (widget.state) {
      LiveSessionUiState.disconnected => (
        'Prêt à écouter',
        colors.inkMuted,
        colors.inkSoft,
      ),
      LiveSessionUiState.connecting => (
        'Connexion en cours…',
        colors.accent,
        colors.ink,
      ),
      LiveSessionUiState.listening => (
        'En écoute',
        colors.accent,
        colors.accent,
      ),
      LiveSessionUiState.thinking => (
        'Analyse en cours…',
        colors.accent,
        colors.ink,
      ),
      LiveSessionUiState.modelSpeaking => (
        'Gemini répond',
        colors.speaking,
        colors.speaking,
      ),
      LiveSessionUiState.reconnecting => (
        'Reconnexion…',
        colors.speaking,
        colors.speaking,
      ),
      LiveSessionUiState.error => (
        'Connexion interrompue',
        colors.error,
        colors.error,
      ),
    };
    final active = _isActive(widget.state) && !_reduced && _tickerEnabled;

    return Semantics(
      liveRegion: true,
      label: 'État de la session : $label',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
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
                        Transform.scale(
                          scaleY: active
                              ? (4.0 +
                                        9.0 *
                                            (0.5 +
                                                0.5 *
                                                    math.sin(wave + i * 1.35))) /
                                    13.0
                              : ((i == 1 ? 10.0 : 5.5) / 13.0),
                          child: Container(
                            width: 2.5,
                            height: 13.0,
                            decoration: BoxDecoration(
                              color: glyphColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Text(
              label,
              style: AppText.label.copyWith(
                color: textColor,
                fontSize: 13,
                letterSpacing: -0.05,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
