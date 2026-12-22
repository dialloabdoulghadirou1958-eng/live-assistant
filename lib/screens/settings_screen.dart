import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_session_manager.dart';
import '../services/user_settings.dart';
import '../widgets/brand_mark.dart';
import '../widgets/gradient_button.dart';

/// Paramètres « Éclat » : en-tête en verre lumineux, cartes prismatiques et
/// feuilles modales pour la voix, la langue et le thème.
///
/// Toute la logique de réglages reste inchangée (test réel de la clé, stockage
/// sécurisé, suppression confirmée, instruction système, thème).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings, this.manager});

  final UserSettings settings;

  /// Gestionnaire de session optionnel pour afficher les métriques techniques
  /// non sensibles (latences, reconnexions, reprise de session).
  final LiveSessionManager? manager;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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

    return Scaffold(
      backgroundColor: colors.background,
      body: AuroraBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _SettingsTopBar(onBack: () => Navigator.of(context).maybePop()),
              Expanded(
                child: ListenableBuilder(
                  listenable: settings,
                  builder: (context, _) {
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 40),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const _Intro(),
                                const _SectionLabel('Clé API'),
                                _buildKeyCard(colors),
                                const SizedBox(height: 22),
                                const _SectionLabel('Voix & langue'),
                                _buildVoiceCard(colors),
                                const SizedBox(height: 22),
                                const _SectionLabel('Modèle'),
                                _buildModelCard(colors),
                                const SizedBox(height: 22),
                                const _SectionLabel('Thème'),
                                _buildThemeCard(colors),
                                const SizedBox(height: 22),
                                const _SectionLabel('Instruction système'),
                                _buildInstructionCard(colors),
                                if (widget.manager != null) ...[
                                  const SizedBox(height: 22),
                                  const _SectionLabel('Diagnostic de session'),
                                  _buildDiagnosticsCard(
                                    colors,
                                    widget.manager!,
                                  ),
                                ],
                                const SizedBox(height: 22),
                                const _SectionLabel('À propos'),
                                _buildAboutCard(colors),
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
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Clé API
  // ---------------------------------------------------------------------

  Widget _buildKeyCard(AppColors colors) {
    final hasKey = settings.hasApiKey;
    final feedbackColor = _keyFeedbackOk == true
        ? colors.success
        : _keyFeedbackOk == false
        ? colors.error
        : colors.inkSoft;
    final feedbackIcon = _keyFeedbackOk == true
        ? Icons.check_circle_rounded
        : _keyFeedbackOk == false
        ? Icons.error_outline_rounded
        : Icons.info_outline_rounded;

    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.all(16),
      shadow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _IconTile(
                icon: Icons.key_rounded,
                color: colors.accent,
                background: colors.accentSoft,
                borderColor: colors.accent.withValues(alpha: 0.16),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        'Clé API Gemini',
                        style: AppText.title.copyWith(
                          color: colors.ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasKey
                          ? 'Enregistrée dans le stockage sécurisé'
                          : 'Aucune clé enregistrée pour le moment',
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkSoft,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusBadge(active: hasKey),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _keyController,
            obscureText: _obscureKey,
            // Clé API : hors du champ autofill / gestionnaire de mots de passe
            // du navigateur (`null` désactive l'intégration).
            autofillHints: null,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            style: AppText.input.copyWith(
              color: colors.ink,
              letterSpacing: _obscureKey ? 1.6 : 0.1,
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
                icon: Icon(
                  _obscureKey
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              GradientButton(
                onPressed: settings.testingKey
                    ? null
                    : () => _saveAndTest(settings),
                loading: settings.testingKey,
                label: 'Enregistrer et tester',
                icon: Icons.verified_outlined,
                height: 50,
                expand: false,
              ),
              if (hasKey)
                RoundIconButton(
                  icon: Icons.delete_outline_rounded,
                  tooltip: 'Supprimer la clé',
                  onPressed: () => _deleteKey(settings),
                  foreground: colors.error,
                  background: colors.errorSoft,
                  borderColor: colors.error.withValues(alpha: 0.22),
                  size: 50,
                  iconSize: 21,
                ),
            ],
          ),
          if (_keyFeedback != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(feedbackIcon, size: 16, color: feedbackColor),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      _keyFeedback!,
                      style: AppText.bodySmall.copyWith(
                        fontSize: 12.5,
                        color: feedbackColor,
                        fontWeight: FontWeight.w600,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hasKey) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 14,
                      color: colors.inkSoft,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Une clé est enregistrée dans le stockage sécurisé de '
                      'l\u2019appareil. Elle reste extractible par une '
                      'personne ayant un accès physique à l\u2019appareil : '
                      'cette app est strictement personnelle.',
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkSoft,
                        fontSize: 11.8,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Voix & langue
  // ---------------------------------------------------------------------

  Widget _buildVoiceCard(AppColors colors) {
    final voiceName =
        UserSettings.knownVoices[settings.voice] ?? settings.voice;
    final voiceTone = UserSettings.knownVoices[settings.voice];
    final languageName =
        UserSettings.languages[settings.language] ?? settings.language;

    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      shadow: true,
      child: Column(
        children: [
          _NavRow(
            icon: Icons.graphic_eq_rounded,
            iconColor: colors.accent,
            iconBackground: colors.accentSoft,
            title: 'Voix de Gemini',
            value: voiceTone == null
                ? voiceName
                : '${settings.voice} · $voiceTone',
            onTap: () => _pickFromSheet<String>(
              title: 'Choisir une voix',
              icon: Icons.graphic_eq_rounded,
              values: UserSettings.knownVoices.keys.toList(),
              label: (v) => v,
              subtitle: (v) => UserSettings.knownVoices[v] ?? '',
              selected: settings.voice,
              onSelect: (v) async => settings.setVoice(v),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: SoftDivider(),
          ),
          _NavRow(
            icon: Icons.translate_rounded,
            iconColor: colors.ink,
            iconBackground: colors.surfaceRaised,
            iconBorder: colors.border,
            title: 'Langue principale',
            value: languageName,
            onTap: () => _pickFromSheet<String>(
              title: 'Choisir une langue',
              icon: Icons.translate_rounded,
              values: UserSettings.languages.keys.toList(),
              label: (v) => UserSettings.languages[v] ?? v,
              subtitle: (v) => v,
              selected: settings.language,
              onSelect: (v) async => settings.setLanguage(v),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Modèle
  // ---------------------------------------------------------------------

  Widget _buildModelCard(AppColors colors) {
    final modelName = UserSettings.knownModels[settings.model] ?? settings.model;
    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      shadow: true,
      child: _NavRow(
        icon: Icons.auto_awesome_rounded,
        iconColor: colors.accent,
        iconBackground: colors.accentSoft,
        title: 'Modèle Gemini Live',
        value: '${settings.model} · $modelName',
        onTap: () => _pickFromSheet<String>(
          title: 'Choisir un modèle',
          icon: Icons.auto_awesome_rounded,
          values: UserSettings.knownModels.keys.toList(),
          label: (v) => v,
          subtitle: (v) => UserSettings.knownModels[v] ?? '',
          selected: settings.model,
          onSelect: (v) async => settings.setModel(v),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Thème
  // ---------------------------------------------------------------------

  Widget _buildThemeCard(AppColors colors) {
    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.all(14),
      shadow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _IconTile(
                icon: Icons.contrast_rounded,
                color: colors.ink,
                background: colors.surfaceRaised,
                borderColor: colors.border,
                size: 38,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Affichage',
                      style: AppText.title.copyWith(
                        color: colors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Comme votre téléphone, ou selon votre choix.',
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkSoft,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _ThemeSelector(
            mode: settings.themeMode,
            onChanged: (m) => settings.setThemeMode(m),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Instruction système
  // ---------------------------------------------------------------------

  Widget _buildInstructionCard(AppColors colors) {
    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.all(16),
      shadow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _IconTile(
                icon: Icons.edit_note_rounded,
                color: colors.ink,
                background: colors.surfaceRaised,
                borderColor: colors.border,
                size: 38,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personnalité de Gemini',
                      style: AppText.title.copyWith(
                        color: colors.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Définissez le ton et le cadre de ses réponses.',
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkSoft,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _instructionController,
            maxLines: 5,
            minLines: 3,
            style: AppText.body.copyWith(
              color: colors.ink,
              fontSize: 14,
              height: 1.45,
            ),
            cursorColor: colors.accent,
            decoration: InputDecoration(
              hintText: 'Instruction système personnalisée…',
              hintStyle: AppText.body.copyWith(
                color: colors.inkMuted,
                fontSize: 14,
              ),
              contentPadding: const EdgeInsets.all(14),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: _applyInstruction,
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Appliquer'),
              style: OutlinedButton.styleFrom(
                backgroundColor: colors.surfaceRaised,
                foregroundColor: colors.ink,
                side: BorderSide(color: colors.borderStrong),
                minimumSize: const Size(48, 46),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Diagnostic de session (métriques techniques non sensibles)
  // ---------------------------------------------------------------------

  Widget _buildDiagnosticsCard(AppColors colors, LiveSessionManager manager) {
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final metrics = manager.connectionMetrics;
        final stateLabel = manager.isReconnecting
            ? 'Reconnexion (${manager.reconnectAttempt}/${manager.maxReconnectAttempts})'
            : switch (manager.uiState) {
                LiveSessionUiState.disconnected => 'Prête (inactive)',
                LiveSessionUiState.connecting => 'Connexion en cours',
                LiveSessionUiState.listening => 'Connectée · écoute',
                LiveSessionUiState.modelSpeaking => 'Connectée · réponse',
                LiveSessionUiState.error => 'Erreur de session',
              };
        final setupMs = metrics?.lastSetupLatencyMs;
        final ttfaMs = metrics?.lastTtfaMs;
        final reconnects = metrics == null
            ? '0 / 0'
            : '${metrics.reconnectSuccesses} / ${metrics.reconnectAttempts}';
        final stability = metrics == null
            ? '—'
            : '${metrics.stabilityScore.toStringAsFixed(0)} / 100';
        final errors = metrics?.connectFailures ?? 0;

        return AuroraPanel(
          radius: 26,
          padding: const EdgeInsets.all(16),
          shadow: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DiagnosticRow('Transport', LiveSessionManager.transportLabel),
              const SoftDivider(),
              _DiagnosticRow('État', stateLabel),
              const SoftDivider(),
              _DiagnosticRow(
                'Reprise de session',
                manager.isSessionResumable ? 'Handle disponible' : 'En attente',
              ),
              const SoftDivider(),
              _DiagnosticRow(
                'Temps de connexion',
                setupMs == null ? '—' : '${setupMs.round()} ms',
              ),
              const SoftDivider(),
              _DiagnosticRow(
                'Premier audio (TTFA)',
                ttfaMs == null ? '—' : '${ttfaMs.round()} ms',
              ),
              const SoftDivider(),
              _DiagnosticRow('Reconnexions', reconnects),
              const SoftDivider(),
              _DiagnosticRow('Échecs connexion', '$errors'),
              const SoftDivider(),
              _DiagnosticRow('Score stabilité', stability),
              const SizedBox(height: 10),
              Text(
                'Métriques locales uniquement : aucune clé API, URL ni '
                'conversation n’est journalisée.',
                style: AppText.caption.copyWith(
                  color: colors.inkMuted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------
  // À propos
  // ---------------------------------------------------------------------

  Widget _buildAboutCard(AppColors colors) {
    return AuroraPanel(
      radius: 26,
      padding: const EdgeInsets.all(16),
      shadow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BrandMark(size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Live Assistant',
                      style: AppText.title.copyWith(
                        color: colors.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Version 1.0.0 · Application personnelle',
                      style: AppText.bodySmall.copyWith(
                        color: colors.inkSoft,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Conversation vocale directe avec Google Gemini Live '
            '(${settings.model}) via WebSocket, sans backend personnel. La '
            'clé API reste sur votre appareil, dans flutter_secure_storage.',
            style: AppText.bodySmall.copyWith(
              color: colors.inkSoft,
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _InfoChip('Sans backend'),
              _InfoChip('Micro direct'),
              _InfoChip('Stockage sécurisé'),
            ],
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
          icon: Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.errorSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.delete_outline_rounded,
              color: colors.error,
              size: 25,
            ),
          ),
          title: Text(
            'Supprimer la clé ?',
            textAlign: TextAlign.center,
            style: AppText.headline.copyWith(color: colors.ink, fontSize: 28),
          ),
          content: Text(
            'La clé API sera retirée du stockage sécurisé. Vous devrez en '
            'saisir une nouvelle pour utiliser la conversation vocale.',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(
              color: colors.inkSoft,
              fontSize: 14.5,
              height: 1.5,
            ),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: FilledButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.isDark ? colors.onAccent : Colors.white,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text('Supprimer'),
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
    required IconData icon,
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
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.74;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
                  child: Text(
                    title,
                    style: AppText.headline.copyWith(
                      color: colors.ink,
                      fontSize: 30,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    itemCount: values.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final v = values[i];
                      final isSelected = v == selected;
                      final sub = subtitle(v);
                      return Material(
                        color: isSelected
                            ? colors.accentSoft
                            : colors.surfaceRaised.withValues(alpha: 0.62),
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(context, v),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? colors.accent.withValues(alpha: 0.14)
                                        : colors.surface,
                                    border: Border.all(
                                      color: isSelected
                                          ? colors.accent.withValues(
                                              alpha: 0.28,
                                            )
                                          : colors.border,
                                    ),
                                  ),
                                  child: Icon(
                                    icon,
                                    size: 18,
                                    color: isSelected
                                        ? colors.accent
                                        : colors.inkSoft,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        label(v),
                                        style: AppText.title.copyWith(
                                          color: colors.ink,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if (sub.isNotEmpty &&
                                          sub != label(v)) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          sub,
                                          style: AppText.bodySmall.copyWith(
                                            color: colors.inkSoft,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isSelected)
                                  Container(
                                    width: 26,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: colors.auroraGradient,
                                    ),
                                    child: Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: colors.onAccent,
                                    ),
                                  )
                                else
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
// En-tête et éléments partagés
// ---------------------------------------------------------------------------

class _SettingsTopBar extends StatelessWidget {
  const _SettingsTopBar({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      height: 64,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 752),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                RoundIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Retour',
                  onPressed: onBack,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LIVE ASSISTANT',
                        style: AppText.eyebrow.copyWith(
                          color: colors.inkMuted,
                          fontSize: 9.5,
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Paramètres',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.screenTitle.copyWith(
                          color: colors.ink,
                          fontSize: 22,
                        ),
                      ),
                    ],
                  ),
                ),
                const BrandMark(size: 26),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Votre assistant, '),
                TextSpan(
                  text: 'à votre façon',
                  style: AppText.displayItalic.copyWith(
                    fontSize: 28,
                    color: colors.accent,
                  ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
            style: AppText.headline.copyWith(
              color: colors.ink,
              fontSize: 28,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Clé, voix et préférences restent sur cet appareil.',
            style: AppText.bodySmall.copyWith(
              color: colors.inkSoft,
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.accent,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label.toUpperCase(),
            style: AppText.eyebrow.copyWith(
              color: colors.inkSoft,
              fontSize: 10,
              letterSpacing: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({
    required this.icon,
    required this.color,
    required this.background,
    this.borderColor,
    this.size = 40,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final Color? borderColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: borderColor ?? Colors.transparent),
      ),
      child: Icon(icon, size: size * 0.47, color: color),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final fg = active ? colors.success : colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: active ? colors.successSoft : colors.accentSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active)
            Icon(Icons.check_rounded, size: 13, color: fg)
          else
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(shape: BoxShape.circle, color: fg),
            ),
          const SizedBox(width: 4),
          Text(
            active ? 'Active' : 'Requise',
            style: AppText.caption.copyWith(
              color: fg,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    this.iconBorder,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final Color? iconBorder;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 66),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                _IconTile(
                  icon: icon,
                  color: iconColor,
                  background: iconBackground,
                  borderColor: iconBorder,
                  size: 38,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AppText.title.copyWith(
                          color: colors.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        value,
                        style: AppText.bodySmall.copyWith(
                          color: colors.inkSoft,
                          fontSize: 12.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 21,
                  color: colors.inkMuted,
                ),
              ],
            ),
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
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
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
    final (icon, label) = switch (mode) {
      ThemeMode.system => (Icons.brightness_auto_outlined, 'Auto'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Clair'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Sombre'),
    };
    final fg = selected ? colors.onAccent : colors.inkSoft;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Thème $label',
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: AppMotion.micro,
          curve: AppMotion.emphasized,
          constraints: const BoxConstraints(minHeight: 46),
          decoration: BoxDecoration(
            gradient: selected ? colors.auroraGradient : null,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              if (selected)
                BoxShadow(
                  color: colors.accentBright.withValues(
                    alpha: colors.isDark ? 0.28 : 0.22,
                  ),
                  blurRadius: 14,
                  spreadRadius: -4,
                  offset: const Offset(0, 6),
                ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodySmall.copyWith(
                          color: fg,
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceRaised,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 4,
            height: 4,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.accent,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppText.caption.copyWith(
              color: colors.inkSoft,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppText.bodySmall.copyWith(
                color: colors.inkSoft,
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodySmall.copyWith(
                color: colors.ink,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
