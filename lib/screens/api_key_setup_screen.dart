import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_connect_config.dart';
import '../services/user_settings.dart';
import '../widgets/brand_mark.dart';
import '../widgets/gradient_button.dart';
import '../widgets/voice_orb.dart';

/// Premier lancement « Éclat » : une orbe-audio spectrale, une promesse
/// éditoriale, puis une carte en verre lumineux pour confier sa clé API.
///
/// La validation reste réelle (requête Google) et la clé n'est écrite dans le
/// stockage sécurisé qu'après succès. Le champ désactive l'autofill.
class ApiKeySetupScreen extends StatefulWidget {
  const ApiKeySetupScreen({super.key, required this.settings});

  final UserSettings settings;

  @override
  State<ApiKeySetupScreen> createState() => _ApiKeySetupScreenState();
}

class _ApiKeySetupScreenState extends State<ApiKeySetupScreen> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _testing = false;
  String? _error;

  UserSettings get settings => widget.settings;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_testing) return;
    final key = _controller.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'Saisissez votre clé API Gemini.');
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
    });
    final ok = await settings.testApiKey(key);
    if (!mounted) return;
    if (ok) {
      await settings.setApiKey(key);
      // La navigation est gérée par le widget racine qui écoute settings.
      if (mounted) setState(() => _testing = false);
    } else {
      setState(() {
        _testing = false;
        _error =
            'Clé invalide ou réseau indisponible. Vérifiez la clé sur '
            'aistudio.google.com/apikey puis réessayez.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      body: AuroraBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final compact = constraints.maxHeight < 760;
              final form = _KeyForm(
                controller: _controller,
                obscure: _obscure,
                onToggleObscure: () => setState(() => _obscure = !_obscure),
                onSubmit: _save,
                testing: _testing,
                error: _error,
              );

              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: wide
                      ? 48
                      : (constraints.maxWidth < 360 ? 16 : 20),
                  vertical: wide ? 36 : (compact ? 10 : 18),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 1080 : 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppMotion.staggered(
                          index: 0,
                          child: const _BrandHeader(),
                        ),
                        SizedBox(height: wide ? 28 : (compact ? 4 : 12)),
                        if (wide)
                          Row(
                            children: [
                              Expanded(
                                child: AppMotion.staggered(
                                  index: 1,
                                  child: const _WideHero(),
                                ),
                              ),
                              const SizedBox(width: 44),
                              SizedBox(
                                width: 400,
                                child: AppMotion.staggered(
                                  index: 2,
                                  child: form,
                                ),
                              ),
                            ],
                          )
                        else ...[
                          AppMotion.staggered(
                            index: 1,
                            child: _MobileHero(compact: compact),
                          ),
                          SizedBox(height: compact ? 10 : 18),
                          AppMotion.staggered(index: 2, child: form),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        const BrandMark(size: 26),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            'Live Assistant',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.title.copyWith(
              color: colors.ink,
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.35,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.surfaceGlass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, size: 13, color: colors.inkSoft),
              const SizedBox(width: 5),
              Text(
                'Configuration',
                style: AppText.caption.copyWith(
                  color: colors.inkSoft,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModelChip extends StatelessWidget {
  const _ModelChip();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: colors.surfaceGlass,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 13, color: colors.accent),
            const SizedBox(width: 6),
            Text(
              geminiLiveModel,
              style: AppText.caption.copyWith(
                color: colors.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
              ),
            ),
            Container(
              width: 1,
              height: 11,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: colors.borderStrong,
            ),
            Text(
              'Temps réel',
              style: AppText.caption.copyWith(
                color: colors.inkSoft,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileHero extends StatelessWidget {
  const _MobileHero({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final titleSize = compact ? 40.0 : 48.0;
    final lead = AppText.display.copyWith(
      fontSize: titleSize,
      color: colors.ink,
    );
    final italic = AppText.displayItalic.copyWith(
      fontSize: titleSize,
      color: colors.accent,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: VoiceOrb(
            state: LiveSessionUiState.disconnected,
            size: compact ? 124 : 156,
          ),
        ),
        SizedBox(height: compact ? 2 : 6),
        const Center(child: _ModelChip()),
        SizedBox(height: compact ? 10 : 14),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'Parlez', style: lead),
              TextSpan(
                text: '.',
                style: lead.copyWith(color: colors.accent),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(height: 0.98),
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'Gemini ', style: lead),
              TextSpan(text: 'écoute', style: italic),
              TextSpan(
                text: '.',
                style: lead.copyWith(color: colors.accent),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.02),
        ),
        SizedBox(height: compact ? 8 : 12),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 330),
            child: Text(
              'Posez vos questions à voix haute. Gemini vous répond en temps '
              'réel, directement depuis votre téléphone.',
              textAlign: TextAlign.center,
              style: AppText.body.copyWith(
                color: colors.inkSoft,
                fontSize: compact ? 13.5 : 14.5,
                height: 1.45,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WideHero extends StatelessWidget {
  const _WideHero();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final titleSize = 58.0;
    final lead = AppText.display.copyWith(
      fontSize: titleSize,
      color: colors.ink,
    );
    final italic = AppText.displayItalic.copyWith(
      fontSize: titleSize,
      color: colors.accent,
    );
    return Row(
      children: [
        const VoiceOrb(state: LiveSessionUiState.disconnected, size: 168),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(width: 22, height: 1.4, color: colors.accent),
                  const SizedBox(width: 9),
                  Text(
                    'ASSISTANT VOCAL PERSONNEL',
                    style: AppText.eyebrow.copyWith(
                      color: colors.accent,
                      fontSize: 10.5,
                      letterSpacing: 1.5,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Parlez', style: lead),
                    TextSpan(
                      text: '.',
                      style: lead.copyWith(color: colors.accent),
                    ),
                  ],
                ),
                style: const TextStyle(height: 0.98),
              ),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Gemini ', style: lead),
                    TextSpan(text: 'écoute', style: italic),
                    TextSpan(
                      text: '.',
                      style: lead.copyWith(color: colors.accent),
                    ),
                  ],
                ),
                style: const TextStyle(height: 1.02),
              ),
              const SizedBox(height: 16),
              Text(
                'Posez vos questions à voix haute. Gemini vous répond en temps '
                'réel, directement depuis votre téléphone.',
                style: AppText.body.copyWith(
                  color: colors.inkSoft,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              const _ModelChip(),
            ],
          ),
        ),
      ],
    );
  }
}

class _KeyForm extends StatelessWidget {
  const _KeyForm({
    required this.controller,
    required this.obscure,
    required this.onToggleObscure,
    required this.onSubmit,
    required this.testing,
    required this.error,
  });

  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final bool testing;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AuroraPanel(
      blurred: true,
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Clé API Gemini',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label.copyWith(
                    color: colors.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.accent,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Requise',
                      style: AppText.caption.copyWith(
                        color: colors.accent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            obscureText: obscure,
            // Clé API : hors du champ autofill / gestionnaire de mots de
            // passe du navigateur (`null` désactive l'intégration).
            autofillHints: null,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            style: AppText.input.copyWith(
              color: colors.ink,
              letterSpacing: obscure ? 1.6 : 0.1,
            ),
            cursorColor: colors.accent,
            onSubmitted: (_) {
              if (!testing) onSubmit();
            },
            decoration: InputDecoration(
              hintText: 'AIza…',
              hintStyle: AppText.input.copyWith(
                color: colors.inkMuted,
                fontWeight: FontWeight.w400,
                letterSpacing: 0.2,
              ),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 14, right: 10),
                child: Icon(
                  Icons.key_rounded,
                  size: 18,
                  color: colors.inkMuted,
                ),
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 42,
                minHeight: 24,
              ),
              suffixIcon: IconButton(
                tooltip: obscure ? 'Afficher la clé' : 'Masquer la clé',
                onPressed: onToggleObscure,
                icon: Icon(
                  obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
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
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Stockée uniquement sur cet appareil (stockage sécurisé), '
                  'transmise uniquement à Google.',
                  style: AppText.bodySmall.copyWith(
                    color: colors.inkSoft,
                    fontSize: 11.8,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.errorSoft,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: colors.error.withValues(alpha: 0.22),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: colors.error,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        error!,
                        style: AppText.bodySmall.copyWith(
                          color: colors.error,
                          fontSize: 12.2,
                          fontWeight: FontWeight.w600,
                          height: 1.38,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          GradientButton(
            onPressed: testing ? null : onSubmit,
            loading: testing,
            label: 'Commencer',
            icon: Icons.arrow_forward_rounded,
            height: 52,
          ),
          const SizedBox(height: 12),
          Text(
            'Obtenir une clé sur aistudio.google.com/apikey',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(
              color: colors.inkMuted,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
