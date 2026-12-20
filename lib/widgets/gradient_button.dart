import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Bouton principal « Éclat » : prisme holographique cyan → périanthère → rose,
/// reflet spéculaire animé, lueur douce et micro-rétraction à l'appui.
class GradientButton extends StatefulWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.loading = false,
    this.height = 54,
    this.expand = true,
    this.danger = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool loading;
  final double height;
  final bool expand;
  final bool danger;

  @override
  State<GradientButton> createState() => _GradientButtonState();
}

class _GradientButtonState extends State<GradientButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  bool _pressed = false;
  bool _hovered = false;
  bool _reduced = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _syncSheen();
  }

  @override
  void didUpdateWidget(covariant GradientButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSheen();
  }

  void _syncSheen() {
    if (_reduced || !_enabled) {
      _sheen
        ..stop()
        ..value = 0.35;
    } else if (!_sheen.isAnimating) {
      _sheen.repeat();
    }
  }

  @override
  void dispose() {
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = _enabled;
    final gradient = widget.danger
        ? LinearGradient(
            colors: [
              colors.error,
              Color.lerp(colors.error, colors.accentAlt, 0.35)!,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : colors.auroraGradient;
    final foreground = widget.danger
        ? (colors.isDark ? colors.onAccent : Colors.white)
        : colors.onAccent;
    final glow = widget.danger ? colors.error : colors.spectrumMid;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: AnimatedScale(
        scale: !enabled ? 1.0 : (_pressed ? 0.975 : (_hovered ? 1.015 : 1.0)),
        duration: AppMotion.micro,
        curve: AppMotion.emphasized,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: AnimatedOpacity(
            duration: AppMotion.micro,
            opacity: enabled ? 1.0 : 0.5,
            child: Container(
              height: widget.height,
              width: widget.expand ? double.infinity : null,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(19),
                border: Border.all(
                  color: Colors.white.withValues(
                    alpha: colors.isDark ? 0.36 : 0.55,
                  ),
                  width: 1.1,
                ),
                boxShadow: [
                  if (enabled)
                    BoxShadow(
                      color: glow.withValues(
                        alpha:
                            (colors.isDark ? 0.44 : 0.34) +
                            (_hovered ? 0.12 : 0),
                      ),
                      blurRadius: _hovered ? 32 : 24,
                      spreadRadius: -6,
                      offset: const Offset(0, 12),
                    ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: enabled ? widget.onPressed : null,
                    onHighlightChanged: (value) {
                      if (_pressed != value) setState(() => _pressed = value);
                    },
                    splashColor: foreground.withValues(alpha: 0.14),
                    highlightColor: foreground.withValues(alpha: 0.06),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(gradient: gradient),
                        ),
                        // Reflet supérieur vitreux.
                        Positioned(
                          left: 10,
                          right: 10,
                          top: 1,
                          height: widget.height * 0.44,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(alpha: 0.36),
                                  Colors.white.withValues(alpha: 0.0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Balayage de lumière périodique.
                        AnimatedBuilder(
                          animation: _sheen,
                          builder: (context, _) {
                            final phase = _sheen.value;
                            final dx = -2.4 + phase * 4.8;
                            return IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment(dx - 0.55, -0.4),
                                    end: Alignment(dx + 0.55, 0.4),
                                    colors: [
                                      Colors.white.withValues(alpha: 0),
                                      Colors.white.withValues(alpha: 0.42),
                                      Colors.white.withValues(alpha: 0),
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: Row(
                            mainAxisSize: widget.expand
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.loading)
                                _LoadingDots(
                                  color: foreground,
                                  controller: _sheen,
                                )
                              else if (widget.icon != null)
                                Icon(widget.icon, size: 20, color: foreground),
                              if (widget.loading || widget.icon != null)
                                const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  widget.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.button.copyWith(
                                    color: foreground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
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

class _LoadingDots extends StatelessWidget {
  const _LoadingDots({required this.color, required this.controller});

  final Color color;
  final Animation<double> controller;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 24,
      height: 14,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final t = controller.value * math.pi * 2 * 2.4;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 5,
                  height: 5 + 5 * (0.5 + 0.5 * math.sin(t - i * 0.9)),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
