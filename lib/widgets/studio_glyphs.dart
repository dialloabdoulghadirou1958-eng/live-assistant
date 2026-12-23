import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';

/// Bespoke compose / new-chat vector glyph (rounded square + diagonal stylus
/// with subtle luminous tip accent) matching the Diapason glass orb language.
class NewChatGlyph extends StatelessWidget {
  const NewChatGlyph({
    super.key,
    this.size = 19,
    required this.color,
    required this.accentColor,
  });

  final double size;
  final Color color;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _NewChatGlyphPainter(color: color, accentColor: accentColor),
    );
  }
}

class _NewChatGlyphPainter extends CustomPainter {
  const _NewChatGlyphPainter({required this.color, required this.accentColor});

  final Color color;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sw = math.max(1.45, w * 0.088);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    // Open rounded frame (top-right corner opened for the stylus).
    final left = w * 0.14;
    final top = h * 0.22;
    final right = w * 0.78;
    final bottom = h * 0.86;
    final r = w * 0.18;

    final frame = Path()
      ..moveTo(w * 0.48, top)
      ..lineTo(left + r, top)
      ..quadraticBezierTo(left, top, left, top + r)
      ..lineTo(left, bottom - r)
      ..quadraticBezierTo(left, bottom, left + r, bottom)
      ..lineTo(right - r, bottom)
      ..quadraticBezierTo(right, bottom, right, bottom - r)
      ..lineTo(right, h * 0.52);
    canvas.drawPath(frame, stroke);

    // Diagonal stylus entering from top-right with crisp cyan/verdigris glint.
    final penTip = Offset(w * 0.44, h * 0.56);
    final penTail = Offset(w * 0.87, h * 0.13);

    canvas.drawLine(penTip, penTail, stroke);

    final glint = Paint()
      ..style = PaintingStyle.fill
      ..color = accentColor;
    canvas.drawCircle(penTail, sw * 0.62, glint);
  }

  @override
  bool shouldRepaint(_NewChatGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accentColor != accentColor;
}

/// Bespoke history vector glyph (sleek open counter-clockwise arc with clean
/// chevron and minimal clock hands) matching the Diapason aesthetic.
class HistoryGlyph extends StatelessWidget {
  const HistoryGlyph({super.key, this.size = 19, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _HistoryGlyphPainter(color: color),
    );
  }
}

class _HistoryGlyphPainter extends CustomPainter {
  const _HistoryGlyphPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final center = Offset(w * 0.52, h * 0.50);
    final radius = w * 0.36;
    final sw = math.max(1.45, w * 0.088);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    // 290-degree clean sweep arc starting near 10 o'clock and wrapping clockwise.
    const startAngle = -math.pi * 0.84;
    const sweepAngle = math.pi * 1.62;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      stroke,
    );

    // Sleek open arrowhead at the counter-clockwise tip.
    final tip = Offset(
      center.dx + radius * math.cos(startAngle),
      center.dy + radius * math.sin(startAngle),
    );
    final arrow = Path()
      ..moveTo(tip.dx - w * 0.04, tip.dy - h * 0.14)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(tip.dx + w * 0.14, tip.dy + h * 0.02);
    canvas.drawPath(arrow, stroke);

    // Minimalist clock hands inside the arc.
    final hands = Path()
      ..moveTo(center.dx, center.dy - radius * 0.44)
      ..lineTo(center.dx, center.dy)
      ..lineTo(center.dx + radius * 0.36, center.dy + radius * 0.22);
    canvas.drawPath(hands, stroke);
  }

  @override
  bool shouldRepaint(_HistoryGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Tactile frosted-glass capsule grouping "Nouveau chat" and "Historique"
/// seamlessly in the HomeScreen header, paired with a matching glass settings
/// trigger so no bare stock toolbar icons break the Diapason aesthetic.
class TopBarGlassCluster extends StatelessWidget {
  const TopBarGlassCluster({
    super.key,
    required this.hasActiveSession,
    required this.hasHistory,
    required this.onNewChat,
    required this.onHistory,
    required this.onSettings,
  });

  final bool hasActiveSession;
  final bool hasHistory;
  final VoidCallback onNewChat;
  final VoidCallback onHistory;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = colors.isDark;
    final glassFill = isDark
        ? const Color(0xFF13161E).withValues(alpha: 0.86)
        : colors.surface.withValues(alpha: 0.92);
    final borderGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: isDark
          ? [
              Colors.white.withValues(alpha: 0.16),
              colors.border.withValues(alpha: 0.65),
              Colors.white.withValues(alpha: 0.06),
            ]
          : [
              colors.borderStrong.withValues(alpha: 0.60),
              colors.border.withValues(alpha: 0.85),
            ],
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Paired glass capsule: Nouveau chat | Historique
        Container(
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.full),
            gradient: borderGradient,
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: colors.shadow.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          padding: const EdgeInsets.all(1),
          child: Container(
            decoration: BoxDecoration(
              color: glassFill,
              borderRadius: BorderRadius.circular(AppRadius.full),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _GlassSegmentTap(
                  tooltip: 'Nouveau chat',
                  semanticLabel: 'Nouveau chat',
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(AppRadius.full),
                  ),
                  onTap: onNewChat,
                  child: NewChatGlyph(
                    size: 18,
                    color: colors.ink,
                    accentColor: isDark
                        ? const Color(0xFF2FF0FF)
                        : colors.accent,
                  ),
                ),
                Container(
                  width: 1,
                  height: 18,
                  color: colors.border.withValues(alpha: isDark ? 0.75 : 0.9),
                ),
                _GlassSegmentTap(
                  tooltip: 'Historique',
                  semanticLabel: 'Ouvrir l’historique des conversations',
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(AppRadius.full),
                  ),
                  onTap: onHistory,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      HistoryGlyph(size: 18, color: colors.ink),
                      if (hasActiveSession || hasHistory)
                        Positioned(
                          top: -2,
                          right: -3,
                          child: IgnorePointer(
                            child: Container(
                              width: 6.5,
                              height: 6.5,
                              decoration: BoxDecoration(
                                color: hasActiveSession
                                    ? (isDark
                                          ? const Color(0xFF2FF0FF)
                                          : colors.accent)
                                    : colors.inkMuted.withValues(alpha: 0.75),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF13161E)
                                      : colors.surface,
                                  width: 1.2,
                                ),
                              ),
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
        const SizedBox(width: AppSpace.sm),
        // Matching circular glass settings button
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: borderGradient,
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: colors.shadow.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          padding: const EdgeInsets.all(1),
          child: Container(
            decoration: BoxDecoration(color: glassFill, shape: BoxShape.circle),
            child: _GlassSegmentTap(
              tooltip: 'Paramètres',
              semanticLabel: 'Ouvrir les paramètres',
              borderRadius: BorderRadius.circular(AppRadius.full),
              width: 40,
              onTap: onSettings,
              child: Icon(Icons.tune_rounded, size: 18, color: colors.ink),
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassSegmentTap extends StatefulWidget {
  const _GlassSegmentTap({
    required this.tooltip,
    required this.semanticLabel,
    required this.borderRadius,
    required this.onTap,
    required this.child,
    this.width = 44,
  });

  final String tooltip;
  final String semanticLabel;
  final BorderRadius borderRadius;
  final VoidCallback onTap;
  final Widget child;
  final double width;

  @override
  State<_GlassSegmentTap> createState() => _GlassSegmentTapState();
}

class _GlassSegmentTapState extends State<_GlassSegmentTap> {
  bool _pressed = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      button: true,
      enabled: true,
      label: widget.semanticLabel,
      excludeSemantics: true,
      onTap: () {
        HapticFeedback.lightImpact();
        widget.onTap();
      },
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: AnimatedScale(
            scale: _pressed ? 0.90 : 1.0,
            duration: reduced ? Duration.zero : AppMotion.micro,
            curve: AppMotion.emphasized,
            child: Material(
              color: _hovered
                  ? colors.ink.withValues(alpha: 0.06)
                  : Colors.transparent,
              borderRadius: widget.borderRadius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: widget.borderRadius,
                splashColor: colors.accent.withValues(alpha: 0.14),
                highlightColor: colors.ink.withValues(alpha: 0.05),
                onHighlightChanged: (v) {
                  if (_pressed != v) setState(() => _pressed = v);
                },
                onTap: () {
                  HapticFeedback.lightImpact();
                  widget.onTap();
                },
                child: SizedBox(
                  width: widget.width,
                  height: 44,
                  child: Center(child: widget.child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
