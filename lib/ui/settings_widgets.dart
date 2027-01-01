import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import 'app_theme.dart';
import 'ble_widgets.dart';

/// Round leading icon used by settings-style grouped rows.
class SettingsRoundIcon extends StatelessWidget {
  const SettingsRoundIcon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 21, color: scheme.onPrimaryContainer),
    );
  }
}

/// One settings row with a title, supporting line and switch. The row is
/// merged into a single semantics node so VoiceOver announces title + state.
class SettingsSwitchRow extends StatelessWidget {
  const SettingsSwitchRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(
          children: [
            Icon(icon, size: 22, color: scheme.primary),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            CupertinoSwitch(
              value: value,
              activeTrackColor: scheme.primary,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

/// Tappable row that pushes another settings page: leading icon, title,
/// one-line summary, trailing chevron. Minimum 64 pt tall.
class SettingsNavRow extends StatelessWidget {
  const SettingsNavRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = subtitle;
    return Semantics(
      button: true,
      label: summary == null ? title : '$title，$summary',
      excludeSemantics: true,
      // excludeSemantics also drops the InkWell's tap action, so the row must
      // carry its own: VoiceOver double-tap then activates the same callback.
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
            child: Row(
              children: [
                SettingsRoundIcon(icon: icon),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (summary != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          summary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Icon(
                  Icons.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bluetooth device row: saved name (or 「未选择」) + role/protocol summary
/// + live phase badge. The subtitle is composed from the actual role, never
/// from a hard-coded model name.
class SettingsDeviceRow extends StatelessWidget {
  const SettingsDeviceRow({
    super.key,
    required this.icon,
    required this.role,
    required this.name,
    required this.detail,
    required this.phase,
  });

  final IconData icon;
  final String role;
  final String? name;
  final String detail;
  final LinkPhase phase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasName = name != null && name!.trim().isNotEmpty;
    final subtitle = hasName ? '$role · $detail' : '$role · 尚未选择';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SettingsRoundIcon(icon: icon),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasName ? name! : '未选择',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        LinkPhaseBadge(phase: phase),
      ],
    );
  }
}
