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
import 'settings_screen.dart';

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

  void _openSettings() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(settings: widget.settings),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: true,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: StudioBackdrop(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 900;
                final narrow = constraints.maxWidth < 360;
                final compact = constraints.maxHeight < 700;
                final veryCompact = constraints.maxHeight < 580;
                final hPad = wide ? 48.0 : (narrow ? AppSpace.lg : AppSpace.xl);
                final vPad = wide
                    ? 40.0
                    : (compact ? AppSpace.sm : AppSpace.lg);
                final form = _KeyForm(
                  controller: _controller,
                  obscure: _obscure,
                  compact: narrow || veryCompact,
                  onToggleObscure: () => setState(() => _obscure = !_obscure),
                  onSubmit: _save,
                  testing: _testing,
                  error: _error,
                );

                // On mobile, compute vertical spacing so the form sits naturally
                // in the thumb zone while remaining scrollable with the keyboard.
                final topGap = wide
                    ? 56.0
                    : (veryCompact ? AppSpace.xs : (compact ? 18.0 : 32.0));
                final middleGap = veryCompact
                    ? AppSpace.sm
                    : (compact ? AppSpace.lg : AppSpace.section);

                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(
                    horizontal: hPad,
                    vertical: vPad,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - vPad * 2).clamp(
                        0.0,
                        double.infinity,
                      ),
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: wide ? 980 : 440),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisAlignment: wide
                              ? MainAxisAlignment.center
                              : MainAxisAlignment.start,
                          children: [
                            AppMotion.staggered(
                              index: 0,
                              child: _BrandHeader(
                                onOpenSettings: _openSettings,
                              ),
                            ),
                            SizedBox(height: topGap),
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
                                child: _HeroContent(
                                  wide: false,
                                  compact: compact,
                                  narrow: narrow,
                                  veryCompact: veryCompact,
                                ),
                              ),
                              SizedBox(height: middleGap),
                              AppMotion.staggered(index: 2, child: form),
                              if (!compact) const SizedBox(height: AppSpace.lg),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.onOpenSettings});

  final VoidCallback onOpenSettings;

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
        Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.full),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onOpenSettings,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm,
                vertical: AppSpace.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune_rounded, size: 15, color: colors.inkSoft),
                  const SizedBox(width: 4),
                  Text(
                    'Paramètres',
                    style: AppText.caption.copyWith(
                      color: colors.inkSoft,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroContent extends StatelessWidget {
  const _HeroContent({
    required this.wide,
    this.compact = false,
    this.narrow = false,
    this.veryCompact = false,
  });

  final bool wide;
  final bool compact;
  final bool narrow;
  final bool veryCompact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final textAlign = wide ? TextAlign.left : TextAlign.center;
    final titleSize = wide
        ? 56.0
        : (veryCompact ? 34.0 : (compact || narrow ? 38.0 : 46.0));
    final orbSize = wide
        ? 156.0
        : (veryCompact ? 80.0 : (compact || narrow ? 114.0 : 136.0));

    return Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceOrb(
          state: LiveSessionUiState.disconnected,
          size: orbSize,
          enableIdleMotion: true,
        ),
        SizedBox(
          height: veryCompact
              ? AppSpace.xs
              : (compact ? AppSpace.md : AppSpace.xl),
        ),
        Text(
          geminiLiveModel,
          style: AppText.mono.copyWith(color: colors.accent, fontSize: 12.5),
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
        SizedBox(height: compact ? AppSpace.xs : AppSpace.md),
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
        if (wide) ...[
          const SizedBox(height: AppSpace.xxl),
          Container(width: 48, height: 1, color: colors.borderStrong),
          const SizedBox(height: AppSpace.md),
          Text(
            'Audio temps réel  ·  WebRTC / WebSocket  ·  Stockage sécurisé',
            style: AppText.caption.copyWith(
              color: colors.inkMuted,
              fontSize: 12,
            ),
          ),
        ],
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
    this.compact = false,
  });

  final TextEditingController controller;
  final bool obscure;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;
  final bool testing;
  final String? error;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return StudioSurface(
      radius: AppRadius.lg,
      padding: EdgeInsets.all(compact ? AppSpace.lg : AppSpace.xl),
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
          SizedBox(height: compact ? AppSpace.md : AppSpace.lg),
          TextField(
            controller: controller,
            obscureText: obscure,
            autofillHints: null,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.visiblePassword,
            textCapitalization: TextCapitalization.none,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 140),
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
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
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
          SizedBox(height: compact ? AppSpace.md : AppSpace.lg),
          StudioButton(
            onPressed: testing ? null : onSubmit,
            loading: testing,
            label: 'Commencer',
            icon: Icons.arrow_forward_rounded,
            height: 50,
          ),
          SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              'Clé disponible sur aistudio.google.com/apikey',
              textAlign: TextAlign.center,
              maxLines: 1,
              style: AppText.caption.copyWith(color: colors.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}
