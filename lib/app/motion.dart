import 'package:material_ui/material_ui.dart';

/// Mouvement « Éclat » : fluide, céleste, jamais bondissant.
///
/// Toutes les animations respectent `MediaQuery.disableAnimationsOf` : les
/// entrées arrivent directement à leur état final et les orbes se figent.
abstract final class AppMotion {
  /// Courbe d'entrée douce et assurée (proche d'un ease-out quint).
  static const Curve enter = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Courbe de sortie / déplacement court.
  static const Curve exit = Cubic(0.4, 0.0, 0.2, 1.0);

  /// Courbe des interactions (pressions, sélections).
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// Courbe céleste, légèrement plus ample, pour les grands titres.
  static const Curve celestial = Cubic(0.16, 0.84, 0.24, 1.0);

  static const Duration micro = Duration(milliseconds: 180);
  static const Duration fast = Duration(milliseconds: 280);
  static const Duration medium = Duration(milliseconds: 420);
  static const Duration slow = Duration(milliseconds: 640);
  static const Duration page = Duration(milliseconds: 460);
  static const Duration staggerStep = Duration(milliseconds: 65);
  static const Duration reveal = Duration(milliseconds: 640);

  /// Transition de page : fondu + glissement vertical + très léger zoom.
  static PageTransitionsTheme pageTransitions() => PageTransitionsTheme(
    builders: {
      for (final platform in TargetPlatform.values)
        platform: const _EclatPageTransition(),
    },
  );

  /// Entrée échelonnée : chaque enfant démarre avec `index * step` de retard.
  ///
  /// Un seul [AnimationController] porte le délai et le mouvement via un
  /// [Interval] : aucun [Timer] en attente, donc aucun test qui fuit.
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
  late final Animation<double> _curved;
  late final Animation<Offset> _slide;
  late final Animation<double> _scale;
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
      begin: const Offset(0, 0.085),
      end: Offset.zero,
    ).animate(_curved);
    _scale = Tween(begin: 0.975, end: 1.0).animate(_curved);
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

class _EclatPageTransition extends PageTransitionsBuilder {
  const _EclatPageTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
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
          begin: const Offset(0.06, 0.025),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween(begin: 0.975, end: 1.0).animate(curved),
          child: FadeTransition(
            opacity: ReverseAnimation(secondary)
                .drive(Tween(begin: 0.82, end: 1.0)),
            child: child,
          ),
        ),
      ),
    );
  }
}
