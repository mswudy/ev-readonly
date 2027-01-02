import 'package:material_ui/material_ui.dart';

import 'gps_service.dart';

/// Compact GPS summary for the overview page: altitude is always visible,
/// with heading/accuracy when the phone has a live fix. No coordinates are
/// ever rendered here.
class GpsQuickRow extends StatelessWidget {
  const GpsQuickRow({super.key, required this.gps});

  final GpsService gps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = gps.enabled;
    final active = gps.active;
    final text = !enabled
        ? '海拔 -- m · GPS 辅助未开启'
        : active
        ? '海拔 ${gps.altitudeText} · ${gps.headingText} · 精度 ${gps.accuracyText}'
        : '海拔 -- m · ${gps.status}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        label: text,
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(
              active ? Icons.terrain_rounded : Icons.location_off_rounded,
              size: 16,
              color: active ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
