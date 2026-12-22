import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'theme.dart';

/// Zero-overhead architectural canvas for "Diapason".
///
/// Replaces the previous 60 fps blurred aurora ribbons with a calm, matte
/// studio surface: zero [Ticker], zero `MaskFilter.blur`, zero GPU waste
/// while real-time audio streams.
class StudioBackdrop extends StatelessWidget {
  const StudioBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 1.15,
          colors: [
            colors.isDark
                ? const Color(0xFF141618)
                : const Color(0xFFFBFAF8),
            colors.background,
          ],
          stops: const [0.0, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Crisp, single-elevation architectural panel.
///
/// Uses a solid surface and a single 1 px hairline border — no gradient
/// borders, no `BackdropFilter`, and no heavy drop shadows.
class StudioSurface extends StatelessWidget {
  const StudioSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.radius = AppRadius.lg,
    this.color,
    this.borderColor,
    this.elevated = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final Color? borderColor;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? colors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? colors.border),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: colors.shadow.withValues(
                    alpha: colors.isDark ? 0.28 : 0.05,
                  ),
                  blurRadius: 20,
                  spreadRadius: -8,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Clean 1 px hairline divider.
class HairlineDivider extends StatelessWidget {
  const HairlineDivider({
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
        width: double.infinity,
        child: ColoredBox(color: color ?? colors.border),
      ),
    );
  }
}

/// Accessible circular icon button with a guaranteed minimum 48×48 dp touch
/// target, clear keyboard focus ring, hover state, and tactile press scale.
class StudioIconButton extends StatefulWidget {
  const StudioIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.size = 48,
    this.iconSize = 20,
    this.foreground,
    this.background,
    this.borderColor,
    this.bordered = false,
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
  final bool bordered;
  final String? semanticLabel;

  @override
  State<StudioIconButton> createState() => _StudioIconButtonState();
}

class _StudioIconButtonState extends State<StudioIconButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final enabled = widget.onPressed != null;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final effectiveSize = widget.size < 48 ? 48.0 : widget.size;

    final baseFill = widget.background ?? Colors.transparent;
    final hoverFill = widget.background != null
        ? Color.lerp(widget.background, colors.ink, 0.05)!
        : colors.ink.withValues(alpha: 0.05);

    final borderCol = _focused
        ? colors.accent
        : (widget.bordered
              ? (widget.borderColor ?? colors.border)
              : Colors.transparent);

    final button = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: AnimatedScale(
        scale: !enabled ? 1.0 : (_pressed ? 0.92 : 1.0),
        duration: reduced ? Duration.zero : AppMotion.micro,
        curve: AppMotion.emphasized,
        child: Material(
          color: (_hovered && enabled) ? hoverFill : baseFill,
          shape: CircleBorder(
            side: BorderSide(
              color: borderCol,
              width: _focused ? 1.5 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: widget.onPressed,
            onFocusChange: (value) {
              if (_focused != value) setState(() => _focused = value);
            },
            onHighlightChanged: (value) {
              if (_pressed != value) setState(() => _pressed = value);
            },
            child: SizedBox(
              width: effectiveSize,
              height: effectiveSize,
              child: Center(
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
    );

    final wrapped = widget.tooltip == null
        ? button
        : Tooltip(
            message: widget.tooltip!,
            excludeFromSemantics: widget.semanticLabel != null,
            child: button,
          );

    if (widget.semanticLabel != null) {
      return Semantics(
        label: widget.semanticLabel,
        button: true,
        enabled: enabled,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: wrapped,
      );
    }
    return wrapped;
  }
}

/// Natural title-case section header with optional muted subtitle.
class StudioSectionHeader extends StatelessWidget {
  const StudioSectionHeader({
    super.key,
    required this.title,
    this.description,
    this.trailing,
  });

  final String title;
  final String? description;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppText.sectionTitle.copyWith(color: colors.inkSoft),
                ),
                if (description != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    description!,
                    style: AppText.caption.copyWith(color: colors.inkMuted),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
