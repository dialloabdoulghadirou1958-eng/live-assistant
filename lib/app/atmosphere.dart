import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

/// Fond statique « Éclat ».
///
/// Le fond ne doit pas consommer de frames pendant une conversation audio.
/// Les anciens rubans, halos floutés, orbites et points de grain étaient
/// redessinés en continu. Un fond statique préserve le budget GPU pour l'audio.
class AuroraBackdrop extends StatelessWidget {
  const AuroraBackdrop({super.key, required this.child, this.intensity = 1.0});

  final Widget child;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final gain = intensity.clamp(0.0, 1.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.background,
            Color.lerp(colors.background, colors.backgroundAlt, 0.58)!,
            colors.background,
          ],
          stops: const [0.0, 0.52, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            top: -150,
            right: -130,
            width: 360,
            height: 360,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      colors.spectrumMid.withValues(alpha: 0.085 * gain),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -160,
            left: -145,
            width: 370,
            height: 370,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      colors.accentAlt.withValues(alpha: 0.07 * gain),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Panneau « verre Éclat » : bordure en dégradé prisme, surface translucide,
/// ombre teintée et option de flou d'arrière-plan.
class AuroraPanel extends StatelessWidget {
  const AuroraPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 28,
    this.blurred = false,
    this.shadow = true,
    this.tint,
    this.glowColor,
    this.borderGradient,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool blurred;
  final bool shadow;
  final Color? tint;
  final Color? glowColor;
  final Gradient? borderGradient;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final borderRadius = BorderRadius.circular(radius);
    final innerRadius = BorderRadius.circular(math.max(0, radius - 1.1));
    final fill =
        tint ??
        (blurred
            ? colors.surfaceGlass
            : colors.surface.withValues(alpha: colors.isDark ? 0.84 : 0.88));
    final glow = glowColor ?? colors.spectrumMid;
    final border =
        borderGradient ??
        LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (colors.isDark ? Colors.white : Colors.white).withValues(
              alpha: colors.isDark ? 0.42 : 0.95,
            ),
            colors.spectrumMid.withValues(alpha: colors.isDark ? 0.32 : 0.22),
            colors.accentAlt.withValues(alpha: colors.isDark ? 0.26 : 0.20),
          ],
          stops: const [0.0, 0.55, 1.0],
        );

    Widget content = DecoratedBox(
      decoration: BoxDecoration(color: fill, borderRadius: innerRadius),
      child: Padding(padding: padding, child: child),
    );
    if (blurred) {
      content = ClipRRect(
        borderRadius: innerRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: content,
        ),
      );
    } else {
      content = ClipRRect(borderRadius: innerRadius, child: content);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          if (shadow)
            BoxShadow(
              color: colors.shadow.withValues(
                alpha: colors.isDark ? 0.42 : 0.11,
              ),
              blurRadius: 36,
              spreadRadius: -12,
              offset: const Offset(0, 18),
            ),
          if (glowColor != null)
            BoxShadow(
              color: glow.withValues(alpha: colors.isDark ? 0.24 : 0.16),
              blurRadius: 40,
              spreadRadius: -10,
              offset: const Offset(0, 10),
            ),
        ],
        gradient: border,
      ),
      child: Padding(padding: const EdgeInsets.all(1.1), child: content),
    );
  }
}

/// Filet horizontal de 1 px, en dégradé ou couleur unie.
class SoftDivider extends StatelessWidget {
  const SoftDivider({
    super.key,
    this.indent = 0,
    this.endIndent = 0,
    this.color,
  });

  final double indent;
  final double endIndent;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent, right: endIndent),
      child: SizedBox(
        height: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                (color ?? colors.border).withValues(alpha: 0),
                color ?? colors.border,
                (color ?? colors.border).withValues(alpha: 0),
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Texte rempli d'un dégradé (titres signature, chiffres, accents).
class GradientText extends StatelessWidget {
  const GradientText(
    this.text, {
    super.key,
    required this.style,
    this.gradient,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle style;
  final Gradient? gradient;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final shader = (gradient ?? colors.spectrumTextGradient);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => shader.createShader(bounds),
      child: Text(
        text,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: style.copyWith(color: Colors.white),
      ),
    );
  }
}

/// Bouton d'icône circulaire en verre Éclat, cible tactile de 44 px minimum.
class RoundIconButton extends StatefulWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 44,
    this.iconSize = 20,
    this.foreground,
    this.background,
    this.borderColor,
    this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final double iconSize;
  final Color? foreground;
  final Color? background;
  final Color? borderColor;
  final String? semanticLabel;

  @override
  State<RoundIconButton> createState() => _RoundIconButtonState();
}

class _RoundIconButtonState extends State<RoundIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onPressed != null;
    final size = widget.size;
    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: !enabled ? 1.0 : (_pressed ? 0.9 : (_hovered ? 1.06 : 1.0)),
        duration: AppMotion.micro,
        curve: AppMotion.emphasized,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                (widget.borderColor ?? colors.borderStrong).withValues(
                  alpha: _hovered && enabled ? 1.0 : 0.9,
                ),
                colors.spectrumMid.withValues(
                  alpha: _hovered && enabled ? 0.7 : 0.32,
                ),
                (widget.borderColor ?? colors.accentAlt).withValues(
                  alpha: _hovered && enabled ? 0.7 : 0.28,
                ),
              ],
            ),
            boxShadow: [
              if (_hovered && enabled)
                BoxShadow(
                  color: colors.spectrumMid.withValues(alpha: 0.28),
                  blurRadius: 22,
                  spreadRadius: -4,
                  offset: const Offset(0, 8),
                ),
            ],
          ),
          padding: const EdgeInsets.all(1.2),
          child: ClipOval(
            child: Material(
              color: widget.background ?? colors.surfaceGlass,
              child: InkWell(
                onTap: widget.onPressed,
                onHighlightChanged: (value) {
                  if (_pressed != value) setState(() => _pressed = value);
                },
                customBorder: const CircleBorder(),
                child: SizedBox(
                  width: size - 2.4,
                  height: size - 2.4,
                  child: Icon(
                    widget.icon,
                    size: widget.iconSize,
                    color: enabled
                        ? (widget.foreground ?? colors.ink)
                        : colors.inkMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Widget wrapped = widget.tooltip == null
        ? button
        : Tooltip(message: widget.tooltip!, child: button);
    if (widget.semanticLabel != null) {
      wrapped = Semantics(
        label: widget.semanticLabel,
        button: true,
        child: wrapped,
      );
    }
    return wrapped;
  }
}
