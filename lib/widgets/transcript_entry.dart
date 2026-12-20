import 'dart:math' as math;

import 'package:gemini_live/gemini_live.dart';
import 'package:material_ui/material_ui.dart';

import '../app/motion.dart';
import '../app/theme.dart';
import 'brand_mark.dart';

/// Message du transcript, façon correspondance céleste.
///
/// - Vous : bulle holographique (prisme cyan → rose) alignée à droite, encre
///   sombre sur la lumière.
/// - Gemini : médaillon de marque, étiquette accent et bulle en verre à
///   bordure prismatique.
class TranscriptEntry extends StatelessWidget {
  const TranscriptEntry({super.key, required this.item});

  final LiveTranscriptItem item;

  @override
  Widget build(BuildContext context) {
    final isUser = item.role == 'user';
    return SlideFadeIn(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: isUser ? _UserMessage(item: item) : _ModelMessage(item: item),
      ),
    );
  }
}

class _UserMessage extends StatelessWidget {
  const _UserMessage({required this.item});

  final LiveTranscriptItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final maxWidth = math.min(MediaQuery.sizeOf(context).width * 0.80, 350.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 6, bottom: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'VOUS',
                style: AppText.eyebrow.copyWith(
                  fontSize: 9.5,
                  letterSpacing: 1.5,
                  color: colors.inkSoft,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                _formatTime(item.timestamp),
                style: AppText.caption.copyWith(
                  fontSize: 10.5,
                  color: colors.inkMuted,
                ),
              ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(22),
                topRight: Radius.circular(22),
                bottomLeft: Radius.circular(22),
                bottomRight: Radius.circular(7),
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.spectrumMid.withValues(
                    alpha: colors.isDark ? 0.34 : 0.25,
                  ),
                  blurRadius: 26,
                  spreadRadius: -6,
                  offset: const Offset(0, 11),
                ),
              ],
            ),
            padding: const EdgeInsets.all(1.2),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: colors.auroraGradient,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(21),
                  topRight: Radius.circular(21),
                  bottomLeft: Radius.circular(21),
                  bottomRight: Radius.circular(6),
                ),
              ),
              child: Stack(
                children: [
                  // Reflet vitreux supérieur.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 16,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white.withValues(alpha: 0.34),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SelectableText(
                    item.text,
                    style: AppText.body.copyWith(
                      color: colors.onAccent,
                      fontSize: 15.5,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ModelMessage extends StatelessWidget {
  const _ModelMessage({required this.item});

  final LiveTranscriptItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.surface.withValues(
                alpha: colors.isDark ? 0.7 : 0.85,
              ),
              border: Border.all(color: colors.border),
            ),
            alignment: Alignment.center,
            child: const BrandMark(size: 24),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 5, top: 3, bottom: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'GEMINI',
                      style: AppText.eyebrow.copyWith(
                        fontSize: 9.5,
                        letterSpacing: 1.5,
                        color: colors.accent,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      _formatTime(item.timestamp),
                      style: AppText.caption.copyWith(
                        fontSize: 10.5,
                        color: colors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              _PrismBubble(
                radius: const BorderRadius.only(
                  topLeft: Radius.circular(7),
                  topRight: Radius.circular(22),
                  bottomLeft: Radius.circular(22),
                  bottomRight: Radius.circular(22),
                ),
                child: SelectableText(
                  item.text,
                  style: AppText.body.copyWith(
                    color: colors.ink,
                    fontSize: 15.5,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 24),
      ],
    );
  }
}

class _PrismBubble extends StatelessWidget {
  const _PrismBubble({required this.radius, required this.child});

  final BorderRadius radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(1.1),
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: colors.isDark ? 0.46 : 0.96),
            colors.spectrumMid.withValues(alpha: colors.isDark ? 0.34 : 0.26),
            colors.accentBright.withValues(alpha: colors.isDark ? 0.30 : 0.24),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: colors.isDark ? 0.35 : 0.09),
            blurRadius: 26,
            spreadRadius: -8,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: colors.surfaceGlass,
          borderRadius: radius.subtract(
            const BorderRadius.all(Radius.circular(1.1)),
          ),
        ),
        child: child,
      ),
    );
  }
}

String _formatTime(DateTime timestamp) {
  final hour = timestamp.hour.toString().padLeft(2, '0');
  final minute = timestamp.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Entrée animée réutilisable : fondu + glissement + léger zoom.
class SlideFadeIn extends StatefulWidget {
  const SlideFadeIn({super.key, required this.child});

  final Widget child;

  @override
  State<SlideFadeIn> createState() => _SlideFadeInState();
}

class _SlideFadeInState extends State<SlideFadeIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.medium + AppMotion.micro,
  );

  late final Animation<double> _curved = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.enter,
  );

  late final Animation<Offset> _slide = Tween(
    begin: const Offset(0, 0.09),
    end: Offset.zero,
  ).animate(_curved);

  late final Animation<double> _scale = Tween(
    begin: 0.97,
    end: 1.0,
  ).animate(_curved);

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curved,
    child: SlideTransition(
      position: _slide,
      child: ScaleTransition(scale: _scale, child: widget.child),
    ),
  );
}
