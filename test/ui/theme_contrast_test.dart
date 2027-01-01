import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/ui/app_theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    test('${brightness.name} theme text pairs clear WCAG AA 4.5:1', () {
      final theme = buildAppTheme(brightness);
      final s = theme.colorScheme;
      // Filled-button label on the accent fill.
      expect(
        _contrast(s.onPrimary, s.primary),
        greaterThanOrEqualTo(4.5),
        reason: 'onPrimary on primary',
      );
      // Body / title text on cards and on the grouped page background.
      expect(
        _contrast(s.onSurface, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: 'onSurface on surface',
      );
      expect(
        _contrast(s.onSurface, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
        reason: 'onSurface on scaffold background',
      );
      // Secondary labels (subtitles, hints, section headers).
      expect(
        _contrast(s.onSurfaceVariant, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: 'onSurfaceVariant on surface',
      );
      expect(
        _contrast(s.onSurfaceVariant, s.surfaceContainerHighest),
        greaterThanOrEqualTo(4.5),
        reason: 'onSurfaceVariant on filled tile',
      );
      expect(
        _contrast(s.onSurfaceVariant, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
        reason: 'onSurfaceVariant on scaffold background',
      );
      // Accent text / text buttons / the "connecting" status colour.
      expect(
        _contrast(s.primary, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: 'primary text on surface',
      );
      expect(
        _contrast(s.primary, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
        reason: 'primary text on scaffold background',
      );
      expect(
        _contrast(s.tertiary, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: 'tertiary status text on surface',
      );
      // Pills: label on primary / error containers.
      expect(
        _contrast(s.onPrimaryContainer, s.primaryContainer),
        greaterThanOrEqualTo(4.5),
        reason: 'onPrimaryContainer on primaryContainer',
      );
      expect(
        _contrast(s.onErrorContainer, s.errorContainer),
        greaterThanOrEqualTo(4.5),
        reason: 'onErrorContainer on errorContainer',
      );
    });
  }
}
