import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_session_manager.dart';
import '../services/user_settings.dart';
import '../widgets/brand_mark.dart';
import '../widgets/studio_button.dart';

/// Settings screen for "Diapason".
///
/// Reorganized by user priority:
/// 1. Voix et langue
/// 2. Modèle et personnalité (includes reset to default instruction)
/// 3. Apparence (System / Light / Dark)
/// 4. Clé API (real validation, masked input, confirmed removal)
/// 5. Diagnostic de session (tabular metrics, shown when manager is provided)
/// 6. À propos (unboxed metadata separated by middots)
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings, this.manager});

  final UserSettings settings;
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
      body: StudioBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _SettingsTopBar(onBack: () => Navigator.of(context).maybePop()),
              const HairlineDivider(),
              Expanded(
                child: ListenableBuilder(
                  listenable: settings,
                  builder: (context, _) {
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.lg,
                        AppSpace.xl,
                        AppSpace.lg,
                        AppSpace.hero,
                      ),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const StudioSectionHeader(
                                  title: 'Voix et langue',
                                ),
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
                                    description:
                                        'Mesures locales non sensibles.',
                                  ),
                                  _buildDiagnosticsGroup(
                                    colors,
                                    widget.manager!,
                                  ),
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
        ),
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
            textInputAction: TextInputAction.done,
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

        return StudioSurface(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DiagnosticRow('Transport', LiveSessionManager.transportLabel),
              const HairlineDivider(),
              _DiagnosticRow('État', stateLabel),
              const HairlineDivider(),
              _DiagnosticRow(
                'Reprise de session',
                manager.isSessionResumable ? 'Handle disponible' : 'En attente',
              ),
              const HairlineDivider(),
              _DiagnosticRow(
                'Temps de connexion',
                setupMs == null ? '—' : '${setupMs.round()} ms',
                numeric: true,
              ),
              const HairlineDivider(),
              _DiagnosticRow(
                'Premier audio (TTFA)',
                ttfaMs == null ? '—' : '${ttfaMs.round()} ms',
                numeric: true,
              ),
              const HairlineDivider(),
              _DiagnosticRow('Reconnexions', reconnects, numeric: true),
              const HairlineDivider(),
              _DiagnosticRow('Échecs connexion', '$errors', numeric: true),
              const HairlineDivider(),
              _DiagnosticRow('Stabilité', stability, numeric: true),
            ],
          ),
        );
      },
    );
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
            'Conversation vocale temps réel directe avec Google Gemini Live '
            '(${settings.model}) via WebSocket, sans backend personnel.',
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
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.72;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.xxl,
                    0,
                    AppSpace.xxl,
                    AppSpace.md,
                  ),
                  child: Text(
                    title,
                    style: AppText.headline.copyWith(
                      color: colors.ink,
                      fontSize: 28,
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
  const _SettingsTopBar({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SizedBox(
      height: 60,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 672),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
            child: Row(
              children: [
                StudioIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Retour',
                  semanticLabel: 'Retour à l’accueil',
                  onPressed: onBack,
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    'Paramètres',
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
    final (icon, label) = switch (mode) {
      ThemeMode.system => (Icons.brightness_auto_outlined, 'Système'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Clair'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Sombre'),
    };
    final fg = selected ? colors.ink : colors.inkSoft;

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
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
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
                      style: AppText.label.copyWith(
                        color: fg,
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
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
        children: [
          Expanded(
            child: Text(
              label,
              style: AppText.bodySmall.copyWith(color: colors.inkSoft),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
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
