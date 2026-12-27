import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_session_manager.dart';
import '../services/user_settings.dart';
import '../services/webrtc/gemini_connection_state.dart' show LiveTransportMode;
import '../widgets/brand_mark.dart';
import '../widgets/history_sheet.dart';
import '../widgets/mic_key.dart';
import '../widgets/status_line.dart';
import '../widgets/studio_glyphs.dart';
import '../widgets/voice_orb.dart';
import 'settings_screen.dart';

/// Single-canvas voice experience for Live Assistant.
///
/// The crystal sphere, animated invitation text, and centered luminous mic
/// share one uninterrupted studio canvas with no navigation bars, harsh
/// horizontal slabs, or redundant technical metadata.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.manager, required this.settings});

  final LiveSessionManager manager;
  final UserSettings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _textController = TextEditingController();
  final _elapsed = ValueNotifier<Duration>(Duration.zero);
  Timer? _sessionTimer;
  DateTime? _sessionStartedAt;

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 860),
  );
  late final Animation<double> _orbOpacity = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.0, 0.70, curve: _velvet),
  );
  late final Animation<double> _orbScale = Tween<double>(begin: 0.94, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _entrance,
          curve: const Interval(0.0, 0.80, curve: _velvet),
        ),
      );
  late final Animation<double> _dockOpacity = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.28, 1.0, curve: _velvet),
  );
  late final Animation<Offset> _dockSlide =
      Tween<Offset>(begin: const Offset(0, 0.16), end: Offset.zero).animate(
        CurvedAnimation(
          parent: _entrance,
          curve: const Interval(0.28, 1.0, curve: _velvet),
        ),
      );

  bool _entranceStarted = false;

  static const Curve _velvet = Cubic(0.16, 1.0, 0.3, 1.0);

  LiveSessionManager get manager => widget.manager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    manager.addListener(_syncTimer);
    _syncTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entranceStarted) return;
    _entranceStarted = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1.0;
    } else {
      _entrance.forward();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(manager.suspendForBackground());
    }
  }

  void _syncTimer() {
    if (manager.isConnected) {
      if (_sessionTimer == null) {
        _sessionStartedAt = DateTime.now();
        _elapsed.value = Duration.zero;
        _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted || _sessionStartedAt == null) return;
          _elapsed.value = DateTime.now().difference(_sessionStartedAt!);
        });
      }
    } else if (_sessionTimer != null) {
      _sessionTimer?.cancel();
      _sessionTimer = null;
      _sessionStartedAt = null;
      _elapsed.value = Duration.zero;
    }
  }

  Future<void> _toggleSession() async {
    if (manager.isConnected || manager.isConnecting) {
      await manager.stop();
    } else {
      await manager.start();
    }
  }

  void _openHistorySheet() {
    unawaited(HistorySheet.show(context, manager, onNewChat: _startNewChat));
  }

  Future<void> _startNewChat() async {
    FocusScope.of(context).unfocus();
    final archived = await manager.startNewChat();
    _textController.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            archived
                ? 'Conversation enregistrée · Nouveau chat prêt.'
                : 'Nouveau chat prêt.',
          ),
        ),
      );
  }

  void _openSettings() {
    FocusScope.of(context).unfocus();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              SettingsScreen(settings: widget.settings, manager: manager),
        ),
      ),
    );
  }

  void _sendText() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    if (manager.sendText(text)) {
      _textController.clear();
    }
  }

  @override
  void dispose() {
    _sessionTimer?.cancel();
    manager.removeListener(_syncTimer);
    WidgetsBinding.instance.removeObserver(this);
    _entrance.dispose();
    _elapsed.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: true,
      body: StudioBackdrop(
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: Listenable.merge([manager, widget.settings]),
            builder: (context, _) {
              final state = manager.uiState;
              final connected = manager.isConnected;
              final connecting = manager.isConnecting;
              final error = manager.errorMessage;
              final hasTranscript = manager.transcripts.isNotEmpty;
              final reduced = MediaQuery.disableAnimationsOf(context);

              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusScope.of(context).unfocus(),
                child: Column(
                  children: [
                    _VoiceTopBar(
                      hasActiveSession: connected || hasTranscript,
                      hasHistory: manager.history.records.isNotEmpty,
                      onNewChat: () => unawaited(_startNewChat()),
                      onHistory: _openHistorySheet,
                      onSettings: _openSettings,
                    ),
                    Expanded(
                      child: FadeTransition(
                        opacity: _orbOpacity,
                        child: ScaleTransition(
                          scale: _orbScale,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 760),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final w = constraints.maxWidth;
                                  final h = constraints.maxHeight;
                                  final idleOrb = math
                                      .min(math.min(w * 0.64, h * 0.54), 288.0)
                                      .clamp(124.0, 288.0);
                                  final liveOrb = math
                                      .min(math.min(w * 0.72, h * 0.56), 312.0)
                                      .clamp(96.0, 312.0);

                                  final Widget stage = connected || connecting
                                      ? _LiveStage(
                                          key: const ValueKey('live-stage'),
                                          state: state,
                                          orbSize: liveOrb,
                                          elapsedListenable: connected
                                              ? _elapsed
                                              : null,
                                          micAmplitude:
                                              manager.audio.micAmplitude,
                                          outputAmplitude:
                                              manager.audio.outputAmplitude,
                                          interruptionPulse:
                                              manager.interruptionPulse,
                                          speakerphoneOn:
                                              manager.speakerphoneOn,
                                          showWebAndroidWebRtcHint:
                                              kIsWeb &&
                                              defaultTargetPlatform ==
                                                  TargetPlatform.android &&
                                              manager.transportMode ==
                                                  LiveTransportMode.webrtc &&
                                              manager.speakerphoneOn,
                                          onToggleSpeakerphone: () => unawaited(
                                            manager.setSpeakerphoneOn(
                                              !manager.speakerphoneOn,
                                            ),
                                          ),
                                        )
                                      : _IdleStage(
                                          key: const ValueKey('idle-stage'),
                                          state: state,
                                          orbSize: idleOrb,
                                          errorMessage: error,
                                          entrance: _entrance,
                                          micAmplitude:
                                              manager.audio.micAmplitude,
                                          outputAmplitude:
                                              manager.audio.outputAmplitude,
                                          interruptionPulse:
                                              manager.interruptionPulse,
                                          onOpenSettings: _openSettings,
                                          onDismissError: manager.clearError,
                                        );

                                  return AnimatedSwitcher(
                                    duration: reduced
                                        ? Duration.zero
                                        : AppMotion.medium,
                                    switchInCurve: _velvet,
                                    switchOutCurve: AppMotion.exit,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: ScaleTransition(
                                            scale: Tween<double>(
                                              begin: 0.96,
                                              end: 1.0,
                                            ).animate(animation),
                                            child: child,
                                          ),
                                        ),
                                    child: stage,
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: AnimatedSize(
                          duration: reduced ? Duration.zero : AppMotion.fast,
                          curve: _velvet,
                          alignment: Alignment.bottomCenter,
                          child: manager.isReconnecting
                              ? _FloatingStatusPill.reconnecting(
                                  attempt: manager.reconnectAttempt,
                                  maxAttempts: manager.maxReconnectAttempts,
                                  resumable: manager.isSessionResumable,
                                )
                              : (connected || connecting) && error != null
                              ? _FloatingStatusPill.error(
                                  message: _FriendlyError.from(error).subtitle,
                                  onDismiss: manager.clearError,
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                      ),
                    ),
                    FadeTransition(
                      opacity: _dockOpacity,
                      child: SlideTransition(
                        position: _dockSlide,
                        child: AnimatedSwitcher(
                          duration: reduced ? Duration.zero : AppMotion.medium,
                          switchInCurve: _velvet,
                          switchOutCurve: AppMotion.exit,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0, 0.14),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: connected
                              ? ConnectedComposerDock(
                                  key: const ValueKey('dock-connected'),
                                  controller: _textController,
                                  enabled: true,
                                  onSend: _sendText,
                                  onToggle: _toggleSession,
                                  amplitude: manager.audio.micAmplitude,
                                )
                              : _FloatingMicAction(
                                  key: const ValueKey('dock-idle'),
                                  state: state,
                                  connecting: connecting,
                                  onToggle: _toggleSession,
                                  amplitude: manager.audio.micAmplitude,
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Minimal Single-Row Top Bar
// ---------------------------------------------------------------------------

class _VoiceTopBar extends StatelessWidget {
  const _VoiceTopBar({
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
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 600;
    final narrow = width < 380;
    final hPad = narrow ? AppSpace.md : AppSpace.xxl;

    return SizedBox(
      height: compact ? 56 : 64,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Row(
              children: [
                BrandMark(size: narrow ? 24 : 26),
                SizedBox(width: narrow ? AppSpace.sm : AppSpace.md),
                Expanded(
                  child: Text(
                    'Live Assistant',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.screenTitle.copyWith(
                      color: colors.ink,
                      fontSize: narrow ? 15.5 : 16.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.25,
                    ),
                  ),
                ),
                TopBarGlassCluster(
                  hasActiveSession: hasActiveSession,
                  hasHistory: hasHistory,
                  onNewChat: onNewChat,
                  onHistory: onHistory,
                  onSettings: onSettings,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Center Stages
// ---------------------------------------------------------------------------

class _LiveStage extends StatelessWidget {
  const _LiveStage({
    super.key,
    required this.state,
    required this.orbSize,
    required this.elapsedListenable,
    required this.micAmplitude,
    required this.outputAmplitude,
    required this.interruptionPulse,
    required this.speakerphoneOn,
    required this.showWebAndroidWebRtcHint,
    required this.onToggleSpeakerphone,
  });

  final LiveSessionUiState state;
  final double orbSize;
  final ValueListenable<Duration>? elapsedListenable;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;
  final ValueListenable<int> interruptionPulse;
  final bool speakerphoneOn;
  final bool showWebAndroidWebRtcHint;
  final VoidCallback onToggleSpeakerphone;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final hint = switch (state) {
      LiveSessionUiState.connecting => 'Liaison audio…',
      LiveSessionUiState.listening => 'Vous pouvez interrompre',
      LiveSessionUiState.thinking => 'Réflexion…',
      LiveSessionUiState.modelSpeaking => 'Parlez pour interrompre',
      LiveSessionUiState.reconnecting => 'Reconnexion…',
      _ => '',
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactHeight = constraints.maxHeight < 280;
        final tinyHeight = constraints.maxHeight < 200;
        return Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpace.xl,
              vertical: compactHeight ? AppSpace.sm : AppSpace.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                VoiceOrb(
                  state: state,
                  size: orbSize,
                  micAmplitude: micAmplitude,
                  outputAmplitude: outputAmplitude,
                  interruptionPulse: interruptionPulse,
                ),
                SizedBox(
                  height: tinyHeight
                      ? AppSpace.xs
                      : (compactHeight ? AppSpace.md : AppSpace.xl),
                ),
                StatusLine(state: state),
                if (elapsedListenable != null) ...[
                  const SizedBox(height: AppSpace.xs),
                  ValueListenableBuilder<Duration>(
                    valueListenable: elapsedListenable!,
                    builder: (context, elapsed, _) => Text(
                      _formatDuration(elapsed),
                      style: AppText.mono.copyWith(
                        color: colors.inkMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                if (hint.isNotEmpty && !compactHeight) ...[
                  const SizedBox(height: AppSpace.sm),
                  AnimatedSwitcher(
                    duration: reduced ? Duration.zero : AppMotion.fast,
                    switchInCurve: const Cubic(0.16, 1.0, 0.3, 1.0),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: Text(
                      hint,
                      key: ValueKey(hint),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                if (!tinyHeight) ...[
                  SizedBox(height: compactHeight ? AppSpace.xs : AppSpace.md),
                  _AudioRouteToggle(
                    speakerphoneOn: speakerphoneOn,
                    onTap: onToggleSpeakerphone,
                  ),
                  if (showWebAndroidWebRtcHint && !compactHeight) ...[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'Son dans l’écouteur ? Passez en WebSocket (Paramètres).',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: colors.inkMuted,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AudioRouteToggle extends StatelessWidget {
  const _AudioRouteToggle({required this.speakerphoneOn, required this.onTap});

  final bool speakerphoneOn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = speakerphoneOn ? 'Haut-parleur' : 'Écouteur / Casque';
    final icon = speakerphoneOn
        ? Icons.volume_up_rounded
        : Icons.hearing_rounded;

    return Semantics(
      button: true,
      toggled: speakerphoneOn,
      label: speakerphoneOn
          ? 'Sortie audio : haut-parleur. Touchez pour passer sur l’écouteur.'
          : 'Sortie audio : écouteur ou casque. Touchez pour activer le haut-parleur.',
      child: Material(
        color: colors.surfaceRaised.withValues(alpha: 0.78),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.full),
          side: BorderSide(
            color: speakerphoneOn
                ? colors.accent.withValues(alpha: 0.42)
                : colors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: speakerphoneOn ? colors.accent : colors.inkSoft,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(
                    color: speakerphoneOn ? colors.ink : colors.inkSoft,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IdleStage extends StatelessWidget {
  const _IdleStage({
    super.key,
    required this.state,
    required this.orbSize,
    required this.errorMessage,
    required this.entrance,
    required this.micAmplitude,
    required this.outputAmplitude,
    required this.interruptionPulse,
    required this.onOpenSettings,
    required this.onDismissError,
  });

  final LiveSessionUiState state;
  final double orbSize;
  final String? errorMessage;
  final Animation<double> entrance;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;
  final ValueListenable<int> interruptionPulse;
  final VoidCallback onOpenSettings;
  final VoidCallback onDismissError;

  static const Curve _velvet = Cubic(0.16, 1.0, 0.3, 1.0);

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final compact = MediaQuery.sizeOf(context).height < 700;
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final titleSize = (narrow || compact) ? 25.0 : 30.0;
    final hasError = state == LiveSessionUiState.error || errorMessage != null;

    final titleAnim = CurvedAnimation(
      parent: entrance,
      curve: const Interval(0.16, 0.90, curve: _velvet),
    );

    final Widget headlineArea = hasError
        ? _InlineErrorNotice(
            key: ValueKey('err:${errorMessage ?? state.name}'),
            error: _FriendlyError.from(errorMessage),
            compact: compact,
            onOpenSettings: onOpenSettings,
            onDismiss: onDismissError,
          )
        : _SilkyInvitationTitle(
            key: const ValueKey('invitation-title'),
            fontSize: titleSize,
            baseColor: colors.ink,
            sheenColor: colors.isDark
                ? Color.lerp(colors.ink, const Color(0xFF9DF0E6), 0.42)!
                : Color.lerp(colors.ink, colors.accent, 0.34)!,
          );

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: narrow ? AppSpace.lg : AppSpace.xxl,
          vertical: compact ? AppSpace.sm : AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Levitate(
              active: !hasError,
              child: VoiceOrb(
                state: state,
                size: orbSize,
                micAmplitude: micAmplitude,
                outputAmplitude: outputAmplitude,
                interruptionPulse: interruptionPulse,
              ),
            ),
            SizedBox(height: compact ? AppSpace.lg : AppSpace.section),
            FadeTransition(
              opacity: titleAnim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.28),
                  end: Offset.zero,
                ).animate(titleAnim),
                child: AnimatedSize(
                  duration: reduced ? Duration.zero : AppMotion.medium,
                  curve: _velvet,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: reduced ? Duration.zero : AppMotion.medium,
                    switchInCurve: _velvet,
                    switchOutCurve: AppMotion.exit,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0, 0.14),
                          end: Offset.zero,
                        ).animate(anim),
                        child: child,
                      ),
                    ),
                    child: headlineArea,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whisper-subtle vertical levitation for the idle crystal sphere.
class _Levitate extends StatefulWidget {
  const _Levitate({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_Levitate> createState() => _LevitateState();
}

class _LevitateState extends State<_Levitate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5400),
  );
  bool _reduced = false;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Levitate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    if (!widget.active || _reduced || !_tickerEnabled) {
      _float
        ..stop()
        ..value = 0.0;
    } else if (!_float.isAnimating) {
      _float.repeat();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || _reduced) return widget.child;
    return AnimatedBuilder(
      animation: _float,
      builder: (context, child) {
        final dy = math.sin(_float.value * math.pi * 2) * 4.0;
        return Transform.translate(offset: Offset(0, dy), child: child);
      },
      child: widget.child,
    );
  }
}

/// Two-phase silky invitation headline with zero ghost overlap and an
/// ultra-wide, soft pearlescent light glide.
class _SilkyInvitationTitle extends StatefulWidget {
  const _SilkyInvitationTitle({
    super.key,
    required this.fontSize,
    required this.baseColor,
    required this.sheenColor,
  });

  final double fontSize;
  final Color baseColor;
  final Color sheenColor;

  @override
  State<_SilkyInvitationTitle> createState() => _SilkyInvitationTitleState();
}

class _SilkyInvitationTitleState extends State<_SilkyInvitationTitle>
    with TickerProviderStateMixin {
  static const _phrases = <String>[
    'Parlez librement',
    'Je vous écoute',
    'Posez une question',
    'Explorons une idée',
  ];

  // 0.00 -> 0.72: crisp resting hold
  // 0.72 -> 0.85: smooth upward melt-out (reaches opacity 0 cleanly)
  // 0.85 -> 1.00: velvety rise-in of the next phrase (zero overlap!)
  late final AnimationController _cycle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  );

  late final AnimationController _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 6800),
  );

  int _index = 0;
  bool _swappedThisCycle = false;
  bool _reduced = false;
  bool _tickerEnabled = true;

  @override
  void initState() {
    super.initState();
    _cycle.addListener(_onCycleTick);
    _cycle.addStatusListener(_onCycleStatus);
  }

  void _onCycleTick() {
    if (_cycle.value >= 0.85 && !_swappedThisCycle) {
      _swappedThisCycle = true;
      if (mounted) {
        setState(() => _index = (_index + 1) % _phrases.length);
      }
    }
  }

  void _onCycleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _swappedThisCycle = false;
      if (mounted && !_reduced && _tickerEnabled) {
        _cycle.forward(from: 0.0);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncLoops();
  }

  void _syncLoops() {
    if (_reduced || !_tickerEnabled) {
      _cycle
        ..stop()
        ..value = 0.0;
      _sheen
        ..stop()
        ..value = 0.0;
      return;
    }
    if (!_cycle.isAnimating) _cycle.forward(from: 0.0);
    if (!_sheen.isAnimating) _sheen.repeat();
  }

  @override
  void dispose() {
    _cycle
      ..removeListener(_onCycleTick)
      ..removeStatusListener(_onCycleStatus)
      ..dispose();
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phrase = _phrases[_index];
    final style = TextStyle(
      fontFamily: AppFonts.sans,
      fontSize: widget.fontSize,
      height: 1.2,
      letterSpacing: -0.2,
      wordSpacing: 1.2,
      fontWeight: FontWeight.w500,
      color: widget.baseColor,
    );

    final text = Text(
      phrase,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );

    if (_reduced) return text;

    final animated = AnimatedBuilder(
      animation: Listenable.merge([_cycle, _sheen]),
      builder: (context, child) {
        final v = _cycle.value;
        double opacity = 1.0;
        double dy = 0.0;
        double scale = 1.0;

        if (v >= 0.72 && v < 0.85) {
          final p = Curves.easeInOutCubic.transform((v - 0.72) / 0.13);
          opacity = 1.0 - p;
          dy = -9.0 * p;
          scale = 1.0 - 0.018 * p;
        } else if (v >= 0.85) {
          final p = const Cubic(
            0.16,
            1.0,
            0.3,
            1.0,
          ).transform((v - 0.85) / 0.15);
          opacity = p;
          dy = 10.0 * (1.0 - p);
          scale = 0.982 + 0.018 * p;
        }

        // Ultra-wide liquid light sheen gliding smoothly across the whole line.
        final easedSheen = Curves.easeInOutSine.transform(_sheen.value);
        final sweep = -1.6 + easedSheen * 3.2;

        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale,
              child: ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment(sweep - 1.05, 0),
                  end: Alignment(sweep + 1.05, 0),
                  colors: [
                    widget.baseColor,
                    widget.baseColor,
                    widget.sheenColor,
                    widget.baseColor,
                    widget.baseColor,
                  ],
                  stops: const [0.0, 0.24, 0.50, 0.76, 1.0],
                ).createShader(bounds),
                child: child,
              ),
            ),
          ),
        );
      },
      child: text,
    );

    return animated;
  }
}

// ---------------------------------------------------------------------------
// Modern Human-Friendly Error Presentation (Zero Heavy Red Cards)
// ---------------------------------------------------------------------------

class _FriendlyError {
  const _FriendlyError({
    required this.title,
    required this.subtitle,
    required this.icon,
    this.needsSettings = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool needsSettings;

  factory _FriendlyError.from(String? raw) {
    final text = (raw ?? '').trim();
    final lower = text.toLowerCase();

    if (lower.contains('micro') || lower.contains('permission')) {
      if (lower.contains('mode texte')) {
        return _FriendlyError(
          title: 'Micro bloqué · Mode texte actif',
          subtitle: text,
          icon: Icons.mic_off_rounded,
        );
      }
      if (lower.contains('aucun micro') || lower.contains('no device')) {
        return _FriendlyError(
          title: 'Aucun micro détecté',
          subtitle: text,
          icon: Icons.mic_off_rounded,
        );
      }
      if (lower.contains('aperçu') ||
          lower.contains('nouvel onglet') ||
          lower.contains('iframe') ||
          lower.contains('https') ||
          lower.contains('autre application')) {
        return _FriendlyError(
          title: 'Accès au micro bloqué',
          subtitle: text,
          icon: Icons.mic_off_rounded,
        );
      }
      return const _FriendlyError(
        title: 'Accès au micro bloqué',
        subtitle:
            'Autorisez le microphone dans les réglages du navigateur ou de l’appareil.',
        icon: Icons.mic_off_rounded,
      );
    }
    if (lower.contains('clé api') ||
        lower.contains('api key') ||
        lower.contains('authentification') ||
        lower.contains('refusée')) {
      return const _FriendlyError(
        title: 'Connexion LiveKit à vérifier',
        subtitle:
            'Vérifiez le Token Server ID LiveKit Cloud dans les paramètres.',
        icon: Icons.cloud_off_rounded,
        needsSettings: true,
      );
    }
    if (lower.contains('unknown parameter') ||
        lower.contains('non compatible') ||
        lower.contains('modèle livekit') ||
        lower.contains('non autorisé') ||
        lower.contains('utilise websocket') ||
        lower.contains('invalid_model')) {
      return const _FriendlyError(
        title: 'Configuration incompatible',
        subtitle: 'Sélectionnez un modèle compatible avec ce mode dans les paramètres.',
        icon: Icons.tune_rounded,
        needsSettings: true,
      );
    }
    if (lower.contains('livekit') ||
        lower.contains('jeton') ||
        lower.contains('agent') ||
        lower.contains('development token server') ||
        lower.contains('https')) {
      return _FriendlyError(
        title: 'Session LiveKit à vérifier',
        subtitle: text.isEmpty
            ? 'Vérifiez l’endpoint de jetons et la disponibilité de l’agent LiveKit Cloud.'
            : text,
        icon: Icons.settings_input_antenna_rounded,
        needsSettings: true,
      );
    }
    if (lower.contains('webrtc') ||
        lower.contains('signalisation') ||
        lower.contains('sdp') ||
        lower.contains('délai dépassé') ||
        lower.contains('ice')) {
      return const _FriendlyError(
        title: 'Connexion vocale impossible',
        subtitle: 'Échec de la négociation WebRTC. Réessayez ou passez en WebSocket dans les paramètres.',
        icon: Icons.wifi_tethering_error_rounded,
        needsSettings: true,
      );
    }
    if (lower.contains('réseau') ||
        lower.contains('connexion impossible') ||
        lower.contains('internet') ||
        lower.contains('reconnexion')) {
      return const _FriendlyError(
        title: 'Connexion impossible',
        subtitle: 'Vérifiez votre accès internet, puis touchez le micro pour réessayer.',
        icon: Icons.wifi_off_rounded,
      );
    }
    if (lower.contains('interrompue') ||
        lower.contains('fermée') ||
        lower.contains('coupée')) {
      return const _FriendlyError(
        title: 'Session interrompue',
        subtitle: 'Touchez le micro pour reprendre la conversation.',
        icon: Icons.graphic_eq_rounded,
      );
    }
    return _FriendlyError(
      title: 'Un souci est survenu',
      subtitle: text.isEmpty
          ? 'Touchez le micro pour relancer la session.'
          : text,
      icon: Icons.error_outline_rounded,
    );
  }
}

class _InlineErrorNotice extends StatelessWidget {
  const _InlineErrorNotice({
    super.key,
    required this.error,
    required this.compact,
    required this.onOpenSettings,
    required this.onDismiss,
  });

  final _FriendlyError error;
  final bool compact;
  final VoidCallback onOpenSettings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final roseTint = colors.isDark ? const Color(0xFFFDA4AF) : colors.error;

    return Semantics(
      liveRegion: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(error.icon, size: 17, color: roseTint),
                const SizedBox(width: AppSpace.sm),
                Flexible(
                  child: Text(
                    error.title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppFonts.sans,
                      fontSize: compact ? 20 : 23,
                      height: 1.2,
                      letterSpacing: -0.25,
                      fontWeight: FontWeight.w500,
                      color: colors.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              error.subtitle,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodySmall.copyWith(
                color: colors.inkSoft,
                fontSize: compact ? 13 : 14,
                height: 1.48,
              ),
            ),
            SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: AppSpace.xs,
              runSpacing: AppSpace.xs,
              children: [
                if (error.needsSettings)
                  TextButton.icon(
                    onPressed: onOpenSettings,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.accent,
                      backgroundColor: colors.accentSoft.withValues(
                        alpha: colors.isDark ? 0.55 : 0.75,
                      ),
                      minimumSize: const Size(48, 40),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                        vertical: AppSpace.xs,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.full),
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 15),
                    label: const Text(
                      'Paramètres',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                TextButton(
                  onPressed: onDismiss,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.inkMuted,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.xs,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.full),
                    ),
                  ),
                  child: const Text(
                    'Ignorer',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FloatingStatusPill extends StatefulWidget {
  const _FloatingStatusPill._({
    required this.message,
    required this.isError,
    this.onDismiss,
  });

  factory _FloatingStatusPill.error({
    required String message,
    required VoidCallback onDismiss,
  }) => _FloatingStatusPill._(
    message: message,
    isError: true,
    onDismiss: onDismiss,
  );

  factory _FloatingStatusPill.reconnecting({
    required int attempt,
    required int maxAttempts,
    required bool resumable,
  }) => _FloatingStatusPill._(
    message: resumable
        ? 'Reprise de session ($attempt/$maxAttempts)…'
        : 'Reconnexion ($attempt/$maxAttempts)…',
    isError: false,
  );

  final String message;
  final bool isError;
  final VoidCallback? onDismiss;

  @override
  State<_FloatingStatusPill> createState() => _FloatingStatusPillState();
}

class _FloatingStatusPillState extends State<_FloatingStatusPill> {
  Timer? _autoHide;

  @override
  void initState() {
    super.initState();
    _scheduleAutoHide();
  }

  @override
  void didUpdateWidget(covariant _FloatingStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message ||
        oldWidget.isError != widget.isError) {
      _autoHide?.cancel();
      _scheduleAutoHide();
    }
  }

  void _scheduleAutoHide() {
    if (widget.isError && widget.onDismiss != null) {
      final duration = widget.message.toLowerCase().contains('mode texte')
          ? const Duration(seconds: 7)
          : const Duration(seconds: 4);
      _autoHide = Timer(duration, () {
        if (mounted) widget.onDismiss?.call();
      });
    }
  }

  @override
  void dispose() {
    _autoHide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final tint = widget.isError
        ? (colors.isDark ? const Color(0xFFFDA4AF) : colors.error)
        : colors.accent;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: colors.surfaceRaised.withValues(alpha: 0.94),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.full),
            side: BorderSide(color: colors.border),
          ),
          child: InkWell(
            onTap: widget.onDismiss,
            borderRadius: BorderRadius.circular(AppRadius.full),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.sm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.isError)
                    Icon(Icons.info_outline_rounded, size: 15, color: tint)
                  else
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: tint,
                      ),
                    ),
                  const SizedBox(width: AppSpace.sm),
                  Flexible(
                    child: Text(
                      widget.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: colors.ink,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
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

// ---------------------------------------------------------------------------
// Seamless Bottom Mic Action (No slab, no harsh divider)
// ---------------------------------------------------------------------------

class _FloatingMicAction extends StatelessWidget {
  const _FloatingMicAction({
    super.key,
    required this.state,
    required this.connecting,
    required this.onToggle,
    required this.amplitude,
  });

  final LiveSessionUiState state;
  final bool connecting;
  final VoidCallback onToggle;
  final ValueListenable<double> amplitude;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final compact = MediaQuery.sizeOf(context).height < 700;

    final (label, labelColor, shouldBreathe) = switch (state) {
      LiveSessionUiState.connecting => (
        'Connexion · annuler',
        colors.inkSoft,
        false,
      ),
      LiveSessionUiState.reconnecting => (
        'Reconnexion…',
        colors.speaking,
        false,
      ),
      LiveSessionUiState.error => (
        'Touchez pour réessayer',
        colors.inkSoft,
        true,
      ),
      _ => ('Touchez pour parler', colors.inkMuted, true),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpace.lg,
        compact ? AppSpace.xs : AppSpace.sm,
        AppSpace.lg,
        bottomInset + (compact ? AppSpace.lg : AppSpace.xxl),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MicKey(
              onToggle: onToggle,
              isActive: false,
              isConnecting: connecting,
              hasError: state == LiveSessionUiState.error,
              amplitude: amplitude,
              size: compact ? 54 : 58,
            ),
            const SizedBox(height: 6),
            AnimatedSwitcher(
              duration: reduced ? Duration.zero : AppMotion.fast,
              switchInCurve: const Cubic(0.16, 1.0, 0.3, 1.0),
              child: _BreathingLabel(
                key: ValueKey(label),
                text: label,
                color: labelColor,
                breathe: shouldBreathe && !reduced,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BreathingLabel extends StatefulWidget {
  const _BreathingLabel({
    super.key,
    required this.text,
    required this.color,
    required this.breathe,
  });

  final String text;
  final Color color;
  final bool breathe;

  @override
  State<_BreathingLabel> createState() => _BreathingLabelState();
}

class _BreathingLabelState extends State<_BreathingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3800),
  );
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(covariant _BreathingLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.breathe != widget.breathe) _sync();
  }

  void _sync() {
    if (!widget.breathe || !_tickerEnabled) {
      _breath
        ..stop()
        ..value = 1.0;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: AppText.caption.copyWith(
        color: widget.color,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.25,
      ),
    );

    if (!widget.breathe) return text;
    return AnimatedBuilder(
      animation: _breath,
      builder: (context, child) {
        final t = Curves.easeInOutSine.transform(_breath.value);
        return Opacity(opacity: 0.60 + 0.34 * t, child: child);
      },
      child: text,
    );
  }
}

// ---------------------------------------------------------------------------
// Connected Live Composer Bar
// ---------------------------------------------------------------------------

/// Floating optical-glass dock uniting the live text composer, send action,
/// and refined voice-session stop control without a heavy slab or flat divider.
class ConnectedComposerDock extends StatefulWidget {
  const ConnectedComposerDock({
    super.key,
    required this.controller,
    required this.enabled,
    required this.onSend,
    required this.onToggle,
    required this.amplitude,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;
  final VoidCallback onToggle;
  final ValueListenable<double> amplitude;

  @override
  State<ConnectedComposerDock> createState() => _ConnectedComposerDockState();
}

class _ConnectedComposerDockState extends State<ConnectedComposerDock> {
  final FocusNode _focusNode = FocusNode();
  bool _hasText = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.trim().isNotEmpty;
    widget.controller.addListener(_onText);
    _focusNode.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant ConnectedComposerDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _hasText = widget.controller.text.trim().isNotEmpty;
    }
  }

  void _onText() {
    final hasText = widget.controller.text.trim().isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
  }

  void _onFocus() {
    if (_focusNode.hasFocus != _focused) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focusNode.removeListener(_onFocus);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 380;
    final compactH = size.height < 700;
    final hPad = narrow ? AppSpace.md : AppSpace.xl;
    final canSend = widget.enabled && _hasText;

    final useBlur = kIsWeb || defaultTargetPlatform != TargetPlatform.android;
    final capsuleFill = colors.isDark
        ? const Color(0xFF0E1118).withValues(alpha: useBlur ? 0.78 : 0.92)
        : Colors.white.withValues(alpha: useBlur ? 0.88 : 0.95);
    final dividerColor = colors.isDark
        ? Colors.white.withValues(alpha: 0.10)
        : colors.border.withValues(alpha: 0.85);
    final radius = BorderRadius.circular(30);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.background.withValues(alpha: 0.0),
            colors.background.withValues(alpha: colors.isDark ? 0.56 : 0.68),
            colors.background.withValues(alpha: colors.isDark ? 0.82 : 0.88),
          ],
          stops: const [0.0, 0.55, 1.0],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              hPad,
              compactH ? AppSpace.sm : AppSpace.md,
              hPad,
              bottomInset + (compactH ? AppSpace.md : AppSpace.lg),
            ),
            child: AnimatedContainer(
              duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
              curve: const Cubic(0.16, 1.0, 0.3, 1.0),
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: _focused
                        ? colors.accent.withValues(
                            alpha: colors.isDark ? 0.15 : 0.11,
                          )
                      : (colors.isDark
                            ? const Color(0xFF000000).withValues(alpha: 0.42)
                            : colors.shadow.withValues(alpha: 0.045)),
                  blurRadius: _focused ? 28 : 24,
                  spreadRadius: -10,
                  offset: Offset(0, _focused ? 10 : 8),
                  ),
                  if (colors.isDark && !_focused)
                    BoxShadow(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.06),
                      blurRadius: 24,
                      spreadRadius: -10,
                      offset: const Offset(0, -2),
                    ),
                ],
              ),
              child: CustomPaint(
                foregroundPainter: _OpticalCapsuleRimPainter(
                  radius: 30,
                  isDark: colors.isDark,
                  focused: _focused,
                  accent: colors.accent,
                  borderFallback: colors.border,
                ),
                child: RepaintBoundary(
                  child: ClipRRect(
                    borderRadius: radius,
                    child: _MaybeBlur(
                      enabled: useBlur,
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: 56,
                          maxHeight: 120,
                        ),
                        decoration: BoxDecoration(
                          color: capsuleFill,
                          borderRadius: radius,
                          gradient: colors.isDark
                              ? LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.055),
                                    Colors.transparent,
                                  ],
                                  stops: const [0.0, 0.42],
                                )
                              : null,
                        ),
                            padding: EdgeInsets.fromLTRB(
                              narrow ? 16 : 20,
                              4,
                              5,
                              4,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: widget.controller,
                                    focusNode: _focusNode,
                                    enabled: widget.enabled,
                                    minLines: 1,
                                    maxLines: 3,
                                    scrollPadding: const EdgeInsets.only(bottom: 112),
                                    style: AppText.input.copyWith(
                                      color: colors.ink,
                                      fontSize: 15,
                                      height: 1.38,
                                    ),
                                    cursorColor: colors.accent,
                                    textInputAction: TextInputAction.send,
                                    textCapitalization: TextCapitalization.sentences,
                                    onSubmitted: (_) {
                                      if (canSend) widget.onSend();
                                    },
                              decoration: InputDecoration(
                                hintText: 'Écrire à Gemini…',
                                hintStyle: AppText.input.copyWith(
                                  color: colors.inkMuted.withValues(
                                    alpha: colors.isDark ? 0.78 : 0.85,
                                  ),
                                  fontSize: 15,
                                ),
                                filled: false,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 13.5,
                                ),
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: _DockSendButton(
                              canSend: canSend,
                              reduced: reduced,
                              onPressed: canSend ? widget.onSend : null,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 13),
                            child: SizedBox(
                              width: 1,
                              height: 22,
                              child: ColoredBox(color: dividerColor),
                            ),
                          ),
                          MicKey(
                            onToggle: widget.onToggle,
                            isActive: true,
                            isConnecting: false,
                            embedded: true,
                            amplitude: widget.amplitude,
                            size: 44,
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
      ),
      ),
    );
  }
}

class _MaybeBlur extends StatelessWidget {
  const _MaybeBlur({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: child,
    );
  }
}

class _DockSendButton extends StatelessWidget {
  const _DockSendButton({
    required this.canSend,
    required this.reduced,
    required this.onPressed,
  });

  final bool canSend;
  final bool reduced;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final duration = reduced ? Duration.zero : const Duration(milliseconds: 180);

    return Semantics(
      button: true,
      enabled: canSend,
      label: 'Envoyer le message',
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: 'Envoyer',
        excludeFromSemantics: true,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedScale(
              scale: canSend ? 1.0 : 0.92,
              duration: duration,
              curve: const Cubic(0.16, 1.0, 0.3, 1.0),
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  splashColor: colors.accent.withValues(alpha: 0.24),
                  highlightColor: colors.ink.withValues(alpha: 0.05),
                  child: AnimatedContainer(
                    duration: duration,
                    curve: const Cubic(0.16, 1.0, 0.3, 1.0),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: canSend
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: colors.isDark
                                  ? const [
                                      Color(0xFF5EEAD4),
                                      Color(0xFF22D3EE),
                                    ]
                                  : [
                                      colors.accent,
                                      Color.lerp(
                                        colors.accent,
                                        const Color(0xFF0E7490),
                                        0.35,
                                      )!,
                                    ],
                            )
                          : null,
                      color: canSend
                          ? null
                          : (colors.isDark
                                ? Colors.white.withValues(alpha: 0.045)
                                : colors.surfaceRaised.withValues(alpha: 0.72)),
                      boxShadow: canSend
                          ? [
                              BoxShadow(
                                color: (colors.isDark
                                        ? const Color(0xFF22D3EE)
                                        : colors.accent)
                                    .withValues(alpha: 0.28),
                                blurRadius: 12,
                                spreadRadius: -2,
                              ),
                            ]
                          : null,
                    ),
                    child: Icon(
                      Icons.arrow_upward_rounded,
                      size: 18,
                      color: canSend
                          ? colors.onAccent
                          : colors.inkMuted.withValues(alpha: 0.65),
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

class _OpticalCapsuleRimPainter extends CustomPainter {
  const _OpticalCapsuleRimPainter({
    required this.radius,
    required this.isDark,
    required this.focused,
    required this.accent,
    required this.borderFallback,
  });

  final double radius;
  final bool isDark;
  final bool focused;
  final Color accent;
  final Color borderFallback;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.6),
      Radius.circular(radius),
    );

    const cyanGlint = Color(0xFF2FF0FF);
    const violetGlint = Color(0xFFA855F7);

    final rimColors = focused
        ? [
            cyanGlint.withValues(alpha: isDark ? 0.56 : 0.45),
            accent.withValues(alpha: isDark ? 0.50 : 0.48),
            violetGlint.withValues(alpha: isDark ? 0.38 : 0.25),
          ]
        : isDark
        ? [
            cyanGlint.withValues(alpha: 0.19),
            Colors.white.withValues(alpha: 0.12),
            violetGlint.withValues(alpha: 0.18),
          ]
        : [
            accent.withValues(alpha: 0.18),
            borderFallback.withValues(alpha: 0.95),
            violetGlint.withValues(alpha: 0.14),
          ];

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = focused ? 1.25 : 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: rimColors,
        stops: const [0.0, 0.5, 1.0],
      ).createShader(rect);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_OpticalCapsuleRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.isDark != isDark ||
      oldDelegate.focused != focused ||
      oldDelegate.accent != accent ||
      oldDelegate.borderFallback != borderFallback;
}

String _formatDuration(Duration d) {
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final hours = d.inHours;
  if (hours > 0) {
    return '$hours:$minutes:$seconds';
  }
  return '$minutes:$seconds';
}
