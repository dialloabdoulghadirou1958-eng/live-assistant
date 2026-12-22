import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, HapticFeedback;
import 'package:gemini_live/gemini_live.dart';
import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';

/// Editorial conversation transcript row inspired by Claude and Linear.
///
/// Clean unboxed typography separated by whitespace and a subtle hairline rule,
/// with tabular timestamps and one-tap copy affordance.
class TranscriptEntry extends StatelessWidget {
  const TranscriptEntry({super.key, required this.item});

  final LiveTranscriptItem item;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isUser = item.role == 'user';
    final roleLabel = isUser ? 'VOUS' : 'GEMINI';
    final roleColor = isUser ? colors.inkSoft : colors.accent;

    return SlideFadeIn(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  roleLabel,
                  style: AppText.eyebrow.copyWith(
                    color: roleColor,
                    fontSize: 10.5,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Text(
                  '·',
                  style: AppText.caption.copyWith(color: colors.inkMuted),
                ),
                const SizedBox(width: AppSpace.sm),
                Text(
                  _formatTime(item.timestamp),
                  style: AppText.mono.copyWith(
                    color: colors.inkMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const Spacer(),
                StudioIconButton(
                  icon: Icons.copy_rounded,
                  tooltip: 'Copier le message',
                  semanticLabel: 'Copier le message de $roleLabel',
                  iconSize: 16,
                  size: 48,
                  foreground: colors.inkMuted,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: item.text));
                    HapticFeedback.selectionClick();
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text('Message copié.'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 2),
            SelectableText(
              item.text,
              style: AppText.body.copyWith(
                color: colors.ink,
                fontSize: 15,
                height: 1.55,
                fontWeight: isUser ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
            const SizedBox(height: AppSpace.md),
            const HairlineDivider(),
          ],
        ),
      ),
    );
  }
}

String _formatTime(DateTime timestamp) {
  final hour = timestamp.hour.toString().padLeft(2, '0');
  final minute = timestamp.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Reusable short fade + settle entrance respecting reduced-motion settings.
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
    duration: AppMotion.fast,
  );

  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.enter,
  );

  late final Animation<Offset> _slide = Tween(
    begin: const Offset(0, 0.04),
    end: Offset.zero,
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
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curved,
    child: SlideTransition(position: _slide, child: widget.child),
  );
}
