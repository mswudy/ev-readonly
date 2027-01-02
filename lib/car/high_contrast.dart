import 'package:material_ui/material_ui.dart';

import '../ui/app_theme.dart';

/// High-contrast palette for bright daylight (strong sun on a vehicle display).
///
/// Light mode is pure white / pure black with a deep teal accent; dark mode is
/// near-black with pure white text and bright cyan / warning colours. Every
/// pair below is checked by `test/car/high_contrast_test.dart` for a WCAG
/// contrast ratio clearly above the regular [buildAppTheme] palette.
const Color kHighContrastLightBackground = Color(0xFFFFFFFF);
const Color kHighContrastLightSurface = Color(0xFFFFFFFF);
const Color kHighContrastLightFill = Color(0xFFE9E9E9);
const Color kHighContrastLightText = Color(0xFF000000);
const Color kHighContrastLightTextMuted = Color(0xFF1C1C1E);
const Color kHighContrastLightOutline = Color(0xFF000000);
const Color kHighContrastLightOutlineVariant = Color(0xFF4A4A4A);
const Color kHighContrastLightPrimary = Color(0xFF004F47);
const Color kHighContrastLightOnPrimary = Color(0xFFFFFFFF);
const Color kHighContrastLightPrimaryContainer = Color(0xFFC9E7E2);
const Color kHighContrastLightOnPrimaryContainer = Color(0xFF00201D);
const Color kHighContrastLightSecondary = Color(0xFF00417A);
const Color kHighContrastLightOnSecondary = Color(0xFFFFFFFF);
const Color kHighContrastLightTertiaryContainer = Color(0xFFDCEBFF);
const Color kHighContrastLightOnTertiaryContainer = Color(0xFF001B33);
const Color kHighContrastLightError = Color(0xFFB00020);
const Color kHighContrastLightOnError = Color(0xFFFFFFFF);
const Color kHighContrastLightErrorContainer = Color(0xFFFFE0E0);
const Color kHighContrastLightOnErrorContainer = Color(0xFF4A0000);

const Color kHighContrastDarkBackground = Color(0xFF000000);
const Color kHighContrastDarkSurface = Color(0xFF0D0F10);
const Color kHighContrastDarkFill = Color(0xFF1A1D1F);
const Color kHighContrastDarkText = Color(0xFFFFFFFF);
const Color kHighContrastDarkTextMuted = Color(0xFFE0E4E6);
const Color kHighContrastDarkOutline = Color(0xFFFFFFFF);
const Color kHighContrastDarkOutlineVariant = Color(0xFFAEB4B7);
const Color kHighContrastDarkPrimary = Color(0xFF66FFE3);
const Color kHighContrastDarkOnPrimary = Color(0xFF000000);
const Color kHighContrastDarkPrimaryContainer = Color(0xFF003B35);
const Color kHighContrastDarkOnPrimaryContainer = Color(0xFFC9FFF6);
const Color kHighContrastDarkSecondary = Color(0xFF8AD4FF);
const Color kHighContrastDarkOnSecondary = Color(0xFF000000);
const Color kHighContrastDarkTertiaryContainer = Color(0xFF0F2A3B);
const Color kHighContrastDarkOnTertiaryContainer = Color(0xFFD6EEFF);
const Color kHighContrastDarkError = Color(0xFFFF9A9A);
const Color kHighContrastDarkOnError = Color(0xFF000000);
const Color kHighContrastDarkErrorContainer = Color(0xFF4A0E0E);
const Color kHighContrastDarkOnErrorContainer = Color(0xFFFFE0E0);

/// A daylight-readable variant of [buildAppTheme].
///
/// The regular theme supplies the whole type scale, radii, paddings and
/// control sizes; this builder only raises contrast and font weight:
///
/// * `dark: false` (default) — pure white background, pure black text, deep
///   teal accent with white label text, black outlines, stronger error red.
/// * `dark: true` — near-black background, pure white text, bright cyan accent
///   with black label text, bright error colour, light outlines.
///
/// Font sizes, letter spacing, font family, card/dialog/button/input radii and
/// minimum touch targets are identical to [buildAppTheme] for the same
/// brightness, so screens only need to switch themes, not relayout.
///
/// No extra package or asset is required; the palette is pure Material.
ThemeData buildHighContrastTheme({bool dark = false}) {
  final brightness = dark ? Brightness.dark : Brightness.light;
  final base = buildAppTheme(brightness);

  final bg = dark ? kHighContrastDarkBackground : kHighContrastLightBackground;
  final surface = dark ? kHighContrastDarkSurface : kHighContrastLightSurface;
  final fill = dark ? kHighContrastDarkFill : kHighContrastLightFill;
  final label = dark ? kHighContrastDarkText : kHighContrastLightText;
  final secondary = dark
      ? kHighContrastDarkTextMuted
      : kHighContrastLightTextMuted;
  final separator = dark ? kHighContrastDarkOutline : kHighContrastLightOutline;
  final separatorVariant = dark
      ? kHighContrastDarkOutlineVariant
      : kHighContrastLightOutlineVariant;
  final accent = dark ? kHighContrastDarkPrimary : kHighContrastLightPrimary;
  final onAccent = dark
      ? kHighContrastDarkOnPrimary
      : kHighContrastLightOnPrimary;
  final secondaryAccent = dark
      ? kHighContrastDarkSecondary
      : kHighContrastLightSecondary;
  final onSecondaryAccent = dark
      ? kHighContrastDarkOnSecondary
      : kHighContrastLightOnSecondary;
  final error = dark ? kHighContrastDarkError : kHighContrastLightError;
  final onError = dark ? kHighContrastDarkOnError : kHighContrastLightOnError;

  final seeded = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  );
  final scheme = seeded.copyWith(
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: dark
        ? kHighContrastDarkPrimaryContainer
        : kHighContrastLightPrimaryContainer,
    onPrimaryContainer: dark
        ? kHighContrastDarkOnPrimaryContainer
        : kHighContrastLightOnPrimaryContainer,
    secondary: secondaryAccent,
    onSecondary: onSecondaryAccent,
    secondaryContainer: fill,
    onSecondaryContainer: label,
    tertiary: secondaryAccent,
    onTertiary: onSecondaryAccent,
    tertiaryContainer: dark
        ? kHighContrastDarkTertiaryContainer
        : kHighContrastLightTertiaryContainer,
    onTertiaryContainer: dark
        ? kHighContrastDarkOnTertiaryContainer
        : kHighContrastLightOnTertiaryContainer,
    error: error,
    onError: onError,
    errorContainer: dark
        ? kHighContrastDarkErrorContainer
        : kHighContrastLightErrorContainer,
    onErrorContainer: dark
        ? kHighContrastDarkOnErrorContainer
        : kHighContrastLightOnErrorContainer,
    surface: surface,
    onSurface: label,
    onSurfaceVariant: secondary,
    surfaceContainerHighest: fill,
    surfaceContainerHigh: fill,
    surfaceContainer: surface,
    surfaceContainerLow: surface,
    surfaceContainerLowest: bg,
    outline: separator,
    outlineVariant: separatorVariant,
    inverseSurface: label,
    onInverseSurface: bg,
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
  );

  // Same font sizes / letter spacing / font family as the base theme; only
  // colours and weights change. Values are heavier than `buildAppTheme` at
  // every level so thin strokes survive direct sunlight.
  final baseText = base.textTheme;
  final textTheme = baseText
      .apply(bodyColor: label, displayColor: label)
      .copyWith(
        displayLarge: baseText.displayLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        displayMedium: baseText.displayMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        displaySmall: baseText.displaySmall?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        headlineLarge: baseText.headlineLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        headlineMedium: baseText.headlineMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        headlineSmall: baseText.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        titleLarge: baseText.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: label,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          color: label,
        ),
        titleSmall: baseText.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: label,
        ),
        bodyLarge: baseText.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: label,
        ),
        bodyMedium: baseText.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: label,
        ),
        bodySmall: baseText.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: secondary,
        ),
        labelLarge: baseText.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: label,
        ),
        labelMedium: baseText.labelMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: secondary,
        ),
        labelSmall: baseText.labelSmall?.copyWith(
          fontWeight: FontWeight.w800,
          color: secondary,
        ),
      );

  WidgetStateProperty<Color?> enabledOrDisabled(Color enabled, Color disabled) {
    return WidgetStateProperty.resolveWith<Color?>(
      (Set<WidgetState> states) =>
          states.contains(WidgetState.disabled) ? disabled : enabled,
    );
  }

  // Shapes, paddings and minimum sizes come from the base button styles; only
  // foreground/background/border colours and text weight are replaced.
  final filledButtonTheme = FilledButtonThemeData(
    style: base.filledButtonTheme.style?.copyWith(
      backgroundColor: enabledOrDisabled(accent, fill),
      foregroundColor: enabledOrDisabled(onAccent, secondary),
      textStyle: const WidgetStatePropertyAll<TextStyle>(
        TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
  );
  final outlinedButtonTheme = OutlinedButtonThemeData(
    style: base.outlinedButtonTheme.style?.copyWith(
      foregroundColor: enabledOrDisabled(accent, secondary),
      side: WidgetStateProperty.resolveWith<BorderSide?>(
        (Set<WidgetState> states) => BorderSide(
          color: states.contains(WidgetState.disabled) ? separator : accent,
          width: 2,
        ),
      ),
      textStyle: const WidgetStatePropertyAll<TextStyle>(
        TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
  );
  final textButtonTheme = TextButtonThemeData(
    style: base.textButtonTheme.style?.copyWith(
      foregroundColor: enabledOrDisabled(accent, secondary),
      textStyle: const WidgetStatePropertyAll<TextStyle>(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
      ),
    ),
  );
  final iconButtonTheme = IconButtonThemeData(
    style: base.iconButtonTheme.style?.copyWith(
      foregroundColor: enabledOrDisabled(label, secondary),
    ),
  );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    textTheme: textTheme,
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: bg,
      foregroundColor: label,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: label, size: 23),
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: label,
      ),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    dividerTheme: DividerThemeData(color: separator, thickness: 1.4, space: 1),
    filledButtonTheme: filledButtonTheme,
    outlinedButtonTheme: outlinedButtonTheme,
    textButtonTheme: textButtonTheme,
    iconButtonTheme: iconButtonTheme,
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: fill,
      labelStyle: TextStyle(
        color: secondary,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      hintStyle: TextStyle(
        color: secondary,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      helperStyle: TextStyle(
        color: secondary,
        fontSize: 12.5,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
      counterStyle: TextStyle(
        color: secondary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: separator, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: separator, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: accent, width: 3),
      ),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      backgroundColor: label,
      contentTextStyle: TextStyle(
        color: bg,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: label,
      ),
      contentTextStyle: TextStyle(
        fontSize: 15,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: label,
      ),
    ),
  );
}
