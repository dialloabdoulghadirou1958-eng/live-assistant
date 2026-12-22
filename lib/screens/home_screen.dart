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
import '../widgets/voice_orb.dart';
import 'settings_screen.dart';

/// Écran principal « Éclat » : un astrolabe vocal vivant, une promesse
/// éditoriale, puis une session immersive.
///
/// Pendant le live, la boule animée est le seul élément visible : les textes
/// (statut, titres, transcription) sont masqués. Après la fin de la
/// discussion, la transcription reste en arrière-plan (conservée par le
/// gestionnaire de session) sans être réaffichée à l'écran.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.manager, required this.settings});

  final LiveSessionManager manager;
  final UserSettings settings;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final _textController = TextEditingController();

  LiveSessionManager get manager => widget.manager;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android suspend le micro en arrière-plan (et à la fermeture) : on ferme
    // proprement la session plutôt que d'écrire dans un enregistreur suspendu.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(manager.suspendForBackground());
    }
  }

  Future<void> _toggleSession() async {
    if (manager.isConnected || manager.isConnecting) {
      await manager.stop();
    } else {
      // Le message d'erreur éventuel est affiché dans la bannière inline.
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: true,
      body: AuroraBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SizedBox.expand(
                child: ListenableBuilder(
                  listenable: Listenable.merge([manager, widget.settings]),
                  builder: (context, _) {
                    final state = manager.uiState;
                    final connected = manager.isConnected;
                    final connecting = manager.isConnecting;
                    final error = manager.errorMessage;

                    return Column(
                      children: [
                        _TopBar(
                          model: manager.model,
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

                              // L'orbe s'adapte à la largeur et à la hauteur
                              // disponibles pour ne jamais pousser le dock
                              // hors de l'écran, même sur un petit téléphone.
                              final idleOrb = math
                                  .min(
                                    math.min(w * 0.62, h * 0.40),
                                    252.0,
                                  )
                                  .clamp(146.0, 252.0);
                              final liveOrb = math
                                  .min(
                                    math.min(w * 0.80, h * 0.58),
                                    320.0,
                                  )
                                  .clamp(170.0, 320.0);

                              final Widget stage =
                                  connected || connecting
                                  ? _LiveStage(
                                      key: const ValueKey('live-stage'),
                                      state: state,
                                      orbSize: liveOrb,
                                      micAmplitude:
                                          manager.audio.micAmplitude,
                                      outputAmplitude:
                                          manager.audio.outputAmplitude,
                                    )
                                  : _IdleStage(
                                      key: const ValueKey('idle-stage'),
                                      state: state,
                                      orbSize: idleOrb,
                                      micAmplitude:
                                          manager.audio.micAmplitude,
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
                                  onDismiss: manager.clearError,
                                ),
                        ),
                        _BottomDock(
                          state: state,
                          connected: connected,
                          connecting: connecting,
                          model: manager.model,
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

  void _sendText() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    if (manager.sendText(text)) {
      _textController.clear();
    }
  }
}

// ---------------------------------------------------------------------------
// En-tête
// ---------------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar({required this.model, required this.onSettings});

  final String model;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      height: 70,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            const BrandMark(size: 32),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Live Assistant',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.title.copyWith(
                      color: colors.ink,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.45,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${model.toUpperCase()} · VOIX',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.eyebrow.copyWith(
                      color: colors.inkMuted,
                      fontSize: 8.5,
                      letterSpacing: 1.75,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            RoundIconButton(
              icon: Icons.tune_rounded,
              tooltip: 'Paramètres',
              onPressed: onSettings,
              size: 44,
              iconSize: 19,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Zone centrale : orbe immersive (live) ou orbe + promesse (repos)
// ---------------------------------------------------------------------------

/// Filet décoratif encadrant un libellé d'accroche (état au repos).
class _Kicker extends StatelessWidget {
  const _Kicker(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 1.6,
            decoration: BoxDecoration(
              gradient: colors.auroraLine,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 9),
          Text(
            label,
            maxLines: 1,
            style: AppText.eyebrow.copyWith(
              color: colors.inkMuted,
              fontSize: 9.5,
              letterSpacing: 1.85,
            ),
          ),
          const SizedBox(width: 9),
          Container(
            width: 22,
            height: 1.6,
            decoration: BoxDecoration(
              gradient: colors.auroraLine,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Vue immersive de session : la boule animée est le seul élément visible.
/// Aucun texte n'est affiché pendant le live (statut, titres, transcription).
class _LiveStage extends StatelessWidget {
  const _LiveStage({
    super.key,
    required this.state,
    required this.orbSize,
    required this.micAmplitude,
    required this.outputAmplitude,
  });

  final LiveSessionUiState state;
  final double orbSize;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: VoiceOrb(
        state: state,
        size: orbSize,
        micAmplitude: micAmplitude,
        outputAmplitude: outputAmplitude,
      ),
    );
  }
}

class _IdleStage extends StatelessWidget {
  const _IdleStage({
    super.key,
    required this.state,
    required this.orbSize,
    required this.micAmplitude,
    required this.outputAmplitude,
  });

  final LiveSessionUiState state;
  final double orbSize;
  final ValueListenable<double> micAmplitude;
  final ValueListenable<double> outputAmplitude;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final titleSize = narrow ? 46.0 : 58.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VoiceOrb(
            state: state,
            size: orbSize,
            micAmplitude: micAmplitude,
            outputAmplitude: outputAmplitude,
          ),
          const SizedBox(height: 2),
          StatusLine(state: state),
          const SizedBox(height: 16),
          const _Kicker('ASSISTANT VOCAL · TEMPS RÉEL'),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Parlez.',
                  textAlign: TextAlign.center,
                  style: AppText.display.copyWith(
                    fontSize: titleSize,
                    color: colors.ink,
                  ),
                ),
                GradientText(
                  'Le reste s’illumine.',
                  textAlign: TextAlign.center,
                  style: AppText.displayItalic.copyWith(
                    fontSize: titleSize * 0.78,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              'Votre conversation vocale en temps réel, portée par '
              'Gemini Live.',
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(
                color: colors.inkSoft,
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bannière d'erreur
// ---------------------------------------------------------------------------

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Semantics(
        liveRegion: true,
        child: AuroraPanel(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
          blurred: false,
          shadow: false,
          tint: colors.errorSoft,
          glowColor: colors.error,
          borderGradient: LinearGradient(
            colors: [
              colors.error.withValues(alpha: 0.62),
              colors.error.withValues(alpha: 0.24),
              colors.error.withValues(alpha: 0.42),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.error.withValues(alpha: 0.14),
                ),
                child: Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: AppText.bodySmall.copyWith(
                    color: colors.error,
                    fontSize: 12.8,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              RoundIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Fermer',
                size: 42,
                iconSize: 17,
                foreground: colors.error,
                background: Colors.transparent,
                borderColor: colors.error.withValues(alpha: 0.35),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bannière de reconnexion automatique
// ---------------------------------------------------------------------------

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
        ? 'Reprise de session en cours ($attempt/$maxAttempts)…'
        : 'Reconnexion en cours ($attempt/$maxAttempts)…';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Semantics(
        liveRegion: true,
        child: AuroraPanel(
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          blurred: false,
          shadow: false,
          tint: colors.accentSoft,
          glowColor: colors.spectrumMid,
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
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySmall.copyWith(
                    color: colors.ink,
                    fontSize: 12.6,
                    fontWeight: FontWeight.w600,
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
// Dock inférieur : micro + saisie
// ---------------------------------------------------------------------------

class _BottomDock extends StatelessWidget {
  const _BottomDock({
    required this.state,
    required this.connected,
    required this.connecting,
    required this.model,
    required this.onToggle,
    required this.amplitude,
    required this.composer,
  });

  final LiveSessionUiState state;
  final bool connected;
  final bool connecting;
  final String model;
  final VoidCallback onToggle;
  final ValueListenable<double> amplitude;
  final Widget composer;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);

    if (connected) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: composer),
            const SizedBox(width: 8),
            MicKey(
              onToggle: onToggle,
              isActive: true,
              isConnecting: false,
              amplitude: amplitude,
              size: 54,
            ),
          ],
        ),
      );
    }

    final (label, labelColor) = switch (state) {
      LiveSessionUiState.connecting => ('Connexion en cours…', colors.inkSoft),
      LiveSessionUiState.error => ('Réessayer', colors.error),
      _ => ('Touchez pour parler', colors.ink),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: AuroraPanel(
        radius: 30,
        padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
        blurred: true,
        glowColor: state == LiveSessionUiState.error
            ? colors.error
            : colors.spectrumMid,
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
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(
                          begin: const Offset(0, 0.25),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Text(
                      label,
                      key: ValueKey(label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.label.copyWith(
                        color: labelColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.accentBright,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Assistant vocal · $model',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: colors.inkMuted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            MicKey(
              onToggle: onToggle,
              isActive: false,
              isConnecting: connecting,
              amplitude: amplitude,
              size: 66,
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

    return AuroraPanel(
      radius: 28,
      padding: const EdgeInsets.only(left: 16, right: 5),
      blurred: true,
      glowColor: colors.spectrumMid,
      child: SizedBox(
        height: 52,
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
                  hintStyle: AppText.input.copyWith(
                    color: colors.inkMuted,
                    fontWeight: FontWeight.w400,
                  ),
                  filled: false,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
              ),
            ),
            const SizedBox(width: 4),
            _SendButton(enabled: canSend, onTap: widget.onSend),
          ],
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.enabled, required this.onTap});

  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Envoyer le message',
      child: ExcludeSemantics(
        child: Tooltip(
          message: 'Envoyer',
          excludeFromSemantics: true,
          child: AnimatedContainer(
            duration: AppMotion.micro,
            curve: AppMotion.emphasized,
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: enabled ? colors.auroraGradient : null,
              color: enabled ? null : colors.surfaceRaised,
              border: Border.all(
                color: enabled
                    ? Colors.white.withValues(alpha: 0.5)
                    : colors.border,
              ),
              boxShadow: [
                if (enabled)
                  BoxShadow(
                    color: colors.spectrumMid.withValues(alpha: 0.45),
                    blurRadius: 16,
                    spreadRadius: -3,
                    offset: const Offset(0, 6),
                  ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: enabled ? onTap : null,
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 20,
                  color: enabled ? colors.onAccent : colors.inkMuted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
