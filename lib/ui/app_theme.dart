import 'package:material_ui/material_ui.dart';

/// Hero palette for the "round screen" overview card (same in light and dark
/// mode so the gauge always reads like a small instrument cluster).
const Color kHeroStart = Color(0xFF0B1F22);
const Color kHeroEnd = Color(0xFF163B37);
const Color kHeroAccent = Color(0xFF6FE3D3);
const Color kHeroWarning = Color(0xFFFFB454);
const Color kHeroText = Color(0xFFF5FBFA);
const Color kHeroMuted = Color(0xB3F5FBFA);

/// Spacing scale (4 pt base) shared by the top-level screens. Using the named
/// steps keeps tight groups tight and large gaps deliberate instead of a
/// stream of one-off 10/12/14 values.
class AppSpace {
  AppSpace._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
}

/// Apple-HIG-inspired grouped theme: system-grouped background, white (or
/// charcoal) cards without heavy shadows, semantic label colors, restrained
/// teal accent, tabular-friendly large numerals and 44 pt controls.
ThemeData buildAppTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  // Light-mode accent is slightly deeper than the first pass (#0E8F85) so
  // white button text and accent text clear 4.5:1 on white / grouped grey.
  final accent = dark ? const Color(0xFF63D8CB) : const Color(0xFF0B7A72);
  final onAccent = dark ? const Color(0xFF00352F) : Colors.white;
  final bg = dark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
  final card = dark ? const Color(0xFF1C1C1E) : Colors.white;
  final fill = dark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7);
  final label = dark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E);
  final secondary = dark ? const Color(0xFFA1A1A6) : const Color(0xFF6B6B70);
  final separator = dark ? const Color(0xFF38383A) : const Color(0xFFE5E5EA);

  final base = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0E8F85),
    brightness: brightness,
  );
  final scheme = base.copyWith(
    primary: accent,
    onPrimary: onAccent,
    surface: card,
    onSurface: label,
    onSurfaceVariant: secondary,
    surfaceContainerHighest: fill,
    surfaceContainerHigh: fill,
    surfaceContainer: card,
    surfaceContainerLow: card,
    surfaceContainerLowest: card,
    outline: separator,
    outlineVariant: separator,
    primaryContainer: dark ? const Color(0xFF123B37) : const Color(0xFFD9F3EF),
    onPrimaryContainer: dark
        ? const Color(0xFFC5F5EE)
        : const Color(0xFF06413B),
    secondary: dark ? const Color(0xFF64D2FF) : const Color(0xFF0063D6),
    onSecondary: Colors.white,
    secondaryContainer: fill,
    onSecondaryContainer: label,
    tertiary: dark ? const Color(0xFF64D2FF) : const Color(0xFF0063D6),
    onTertiary: Colors.white,
    tertiaryContainer: dark ? const Color(0xFF123246) : const Color(0xFFE1F0FF),
    onTertiaryContainer: dark
        ? const Color(0xFFCBE8FF)
        : const Color(0xFF003A66),
    error: dark ? const Color(0xFFFF6961) : const Color(0xFFFF3B30),
    onError: Colors.white,
    errorContainer: dark ? const Color(0xFF4A1310) : const Color(0xFFFFE5E2),
    onErrorContainer: dark ? const Color(0xFFFFD9D5) : const Color(0xFF7A0B05),
    surfaceTint: Colors.transparent,
    shadow: Colors.transparent,
  );

  final baseTheme = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    splashFactory: InkRipple.splashFactory,
  );
  final textTheme = baseTheme.textTheme
      .apply(bodyColor: label, displayColor: label)
      .copyWith(
        headlineMedium: baseTheme.textTheme.headlineMedium?.copyWith(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: label,
        ),
        headlineSmall: baseTheme.textTheme.headlineSmall?.copyWith(
          fontSize: 24,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: label,
        ),
        titleLarge: baseTheme.textTheme.titleLarge?.copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: label,
        ),
        titleMedium: baseTheme.textTheme.titleMedium?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: label,
        ),
        titleSmall: baseTheme.textTheme.titleSmall?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: label,
        ),
        bodyLarge: baseTheme.textTheme.bodyLarge?.copyWith(
          fontSize: 17,
          height: 1.35,
          color: label,
        ),
        bodyMedium: baseTheme.textTheme.bodyMedium?.copyWith(
          fontSize: 15,
          height: 1.35,
          color: label,
        ),
        bodySmall: baseTheme.textTheme.bodySmall?.copyWith(
          fontSize: 13,
          height: 1.38,
          color: secondary,
        ),
        labelSmall: baseTheme.textTheme.labelSmall?.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: secondary,
        ),
        labelMedium: baseTheme.textTheme.labelMedium?.copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: secondary,
        ),
      );

  RoundedRectangleBorder pill([double radius = 16]) =>
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

  return baseTheme.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: label,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      toolbarHeight: 50,
      iconTheme: IconThemeData(color: label, size: 23),
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: label,
      ),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    dividerTheme: DividerThemeData(color: separator, thickness: 0.7, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: onAccent,
        disabledBackgroundColor: fill,
        disabledForegroundColor: secondary,
        minimumSize: const Size(44, 50),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        elevation: 0,
        shape: pill(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: accent,
        disabledForegroundColor: secondary,
        minimumSize: const Size(44, 50),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        side: BorderSide(color: separator),
        shape: pill(),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: accent,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: pill(12),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: label,
        minimumSize: const Size(44, 44),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: fill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: secondary, fontSize: 15),
      hintStyle: TextStyle(color: secondary, fontSize: 15),
      helperStyle: TextStyle(color: secondary, fontSize: 12.5, height: 1.35),
      helperMaxLines: 3,
      counterStyle: TextStyle(color: secondary, fontSize: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: label,
      ),
      contentTextStyle: TextStyle(fontSize: 15, height: 1.4, color: label),
    ),
  );
}

/// Rounded grouped card used across the dashboard and settings.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.radius = 24,
    this.onTap,
    this.margin,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = color ?? scheme.surface;
    final card = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: Theme.of(context).brightness == Brightness.light
            ? <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(radius),
                child: Padding(padding: padding, child: child),
              ),
      ),
    );
    return margin == null ? card : Padding(padding: margin!, child: card);
  }
}

/// Large title of a top-level screen: 32 pt semibold, one-line supporting
/// subtitle, optional trailing action. The two tabs share this role so they
/// no longer drift between 30 and 34 pt.
class AppScreenTitle extends StatelessWidget {
  const AppScreenTitle({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.xs, AppSpace.xs, 0, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    height: 1.12,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xxs + 1),
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpace.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Quiet grouped-list section heading above an [AppCard]. At 13 pt in the
/// secondary label colour it recedes behind row titles (17 pt semibold),
/// which is the inverse of the earlier 17 pt bold section headings.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
        AppSpace.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

enum SourceTone { accent, neutral, warning }

/// Small pill that labels where a value came from (BMS / 凌博 / 极核云端).
class SourceBadge extends StatelessWidget {
  const SourceBadge({
    super.key,
    required this.label,
    this.icon,
    this.tone = SourceTone.accent,
  });

  final String label;
  final IconData? icon;
  final SourceTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = switch (tone) {
      SourceTone.accent => (scheme.primaryContainer, scheme.onPrimaryContainer),
      SourceTone.neutral => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      SourceTone.warning => (scheme.errorContainer, scheme.onErrorContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft-filled metric tile: label, prominent value, optional footnote.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.valueColor,
    this.emphasized = false,
  });

  final String label;
  final String value;
  final String? hint;
  final Color? valueColor;

  /// Key metric: larger, heavier value that scales down instead of wrapping.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      constraints: BoxConstraints(minHeight: emphasized ? 86 : 78),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style:
                (emphasized
                        ? theme.textTheme.labelMedium
                        : theme.textTheme.labelSmall)
                    ?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: emphasized ? FontWeight.w600 : null,
                    ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: emphasized ? 23 : null,
                fontWeight: emphasized ? FontWeight.w800 : FontWeight.w700,
                letterSpacing: emphasized ? -0.4 : null,
                height: emphasized ? 1.1 : null,
                color: valueColor,
              ),
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
