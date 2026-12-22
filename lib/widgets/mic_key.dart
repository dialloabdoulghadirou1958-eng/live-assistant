import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Tactile hardware-inspired microphone trigger for "Diapason".
///
/// - **Idle**: solid carbon/alabaster primary disc with crisp mic icon.
/// - **Connecting**: active stop glyph with subtle progress arc so the user
///   can cleanly cancel a pending handshake instead of getting stuck.
/// - **Active (live)**: shifts to vermilion stop disc with a live amplitude
///   ring reacting directly to `amplitude`.
class MicKey extends StatefulWidget {
  const MicKey({
    super.key,
    required this.onToggle,
    required this.isActive,
    required this.isConnecting,
    required this.amplitude,
    this.size = 68,
  });

  final VoidCallback onToggle;
  final bool isActive;
  final bool isConnecting;
  final ValueListenable<double> amplitude;
  final double size;

  @override
  State<MicKey> createState() => _MicKeyState();
}

class _MicKeyState extends State<MicKey> {
  bool _pressed = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final size = widget.size < 52 ? 52.0 : widget.size;
    final outerSize = size + 16;

    final label = widget.isActive
        ? 'Arrêter la conversation'
        : widget.isConnecting
        ? 'Annuler la connexion'
        : 'Démarrer la conversation';

    final discColor = widget.isActive
        ? colors.error
        : widget.isConnecting
        ? colors.surfaceRaised
        : colors.ink;
    final iconColor = widget.isActive
        ? (colors.isDark ? const Color(0xFF2B0B08) : Colors.white)
        : widget.isConnecting
        ? colors.ink
        : colors.background;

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
            scale: _pressed ? 0.93 : (_hovered ? 1.03 : 1.0),
            duration: reduced ? Duration.zero : AppMotion.micro,
            curve: AppMotion.emphasized,
            child: SizedBox(
              width: outerSize,
              height: outerSize,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Amplitude-reactive perimeter ring (only while active).
                  if (widget.isActive && !reduced)
                    ValueListenableBuilder<double>(
                      valueListenable: widget.amplitude,
                      builder: (context, amp, _) {
                        final clamped = amp.clamp(0.0, 1.0);
                        final ringSize = size + 6 + clamped * 10;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 90),
                          width: ringSize,
                          height: ringSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.error.withValues(
                                alpha: 0.20 + clamped * 0.40,
                              ),
                              width: 1.5,
                            ),
                          ),
                        );
                      },
                    ),

                  // Subtle progress ring when connecting.
                  if (widget.isConnecting)
                    SizedBox(
                      width: size + 8,
                      height: size + 8,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accent,
                      ),
                    ),

                  // Primary tactile disc.
                  Material(
                    color: discColor,
                    shape: CircleBorder(
                      side: BorderSide(
                        color: _focused
                            ? colors.accent
                            : (widget.isConnecting
                                  ? colors.borderStrong
                                  : Colors.transparent),
                        width: _focused ? 2.0 : 1.0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const CircleBorder(),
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
                            child: Icon(
                              widget.isActive
                                  ? Icons.stop_rounded
                                  : widget.isConnecting
                                  ? Icons.close_rounded
                                  : Icons.mic_rounded,
                              key: ValueKey(
                                widget.isActive
                                    ? 'stop'
                                    : widget.isConnecting
                                    ? 'cancel'
                                    : 'mic',
                              ),
                              size: widget.isActive
                                  ? size * 0.40
                                  : widget.isConnecting
                                  ? size * 0.36
                                  : size * 0.42,
                              color: iconColor,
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
