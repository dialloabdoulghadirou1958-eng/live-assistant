import 'package:material_ui/material_ui.dart';

import '../app/atmosphere.dart';
import '../app/motion.dart';
import '../app/theme.dart';
import '../models/transcript_entry.dart' show LiveSessionUiState;
import '../services/live_connect_config.dart';
import '../services/user_settings.dart';
import '../widgets/brand_mark.dart';
import '../widgets/studio_button.dart';
import '../widgets/voice_orb.dart';

/// First-run API key configuration screen for "Diapason".
///
/// Validates the key with a real Google API request before storing it locally
/// via `flutter_secure_storage`. Clean editorial hierarchy on both narrow
/// phones and wide desktop/tablet viewports.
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
      if (mounted) setState(() => _testing = false);
    } else {
      setState(() {
        _testing = false;
        _error =
            'Clé invalide ou réseau indisponible. Vérifiez-la sur '
            'aistudio.google.com/apikey puis réessayez.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      body: StudioBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final compact = constraints.maxHeight < 700;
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
                  horizontal: wide ? 48 : AppSpace.xl,
                  vertical: wide ? 40 : (compact ? AppSpace.sm : AppSpace.lg),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 980 : 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppMotion.staggered(
                          index: 0,
                          child: const _BrandHeader(),
                        ),
                        SizedBox(height: wide ? 48 : (compact ? 12 : 24)),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: AppMotion.staggered(
                                  index: 1,
                                  child: const _HeroContent(wide: true),
                                ),
                              ),
                              const SizedBox(width: 56),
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
                            child: _HeroContent(wide: false, compact: compact),
                          ),
                          SizedBox(
                            height: compact ? AppSpace.lg : AppSpace.xxl,
                          ),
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
        Text(
          'Configuration',
          style: AppText.caption.copyWith(color: colors.inkMuted),
        ),
      ],
    );
  }
}

class _HeroContent extends StatelessWidget {
  const _HeroContent({required this.wide, this.compact = false});

  final bool wide;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final textAlign = wide ? TextAlign.left : TextAlign.center;
    final titleSize = wide ? 56.0 : (compact ? 38.0 : 46.0);

    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceOrb(
          state: LiveSessionUiState.disconnected,
          size: wide ? 156 : (compact ? 112 : 140),
        ),
        SizedBox(height: compact ? AppSpace.md : AppSpace.xl),
        Text(
          geminiLiveModel,
          style: AppText.mono.copyWith(
            color: colors.accent,
            fontSize: 12.5,
          ),
        ),
        SizedBox(height: compact ? AppSpace.xs : AppSpace.sm),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'Parlez.\nGemini ',
                style: AppText.display.copyWith(
                  fontSize: titleSize,
                  color: colors.ink,
                ),
              ),
              TextSpan(
                text: 'écoute.',
                style: AppText.displayItalic.copyWith(
                  fontSize: titleSize,
                  color: colors.accent,
                ),
              ),
            ],
          ),
          textAlign: textAlign,
        ),
        SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(
            'Une conversation vocale en temps réel, directement depuis votre '
            'appareil, sans serveur intermédiaire.',
            textAlign: textAlign,
            style: AppText.body.copyWith(
              color: colors.inkSoft,
              fontSize: compact ? 13.5 : 15,
              height: 1.5,
            ),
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

    return StudioSurface(
      radius: AppRadius.lg,
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Clé API Gemini',
            style: AppText.title.copyWith(color: colors.ink, fontSize: 16),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            'Stockée uniquement sur cet appareil et transmise directement à '
            'Google.',
            style: AppText.bodySmall.copyWith(color: colors.inkSoft),
          ),
          const SizedBox(height: AppSpace.lg),
          TextField(
            controller: controller,
            obscureText: obscure,
            autofillHints: null,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            style: AppText.input.copyWith(
              color: colors.ink,
              letterSpacing: obscure ? 1.4 : 0.0,
            ),
            cursorColor: colors.accent,
            onSubmitted: (_) {
              if (!testing) onSubmit();
            },
            decoration: InputDecoration(
              hintText: 'AIza…',
              prefixIcon: const Icon(Icons.key_rounded, size: 18),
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
          if (error != null) ...[
            const SizedBox(height: AppSpace.md),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(
                      Icons.error_outline_rounded,
                      size: 16,
                      color: colors.error,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      error!,
                      style: AppText.bodySmall.copyWith(
                        color: colors.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          StudioButton(
            onPressed: testing ? null : onSubmit,
            loading: testing,
            label: 'Commencer',
            icon: Icons.arrow_forward_rounded,
            height: 50,
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            'Clé disponible sur aistudio.google.com/apikey',
            textAlign: TextAlign.center,
            style: AppText.caption.copyWith(color: colors.inkMuted),
          ),
        ],
      ),
    );
  }
}
