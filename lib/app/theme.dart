import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Familles embarquées (SIL Open Font License, voir assets/fonts/OFL-*.txt).
abstract final class AppFonts {
  static const display = 'InstrumentSerif';
  static const sans = 'PlusJakartaSans';
}

/// Styles partagés de la direction « Éclat ».
///
/// Les styles ne fixent pas de couleur : chaque texte reçoit la sienne depuis
/// [AppColors] pour rester lisible en clair comme en sombre.
abstract final class AppText {
  static const display = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 60,
    height: 0.95,
    letterSpacing: -0.8,
    fontWeight: FontWeight.w400,
  );

  static const displayItalic = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 60,
    height: 0.98,
    letterSpacing: -0.5,
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w400,
  );

  static const headline = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 34,
    height: 1.05,
    letterSpacing: -0.4,
    fontWeight: FontWeight.w400,
  );

  static const screenTitle = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 26,
    height: 1.15,
    letterSpacing: -0.8,
    fontWeight: FontWeight.w700,
  );

  static const title = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 16,
    height: 1.3,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w600,
  );

  static const body = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15.5,
    height: 1.5,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w400,
  );

  static const bodySmall = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 13,
    height: 1.45,
    fontWeight: FontWeight.w400,
  );

  static const label = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 13.5,
    height: 1.3,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w600,
  );

  static const eyebrow = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 10.5,
    height: 1.2,
    letterSpacing: 1.7,
    fontWeight: FontWeight.w700,
  );

  static const button = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15.5,
    height: 1.2,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w700,
  );

  static const caption = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 11.5,
    height: 1.3,
    letterSpacing: 0.1,
    fontWeight: FontWeight.w500,
  );

  static const input = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15,
    height: 1.4,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w500,
  );
}

/// Tokens sémantiques du thème « Éclat ».
///
/// Une nuit cosmique en mode sombre, une porcelaine lilas en mode clair ; un
/// prisme cyan → périanthère → rose porte l'énergie vocale, réchauffé en or
/// et abricot quand Gemini parle. Tous les textes respectent un contraste
/// WCAG AA sur leur fond cible.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.backgroundAlt,
    required this.surface,
    required this.surfaceGlass,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkSoft,
    required this.inkMuted,
    required this.accent,
    required this.accentBright,
    required this.spectrumMid,
    required this.accentAlt,
    required this.gold,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.error,
    required this.errorSoft,
    required this.shadow,
    required this.scrim,
    required this.brightness,
  });

  /// Fond général de l'application.
  final Color background;

  /// Second ton du fond, utilisé par les dégradés et voiles.
  final Color backgroundAlt;

  /// Surface solide (fiches, feuilles modales).
  final Color surface;

  /// Surface translucide (verre dépoli, cartes, bulles).
  final Color surfaceGlass;

  /// Surface haute (champs de saisie, tuiles d'icône).
  final Color surfaceRaised;

  final Color border;
  final Color borderStrong;

  final Color ink;
  final Color inkSoft;
  final Color inkMuted;

  /// Accent lisible utilisé pour le texte et les icônes.
  final Color accent;

  /// Première couleur du prisme vocal (cyan lumineux).
  final Color accentBright;

  /// Cœur du prisme vocal (périanthère électrique).
  final Color spectrumMid;

  /// Fin du prisme vocal (rose aura).
  final Color accentAlt;

  /// Or solaire, utilisé quand Gemini répond et pour les accents chauds.
  final Color gold;

  /// Encre sombre posée sur le prisme (contraste > 5:1).
  final Color onAccent;

  /// Teinte douce de l'accent (badges, tuiles, sélection).
  final Color accentSoft;

  final Color success;
  final Color successSoft;
  final Color error;
  final Color errorSoft;

  /// Couleur des ombres portées douces.
  final Color shadow;

  /// Voile des feuilles modales / dialogues.
  final Color scrim;

  final Brightness brightness;

  bool get isDark => brightness == Brightness.dark;

  /// Dégradé signature : cyan → périanthère → rose.
  LinearGradient get auroraGradient => LinearGradient(
    colors: [accentBright, spectrumMid, accentAlt],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Dégradé signature à l'horizontale (jauges, filets, soulignements).
  LinearGradient get auroraLine =>
      LinearGradient(colors: [accentBright, spectrumMid, accentAlt]);

  /// Dégradé chaleureux quand la voix de Gemini est active.
  LinearGradient get warmGradient => LinearGradient(
    colors: [gold, const Color(0xFFFF9B73), accentAlt],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Dégradé lisible pour les grands titres en texte plein.
  LinearGradient get spectrumTextGradient => isDark
      ? LinearGradient(
          colors: [accentBright, spectrumMid, accentAlt],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        )
      : const LinearGradient(
          colors: [Color(0xFF4C3FE0), Color(0xFF8A3CF5), Color(0xFFD13C8F)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        );

  static const light = AppColors(
    background: Color(0xFFF4F2FC),
    backgroundAlt: Color(0xFFEAE7FB),
    surface: Color(0xFFFFFFFF),
    surfaceGlass: Color(0xE8FFFFFF),
    surfaceRaised: Color(0xFFEEEBF9),
    border: Color(0x1F2A2466),
    borderStrong: Color(0x3D2A2466),
    ink: Color(0xFF16132E),
    inkSoft: Color(0xFF57527A),
    inkMuted: Color(0xFF6E6991),
    accent: Color(0xFF5246E5),
    accentBright: Color(0xFF36D6CB),
    spectrumMid: Color(0xFF6F7BFF),
    accentAlt: Color(0xFFFF9CD6),
    gold: Color(0xFFFFC466),
    onAccent: Color(0xFF0E0B2A),
    accentSoft: Color(0xFFE6E3FF),
    success: Color(0xFF0B8C6B),
    successSoft: Color(0xFFDDF8EF),
    error: Color(0xFFC42F5C),
    errorSoft: Color(0xFFFFE4EC),
    shadow: Color(0xFF241B6E),
    scrim: Color(0x3315103A),
    brightness: Brightness.light,
  );

  static const dark = AppColors(
    background: Color(0xFF060816),
    backgroundAlt: Color(0xFF0C0F26),
    surface: Color(0xFF10142C),
    surfaceGlass: Color(0xD110142C),
    surfaceRaised: Color(0xFF191E3B),
    border: Color(0x26FFFFFF),
    borderStrong: Color(0x47FFFFFF),
    ink: Color(0xFFF5F3FF),
    inkSoft: Color(0xFFB9B5DE),
    inkMuted: Color(0xFF8F8AB9),
    accent: Color(0xFFB4AEFF),
    accentBright: Color(0xFF5DE8DD),
    spectrumMid: Color(0xFF8D91FF),
    accentAlt: Color(0xFFFF9BD8),
    gold: Color(0xFFFFD27A),
    onAccent: Color(0xFF0A0B22),
    accentSoft: Color(0xFF242352),
    success: Color(0xFF6BF0C0),
    successSoft: Color(0xFF10302C),
    error: Color(0xFFFF8AB0),
    errorSoft: Color(0xFF3B1731),
    shadow: Color(0xFF000000),
    scrim: Color(0xA6020312),
    brightness: Brightness.dark,
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppColors copyWith({
    Color? background,
    Color? backgroundAlt,
    Color? surface,
    Color? surfaceGlass,
    Color? surfaceRaised,
    Color? border,
    Color? borderStrong,
    Color? ink,
    Color? inkSoft,
    Color? inkMuted,
    Color? accent,
    Color? accentBright,
    Color? spectrumMid,
    Color? accentAlt,
    Color? gold,
    Color? onAccent,
    Color? accentSoft,
    Color? success,
    Color? successSoft,
    Color? error,
    Color? errorSoft,
    Color? shadow,
    Color? scrim,
    Brightness? brightness,
  }) => AppColors(
    background: background ?? this.background,
    backgroundAlt: backgroundAlt ?? this.backgroundAlt,
    surface: surface ?? this.surface,
    surfaceGlass: surfaceGlass ?? this.surfaceGlass,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    ink: ink ?? this.ink,
    inkSoft: inkSoft ?? this.inkSoft,
    inkMuted: inkMuted ?? this.inkMuted,
    accent: accent ?? this.accent,
    accentBright: accentBright ?? this.accentBright,
    spectrumMid: spectrumMid ?? this.spectrumMid,
    accentAlt: accentAlt ?? this.accentAlt,
    gold: gold ?? this.gold,
    onAccent: onAccent ?? this.onAccent,
    accentSoft: accentSoft ?? this.accentSoft,
    success: success ?? this.success,
    successSoft: successSoft ?? this.successSoft,
    error: error ?? this.error,
    errorSoft: errorSoft ?? this.errorSoft,
    shadow: shadow ?? this.shadow,
    scrim: scrim ?? this.scrim,
    brightness: brightness ?? this.brightness,
  );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      backgroundAlt: Color.lerp(backgroundAlt, other.backgroundAlt, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceGlass: Color.lerp(surfaceGlass, other.surfaceGlass, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSoft: Color.lerp(inkSoft, other.inkSoft, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentBright: Color.lerp(accentBright, other.accentBright, t)!,
      spectrumMid: Color.lerp(spectrumMid, other.spectrumMid, t)!,
      accentAlt: Color.lerp(accentAlt, other.accentAlt, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      error: Color.lerp(error, other.error, t)!,
      errorSoft: Color.lerp(errorSoft, other.errorSoft, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      brightness: t < 0.5 ? brightness : other.brightness,
    );
  }
}

/// Thème « Éclat » : surfaces en verre lumineux, prisme cyan/rose, or solaire.
abstract final class AppTheme {
  static const seed = Color(0xFF6F7BFF);

  static ThemeData light() => _build(AppColors.light);

  static ThemeData dark() => _build(AppColors.dark);

  static ThemeData _build(AppColors c) {
    final scheme = ColorScheme(
      brightness: c.brightness,
      primary: c.accent,
      onPrimary: c.isDark ? c.onAccent : Colors.white,
      primaryContainer: c.accentSoft,
      onPrimaryContainer: c.ink,
      secondary: c.ink,
      onSecondary: c.background,
      secondaryContainer: c.accentSoft,
      onSecondaryContainer: c.ink,
      tertiary: c.gold,
      onTertiary: c.onAccent,
      tertiaryContainer: c.accentSoft,
      onTertiaryContainer: c.ink,
      error: c.error,
      onError: c.isDark ? c.onAccent : Colors.white,
      errorContainer: c.errorSoft,
      onErrorContainer: c.error,
      surface: c.surface,
      onSurface: c.ink,
      surfaceContainerHighest: c.surfaceRaised,
      surfaceContainerHigh: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerLow: c.surfaceGlass,
      surfaceContainerLowest: c.background,
      onSurfaceVariant: c.inkSoft,
      outline: c.borderStrong,
      outlineVariant: c.border,
      shadow: c.shadow,
      scrim: c.scrim,
      inverseSurface: c.ink,
      onInverseSurface: c.background,
      inversePrimary: c.accentAlt,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: c.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.background,
      fontFamily: AppFonts.sans,
      splashFactory: InkSparkle.splashFactory,
      splashColor: c.accent.withValues(alpha: 0.12),
      highlightColor: c.ink.withValues(alpha: 0.04),
      hoverColor: c.ink.withValues(alpha: 0.04),
      focusColor: c.accent.withValues(alpha: 0.14),
      pageTransitionsTheme: AppMotion.pageTransitions(),
      visualDensity: VisualDensity.standard,
      extensions: [c],
      textTheme: _textTheme(c),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.spectrumMid.withValues(alpha: 0.32),
        selectionHandleColor: c.accent,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppText.screenTitle.copyWith(color: c.ink),
        iconTheme: IconThemeData(color: c.ink, size: 22),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceRaised.withValues(alpha: c.isDark ? 0.86 : 0.92),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: AppText.input.copyWith(color: c.inkMuted),
        labelStyle: AppText.bodySmall.copyWith(color: c.inkSoft),
        errorStyle: AppText.bodySmall.copyWith(color: c.error),
        prefixIconColor: c.inkMuted,
        suffixIconColor: c.inkSoft,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c.accent, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: c.error, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.ink,
          foregroundColor: c.background,
          disabledBackgroundColor: c.surfaceRaised,
          disabledForegroundColor: c.inkMuted,
          elevation: 0,
          minimumSize: const Size(48, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: AppText.button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: c.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: AppText.label,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: AppText.label,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(44, 44),
          shape: const CircleBorder(),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        elevation: 0,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        contentTextStyle: AppText.bodySmall.copyWith(
          color: c.background,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        barrierColor: c.scrim,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
          side: BorderSide(color: c.border),
        ),
        titleTextStyle: AppText.headline.copyWith(color: c.ink, fontSize: 30),
        contentTextStyle: AppText.body.copyWith(
          color: c.inkSoft,
          fontSize: 14.5,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        modalBackgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.inkSoft,
        textColor: c.ink,
        minVerticalPadding: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accent,
        linearTrackColor: c.border,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: c.ink,
          borderRadius: BorderRadius.circular(12),
        ),
        textStyle: AppText.caption.copyWith(
          color: c.background,
          fontWeight: FontWeight.w600,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.border),
        ),
      ),
    );
  }

  static TextTheme _textTheme(AppColors c) => TextTheme(
    displayLarge: AppText.display.copyWith(color: c.ink),
    displayMedium: AppText.display.copyWith(color: c.ink, fontSize: 48),
    displaySmall: AppText.display.copyWith(color: c.ink, fontSize: 40),
    headlineLarge: AppText.headline.copyWith(color: c.ink, fontSize: 36),
    headlineMedium: AppText.headline.copyWith(color: c.ink, fontSize: 30),
    headlineSmall: AppText.screenTitle.copyWith(color: c.ink, fontSize: 24),
    titleLarge: AppText.title.copyWith(color: c.ink, fontSize: 19),
    titleMedium: AppText.title.copyWith(color: c.ink),
    titleSmall: AppText.label.copyWith(color: c.ink),
    bodyLarge: AppText.body.copyWith(color: c.ink),
    bodyMedium: AppText.body.copyWith(color: c.ink, fontSize: 14.5),
    bodySmall: AppText.bodySmall.copyWith(color: c.inkSoft, fontSize: 12.5),
    labelLarge: AppText.button.copyWith(color: c.ink),
    labelMedium: AppText.label.copyWith(color: c.inkSoft),
    labelSmall: AppText.eyebrow.copyWith(color: c.inkSoft),
  );
}
