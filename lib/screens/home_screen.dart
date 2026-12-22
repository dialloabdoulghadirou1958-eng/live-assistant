import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_session_manager.dart';
import '../services/user_settings.dart';
import '../widgets/brand_mark.dart';
import '../widgets/mic_key.dart';
import '../widgets/status_line.dart';
import '../widgets/transcript_sheet.dart';
import '../widgets/voice_orb.dart';
import 'settings_screen.dart';

/// Primary voice screen for "Diapason".
///
/// Calm, uncluttered layout with one dominant focal anchor (the Diapason
/// acoustic core) and one ergonomic primary control in the thumb zone
/// ([MicKey]). During a live session the user always sees their real-time state,
/// elapsed duration (tabular figures), and can open the live transcript sheet
/// on demand without crowding the voice stage.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.manager, required this.settings});

  final LiveSessionManager manager;
  final UserSettings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _textController = TextEditingController();
  Timer? _sessionTimer;
  DateTime? _sessionStartedAt;
  final _elapsed = ValueNotifier<Duration>(Duration.zero);

  LiveSessionManager get manager => widget.manager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    manager.addListener(_syncTimer);
    _syncTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android suspends the microphone in background and on detach: close the
    // session cleanly instead of writing to a suspended recorder.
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

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SettingsScreen(settings: widget.settings, manager: manager),
      ),
    );
  }

  void _openTranscript() {
    unawaited(TranscriptSheet.show(context, manager));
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
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: SizedBox.expand(
                child: ListenableBuilder(
                  listenable: Listenable.merge([manager, widget.settings]),
                  builder: (context, _) {
                    final state = manager.uiState;
                    final connected = manager.isConnected;
                    final connecting = manager.isConnecting;
                    final error = manager.errorMessage;
                    final hasTranscript = manager.transcripts.isNotEmpty;

                    return Column(
                      children: [
                        _TopBar(
                          showTranscript: connected || hasTranscript,
                          onTranscript: _openTranscript,
                          onSettings: _openSettings,
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final w = constraints.maxWidth;
                              final h = constraints.maxHeight;
                              final reduced = MediaQuery.disableAnimationsOf(
                                context,
                              );

                              final idleOrb = math
                                  .min(math.min(w * 0.56, h * 0.38), 228.0)
                                  .clamp(128.0, 228.0);
                              final liveOrb = math
                                  .min(math.min(w * 0.72, h * 0.52), 296.0)
                                  .clamp(156.0, 296.0);

                              final Widget stage = connected || connecting
                                  ? _LiveStage(
                                      key: const ValueKey('live-stage'),
                                      state: state,
                                      orbSize: liveOrb,
                                      elapsedListenable: connected
                                          ? _elapsed
                                          : null,
                                      micAmplitude: manager.audio.micAmplitude,
                                      outputAmplitude:
                                          manager.audio.outputAmplitude,
                                    )
                                  : _IdleStage(
                                      key: const ValueKey('idle-stage'),
                                      state: state,
                                      orbSize: idleOrb,
                                      model: manager.model,
                                      voice: widget.settings.voice,
                                      micAmplitude: manager.audio.micAmplitude,
                                      outputAmplitude:
                                          manager.audio.outputAmplitude,
                                    );

                              return AnimatedSwitcher(
                                duration: reduced
                                    ? Duration.zero
                                    : AppMotion.medium,
                                switchInCurve: AppMotion.enter,
                                switchOutCurve: AppMotion.exit,
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                      opacity: animation,
                                      child: child,
                                    ),
                                child: stage,
                              );
                            },
                          ),
                        ),
                        AnimatedSize(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AppMotion.fast,
                          curve: AppMotion.enter,
                          alignment: Alignment.bottomCenter,
                          child: manager.isReconnecting
                              ? _ReconnectBanner(
                                  attempt: manager.reconnectAttempt,
                                  maxAttempts: manager.maxReconnectAttempts,
                                  resumable: manager.isSessionResumable,
                                )
                              : error == null
                              ? const SizedBox(width: double.infinity)
                              : _ErrorBanner(
                                  message: error,
                                  onRetry: connected || connecting
                                      ? null
                                      : _toggleSession,
                                  onDismiss: manager.clearError,
                                ),
                        ),
                        const HairlineDivider(),
                        _BottomDock(
                          state: state,
                          connected: connected,
                          connecting: connecting,
                          model: manager.model,
                          voice: widget.settings.voice,
                          onToggle: _toggleSession,
                          amplitude: manager.audio.micAmplitude,
                          composer: _Composer(
                            controller: _textController,
                            enabled: connected,
                            onSend: _sendText,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top Bar (strictly single-row, crisp alignment, >= 48dp targets)
// ---------------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.showTranscript,
    required this.onTranscript,
    required this.onSettings,
  });

  final bool showTranscript;
  final VoidCallback onTranscript;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        child: Row(
          children: [
            const BrandMark(size: 26),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Text(
                'Live Assistant',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.screenTitle.copyWith(
                  color: colors.ink,
                  fontSize: 17,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            if (showTranscript) ...[
              StudioIconButton(
                icon: Icons.subject_rounded,
                tooltip: 'Transcription',
                semanticLabel: 'Ouvrir la transcription',
                onPressed: onTranscript,
                iconSize: 20,
              ),
              const SizedBox(width: AppSpace.xs),
            ],
            StudioIconButton(
              icon: Icons.tune_rounded,
              tooltip: 'Paramètres',
              semanticLabel: 'Ouvrir les paramètres',
              onPressed: onSettings,
              iconSize: 20,
            ),
          ],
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
  });

  final LiveSessionUiState state;
  final double orbSize;
  final ValueListenable<Duration>? elapsedListenable;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hint = switch (state) {
      LiveSessionUiState.connecting => 'Ouverture de la liaison audio…',
      LiveSessionUiState.listening =>
        'Parlez librement, vous pouvez interrompre',
      LiveSessionUiState.modelSpeaking =>
        'Parlez à tout moment pour interrompre',
      _ => '',
    };

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VoiceOrb(
              state: state,
              size: orbSize,
              micAmplitude: micAmplitude,
              outputAmplitude: outputAmplitude,
            ),
            const SizedBox(height: AppSpace.xl),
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
            if (hint.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                hint,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodySmall.copyWith(
                  color: colors.inkMuted,
                  fontSize: 12.5,
                ),
              ),
            ],
          ],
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
    required this.model,
    required this.voice,
    required this.micAmplitude,
    required this.outputAmplitude,
  });

  final LiveSessionUiState state;
  final double orbSize;
  final String model;
  final String voice;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final compact = MediaQuery.sizeOf(context).height < 700;
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final titleSize = (narrow || compact) ? 40.0 : 52.0;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpace.xxl,
          vertical: compact ? AppSpace.sm : AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VoiceOrb(
              state: state,
              size: orbSize,
              micAmplitude: micAmplitude,
              outputAmplitude: outputAmplitude,
            ),
            SizedBox(height: compact ? AppSpace.md : AppSpace.xl),
            StatusLine(state: state),
            SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Parlez, ',
                      style: AppText.display.copyWith(
                        fontSize: titleSize,
                        color: colors.ink,
                      ),
                    ),
                    TextSpan(
                      text: 'naturellement.',
                      style: AppText.displayItalic.copyWith(
                        fontSize: titleSize,
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
              ),
            ),
            SizedBox(height: compact ? AppSpace.xs : AppSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                'Conversation vocale directe avec Gemini Live, sans '
                'intermédiaire.',
                textAlign: TextAlign.center,
                style: AppText.bodySmall.copyWith(
                  color: colors.inkSoft,
                  fontSize: compact ? 13 : 14,
                  height: 1.5,
                ),
              ),
            ),
            SizedBox(height: compact ? AppSpace.sm : AppSpace.lg),
            // Quiet unboxed metadata separated by typographic middots (zero pills).
            Text(
              '$model  ·  $voice',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppText.caption.copyWith(
                color: colors.inkMuted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Inline Status Banners
// ---------------------------------------------------------------------------

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
    this.onRetry,
  });

  final String message;
  final VoidCallback onDismiss;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Semantics(
        liveRegion: true,
        child: StudioSurface(
          radius: AppRadius.md,
          color: colors.errorSoft,
          borderColor: colors.error.withValues(alpha: 0.28),
          padding: const EdgeInsets.fromLTRB(
            AppSpace.md,
            AppSpace.xs,
            AppSpace.xs,
            AppSpace.xs,
          ),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: colors.error),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
                  child: Text(
                    message,
                    style: AppText.bodySmall.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.error,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Réessayer'),
                ),
              StudioIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Fermer',
                semanticLabel: 'Fermer le message d’erreur',
                foreground: colors.error,
                iconSize: 18,
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReconnectBanner extends StatelessWidget {
  const _ReconnectBanner({
    required this.attempt,
    required this.maxAttempts,
    required this.resumable,
  });

  final int attempt;
  final int maxAttempts;
  final bool resumable;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = resumable
        ? 'Reprise de session ($attempt/$maxAttempts)…'
        : 'Reconnexion ($attempt/$maxAttempts)…';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Semantics(
        liveRegion: true,
        child: StudioSurface(
          radius: AppRadius.md,
          color: colors.accentSoft,
          borderColor: colors.accent.withValues(alpha: 0.25),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label.copyWith(
                    color: colors.accent,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom Dock (Thumb-Zone Ergonomics)
// ---------------------------------------------------------------------------

class _BottomDock extends StatelessWidget {
  const _BottomDock({
    required this.state,
    required this.connected,
    required this.connecting,
    required this.model,
    required this.voice,
    required this.onToggle,
    required this.amplitude,
    required this.composer,
  });

  final LiveSessionUiState state;
  final bool connected;
  final bool connecting;
  final String model;
  final String voice;
  final VoidCallback onToggle;
  final ValueListenable<double> amplitude;
  final Widget composer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);

    if (connected) {
      return ColoredBox(
        color: colors.background,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.sm,
            AppSpace.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: composer),
              const SizedBox(width: AppSpace.xs),
              MicKey(
                onToggle: onToggle,
                isActive: true,
                isConnecting: false,
                amplitude: amplitude,
                size: 54,
              ),
            ],
          ),
        ),
      );
    }

    final (label, sublabel, labelColor) = switch (state) {
      LiveSessionUiState.connecting => (
        'Connexion en cours…',
        'Touchez pour annuler',
        colors.ink,
      ),
      LiveSessionUiState.error => (
        'Réessayer',
        'Vérifiez votre clé ou le réseau',
        colors.error,
      ),
      _ => ('Touchez pour parler', '$voice · Micro en direct', colors.ink),
    };

    return ColoredBox(
      color: colors.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl,
          AppSpace.xs,
          AppSpace.md,
          AppSpace.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedSwitcher(
                    duration: reduced ? Duration.zero : AppMotion.fast,
                    switchInCurve: AppMotion.enter,
                    child: Align(
                      key: ValueKey(label),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title.copyWith(
                          color: labelColor,
                          fontSize: 15.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    sublabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.caption.copyWith(color: colors.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            MicKey(
              onToggle: onToggle,
              isActive: false,
              isConnecting: connecting,
              amplitude: amplitude,
              size: 62,
            ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onSend;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant _Composer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  void _onText() {
    final hasText = widget.controller.text.trim().isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final canSend = widget.enabled && _hasText;

    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.full),
        border: Border.all(color: colors.border),
      ),
      padding: const EdgeInsets.only(left: AppSpace.lg, right: 2),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              enabled: widget.enabled,
              style: AppText.input.copyWith(color: colors.ink),
              cursorColor: colors.accent,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => widget.onSend(),
              decoration: InputDecoration(
                hintText: 'Écrire à Gemini…',
                hintStyle: AppText.input.copyWith(color: colors.inkMuted),
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
            ),
          ),
          StudioIconButton(
            icon: Icons.arrow_upward_rounded,
            tooltip: 'Envoyer',
            semanticLabel: 'Envoyer le message',
            iconSize: 18,
            size: 48,
            background: canSend ? colors.ink : Colors.transparent,
            foreground: canSend ? colors.background : colors.inkMuted,
            onPressed: canSend ? widget.onSend : null,
          ),
        ],
      ),
    );
  }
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
