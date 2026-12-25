import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Bundled font families (SIL Open Font License — see assets/fonts/OFL-*.txt).
abstract final class AppFonts {
  static const display = 'InstrumentSerif';
  static const editorial = 'CormorantGaramond';
  static const sans = 'PlusJakartaSans';
}

/// 4dp / 8dp spatial scale for the "Diapason" design system.
abstract final class AppSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double section = 28;
  static const double hero = 40;
}

/// Corner radius scale respecting nested radius math (r_inner = r_outer - pad).
abstract final class AppRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
  static const double full = 999;
}

/// Typographic styles for "Diapason".
///
/// Colors are intentionally omitted here and supplied from [AppColors] so
/// every style stays legible across light and dark surfaces.
abstract final class AppText {
  static const display = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 54,
    height: 0.98,
    letterSpacing: -0.6,
    fontWeight: FontWeight.w400,
  );

  static const displayItalic = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 54,
    height: 1.0,
    letterSpacing: -0.4,
    fontStyle: FontStyle.italic,
    fontWeight: FontWeight.w400,
  );

  static const headline = TextStyle(
    fontFamily: AppFonts.display,
    fontSize: 30,
    height: 1.08,
    letterSpacing: -0.3,
    fontWeight: FontWeight.w400,
  );

  static const screenTitle = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 20,
    height: 1.2,
    letterSpacing: -0.45,
    fontWeight: FontWeight.w600,
  );

  static const sectionTitle = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 13,
    height: 1.3,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w600,
  );

  static const title = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15,
    height: 1.3,
    letterSpacing: -0.15,
    fontWeight: FontWeight.w600,
  );

  static const body = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15,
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

  static const button = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 14.5,
    height: 1.2,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w600,
  );

  static const caption = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 12,
    height: 1.35,
    letterSpacing: 0.05,
    fontWeight: FontWeight.w500,
  );

  static const eyebrow = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 11,
    height: 1.25,
    letterSpacing: 0.9,
    fontWeight: FontWeight.w600,
  );

  static const input = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 15,
    height: 1.4,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w400,
  );

  /// Tabular numeric style for timers, latencies (ms), scores, and timestamps.
  static const mono = TextStyle(
    fontFamily: AppFonts.sans,
    fontSize: 13,
    height: 1.35,
    letterSpacing: 0.1,
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

/// Semantic color tokens for the "Diapason" acoustic instrument identity.
///
/// Strict 60-30-10 discipline:
/// - Light ("Atelier"): warm alabaster paper (#F7F6F3), crisp white surfaces,
///   carbon ink (#141413), acoustic verdigris (#0E6B5E), studio amber (#9E4B15).
/// - Dark ("Obsidienne"): matte charcoal (#0E0F10), graphite surfaces,
///   alabaster ink (#F2F1EE), mineral jade (#3AB8A4), warm amber (#E69148).
///
/// Every foreground/background text pairing satisfies WCAG AA (>= 4.5:1).
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.ink,
    required this.inkSoft,
    required this.inkMuted,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.speaking,
    required this.speakingSoft,
    required this.onSpeaking,
    required this.success,
    required this.successSoft,
    required this.error,
    required this.errorSoft,
    required this.shadow,
    required this.scrim,
    required this.brightness,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color borderStrong;

  final Color ink;
  final Color inkSoft;
  final Color inkMuted;

  /// Primary brand accent (acoustic verdigris / mineral jade) — listening & CTA.
  final Color accent;
  final Color accentSoft;
  final Color onAccent;

  /// Model speaking accent (studio amber / warm brass).
  final Color speaking;
  final Color speakingSoft;
  final Color onSpeaking;

  final Color success;
  final Color successSoft;
  final Color error;
  final Color errorSoft;

  final Color shadow;
  final Color scrim;
  final Brightness brightness;

  bool get isDark => brightness == Brightness.dark;

  static const light = AppColors(
    background: Color(0xFFF6F5F1),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFECEAE3),
    border: Color(0xFFE0DBD2),
    borderStrong: Color(0xFFC5BEB0),
    ink: Color(0xFF111214),
    inkSoft: Color(0xFF4F4E4A),
    inkMuted: Color(0xFF64625B),
    accent: Color(0xFF0D7A6E),
    accentSoft: Color(0xFFE1F1EE),
    onAccent: Color(0xFFFFFFFF),
    speaking: Color(0xFF9F5019),
    speakingSoft: Color(0xFFF7EBE2),
    onSpeaking: Color(0xFFFFFFFF),
    success: Color(0xFF0D7A6E),
    successSoft: Color(0xFFE1F1EE),
    error: Color(0xFFB42318),
    errorSoft: Color(0xFFFCECEB),
    shadow: Color(0xFF111214),
    scrim: Color(0x4D090A0C),
    brightness: Brightness.light,
  );

  static const dark = AppColors(
    background: Color(0xFF090A0C),
    surface: Color(0xFF101215),
    surfaceRaised: Color(0xFF181B20),
    border: Color(0xFF23272F),
    borderStrong: Color(0xFF363C47),
    ink: Color(0xFFF3F2EE),
    inkSoft: Color(0xFFA9B0BC),
    inkMuted: Color(0xFF7E8694),
    accent: Color(0xFF2DD4BF),
    accentSoft: Color(0xFF0C2A27),
    onAccent: Color(0xFF041B18),
    speaking: Color(0xFFE7A35B),
    speakingSoft: Color(0xFF2B1F12),
    onSpeaking: Color(0xFF1F1205),
    success: Color(0xFF2DD4BF),
    successSoft: Color(0xFF0C2A27),
    error: Color(0xFFF26D62),
    errorSoft: Color(0xFF2D1615),
    shadow: Color(0xFF000000),
    scrim: Color(0xB3000000),
    brightness: Brightness.dark,
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? border,
    Color? borderStrong,
    Color? ink,
    Color? inkSoft,
    Color? inkMuted,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? speaking,
    Color? speakingSoft,
    Color? onSpeaking,
    Color? success,
    Color? successSoft,
    Color? error,
    Color? errorSoft,
    Color? shadow,
    Color? scrim,
    Brightness? brightness,
  }) => AppColors(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    ink: ink ?? this.ink,
    inkSoft: inkSoft ?? this.inkSoft,
    inkMuted: inkMuted ?? this.inkMuted,
    accent: accent ?? this.accent,
    accentSoft: accentSoft ?? this.accentSoft,
    onAccent: onAccent ?? this.onAccent,
    speaking: speaking ?? this.speaking,
    speakingSoft: speakingSoft ?? this.speakingSoft,
    onSpeaking: onSpeaking ?? this.onSpeaking,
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
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkSoft: Color.lerp(inkSoft, other.inkSoft, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      speaking: Color.lerp(speaking, other.speaking, t)!,
      speakingSoft: Color.lerp(speakingSoft, other.speakingSoft, t)!,
      onSpeaking: Color.lerp(onSpeaking, other.onSpeaking, t)!,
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

/// Material 3 theme builder for "Diapason".
abstract final class AppTheme {
  static const seed = Color(0xFF2DD4BF);

  static ThemeData light() => _build(AppColors.light);

  static ThemeData dark() => _build(AppColors.dark);

  static ThemeData _build(AppColors c) {
    final scheme = ColorScheme(
      brightness: c.brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: c.accentSoft,
      onPrimaryContainer: c.ink,
      secondary: c.ink,
      onSecondary: c.background,
      secondaryContainer: c.surfaceRaised,
      onSecondaryContainer: c.ink,
      tertiary: c.speaking,
      onTertiary: c.onSpeaking,
      tertiaryContainer: c.speakingSoft,
      onTertiaryContainer: c.ink,
      error: c.error,
      onError: c.isDark ? const Color(0xFF2B0B08) : Colors.white,
      errorContainer: c.errorSoft,
      onErrorContainer: c.error,
      surface: c.surface,
      onSurface: c.ink,
      surfaceContainerHighest: c.surfaceRaised,
      surfaceContainerHigh: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerLow: c.surface,
      surfaceContainerLowest: c.background,
      onSurfaceVariant: c.inkSoft,
      outline: c.borderStrong,
      outlineVariant: c.border,
      shadow: c.shadow,
      scrim: c.scrim,
      inverseSurface: c.ink,
      onInverseSurface: c.background,
      inversePrimary: c.accent,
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
      splashColor: c.ink.withValues(alpha: 0.06),
      highlightColor: c.ink.withValues(alpha: 0.03),
      hoverColor: c.ink.withValues(alpha: 0.035),
      focusColor: c.accent.withValues(alpha: 0.16),
      pageTransitionsTheme: AppMotion.pageTransitions(),
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [c],
      textTheme: _textTheme(c),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.24),
        selectionHandleColor: c.accent,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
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
        fillColor: c.surfaceRaised,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: AppText.input.copyWith(color: c.inkMuted),
        labelStyle: AppText.bodySmall.copyWith(color: c.inkSoft),
        errorStyle: AppText.bodySmall.copyWith(color: c.error),
        prefixIconColor: c.inkMuted,
        suffixIconColor: c.inkSoft,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: c.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: c.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: BorderSide(color: c.error, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.ink,
          foregroundColor: c.background,
          disabledBackgroundColor: c.surfaceRaised,
          disabledForegroundColor: c.inkMuted,
          elevation: 0,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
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
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: AppText.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          textStyle: AppText.label,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.ink,
          minimumSize: const Size(48, 48),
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
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        barrierColor: c.scrim,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(color: c.border),
        ),
        titleTextStyle: AppText.headline.copyWith(color: c.ink, fontSize: 26),
        contentTextStyle: AppText.body.copyWith(
          color: c.inkSoft,
          fontSize: 14.5,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: c.borderStrong,
        dragHandleSize: const Size(36, 4),
        elevation: 0,
        modalElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.xl),
          ),
          side: BorderSide(color: c.border),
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
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        textStyle: AppText.caption.copyWith(
          color: c.background,
          fontWeight: FontWeight.w500,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          side: BorderSide(color: c.border),
        ),
      ),
    );
  }

  static TextTheme _textTheme(AppColors c) => TextTheme(
    displayLarge: AppText.display.copyWith(color: c.ink),
    displayMedium: AppText.display.copyWith(color: c.ink, fontSize: 44),
    displaySmall: AppText.display.copyWith(color: c.ink, fontSize: 38),
    headlineLarge: AppText.headline.copyWith(color: c.ink, fontSize: 32),
    headlineMedium: AppText.headline.copyWith(color: c.ink, fontSize: 28),
    headlineSmall: AppText.screenTitle.copyWith(color: c.ink, fontSize: 22),
    titleLarge: AppText.title.copyWith(color: c.ink, fontSize: 18),
    titleMedium: AppText.title.copyWith(color: c.ink),
    titleSmall: AppText.label.copyWith(color: c.ink),
    bodyLarge: AppText.body.copyWith(color: c.ink),
    bodyMedium: AppText.body.copyWith(color: c.ink, fontSize: 14.5),
    bodySmall: AppText.bodySmall.copyWith(color: c.inkSoft),
    labelLarge: AppText.button.copyWith(color: c.ink),
    labelMedium: AppText.label.copyWith(color: c.inkSoft),
    labelSmall: AppText.eyebrow.copyWith(color: c.inkMuted),
  );
}
