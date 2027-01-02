import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/car/high_contrast.dart';
import 'package:evreadonly/ui/app_theme.dart';

/// WCAG 2.x relative luminance contrast ratio (1.0 – 21.0).
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('high contrast theme colours', () {
    test('defaults to light and uses pure white / pure black', () {
      final hc = buildHighContrastTheme();
      expect(hc.brightness, Brightness.light);
      expect(hc.scaffoldBackgroundColor, kHighContrastLightBackground);
      expect(hc.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
      expect(hc.colorScheme.surface, const Color(0xFFFFFFFF));
      expect(hc.colorScheme.onSurface, const Color(0xFF000000));
      expect(hc.colorScheme.onSurfaceVariant, kHighContrastLightTextMuted);
      expect(hc.colorScheme.primary, kHighContrastLightPrimary);
    });

    test('light palette clears WCAG AAA on the primary text pairs', () {
      final hc = buildHighContrastTheme();
      final s = hc.colorScheme;
      expect(
        _contrast(s.onSurface, hc.scaffoldBackgroundColor),
        greaterThanOrEqualTo(15),
      );
      expect(
        _contrast(s.onSurfaceVariant, hc.scaffoldBackgroundColor),
        greaterThanOrEqualTo(12),
      );
      expect(
        _contrast(s.onSurfaceVariant, s.surfaceContainerHighest),
        greaterThanOrEqualTo(9),
      );
      expect(_contrast(s.primary, s.surface), greaterThanOrEqualTo(7));
      expect(_contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(7));
      expect(_contrast(s.secondary, s.surface), greaterThanOrEqualTo(7));
      expect(_contrast(s.onSecondary, s.secondary), greaterThanOrEqualTo(7));
      expect(_contrast(s.error, s.surface), greaterThanOrEqualTo(7));
      expect(_contrast(s.onError, s.error), greaterThanOrEqualTo(7));
      expect(
        _contrast(s.onPrimaryContainer, s.primaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onSecondaryContainer, s.secondaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onTertiaryContainer, s.tertiaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onErrorContainer, s.errorContainer),
        greaterThanOrEqualTo(7),
      );
    });

    test('dark palette is near-black / pure white and clears WCAG AAA', () {
      final hc = buildHighContrastTheme(dark: true);
      final s = hc.colorScheme;
      expect(hc.brightness, Brightness.dark);
      expect(hc.scaffoldBackgroundColor, kHighContrastDarkBackground);
      expect(hc.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(s.onSurface, const Color(0xFFFFFFFF));
      expect(s.surface.computeLuminance(), lessThan(0.01));
      expect(
        _contrast(s.onSurface, hc.scaffoldBackgroundColor),
        greaterThanOrEqualTo(15),
      );
      expect(
        _contrast(s.onSurfaceVariant, hc.scaffoldBackgroundColor),
        greaterThanOrEqualTo(12),
      );
      expect(
        _contrast(s.onSurfaceVariant, s.surface),
        greaterThanOrEqualTo(12),
      );
      expect(_contrast(s.primary, s.surface), greaterThanOrEqualTo(9));
      expect(_contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(9));
      expect(_contrast(s.secondary, s.surface), greaterThanOrEqualTo(7));
      expect(_contrast(s.onSecondary, s.secondary), greaterThanOrEqualTo(7));
      expect(_contrast(s.error, s.surface), greaterThanOrEqualTo(7));
      expect(_contrast(s.onError, s.error), greaterThanOrEqualTo(7));
      expect(
        _contrast(s.onPrimaryContainer, s.primaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onSecondaryContainer, s.secondaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onTertiaryContainer, s.tertiaryContainer),
        greaterThanOrEqualTo(7),
      );
      expect(
        _contrast(s.onErrorContainer, s.errorContainer),
        greaterThanOrEqualTo(7),
      );
    });

    test('every key pair beats the regular theme for the same brightness', () {
      for (final dark in <bool>[false, true]) {
        final base = buildAppTheme(dark ? Brightness.dark : Brightness.light);
        final hc = buildHighContrastTheme(dark: dark);
        final b = base.colorScheme;
        final h = hc.colorScheme;
        final reason = dark ? 'dark' : 'light';
        expect(
          _contrast(h.onSurface, hc.scaffoldBackgroundColor),
          greaterThan(_contrast(b.onSurface, base.scaffoldBackgroundColor)),
          reason: '$reason onSurface vs background',
        );
        expect(
          _contrast(h.onSurfaceVariant, hc.scaffoldBackgroundColor),
          greaterThan(
            _contrast(b.onSurfaceVariant, base.scaffoldBackgroundColor),
          ),
          reason: '$reason onSurfaceVariant vs background',
        );
        expect(
          _contrast(h.primary, h.surface),
          greaterThan(_contrast(b.primary, b.surface)),
          reason: '$reason primary vs surface',
        );
        expect(
          _contrast(h.onPrimary, h.primary),
          greaterThan(_contrast(b.onPrimary, b.primary)),
          reason: '$reason onPrimary vs primary',
        );
        expect(
          _contrast(h.error, h.surface),
          greaterThan(_contrast(b.error, b.surface)),
          reason: '$reason error vs surface',
        );
      }
    });
  });

  group('high contrast typography', () {
    test('keeps font sizes and family, raises weights on every text role', () {
      for (final dark in <bool>[false, true]) {
        final brightness = dark ? Brightness.dark : Brightness.light;
        final base = buildAppTheme(brightness).textTheme;
        final hc = buildHighContrastTheme(dark: dark).textTheme;
        final reason = dark ? 'dark' : 'light';

        // Sizes and family are identical: the layout does not change.
        for (final (String role, double? baseSize, double? hcSize)
            in <(String, double?, double?)>[
              (
                'headlineMedium',
                base.headlineMedium?.fontSize,
                hc.headlineMedium?.fontSize,
              ),
              (
                'headlineSmall',
                base.headlineSmall?.fontSize,
                hc.headlineSmall?.fontSize,
              ),
              (
                'titleLarge',
                base.titleLarge?.fontSize,
                hc.titleLarge?.fontSize,
              ),
              (
                'titleMedium',
                base.titleMedium?.fontSize,
                hc.titleMedium?.fontSize,
              ),
              (
                'titleSmall',
                base.titleSmall?.fontSize,
                hc.titleSmall?.fontSize,
              ),
              ('bodyLarge', base.bodyLarge?.fontSize, hc.bodyLarge?.fontSize),
              (
                'bodyMedium',
                base.bodyMedium?.fontSize,
                hc.bodyMedium?.fontSize,
              ),
              ('bodySmall', base.bodySmall?.fontSize, hc.bodySmall?.fontSize),
              (
                'labelMedium',
                base.labelMedium?.fontSize,
                hc.labelMedium?.fontSize,
              ),
              (
                'labelSmall',
                base.labelSmall?.fontSize,
                hc.labelSmall?.fontSize,
              ),
            ]) {
          expect(baseSize, isNotNull, reason: '$reason $role base size');
          expect(hcSize, baseSize, reason: '$reason $role size kept');
        }
        for (final (String role, String? baseFamily, String? hcFamily)
            in <(String, String?, String?)>[
              (
                'headlineMedium',
                base.headlineMedium?.fontFamily,
                hc.headlineMedium?.fontFamily,
              ),
              (
                'titleMedium',
                base.titleMedium?.fontFamily,
                hc.titleMedium?.fontFamily,
              ),
              (
                'bodyMedium',
                base.bodyMedium?.fontFamily,
                hc.bodyMedium?.fontFamily,
              ),
              (
                'bodySmall',
                base.bodySmall?.fontFamily,
                hc.bodySmall?.fontFamily,
              ),
              (
                'labelMedium',
                base.labelMedium?.fontFamily,
                hc.labelMedium?.fontFamily,
              ),
            ]) {
          // No new font family is introduced: the high-contrast theme uses the
          // exact same family as the regular theme (null or the platform
          // typography family, depending on the running platform).
          expect(
            hcFamily,
            baseFamily,
            reason: '$reason $role font family kept',
          );
        }

        // Weights are heavier than the regular theme, never lighter.
        final pairs = <(String, FontWeight?, FontWeight?)>[
          (
            'headlineMedium',
            base.headlineMedium?.fontWeight,
            hc.headlineMedium?.fontWeight,
          ),
          (
            'headlineSmall',
            base.headlineSmall?.fontWeight,
            hc.headlineSmall?.fontWeight,
          ),
          (
            'titleLarge',
            base.titleLarge?.fontWeight,
            hc.titleLarge?.fontWeight,
          ),
          (
            'titleMedium',
            base.titleMedium?.fontWeight,
            hc.titleMedium?.fontWeight,
          ),
          (
            'titleSmall',
            base.titleSmall?.fontWeight,
            hc.titleSmall?.fontWeight,
          ),
          ('bodyLarge', base.bodyLarge?.fontWeight, hc.bodyLarge?.fontWeight),
          (
            'bodyMedium',
            base.bodyMedium?.fontWeight,
            hc.bodyMedium?.fontWeight,
          ),
          ('bodySmall', base.bodySmall?.fontWeight, hc.bodySmall?.fontWeight),
          (
            'labelMedium',
            base.labelMedium?.fontWeight,
            hc.labelMedium?.fontWeight,
          ),
          (
            'labelSmall',
            base.labelSmall?.fontWeight,
            hc.labelSmall?.fontWeight,
          ),
        ];
        for (final (role, baseWeight, hcWeight) in pairs) {
          expect(hcWeight, isNotNull, reason: '$reason $role weight');
          expect(
            hcWeight!.value,
            greaterThan(baseWeight?.value ?? FontWeight.w400.value),
            reason: '$reason $role is bolder than the base theme',
          );
          expect(
            hcWeight.value,
            greaterThanOrEqualTo(FontWeight.w600.value),
            reason: '$reason $role at least semibold',
          );
        }
        expect(hc.headlineMedium?.fontWeight, FontWeight.w800);
        expect(hc.titleMedium?.fontWeight, FontWeight.w700);
        expect(hc.bodyMedium?.fontWeight, FontWeight.w600);
        expect(hc.bodySmall?.fontWeight, FontWeight.w600);
        expect(hc.labelMedium?.fontWeight, FontWeight.w800);
        expect(hc.labelSmall?.fontWeight, FontWeight.w800);
      }
    });

    test('text colours follow the high-contrast palette', () {
      final hc = buildHighContrastTheme();
      expect(hc.textTheme.bodyMedium?.color, hc.colorScheme.onSurface);
      expect(hc.textTheme.bodySmall?.color, hc.colorScheme.onSurfaceVariant);
      expect(hc.textTheme.labelSmall?.color, hc.colorScheme.onSurfaceVariant);
      final darkHc = buildHighContrastTheme(dark: true);
      expect(darkHc.textTheme.bodyMedium?.color, darkHc.colorScheme.onSurface);
      expect(
        _contrast(
          darkHc.textTheme.bodySmall!.color!,
          darkHc.scaffoldBackgroundColor,
        ),
        greaterThanOrEqualTo(12),
      );
    });
  });

  group('high contrast shapes and component themes', () {
    test('card, dialog, input and button geometry match the regular theme', () {
      for (final dark in <bool>[false, true]) {
        final base = buildAppTheme(dark ? Brightness.dark : Brightness.light);
        final hc = buildHighContrastTheme(dark: dark);
        final reason = dark ? 'dark' : 'light';
        expect(hc.useMaterial3, base.useMaterial3, reason: reason);
        expect(
          hc.appBarTheme.toolbarHeight,
          base.appBarTheme.toolbarHeight,
          reason: reason,
        );
        expect(
          hc.appBarTheme.centerTitle,
          base.appBarTheme.centerTitle,
          reason: reason,
        );

        final baseCard = base.cardTheme.shape! as RoundedRectangleBorder;
        final hcCard = hc.cardTheme.shape! as RoundedRectangleBorder;
        expect(
          hcCard.borderRadius,
          baseCard.borderRadius,
          reason: '$reason card radius',
        );

        final baseDialog = base.dialogTheme.shape! as RoundedRectangleBorder;
        final hcDialog = hc.dialogTheme.shape! as RoundedRectangleBorder;
        expect(
          hcDialog.borderRadius,
          baseDialog.borderRadius,
          reason: '$reason dialog radius',
        );

        final baseInput =
            base.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
        final hcInput =
            hc.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
        expect(
          hcInput.borderRadius,
          baseInput.borderRadius,
          reason: '$reason input radius',
        );

        for (final entry in <String, (ButtonStyle?, ButtonStyle?)>{
          'filled': (base.filledButtonTheme.style, hc.filledButtonTheme.style),
          'outlined': (
            base.outlinedButtonTheme.style,
            hc.outlinedButtonTheme.style,
          ),
          'text': (base.textButtonTheme.style, hc.textButtonTheme.style),
          'icon': (base.iconButtonTheme.style, hc.iconButtonTheme.style),
        }.entries) {
          final (baseStyle, hcStyle) = entry.value;
          expect(
            hcStyle,
            isNotNull,
            reason: '$reason ${entry.key} button style',
          );
          expect(
            hcStyle!.minimumSize?.resolve(<WidgetState>{}),
            baseStyle?.minimumSize?.resolve(<WidgetState>{}),
            reason: '$reason ${entry.key} button minimum size kept',
          );
          final baseShape = baseStyle?.shape?.resolve(<WidgetState>{});
          if (baseShape is RoundedRectangleBorder) {
            final hcShape = hcStyle.shape?.resolve(<WidgetState>{});
            expect(
              hcShape,
              isA<RoundedRectangleBorder>(),
              reason: '$reason ${entry.key} shape type',
            );
            expect(
              (hcShape! as RoundedRectangleBorder).borderRadius,
              baseShape.borderRadius,
              reason: '$reason ${entry.key} shape radius kept',
            );
          }
        }
      }
    });

    test('buttons, snackbars and dialogs use high-contrast pairs', () {
      for (final dark in <bool>[false, true]) {
        final hc = buildHighContrastTheme(dark: dark);
        final s = hc.colorScheme;
        final reason = dark ? 'dark' : 'light';

        final filled = hc.filledButtonTheme.style!;
        expect(
          filled.backgroundColor!.resolve(<WidgetState>{}),
          s.primary,
          reason: reason,
        );
        expect(
          filled.foregroundColor!.resolve(<WidgetState>{}),
          s.onPrimary,
          reason: reason,
        );
        expect(
          _contrast(
            filled.foregroundColor!.resolve(<WidgetState>{})!,
            filled.backgroundColor!.resolve(<WidgetState>{})!,
          ),
          greaterThanOrEqualTo(7),
          reason: '$reason filled button label contrast',
        );
        expect(
          filled.backgroundColor!.resolve(<WidgetState>{WidgetState.disabled}),
          s.surfaceContainerHighest,
          reason: '$reason disabled filled background',
        );
        expect(
          filled.textStyle!.resolve(<WidgetState>{})?.fontWeight,
          FontWeight.w800,
          reason: '$reason filled button weight',
        );

        final outlined = hc.outlinedButtonTheme.style!;
        expect(
          outlined.foregroundColor!.resolve(<WidgetState>{}),
          s.primary,
          reason: reason,
        );
        final side = outlined.side!.resolve(<WidgetState>{});
        expect(side?.color, s.primary, reason: '$reason outlined border');
        expect(side?.width, 2, reason: '$reason outlined border width');
        expect(
          outlined.textStyle!.resolve(<WidgetState>{})?.fontWeight,
          FontWeight.w800,
          reason: '$reason outlined button weight',
        );

        final textButton = hc.textButtonTheme.style!;
        expect(
          textButton.foregroundColor!.resolve(<WidgetState>{}),
          s.primary,
          reason: reason,
        );
        expect(
          textButton.textStyle!.resolve(<WidgetState>{})?.fontWeight,
          FontWeight.w800,
          reason: '$reason text button weight',
        );

        // Snackbar: inverted high-contrast pair.
        final snackBg = hc.snackBarTheme.backgroundColor!;
        final snackFg = hc.snackBarTheme.contentTextStyle!.color!;
        expect(snackBg, dark ? s.onSurface : Colors.black, reason: reason);
        expect(snackFg, dark ? Colors.black : Colors.white, reason: reason);
        expect(
          _contrast(snackFg, snackBg),
          greaterThanOrEqualTo(15),
          reason: '$reason snackbar contrast',
        );

        // Dialog text on the dialog background.
        final dialogBg = hc.dialogTheme.backgroundColor!;
        final dialogTitle = hc.dialogTheme.titleTextStyle!;
        final dialogContent = hc.dialogTheme.contentTextStyle!;
        expect(dialogTitle.fontWeight, FontWeight.w800, reason: reason);
        expect(dialogContent.fontWeight, FontWeight.w600, reason: reason);
        expect(
          _contrast(dialogTitle.color!, dialogBg),
          greaterThanOrEqualTo(15),
          reason: '$reason dialog title',
        );
        expect(
          _contrast(dialogContent.color!, dialogBg),
          greaterThanOrEqualTo(15),
          reason: '$reason dialog body',
        );

        // Input labels and borders are stronger than the regular theme.
        expect(hc.inputDecorationTheme.filled, isTrue, reason: reason);
        expect(
          hc.inputDecorationTheme.fillColor,
          s.surfaceContainerHighest,
          reason: reason,
        );
        expect(
          hc.inputDecorationTheme.labelStyle!.fontWeight,
          FontWeight.w700,
          reason: '$reason input label weight',
        );
        expect(
          hc.inputDecorationTheme.focusedBorder!.borderSide.width,
          greaterThan(baseInputWidth(dark)),
          reason: '$reason focused input border is thicker',
        );
      }
    });
  });
}

/// The regular theme's focused input border width, used to prove the
/// high-contrast theme thickens it rather than changing its shape.
double baseInputWidth(bool dark) {
  final base = buildAppTheme(dark ? Brightness.dark : Brightness.light);
  return base.inputDecorationTheme.focusedBorder!.borderSide.width;
}
