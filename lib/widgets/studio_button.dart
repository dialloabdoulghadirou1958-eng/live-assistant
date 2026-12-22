import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Semantic role for [StudioButton].
enum StudioButtonVariant { primary, secondary, tonal, danger, ghost }

/// Core action button for "Diapason".
///
/// Covers normal, hover, keyboard focus, pressed, disabled, and loading states
/// with a guaranteed minimum height of 48 dp and zero decorative looping sheen.
class StudioButton extends StatefulWidget {
  const StudioButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.variant = StudioButtonVariant.primary,
    this.loading = false,
    this.height = 48,
    this.expand = true,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final StudioButtonVariant variant;
  final bool loading;
  final double height;
  final bool expand;

  @override
  State<StudioButton> createState() => _StudioButtonState();
}

class _StudioButtonState extends State<StudioButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onPressed != null && !widget.loading;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final enabled = _enabled;
    final effectiveHeight = widget.height < 48 ? 48.0 : widget.height;

    final (bg, fg, border) = switch (widget.variant) {
      StudioButtonVariant.primary => (
        colors.ink,
        colors.background,
        Colors.transparent,
      ),
      StudioButtonVariant.secondary => (
        colors.surface,
        colors.ink,
        colors.borderStrong,
      ),
      StudioButtonVariant.tonal => (
        colors.accentSoft,
        colors.accent,
        Colors.transparent,
      ),
      StudioButtonVariant.danger => (
        colors.error,
        colors.isDark ? const Color(0xFF2B0B08) : Colors.white,
        Colors.transparent,
      ),
      StudioButtonVariant.ghost => (
        Colors.transparent,
        colors.inkSoft,
        Colors.transparent,
      ),
    };

    final hoverBg = switch (widget.variant) {
      StudioButtonVariant.primary => Color.lerp(bg, colors.accent, 0.25)!,
      StudioButtonVariant.danger => Color.lerp(bg, Colors.black, 0.1)!,
      _ => Color.lerp(bg, colors.ink, 0.05)!,
    };

    final effectiveBg = !enabled
        ? (widget.variant == StudioButtonVariant.ghost
              ? Colors.transparent
              : colors.surfaceRaised)
        : (_hovered ? hoverBg : bg);

    final effectiveFg = !enabled ? colors.inkMuted : fg;
    final effectiveBorder = _focused
        ? colors.accent
        : (!enabled && widget.variant == StudioButtonVariant.secondary
              ? colors.border
              : border);

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.loading ? '${widget.label}, chargement' : widget.label,
      excludeSemantics: true,
      onTap: enabled ? widget.onPressed : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: AnimatedScale(
          scale: !enabled ? 1.0 : (_pressed ? 0.975 : 1.0),
          duration: reduced ? Duration.zero : AppMotion.micro,
          curve: AppMotion.emphasized,
          child: SizedBox(
            height: effectiveHeight,
            width: widget.expand ? double.infinity : null,
            child: Material(
              color: effectiveBg,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                side: BorderSide(
                  color: effectiveBorder,
                  width: _focused ? 1.5 : 1.0,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: enabled
                    ? () {
                        HapticFeedback.selectionClick();
                        widget.onPressed?.call();
                      }
                    : null,
                onFocusChange: (value) {
                  if (_focused != value) setState(() => _focused = value);
                },
                onHighlightChanged: (value) {
                  if (_pressed != value) setState(() => _pressed = value);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    mainAxisSize: widget.expand
                        ? MainAxisSize.max
                        : MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.loading)
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: effectiveFg,
                          ),
                        )
                      else if (widget.icon != null)
                        Icon(widget.icon, size: 18, color: effectiveFg),
                      if (widget.loading || widget.icon != null)
                        const SizedBox(width: AppSpace.sm),
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.button.copyWith(color: effectiveFg),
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
    );
  }
}
