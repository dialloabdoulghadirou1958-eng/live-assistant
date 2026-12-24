import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/bandwidth_meter.dart';
import '../services/live_session_manager.dart';
import '../services/network_profile.dart';
import '../services/user_settings.dart';
import '../services/webrtc/gemini_connection_state.dart';
import '../services/webrtc/gemini_interaction_service.dart';
import '../widgets/brand_mark.dart';
import '../widgets/studio_button.dart';

/// Settings screen for "Live Assistant".
///
/// Reorganized by user priority:
/// 1. Voix et langue
/// 2. Modèle et personnalité (includes reset to default instruction)
/// 3. Apparence (System / Light / Dark)
/// 4. Clé API (real validation, masked input, confirmed removal)
/// 5. Diagnostic de session (mesures réseau et audio locales en direct)
/// 6. À propos (unboxed metadata separated by middots)
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings, this.manager});

  final UserSettings settings;
  final LiveSessionManager? manager;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      body: StudioBackdrop(
        child: SafeArea(
          child: SettingsView(
            settings: settings,
            manager: manager,
            onBack: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
    );
  }
}

/// Settings body displaying voice, model, appearance, API key, diagnostics,
/// and about sections.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.settings,
    this.manager,
    this.onBack,
  });

  final UserSettings settings;
  final LiveSessionManager? manager;
  final VoidCallback? onBack;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final TextEditingController _keyController;
  late final TextEditingController _instructionController;
  bool _obscureKey = true;
  String? _keyFeedback;
  bool? _keyFeedbackOk;

  UserSettings get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _keyController = TextEditingController();
    _instructionController = TextEditingController(
      text: settings.systemInstruction,
    );
  }

  @override
  void dispose() {
    _keyController.dispose();
    _instructionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isNarrow = MediaQuery.sizeOf(context).width < 380;
    final hPad = isNarrow ? AppSpace.md : AppSpace.lg;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Column(
        children: [
          _SettingsTopBar(title: 'Paramètres', onBack: widget.onBack),
          const HairlineDivider(),
          Expanded(
            child: ListenableBuilder(
              listenable: settings,
              builder: (context, _) {
                return ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    AppSpace.xl,
                    hPad,
                    AppSpace.hero,
                  ),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const StudioSectionHeader(title: 'Voix et langue'),
                            _buildVoiceGroup(colors),
                            const SizedBox(height: AppSpace.section),
                            const StudioSectionHeader(
                              title: 'Modèle et personnalité',
                            ),
                            _buildModelAndInstructionGroup(colors),
                            const SizedBox(height: AppSpace.section),
                            const StudioSectionHeader(title: 'Apparence'),
                            _buildThemeGroup(colors),
                            const SizedBox(height: AppSpace.section),
                            const StudioSectionHeader(title: 'Clé API'),
                            _buildKeyGroup(colors),
                            if (widget.manager != null) ...[
                              const SizedBox(height: AppSpace.section),
                              const StudioSectionHeader(
                                title: 'Diagnostic de session',
                                description: 'Mesures locales non sensibles.',
                              ),
                              _buildDiagnosticsGroup(colors, widget.manager!),
                            ],
                            const SizedBox(height: AppSpace.section),
                            const StudioSectionHeader(title: 'À propos'),
                            _buildAboutGroup(colors),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 1. Voix et langue
  // ---------------------------------------------------------------------

  Widget _buildVoiceGroup(AppColors colors) {
    final voiceTone = UserSettings.knownVoices[settings.voice];
    final languageName =
        UserSettings.languages[settings.language] ?? settings.language;

    return StudioSurface(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Column(
        children: [
          _NavRow(
            title: 'Voix de Gemini',
            subtitle: voiceTone == null
                ? settings.voice
                : '${settings.voice} · $voiceTone',
            onTap: () => _pickFromSheet<String>(
              title: 'Choisir une voix',
              values: UserSettings.knownVoices.keys.toList(),
              label: (v) => v,
              subtitle: (v) => UserSettings.knownVoices[v] ?? '',
              selected: settings.voice,
              onSelect: (v) async => settings.setVoice(v),
            ),
          ),
          const HairlineDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
          _NavRow(
            title: 'Langue principale',
            subtitle: languageName,
            onTap: () => _pickFromSheet<String>(
              title: 'Choisir une langue',
              values: UserSettings.languages.keys.toList(),
              label: (v) => UserSettings.languages[v] ?? v,
              subtitle: (v) => v,
              selected: settings.language,
              onSelect: (v) async => settings.setLanguage(v),
            ),
          ),
          const HairlineDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
          _AudioSwitchRow(
            title: 'Sortie haut-parleur',
            subtitle: 'Active le haut-parleur mains libres dès le début de la session (casque et Bluetooth prioritaires).',
            value: settings.speakerphoneEnabled,
            onChanged: settings.setSpeakerphoneEnabled,
          ),
          const HairlineDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
          _AudioSwitchRow(
            title: 'Haut-parleur Chrome Android',
            subtitle: 'Évite le basculement sur l’écouteur d’oreille dans le navigateur. Désactivez si vous utilisez un casque.',
            value: settings.webBrowserSpeakerFix,
            onChanged: settings.setWebBrowserSpeakerFix,
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 2. Modèle et personnalité
  // ---------------------------------------------------------------------

  Widget _buildModelAndInstructionGroup(AppColors colors) {
    final modelDesc = UserSettings.knownModels[settings.model] ?? '';
    return StudioSurface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: _NavRow(
              title: 'Modèle Gemini Live',
              subtitle: modelDesc.isEmpty
                  ? settings.model
                  : '${settings.model} · $modelDesc',
              onTap: () => _pickFromSheet<String>(
                title: 'Choisir un modèle',
                values: UserSettings.knownModels.keys.toList(),
                label: (v) => v,
                subtitle: (v) => UserSettings.knownModels[v] ?? '',
                selected: settings.model,
                onSelect: (v) async => settings.setModel(v),
              ),
            ),
          ),
          const HairlineDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
          Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Transport temps réel',
                  style: AppText.title.copyWith(color: colors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  settings.transportMode == LiveTransportMode.webrtc
                      ? 'WebRTC natif (Live Interactions v1beta + jeton temporaire).'
                      : 'WebSocket direct (BidiGenerateContent, repli compatible).',
                  style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                ),
                const SizedBox(height: AppSpace.md),
                _TransportSelector(
                  mode: settings.transportMode,
                  onChanged: (m) async {
                    await settings.setTransportMode(m);
                    if (m == LiveTransportMode.webrtc &&
                        !GeminiInteractionService.allowedModels.contains(
                          settings.model,
                        )) {
                      await settings.setModel('gemini-live-1');
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Modèle basculé sur gemini-live-1 (compatible WebRTC).',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
                if (settings.transportMode == LiveTransportMode.webrtc &&
                    !GeminiInteractionService.allowedModels.contains(
                      settings.model,
                    )) ...[
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    'Le modèle ${settings.model} fonctionne uniquement en '
                    'WebSocket. Choisissez gemini-live-1 ou '
                    'gemini-live-duplex-1 pour WebRTC.',
                    style: AppText.caption.copyWith(
                      color: colors.error,
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpace.lg),
                Text(
                  'Profil de données réseau',
                  style: AppText.title.copyWith(color: colors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  settings.dataProfile.description,
                  style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                ),
                const SizedBox(height: AppSpace.md),
                _DataProfileSelector(
                  profile: settings.dataProfile,
                  onChanged: settings.setDataProfile,
                ),
              ],
            ),
          ),
          const HairlineDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
          Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Instruction système',
                  style: AppText.title.copyWith(color: colors.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  'Définissez le ton, la langue et les règles de réponse.',
                  style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                ),
                const SizedBox(height: AppSpace.md),
                TextField(
                  controller: _instructionController,
                  maxLines: 5,
                  minLines: 3,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  style: AppText.body.copyWith(
                    color: colors.ink,
                    fontSize: 14,
                    height: 1.5,
                  ),
                  cursorColor: colors.accent,
                  decoration: const InputDecoration(
                    hintText: 'Instruction système personnalisée…',
                    contentPadding: EdgeInsets.all(14),
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  alignment: WrapAlignment.end,
                  children: [
                    StudioButton(
                      onPressed: _resetInstruction,
                      label: 'Réinitialiser',
                      variant: StudioButtonVariant.ghost,
                      expand: false,
                    ),
                    StudioButton(
                      onPressed: _applyInstruction,
                      label: 'Enregistrer',
                      icon: Icons.check_rounded,
                      variant: StudioButtonVariant.secondary,
                      expand: false,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 3. Apparence
  // ---------------------------------------------------------------------

  Widget _buildThemeGroup(AppColors colors) {
    return StudioSurface(
      padding: const EdgeInsets.all(AppSpace.sm),
      child: _ThemeSelector(
        mode: settings.themeMode,
        onChanged: (m) => settings.setThemeMode(m),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 4. Clé API
  // ---------------------------------------------------------------------

  Widget _buildKeyGroup(AppColors colors) {
    final hasKey = settings.hasApiKey;
    final feedbackColor = _keyFeedbackOk == true
        ? colors.success
        : _keyFeedbackOk == false
        ? colors.error
        : colors.inkSoft;
    final feedbackIcon = _keyFeedbackOk == true
        ? Icons.check_circle_outline_rounded
        : _keyFeedbackOk == false
        ? Icons.error_outline_rounded
        : Icons.info_outline_rounded;

    return StudioSurface(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Clé API Gemini',
                      style: AppText.title.copyWith(color: colors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasKey
                          ? 'Active · stockée sur cet appareil'
                          : 'Requise pour démarrer une session vocale',
                      style: AppText.bodySmall.copyWith(
                        color: hasKey ? colors.success : colors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasKey)
                StudioIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Supprimer la clé',
                  semanticLabel: 'Supprimer la clé API',
                  foreground: colors.error,
                  onPressed: () => _deleteKey(settings),
                ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _keyController,
            obscureText: _obscureKey,
            autofillHints: null,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 120),
            style: AppText.input.copyWith(
              color: colors.ink,
              letterSpacing: _obscureKey ? 1.4 : 0.0,
            ),
            cursorColor: colors.accent,
            onSubmitted: (_) {
              if (!settings.testingKey) _saveAndTest(settings);
            },
            decoration: InputDecoration(
              hintText: hasKey ? '•••••••• (clé enregistrée)' : 'AIza…',
              suffixIcon: IconButton(
                tooltip: _obscureKey ? 'Afficher la clé' : 'Masquer la clé',
                onPressed: () => setState(() => _obscureKey = !_obscureKey),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          StudioButton(
            onPressed: settings.testingKey
                ? null
                : () => _saveAndTest(settings),
            loading: settings.testingKey,
            label: 'Enregistrer et tester',
            icon: Icons.verified_outlined,
          ),
          if (_keyFeedback != null) ...[
            const SizedBox(height: AppSpace.md),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(feedbackIcon, size: 16, color: feedbackColor),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      _keyFeedback!,
                      style: AppText.bodySmall.copyWith(
                        color: feedbackColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasKey) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              'Usage strictement personnel : la clé reste dans le stockage '
              'sécurisé local (flutter_secure_storage).',
              style: AppText.caption.copyWith(
                color: colors.inkMuted,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // 5. Diagnostic de session
  // ---------------------------------------------------------------------

  Widget _buildDiagnosticsGroup(AppColors colors, LiveSessionManager manager) {
    return ListenableBuilder(
      listenable: Listenable.merge([manager, manager.diagnostics]),
      builder: (context, _) {
        final diag = manager.diagnosticsSnapshot;
        final isWebRtc = manager.transportMode == LiveTransportMode.webrtc;
        final metrics = manager.connectionMetrics;
        final stateLabel = manager.isReconnecting
            ? 'Reconnexion (${manager.reconnectAttempt}/${manager.maxReconnectAttempts})'
            : switch (manager.uiState) {
                LiveSessionUiState.disconnected => 'Prête (inactive)',
                LiveSessionUiState.connecting => 'Connexion en cours',
                LiveSessionUiState.listening => 'Connectée · écoute',
                LiveSessionUiState.thinking => 'Connectée · traitement',
                LiveSessionUiState.modelSpeaking => 'Connectée · réponse',
                LiveSessionUiState.reconnecting => 'Reconnexion',
                LiveSessionUiState.error => 'Erreur de session',
              };

        final backendLabel = switch (diag.backendStatus) {
          BackendStatus.stopped => 'Arrêté',
          BackendStatus.starting => 'Démarrage…',
          BackendStatus.ready => 'Prêt',
          BackendStatus.error => 'Erreur',
        };
        final interactionLabel = switch (diag.interactionStatus) {
          InteractionStatus.idle => 'Inactive',
          InteractionStatus.creating => 'Création…',
          InteractionStatus.active => 'Active (store: false)',
          InteractionStatus.completed => 'Terminée',
          InteractionStatus.error => 'Erreur',
        };
        final tokenLabel = switch (diag.tokenStatus) {
          TokenStatus.none => 'Absent',
          TokenStatus.minting => 'Émission…',
          TokenStatus.valid => _formatTokenExpiry(diag.tokenExpiresAt),
          TokenStatus.expired => 'Expiré',
          TokenStatus.revoked => 'Révoqué',
          TokenStatus.error => 'Erreur',
        };
        final webrtcLabel = switch (diag.webrtcPhase) {
          WebRtcConnectionPhase.idle => 'Inactive',
          WebRtcConnectionPhase.initializing => 'Initialisation',
          WebRtcConnectionPhase.creatingOffer => 'Offre SDP',
          WebRtcConnectionPhase.exchangingSdp => 'Échange SDP',
          WebRtcConnectionPhase.connecting => 'Connexion',
          WebRtcConnectionPhase.connected => 'Connectée',
          WebRtcConnectionPhase.reconnecting => 'Reconnexion',
          WebRtcConnectionPhase.closing => 'Fermeture',
          WebRtcConnectionPhase.closed => 'Fermée',
          WebRtcConnectionPhase.failed => 'Échec',
        };
        final iceLabel = switch (diag.icePhase) {
          IcePhase.idle => '—',
          IcePhase.newState => 'new',
          IcePhase.checking => 'checking',
          IcePhase.connected => 'connected',
          IcePhase.completed => 'completed',
          IcePhase.disconnected => 'disconnected',
          IcePhase.failed => 'failed',
          IcePhase.closed => 'closed',
        };
        final dcLabel = switch (diag.dataChannelPhase) {
          DataChannelPhase.idle => '—',
          DataChannelPhase.connecting => 'connecting',
          DataChannelPhase.open => 'open',
          DataChannelPhase.closing => 'closing',
          DataChannelPhase.closed => 'closed',
        };
        String trackLabel(MediaTrackPhase phase) => switch (phase) {
          MediaTrackPhase.inactive => 'Inactive',
          MediaTrackPhase.requesting => 'Demande…',
          MediaTrackPhase.active => 'Active',
          MediaTrackPhase.muted => 'Coupée',
          MediaTrackPhase.ended => 'Terminée',
          MediaTrackPhase.error => 'Erreur',
        };
        final durationSec = diag.sessionDuration.inSeconds;
        final durationLabel =
            '${(durationSec ~/ 60).toString().padLeft(2, '0')}:'
            '${(durationSec % 60).toString().padLeft(2, '0')}';

        final setupMs = metrics?.lastSetupLatencyMs;
        final ttfaMs = isWebRtc
            ? diag.timeToFirstAudioMs
            : metrics?.lastTtfaMs?.round();
        final reconnects = isWebRtc
            ? '${diag.reconnectCount}'
            : (metrics == null
                  ? '0 / 0'
                  : '${metrics.reconnectSuccesses} / ${metrics.reconnectAttempts}');
        final stability = metrics == null
            ? '—'
            : '${metrics.stabilityScore.toStringAsFixed(0)} / 100';

        return StudioSurface(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DiagnosticRow('Transport', manager.activeTransportLabel),
              const HairlineDivider(),
              _DiagnosticRow(
                'Sortie audio',
                manager.isWebAndroidSpeakerWorkaroundActive
                    ? 'Haut-parleur (mode média)'
                    : (manager.speakerphoneOn
                          ? 'Haut-parleur'
                          : 'Écouteur / Casque'),
              ),
              const HairlineDivider(),
              _DiagnosticRow('État', stateLabel),
              const HairlineDivider(),
              _DiagnosticRow(
                'Backend',
                '${diag.backendKindLabel} · $backendLabel',
              ),
              if (isWebRtc) ...[
                const HairlineDivider(),
                _DiagnosticRow('Interaction', interactionLabel),
                const HairlineDivider(),
                _DiagnosticRow('Jeton temporaire', tokenLabel),
                const HairlineDivider(),
                _DiagnosticRow('WebRTC', webrtcLabel),
                const HairlineDivider(),
                _DiagnosticRow('ICE', iceLabel, numeric: true),
                const HairlineDivider(),
                _DiagnosticRow('DataChannel events', dcLabel, numeric: true),
                const HairlineDivider(),
                _DiagnosticRow('Piste micro', trackLabel(diag.micTrackPhase)),
                const HairlineDivider(),
                _DiagnosticRow(
                  'Audio distant',
                  trackLabel(diag.remoteAudioPhase),
                ),
                const HairlineDivider(),
                _DiagnosticRow('Durée session', durationLabel, numeric: true),
                if (diag.backendStartMs != null) ...[
                  const HairlineDivider(),
                  _DiagnosticRow(
                    'Démarrage backend',
                    '${diag.backendStartMs} ms',
                    numeric: true,
                  ),
                ],
                if (diag.interactionCreateMs != null) ...[
                  const HairlineDivider(),
                  _DiagnosticRow(
                    'Temps interaction',
                    '${diag.interactionCreateMs} ms',
                    numeric: true,
                  ),
                ],
                if (diag.tokenMintMs != null) ...[
                  const HairlineDivider(),
                  _DiagnosticRow(
                    'Temps jeton',
                    '${diag.tokenMintMs} ms',
                    numeric: true,
                  ),
                ],
                if (diag.webrtcConnectMs != null) ...[
                  const HairlineDivider(),
                  _DiagnosticRow(
                    'Établissement WebRTC',
                    '${diag.webrtcConnectMs} ms',
                    numeric: true,
                  ),
                ],
              ] else ...[
                const HairlineDivider(),
                _DiagnosticRow(
                  'Reprise de session',
                  manager.isSessionResumable
                      ? 'Handle disponible'
                      : 'En attente',
                ),
                const HairlineDivider(),
                _DiagnosticRow(
                  'Temps de connexion',
                  setupMs == null ? '—' : '${setupMs.round()} ms',
                  numeric: true,
                ),
                const HairlineDivider(),
                _DiagnosticRow('Stabilité', stability, numeric: true),
              ],
              const HairlineDivider(),
              _DiagnosticRow(
                'Premier audio (TTFA)',
                ttfaMs == null ? '—' : '$ttfaMs ms',
                numeric: true,
              ),
              const HairlineDivider(),
              _DiagnosticRow(
                diag.bandwidth.isEstimated
                    ? 'Débit montant (est.)'
                    : 'Débit montant',
                diag.bandwidth.totalBytes == 0 &&
                        diag.bandwidth.uploadBytesPerSecond == 0
                    ? '—'
                    : BandwidthMeter.formatRate(
                        diag.bandwidth.uploadBytesPerSecond,
                      ),
                numeric: true,
              ),
              const HairlineDivider(),
              _DiagnosticRow(
                diag.bandwidth.isEstimated
                    ? 'Débit descendant (est.)'
                    : 'Débit descendant',
                diag.bandwidth.totalBytes == 0 &&
                        diag.bandwidth.downloadBytesPerSecond == 0
                    ? '—'
                    : BandwidthMeter.formatRate(
                        diag.bandwidth.downloadBytesPerSecond,
                      ),
                numeric: true,
              ),
              const HairlineDivider(),
              _DiagnosticRow(
                diag.bandwidth.isEstimated
                    ? 'Données session (est.)'
                    : 'Données session',
                diag.bandwidth.totalBytes == 0
                    ? '—'
                    : '↑ ${BandwidthMeter.formatTotal(diag.bandwidth.totalBytesSent)}'
                          ' · ↓ ${BandwidthMeter.formatTotal(diag.bandwidth.totalBytesReceived)}',
                numeric: true,
              ),
              if (isWebRtc && diag.audioJitterMs != null) ...[
                const HairlineDivider(),
                _DiagnosticRow(
                  'Gigue audio (jitter)',
                  '${diag.audioJitterMs} ms',
                  numeric: true,
                ),
              ],
              if (isWebRtc && diag.packetsLost != null) ...[
                const HairlineDivider(),
                _DiagnosticRow(
                  'Paquets perdus',
                  '${diag.packetsLost}',
                  numeric: true,
                ),
              ],
              const HairlineDivider(),
              _DiagnosticRow('Reconnexions', reconnects, numeric: true),
              if (diag.networkProfileLabel != null) ...[
                const HairlineDivider(),
                _DiagnosticRow('Profil réseau', diag.networkProfileLabel!),
              ],
              const HairlineDivider(),
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  title: Text(
                    'Détails réseau développeur',
                    style: AppText.bodySmall.copyWith(
                      color: colors.inkSoft,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    const HairlineDivider(),
                    _DiagnosticRow(
                      diag.bandwidth.isEstimated
                          ? 'Conso / min (est.)'
                          : 'Consommation / min',
                      diag.sessionDuration.inSeconds == 0 ||
                              diag.bandwidth.totalBytes == 0
                          ? '—'
                          : BandwidthMeter.formatPerMinute(
                              diag.bandwidth.bytesPerMinute(
                                diag.sessionDuration,
                              ),
                            ),
                      numeric: true,
                    ),
                    const HairlineDivider(),
                    _DiagnosticRow(
                      'Audio (↑ / ↓)',
                      diag.bandwidth.totalAudioBytes == 0
                          ? '—'
                          : '${BandwidthMeter.formatTotal(diag.bandwidth.audioBytesSent)}'
                                ' · ${BandwidthMeter.formatTotal(diag.bandwidth.audioBytesReceived)}',
                      numeric: true,
                    ),
                    const HairlineDivider(),
                    _DiagnosticRow(
                      'Contrôle JSON (↑ / ↓)',
                      diag.bandwidth.totalControlBytes == 0
                          ? '—'
                          : '${BandwidthMeter.formatTotal(diag.bandwidth.controlBytesSent)}'
                                ' · ${BandwidthMeter.formatTotal(diag.bandwidth.controlBytesReceived)}',
                      numeric: true,
                    ),
                    if (!isWebRtc) ...[
                      const HairlineDivider(),
                      _DiagnosticRow(
                        'Silence économisé (est.)',
                        diag.bandwidth.savedSilenceWireBytes == 0
                            ? '0 o'
                            : '${BandwidthMeter.formatTotal(diag.bandwidth.savedSilenceWireBytes)}'
                                  ' (${diag.bandwidth.uplinkSavingsPercent.toStringAsFixed(0)} % ↑)',
                        numeric: true,
                      ),
                      if (diag.wsCompressionLabel != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'Compression WS',
                          diag.wsCompressionLabel!,
                        ),
                      ],
                      if (diag.wsExtensionsNegotiated != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'Extensions WS négociées',
                          diag.wsExtensionsNegotiated!,
                          numeric: true,
                        ),
                      ],
                    ],
                    if (isWebRtc) ...[
                      const HairlineDivider(),
                      _DiagnosticRow(
                        'Codec négocié',
                        diag.negotiatedCodec ?? '—',
                        numeric: true,
                      ),
                      const HairlineDivider(),
                      _DiagnosticRow(
                        'Palier adaptatif',
                        diag.adaptiveTierLabel ?? '—',
                      ),
                      if (diag.appliedAudioBitrateBps != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'Bitrate audio max',
                          '${(diag.appliedAudioBitrateBps! / 1000).round()} kbps',
                          numeric: true,
                        ),
                      ],
                      if (diag.packetsSent != null ||
                          diag.packetsReceived != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'Paquets (↑ / ↓)',
                          '${diag.packetsSent ?? 0} · ${diag.packetsReceived ?? 0}',
                          numeric: true,
                        ),
                      ],
                      if (diag.retransmittedPacketsSent != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'Retransmissions ↑',
                          '${diag.retransmittedPacketsSent}',
                          numeric: true,
                        ),
                      ],
                      if (diag.roundTripTimeMs != null) ...[
                        const HairlineDivider(),
                        _DiagnosticRow(
                          'RTT aller-retour',
                          '${diag.roundTripTimeMs} ms',
                          numeric: true,
                        ),
                      ],
                    ],
                    const HairlineDivider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.md,
                      ),
                      child: Text(
                        BandwidthSnapshot.measurementCaveat,
                        style: AppText.caption.copyWith(
                          color: colors.inkMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (diag.lastError != null) ...[
                const HairlineDivider(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                  child: Text(
                    'Dernière erreur : ${diag.lastError}',
                    style: AppText.caption.copyWith(
                      color: colors.error,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  String _formatTokenExpiry(DateTime? expiresAt) {
    if (expiresAt == null) return 'Valide';
    final remaining = expiresAt.difference(DateTime.now().toUtc());
    if (remaining.isNegative) return 'Expiré';
    final mins = remaining.inMinutes;
    return mins > 0 ? 'Valide · $mins min' : 'Valide · <1 min';
  }

  // ---------------------------------------------------------------------
  // 6. À propos
  // ---------------------------------------------------------------------

  Widget _buildAboutGroup(AppColors colors) {
    return StudioSurface(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const BrandMark(size: 26),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Live Assistant',
                      style: AppText.title.copyWith(color: colors.ink),
                    ),
                    Text(
                      'Version 1.0.0 · Application personnelle',
                      style: AppText.caption.copyWith(color: colors.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            settings.transportMode == LiveTransportMode.webrtc
                ? 'Conversation vocale temps réel avec Google Gemini Live '
                      '(${settings.model}) via WebRTC natif (jeton temporaire).'
                : 'Conversation vocale temps réel directe avec Google Gemini '
                      'Live (${settings.model}) via WebSocket, sans backend '
                      'personnel.',
            style: AppText.bodySmall.copyWith(
              color: colors.inkSoft,
              height: 1.5,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Sans backend  ·  Micro direct  ·  Stockage sécurisé',
            style: AppText.caption.copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------

  Future<void> _applyInstruction() async {
    await settings.setSystemInstruction(_instructionController.text);
    final normalized = settings.systemInstruction;
    _instructionController.value = TextEditingValue(
      text: normalized,
      selection: TextSelection.collapsed(offset: normalized.length),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Instruction système enregistrée.')),
    );
  }

  Future<void> _resetInstruction() async {
    await settings.setSystemInstruction(UserSettings.defaultSystemInstruction);
    _instructionController.value = TextEditingValue(
      text: UserSettings.defaultSystemInstruction,
      selection: const TextSelection.collapsed(
        offset: UserSettings.defaultSystemInstruction.length,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Instruction par défaut restaurée.')),
    );
  }

  Future<void> _saveAndTest(UserSettings settings) async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _keyFeedback = 'Saisissez une clé API.';
        _keyFeedbackOk = false;
      });
      return;
    }
    final ok = await settings.testApiKey(key);
    if (!mounted) return;
    if (ok) {
      await settings.setApiKey(key);
      _keyController.clear();
      if (!mounted) return;
      setState(() {
        _keyFeedback = 'Clé valide — connexion vérifiée auprès de Google.';
        _keyFeedbackOk = true;
      });
    } else {
      setState(() {
        _keyFeedback =
            'Clé invalide ou réseau indisponible (vérification Google '
            'échouée).';
        _keyFeedbackOk = false;
      });
    }
  }

  Future<void> _deleteKey(UserSettings settings) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = AppColors.of(dialogContext);
        return AlertDialog(
          title: const Text('Supprimer la clé ?'),
          content: Text(
            'La clé API sera retirée du stockage sécurisé. Vous devrez en '
            'saisir une nouvelle pour relancer une conversation vocale.',
            style: AppText.bodySmall.copyWith(
              color: colors.inkSoft,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            StudioButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              label: 'Supprimer',
              variant: StudioButtonVariant.danger,
              expand: false,
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await settings.setApiKey(null);
      if (mounted) {
        setState(() {
          _keyFeedback = 'Clé supprimée.';
          _keyFeedbackOk = null;
        });
      }
    }
  }

  Future<void> _pickFromSheet<T>({
    required String title,
    required List<T> values,
    required String Function(T) label,
    required String Function(T) subtitle,
    required T selected,
    required Future<void> Function(T) onSelect,
  }) async {
    final value = await showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        final sheetSize = MediaQuery.sizeOf(sheetContext);
        final isNarrowSheet = sheetSize.width < 400;
        final hPad = isNarrowSheet ? AppSpace.lg : AppSpace.xxl;
        final maxHeight = sheetSize.height * 0.78;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 0, hPad, AppSpace.md),
                  child: Text(
                    title,
                    style: AppText.headline.copyWith(
                      color: colors.ink,
                      fontSize: isNarrowSheet ? 25 : 28,
                    ),
                  ),
                ),
                const HairlineDivider(),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.sm,
                    ),
                    itemCount: values.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, i) {
                      final v = values[i];
                      final isSelected = v == selected;
                      final sub = subtitle(v);
                      return Material(
                        color: isSelected
                            ? colors.accentSoft
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(context, v),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 56),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.md,
                                vertical: AppSpace.md,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          label(v),
                                          style: AppText.title.copyWith(
                                            color: isSelected
                                                ? colors.accent
                                                : colors.ink,
                                          ),
                                        ),
                                        if (sub.isNotEmpty &&
                                            sub != label(v)) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            sub,
                                            style: AppText.bodySmall.copyWith(
                                              color: colors.inkSoft,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: AppSpace.sm),
                                  if (isSelected)
                                    Icon(
                                      Icons.check_rounded,
                                      size: 20,
                                      color: colors.accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (value != null) await onSelect(value);
  }
}

// ---------------------------------------------------------------------------
// Supporting Widgets
// ---------------------------------------------------------------------------

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({required this.title, this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 600;
    final isNarrow = width < 380;
    final hPad = onBack != null
        ? AppSpace.sm
        : (isNarrow ? AppSpace.md : AppSpace.lg);
    return SizedBox(
      height: compact ? 56 : 64,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Row(
              children: [
                if (onBack != null) ...[
                  StudioIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Retour',
                    semanticLabel: 'Retour à l’accueil',
                    onPressed: onBack,
                  ),
                  const SizedBox(width: AppSpace.xs),
                ],
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.screenTitle.copyWith(color: colors.ink),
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

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppText.title.copyWith(color: colors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.inkMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioSwitchRow extends StatelessWidget {
  const _AudioSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppText.title.copyWith(color: colors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodySmall.copyWith(color: colors.inkSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Switch.adaptive(
                value: value,
                activeTrackColor: colors.accent,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeSelector extends StatelessWidget {
  const _ThemeSelector({required this.mode, required this.onChanged});

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          for (final m in ThemeMode.values)
            Expanded(
              child: _ThemeSegment(
                mode: m,
                selected: m == mode,
                onTap: () => onChanged(m),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeSegment extends StatelessWidget {
  const _ThemeSegment({
    required this.mode,
    required this.selected,
    required this.onTap,
  });

  final ThemeMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final stacked = MediaQuery.sizeOf(context).width < 390;
    final (icon, label) = switch (mode) {
      ThemeMode.system => (Icons.brightness_auto_outlined, 'Système'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Clair'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Sombre'),
    };
    final fg = selected ? colors.ink : colors.inkSoft;

    final labelText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.label.copyWith(
        color: fg,
        fontSize: stacked ? 11.5 : 12.5,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: 'Thème $label',
      excludeSemantics: true,
      onTap: onTap,
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : AppMotion.micro,
        curve: AppMotion.emphasized,
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          color: selected ? colors.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm + 1),
          border: Border.all(
            color: selected ? colors.border : Colors.transparent,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm + 1),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: stacked ? 4 : 6,
                vertical: stacked ? 8 : 10,
              ),
              child: stacked
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 17, color: fg),
                        const SizedBox(height: 3),
                        labelText,
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: 16, color: fg),
                        const SizedBox(width: 5),
                        Flexible(child: labelText),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TransportSelector extends StatelessWidget {
  const _TransportSelector({required this.mode, required this.onChanged});

  final LiveTransportMode mode;
  final ValueChanged<LiveTransportMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          for (final m in LiveTransportMode.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: m == mode,
                label: m == LiveTransportMode.webrtc
                    ? 'Transport WebRTC v1beta'
                    : 'Transport WebSocket',
                excludeSemantics: true,
                onTap: () => onChanged(m),
                child: AnimatedContainer(
                  duration: reduced ? Duration.zero : AppMotion.micro,
                  curve: AppMotion.emphasized,
                  constraints: const BoxConstraints(minHeight: 48),
                  decoration: BoxDecoration(
                    color: m == mode ? colors.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.sm + 1),
                    border: Border.all(
                      color: m == mode ? colors.border : Colors.transparent,
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadius.sm + 1),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onChanged(m),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Center(
                          child: Text(
                            m == LiveTransportMode.webrtc
                                ? 'WebRTC (v1beta)'
                                : 'WebSocket',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label.copyWith(
                              color: m == mode ? colors.ink : colors.inkSoft,
                              fontSize: 12.5,
                              fontWeight: m == mode
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DataProfileSelector extends StatelessWidget {
  const _DataProfileSelector({required this.profile, required this.onChanged});

  final NetworkDataProfile profile;
  final ValueChanged<NetworkDataProfile> onChanged;

  Widget _buildOption(
    BuildContext context,
    NetworkDataProfile p,
    AppColors colors,
    bool reduced,
  ) {
    final selected = p == profile;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Profil réseau ${p.label}',
        excludeSemantics: true,
        onTap: () => onChanged(p),
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : AppMotion.micro,
          curve: AppMotion.emphasized,
          constraints: const BoxConstraints(minHeight: 42),
          decoration: BoxDecoration(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm + 1),
            border: Border.all(
              color: selected ? colors.border : Colors.transparent,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm + 1),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onChanged(p),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Center(
                  child: Text(
                    p.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(
                      color: selected ? colors.ink : colors.inkSoft,
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        children: [
          Row(
            children: [
              _buildOption(context, NetworkDataProfile.balanced, colors, reduced),
              const SizedBox(width: 3),
              _buildOption(context, NetworkDataProfile.dataSaver, colors, reduced),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              _buildOption(
                context,
                NetworkDataProfile.extremeEconomy,
                colors,
                reduced,
              ),
              const SizedBox(width: 3),
              _buildOption(
                context,
                NetworkDataProfile.highQuality,
                colors,
                reduced,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow(this.label, this.value, {this.numeric = false});

  final String label;
  final String value;
  final bool numeric;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: AppText.bodySmall.copyWith(color: colors.inkSoft),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: (numeric ? AppText.mono : AppText.bodySmall).copyWith(
                color: colors.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
