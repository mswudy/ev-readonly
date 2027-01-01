import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';

/// Small pill showing the BLE link phase.
class LinkPhaseBadge extends StatelessWidget {
  const LinkPhaseBadge({super.key, required this.phase});

  final LinkPhase phase;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    late final String text;
    late final Color background;
    late final Color foreground;
    switch (phase) {
      case LinkPhase.idle:
        text = '未连接';
        background = colors.surfaceContainerHighest;
        foreground = colors.onSurfaceVariant;
      case LinkPhase.connecting:
        text = '连接中';
        background = colors.secondaryContainer;
        foreground = colors.onSecondaryContainer;
      case LinkPhase.connected:
        text = '已连接';
        background = colors.tertiaryContainer;
        foreground = colors.onTertiaryContainer;
      case LinkPhase.active:
        text = '采集中';
        background = colors.primaryContainer;
        foreground = colors.onPrimaryContainer;
      case LinkPhase.error:
        text = '异常';
        background = colors.errorContainer;
        foreground = colors.onErrorContainer;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Keeps the tail of a peripheral identifier readable in narrow rows.
String shortDeviceId(String id) {
  if (id.length <= 12) return id;
  return '…${id.substring(id.length - 8)}';
}

/// Local wall-clock `HH:mm:ss` for "last updated" footnotes.
String formatClock(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
