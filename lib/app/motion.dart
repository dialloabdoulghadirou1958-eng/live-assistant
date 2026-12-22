import 'package:material_ui/material_ui.dart';

/// Restrained, settling motion grammar for "Diapason".
///
/// Short durations keep interactions feeling crisp and physical without
/// competing with real-time voice audio. All transitions respect
/// `MediaQuery.disableAnimationsOf`.
abstract final class AppMotion {
  /// Settling curve for entrances and state changes (no overshoot).
  static const Curve enter = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Crisp acceleration for exits.
  static const Curve exit = Cubic(0.3, 0.0, 1.0, 1.0);

  /// Tactile curve for presses, toggles, and selections.
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  static const Duration micro = Duration(milliseconds: 140);
  static const Duration fast = Duration(milliseconds: 220);
  static const Duration medium = Duration(milliseconds: 320);
  static const Duration page = Duration(milliseconds: 360);
  static const Duration staggerStep = Duration(milliseconds: 45);
  static const Duration reveal = Duration(milliseconds: 360);

  /// Quiet, modern page transition: short cross-fade with gentle horizontal
  /// settle and zero heavy zoom.
  static PageTransitionsTheme pageTransitions() => PageTransitionsTheme(
    builders: {
      for (final platform in TargetPlatform.values)
        platform: const _DiapasonPageTransition(),
    },
  );

  /// Single-controller staggered entrance (no pending timers in tests).
  static Widget staggered({
    required int index,
    required Widget child,
    Duration step = staggerStep,
  }) => _StaggerEntrance(index: index, step: step, child: child);
}

class _StaggerEntrance extends StatefulWidget {
  const _StaggerEntrance({
    required this.index,
    required this.step,
    required this.child,
  });

  final int index;
  final Duration step;
  final Widget child;

  @override
  State<_StaggerEntrance> createState() => _StaggerEntranceState();
}

class _StaggerEntranceState extends State<_StaggerEntrance>
    with SingleTickerProviderStateMixin {
  late final Duration _delay = widget.step * widget.index;
  late final Duration _total = _delay + AppMotion.reveal;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _total,
  );
  late final CurvedAnimation _curved;
  late final Animation<Offset> _slide;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final begin = _delay.inMicroseconds / _total.inMicroseconds;
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Interval(begin, 1.0, curve: AppMotion.enter),
    );
    _slide = Tween(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(_curved);
  }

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

class _DiapasonPageTransition extends PageTransitionsBuilder {
  const _DiapasonPageTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: AppMotion.enter,
      reverseCurve: AppMotion.exit.flipped,
    );
    final secondary = CurvedAnimation(
      parent: secondaryAnimation,
      curve: AppMotion.exit,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.035, 0),
          end: Offset.zero,
        ).animate(curved),
        child: FadeTransition(
          opacity: ReverseAnimation(secondary)
              .drive(Tween(begin: 0.9, end: 1.0)),
          child: child,
        ),
      ),
    );
  }
}
