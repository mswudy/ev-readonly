import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import '../ui/app_theme.dart';
import 'app_updater.dart';
import 'fullscreen_dashboard.dart';
import 'car_metrics.dart';
import 'car_telemetry.dart';
import 'gps_service.dart';
import 'gps_quick_row.dart';
import 'gps_track.dart';
import 'metric_detail_sheet.dart';
import 'ride_history_detail_page.dart';
import 'ride_track.dart';
import 'ride_track_page.dart';
import 'telemetry_history.dart';
import 'track_map.dart';
import 'trend_charts.dart';
import 'trip_computer.dart';

/// Local-first Android car dashboard.
///
/// Four sub-pages live inside the "riding" tab: overview, battery, motor and
/// trip. The original vehicle dash already shows speed/time, so the overview
/// puts the EV-only information (SOC, range, power) first and keeps speed,
/// gear and RPM as one small secondary line. Only BLE readings and local
/// preferences are used; no cloud controller is imported.
class CarDashboardPage extends StatefulWidget {
  const CarDashboardPage({
    super.key,
    required this.ble,
    required this.wheelCircumferenceMm,
    required this.trip,
    required this.gps,
    required this.telemetryRecorder,
    this.appUpdater,
    this.onOpenSettings,
    this.autoFullscreenOnLandscape = false,
    this.isActive = true,
  });

  final EvBleController ble;
  final ValueListenable<int> wheelCircumferenceMm;
  final TripComputer trip;
  final GpsService gps;
  final TelemetryRecorder telemetryRecorder;
  final AppUpdater? appUpdater;
  final VoidCallback? onOpenSettings;

  /// Whether rotating the device to landscape while this (riding) tab is
  /// active automatically opens the immersive fullscreen cockpit. Enabled by
  /// CarApp in production; kept off by default for focused widget tests.
  final bool autoFullscreenOnLandscape;

  /// Whether the riding tab is the currently selected tab. The settings tab is
  /// kept alive in an IndexedStack, so the dashboard must not open the
  /// fullscreen cockpit while it is hidden.
  final bool isActive;

  @override
  State<CarDashboardPage> createState() => _CarDashboardPageState();
}

class _CarDashboardPageState extends State<CarDashboardPage> {
  static const String _prefsPage = 'ev_dashboard_page';
  static const List<String> _pageLabels = <String>['总览', '电池', '电机', '行程'];

  final PageController _controller = PageController();
  int _page = 0;
  bool _autoFullscreenShown = false;
  bool _fullscreenRouteOpen = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restorePage());
  }

  Future<void> _restorePage() async {
    int? saved;
    try {
      final prefs = await SharedPreferences.getInstance();
      saved = prefs.getInt(_prefsPage);
    } catch (_) {
      // Fall back to the overview when storage is unavailable.
    }
    if (!mounted || saved == null || saved < 0 || saved >= _pageLabels.length) {
      return;
    }
    if (saved != _page) {
      setState(() => _page = saved!);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (_controller.page?.round() != _page) {
        _controller.jumpToPage(_page);
      }
    });
  }

  Future<void> _savePage(int page) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefsPage, page);
    } catch (_) {
      // Page memory is a convenience only.
    }
  }

  void _selectPage(int index) {
    if (index < 0 || index >= _pageLabels.length || index == _page) return;
    setState(() => _page = index);
    unawaited(_savePage(index));
    if (_controller.hasClients) {
      unawaited(
        _controller.animateToPage(
          index,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _openFullscreen({bool auto = false}) {
    if (!mounted || _fullscreenRouteOpen) return;
    if (auto) {
      try {
        TestLog.instance.add('ui', '横屏自动进入全屏仪表');
      } catch (_) {}
    }
    _fullscreenRouteOpen = true;
    unawaited(
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => FullscreenDashboardPage(
                ble: widget.ble,
                gps: widget.gps,
                trip: widget.trip,
                wheelCircumferenceMm: widget.wheelCircumferenceMm,
                lockOrientation: !auto,
                autoExitOnPortrait: auto,
              ),
            ),
          )
          .whenComplete(() => _fullscreenRouteOpen = false),
    );
  }

  /// Automatically opens the immersive cockpit once per landscape session.
  /// Backing out with the close button / system back keeps the normal
  /// split dashboard usable in landscape (the flag stays set until the device
  /// returns to portrait). Rotating to portrait resets it, so the next
  /// rotation to landscape opens the cockpit again.
  void _syncAutoFullscreen(bool landscape) {
    if (!landscape) {
      _autoFullscreenShown = false;
      return;
    }
    if (!widget.autoFullscreenOnLandscape ||
        !widget.isActive ||
        _autoFullscreenShown ||
        _fullscreenRouteOpen) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _autoFullscreenShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _fullscreenRouteOpen) return;
      if (!widget.isActive) {
        // Switched to the settings tab before the frame ran.
        _autoFullscreenShown = false;
        return;
      }
      _openFullscreen(auto: true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final updater = widget.appUpdater;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.ble,
        widget.wheelCircumferenceMm,
        widget.trip,
        widget.gps,
        widget.telemetryRecorder,
        ?updater,
      ]),
      builder: (context, _) {
        final telemetry = CarTelemetry.from(
          ble: widget.ble,
          wheelCircumferenceMm: widget.wheelCircumferenceMm.value,
          measuredWhPerKm: widget.trip.measuredWhPerKm,
        );
        final alarms = telemetry.alarms;
        return LayoutBuilder(
          builder: (context, constraints) {
            final landscape = constraints.maxWidth > constraints.maxHeight;
            _syncAutoFullscreen(landscape);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StatusStrip(
                  telemetry: telemetry,
                  appUpdater: updater,
                  onUpdateTap: widget.onOpenSettings,
                  onOpenFullscreen: _openFullscreen,
                ),
                _PagePills(
                  labels: _pageLabels,
                  page: _page,
                  onSelected: _selectPage,
                ),
                if (alarms.isNotEmpty) _AlarmBanner(alarms: alarms),
                Expanded(
                  child: PageView(
                    controller: _controller,
                    onPageChanged: (index) {
                      if (index == _page) return;
                      setState(() => _page = index);
                      unawaited(_savePage(index));
                    },
                    children: [
                      _OverviewPage(
                        telemetry: telemetry,
                        gps: widget.gps,
                        landscape: landscape,
                        onOpenSettings: widget.onOpenSettings,
                      ),
                      _BatteryPage(
                        telemetry: telemetry,
                        trip: widget.trip,
                        landscape: landscape,
                      ),
                      _MotorPage(telemetry: telemetry, landscape: landscape),
                      _TripPage(
                        telemetry: telemetry,
                        trip: widget.trip,
                        gps: widget.gps,
                        telemetryRecorder: widget.telemetryRecorder,
                        landscape: landscape,
                        backgroundRecording: widget.ble.backgroundRecording,
                      ),
                    ],
                  ),
                ),
                const _CarFooter(),
              ],
            );
          },
        );
      },
    );
  }
}

// --------------------------------------------------------------- status bar

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.telemetry,
    required this.appUpdater,
    required this.onUpdateTap,
    this.onOpenFullscreen,
  });

  final CarTelemetry telemetry;
  final AppUpdater? appUpdater;
  final VoidCallback? onUpdateTap;
  final VoidCallback? onOpenFullscreen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final updater = appUpdater;
    final info = updater?.info;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _LinkChip(label: '保护板', state: telemetry.bmsLink),
                _LinkChip(label: '控制器', state: telemetry.controllerLink),
              ],
            ),
          ),
          if (updater != null &&
              updater.hasUpdate &&
              info != null &&
              updater.configured)
            InkWell(
              onTap: onUpdateTap,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.system_update_rounded,
                      size: 14,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '新版本 ›',
                      style: TextStyle(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (onOpenFullscreen != null)
            IconButton(
              tooltip: '全屏仪表',
              onPressed: onOpenFullscreen,
              icon: const Icon(Icons.fullscreen_rounded, size: 22),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            ),
        ],
      ),
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.label, required this.state});

  final String label;
  final CarLinkState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color color = switch (state) {
      CarLinkState.live =>
        isDark ? const Color(0xFF5DD487) : const Color(0xFF1F8F4E),
      CarLinkState.connecting =>
        isDark ? const Color(0xFFFFB454) : const Color(0xFFB26A00),
      CarLinkState.stale =>
        isDark ? const Color(0xFFFF6B5E) : const Color(0xFFC62828),
      CarLinkState.offline => scheme.outline,
    };
    return Semantics(
      label: '$label ${state.label}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            '$label${state.label}',
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PagePills extends StatelessWidget {
  const _PagePills({
    required this.labels,
    required this.page,
    required this.onSelected,
  });

  final List<String> labels;
  final int page;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Row(
        children: List<Widget>.generate(labels.length, (index) {
          final selected = index == page;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: index == 0 ? 0 : 3,
                right: index == labels.length - 1 ? 0 : 3,
              ),
              child: Semantics(
                button: true,
                selected: selected,
                label: '${labels[index]}页',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => onSelected(index),
                  borderRadius: BorderRadius.circular(999),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      labels[index],
                      style: TextStyle(
                        color: selected
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                        fontSize: 14.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _AlarmBanner extends StatelessWidget {
  const _AlarmBanner({required this.alarms});

  final List<CarAlarm> alarms;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final severe = alarms.any((alarm) => alarm.severe);
    final color = severe
        ? (isDark ? const Color(0xFFFF6B5E) : const Color(0xFFC62828))
        : (isDark ? const Color(0xFFFFB454) : const Color(0xFFB26A00));
    final message = alarms.map((alarm) => alarm.message).join('；');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        0,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(Icons.warning_amber_rounded, color: color, size: 18),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                liveRegion: true,
                label: message,
                excludeSemantics: true,
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ overview

class _OverviewPage extends StatelessWidget {
  const _OverviewPage({
    required this.telemetry,
    required this.gps,
    required this.landscape,
    required this.onOpenSettings,
  });

  final CarTelemetry telemetry;
  final GpsService gps;
  final bool landscape;
  final VoidCallback? onOpenSettings;

  List<Widget> _tiles(BuildContext context) {
    void openDetail() {
      unawaited(showMetricDetailSheet(context, telemetry: telemetry, gps: gps));
    }

    return <Widget>[
      _MetricTile(
        label: '电池总压',
        value: telemetry.packVoltageText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '电池电流',
        value: telemetry.packCurrentText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '单体压差',
        value: telemetry.cellDeltaText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: 'MOS 温度',
        value: telemetry.mosTemperatureText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '控制器温度',
        value: telemetry.controllerTemperatureText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '电机温度',
        value: telemetry.motorTemperatureText,
        onTap: openDetail,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (landscape) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _EnergyHero(telemetry: telemetry, landscape: true),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  _SmallSpeedLine(telemetry: telemetry),
                  const SizedBox(height: AppSpace.xs),
                  GpsQuickRow(gps: gps),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              flex: 12,
              child: SingleChildScrollView(
                child: telemetry.hasSavedOrLive
                    ? _MetricGrid(tiles: _tiles(context), columns: 2)
                    : _CarEmptyCard(onOpenSettings: onOpenSettings),
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EnergyHero(telemetry: telemetry, landscape: false),
          const SizedBox(height: AppSpace.sm),
          _SmallSpeedLine(telemetry: telemetry),
          const SizedBox(height: AppSpace.xs),
          GpsQuickRow(gps: gps),
          const SizedBox(height: AppSpace.sm),
          if (telemetry.hasSavedOrLive)
            _MetricGrid(tiles: _tiles(context), columns: 2)
          else
            _CarEmptyCard(onOpenSettings: onOpenSettings),
        ],
      ),
    );
  }
}

class _EnergyHero extends StatelessWidget {
  const _EnergyHero({required this.telemetry, required this.landscape});

  final CarTelemetry telemetry;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final soc = telemetry.socPercent;
    final socFraction = soc == null
        ? null
        : (soc.clamp(0, 100) / 100.0).toDouble();
    final socColor = (soc != null && soc <= kCarLowSocWarnPercent)
        ? kHeroWarning
        : kHeroAccent;
    return Container(
      padding: EdgeInsets.fromLTRB(
        landscape ? 14 : 18,
        landscape ? 10 : 16,
        landscape ? 14 : 18,
        landscape ? 10 : 16,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kHeroStart, kHeroEnd],
        ),
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _SocRing(
            fraction: socFraction,
            color: socColor,
            size: landscape ? 104 : 132,
            label: soc == null ? '--' : '${soc.clamp(0, 100)}%',
          ),
          SizedBox(width: landscape ? 14 : 18),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _HeroStat(
                  label: '预计续航',
                  value: telemetry.rangeText,
                  hint: telemetry.rangeSource,
                  compact: landscape,
                ),
                SizedBox(height: landscape ? 6 : 10),
                _HeroStat(
                  label: '实时功率',
                  value: telemetry.powerText,
                  hint: telemetry.powerSource == null
                      ? (telemetry.powerWatts == null ? '数据不足' : null)
                      : '来自${telemetry.powerSource}',
                  compact: landscape,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    this.hint,
    this.compact = false,
  });

  final String label;
  final String value;
  final String? hint;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label $value${hint == null ? '' : '，$hint'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: kHeroMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: kHeroText,
                fontSize: compact ? 24 : 28,
                height: 1.05,
                fontWeight: FontWeight.w800,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kHeroMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

class _SmallSpeedLine extends StatelessWidget {
  const _SmallSpeedLine({required this.telemetry});

  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        label:
            '车速 ${telemetry.speedText} 公里每小时，挡位 ${telemetry.gearText}，转速 ${telemetry.rpmText}',
        excludeSemantics: true,
        child: Text(
          telemetry.secondaryLine,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Fixed two-column grid of metric tiles. Kept as rows (instead of a nested
/// GridView) so it can live inside a scroll view without unbounded height.
class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.tiles, this.columns = 2});

  final List<Widget> tiles;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += columns) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + columns < tiles.length ? 8 : 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < columns; j++) ...[
                if (j > 0) const SizedBox(width: 8),
                Expanded(
                  child: i + j < tiles.length
                      ? tiles[i + j]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: '$label $value',
      button: onTap != null,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: scheme.outline,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 22,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- battery

class _BatteryPage extends StatelessWidget {
  const _BatteryPage({
    required this.telemetry,
    required this.trip,
    required this.landscape,
  });

  final CarTelemetry telemetry;
  final TripComputer trip;
  final bool landscape;

  List<Widget> _tiles(BuildContext context) {
    void openDetail() {
      unawaited(showMetricDetailSheet(context, telemetry: telemetry));
    }

    return <Widget>[
      _MetricTile(
        label: '剩余 / 设计容量',
        value: telemetry.bmsCapacityText,
        onTap: openDetail,
      ),
      _MetricTile(label: 'SOH', value: telemetry.bmsSohText, onTap: openDetail),
      _MetricTile(
        label: '循环次数',
        value: telemetry.bmsCyclesText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: 'MOS 温度',
        value: telemetry.mosTemperatureText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '告警',
        value: telemetry.alarmBitsText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '今日实测能耗',
        value: trip.todayEnergyText,
        onTap: openDetail,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cellCard = _CellCard(telemetry: telemetry);
    final stats = _MetricGrid(tiles: _tiles(context), columns: 2);
    if (landscape) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: _BatteryHero(telemetry: telemetry, landscape: true),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              flex: 12,
              child: SingleChildScrollView(
                child: Column(
                  children: [cellCard, const SizedBox(height: 10), stats],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BatteryHero(telemetry: telemetry, landscape: false),
          const SizedBox(height: 10),
          cellCard,
          const SizedBox(height: 10),
          stats,
        ],
      ),
    );
  }
}

class _BatteryHero extends StatelessWidget {
  const _BatteryHero({required this.telemetry, required this.landscape});

  final CarTelemetry telemetry;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final soc = telemetry.socPercent;
    final socFraction = soc == null
        ? null
        : (soc.clamp(0, 100) / 100.0).toDouble();
    final socColor = (soc != null && soc <= kCarLowSocWarnPercent)
        ? kHeroWarning
        : kHeroAccent;
    return Container(
      padding: EdgeInsets.fromLTRB(
        landscape ? 14 : 18,
        landscape ? 10 : 16,
        landscape ? 14 : 18,
        landscape ? 10 : 16,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kHeroStart, kHeroEnd],
        ),
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _SocRing(
            fraction: socFraction,
            color: socColor,
            size: landscape ? 100 : 122,
            label: soc == null ? '--' : '${soc.clamp(0, 100)}%',
          ),
          SizedBox(width: landscape ? 14 : 18),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      '保护板',
                      style: TextStyle(
                        color: kHeroMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        telemetry.bms != null
                            ? telemetry.bmsStateText
                            : telemetry.bmsLink.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kHeroText,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _HeroStat(
                        label: '总压',
                        value: telemetry.packVoltageText,
                        compact: true,
                      ),
                    ),
                    Expanded(
                      child: _HeroStat(
                        label: '电流',
                        value: telemetry.packCurrentText,
                        compact: true,
                      ),
                    ),
                  ],
                ),
                if (telemetry.bmsName != null &&
                    telemetry.bmsName!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    telemetry.bmsName!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: kHeroMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CellCard extends StatelessWidget {
  const _CellCard({required this.telemetry});

  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cells = telemetry.validCellVoltages;
    final count = telemetry.cellCount;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '单体电压',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                count > 0 ? '$count 串' : '-- 串',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 76,
            width: double.infinity,
            child: CustomPaint(
              painter: _CellBarsPainter(
                voltages: cells,
                barColor: scheme.primary.withValues(alpha: 0.55),
                minColor: theme.brightness == Brightness.dark
                    ? const Color(0xFFFFB454)
                    : const Color(0xFFD98A00),
                maxColor: theme.brightness == Brightness.dark
                    ? const Color(0xFF6FE3D3)
                    : const Color(0xFF0E8C84),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              telemetry.cellSummaryText,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (telemetry.bms == null) ...[
            const SizedBox(height: 4),
            Text(
              '保护板未连接，单体数据暂不可用',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _CellBarsPainter extends CustomPainter {
  const _CellBarsPainter({
    required this.voltages,
    required this.barColor,
    required this.minColor,
    required this.maxColor,
  });

  final List<double> voltages;
  final Color barColor;
  final Color minColor;
  final Color maxColor;

  @override
  void paint(Canvas canvas, Size size) {
    final slots = voltages.isEmpty ? 24 : voltages.length;
    final slot = size.width / slots;
    final barW = math.min(14.0, slot * 0.62);
    if (voltages.isEmpty) {
      final paint = Paint()..color = barColor.withValues(alpha: 0.35);
      for (var i = 0; i < slots; i++) {
        final rect = Rect.fromLTWH(
          i * slot + (slot - barW) / 2,
          size.height - 6,
          barW,
          6,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(barW * 0.3)),
          paint,
        );
      }
      return;
    }
    final minV = voltages.reduce(math.min);
    final maxV = voltages.reduce(math.max);
    final uniform = maxV - minV < 0.0005;
    final low = minV - 0.02;
    final high = maxV + 0.02;
    final span = math.max(0.02, high - low);
    for (var i = 0; i < slots; i++) {
      final v = voltages[i];
      final fraction = ((v - low) / span).clamp(0.12, 1.0);
      final barHeight = size.height * fraction;
      final color = uniform
          ? barColor
          : (v <= minV + 0.0001
                ? minColor
                : (v >= maxV - 0.0001 ? maxColor : barColor));
      final rect = Rect.fromLTWH(
        i * slot + (slot - barW) / 2,
        size.height - barHeight,
        barW,
        barHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(barW * 0.3)),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CellBarsPainter oldDelegate) {
    if (oldDelegate.barColor != barColor ||
        oldDelegate.minColor != minColor ||
        oldDelegate.maxColor != maxColor) {
      return true;
    }
    if (oldDelegate.voltages.length != voltages.length) return true;
    for (var i = 0; i < voltages.length; i++) {
      if (oldDelegate.voltages[i] != voltages[i]) return true;
    }
    return false;
  }
}

// --------------------------------------------------------------------- motor

class _MotorPage extends StatelessWidget {
  const _MotorPage({required this.telemetry, required this.landscape});

  final CarTelemetry telemetry;
  final bool landscape;

  List<Widget> _tiles(BuildContext context) {
    void openDetail() {
      unawaited(showMetricDetailSheet(context, telemetry: telemetry));
    }

    return <Widget>[
      _MetricTile(
        label: '母线电压',
        value: telemetry.busVoltageText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '母线电流',
        value: telemetry.busCurrentText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '控制器功率',
        value: telemetry.controllerOnlyPowerText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '相电流',
        value: telemetry.phaseCurrentText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '控制器温度',
        value: telemetry.controllerTemperatureText,
        onTap: openDetail,
      ),
      _MetricTile(
        label: '电机温度',
        value: telemetry.motorTemperatureText,
        onTap: openDetail,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final hero = _MotorHero(telemetry: telemetry, landscape: landscape);
    final grid = _MetricGrid(tiles: _tiles(context), columns: 2);
    if (landscape) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 11, child: hero),
            const SizedBox(width: AppSpace.md),
            Expanded(flex: 12, child: SingleChildScrollView(child: grid)),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hero, const SizedBox(height: 10), grid],
      ),
    );
  }
}

class _MotorHero extends StatelessWidget {
  const _MotorHero({required this.telemetry, required this.landscape});

  final CarTelemetry telemetry;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final controller = telemetry.controller;
    return Container(
      padding: EdgeInsets.fromLTRB(
        landscape ? 16 : 18,
        landscape ? 12 : 16,
        landscape ? 16 : 18,
        landscape ? 12 : 16,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kHeroStart, kHeroEnd],
        ),
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: _HeroStat(
                  label: '挡位',
                  value: telemetry.gearText,
                  compact: landscape,
                ),
              ),
              Expanded(
                child: _HeroStat(
                  label: '电机转速',
                  value: telemetry.rpmText,
                  compact: landscape,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _HeroStat(
                  label: '车速（换算）',
                  value: '${telemetry.speedText} km/h',
                  compact: true,
                ),
              ),
              Expanded(
                child: _HeroStat(
                  label: '控制器',
                  value: telemetry.controllerLink.label,
                  hint: controller == null ? '数据不可用' : null,
                  compact: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '故障：${telemetry.faultText}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kHeroMuted,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------- trip

class _TripPage extends StatelessWidget {
  const _TripPage({
    required this.telemetry,
    required this.trip,
    required this.gps,
    required this.telemetryRecorder,
    required this.landscape,
    required this.backgroundRecording,
  });

  final CarTelemetry telemetry;
  final TripComputer trip;
  final GpsService gps;
  final TelemetryRecorder telemetryRecorder;
  final bool landscape;
  final bool backgroundRecording;

  Future<void> _confirmReset(
    BuildContext context, {
    required String title,
    required String message,
    required VoidCallback onConfirm,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('重置'),
          ),
        ],
      ),
    );
    if (confirmed == true) onConfirm();
  }

  @override
  Widget build(BuildContext context) {
    final sessionCard = _TripCard(
      title: '本次',
      subtitle: 'App 启动以来',
      distance: trip.sessionDistanceText,
      duration: trip.sessionDurationText,
      facts: <(String, String)>[
        ('平均速度', trip.sessionAvgSpeedText),
        ('最高速度', trip.sessionMaxSpeedText),
        ('能耗', trip.sessionEnergyText),
        ('电耗', trip.sessionWhPerKmText),
      ],
      resetLabel: '重置本次',
      onReset: () => _confirmReset(
        context,
        title: '重置本次行程？',
        message: '只清零本次里程、时长、能耗与最高车速；今日累计不变。',
        onConfirm: trip.resetSession,
      ),
    );
    final todayCard = _TripCard(
      title: '今日',
      subtitle: backgroundRecording ? '本机记录 · 支持后台' : '本机记录 · 仅前台',
      distance: trip.todayDistanceText,
      duration: trip.todayDurationText,
      facts: <(String, String)>[
        ('平均速度', trip.todayAvgSpeedText),
        ('最高速度', trip.todayMaxSpeedText),
        ('能耗', trip.todayEnergyText),
        ('电耗', trip.todayWhPerKmText),
      ],
      resetLabel: '重置今日',
      onReset: () => _confirmReset(
        context,
        title: '重置今日累计？',
        message: '清零今日里程、时长、能耗与电耗学习样本，同时重置本次行程。',
        onConfirm: trip.resetToday,
      ),
    );
    final rangeCard = _TripRangeCard(telemetry: telemetry, trip: trip);
    final gpsCard = _GpsCard(gps: gps, telemetry: telemetry);
    final historyCard = _RideHistoryCard(
      trip: trip,
      onOpen: (record) {
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => RideHistoryDetailPage(
                record: record,
                telemetryStore: telemetryRecorder.store,
              ),
            ),
          ),
        );
      },
    );
    final track = RideTrack.fromSamples(gps.todaySamples);
    final latest = track.latestSegment;
    final trackSamples = latest?.samples ?? const <GpsSample>[];
    final trackCard = _TrackCard(
      samples: trackSamples,
      height: landscape ? 170 : 220,
      onOpen: () {
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => RideTrackPage(samples: trackSamples),
            ),
          ),
        );
      },
    );
    final trendCard = _TrendCard(recorder: telemetryRecorder);
    final note = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        '${backgroundRecording ? '开启后台记录：锁屏/切后台会继续记录（建议允许通知，以便看到“骑行记录中”）' : '仅在前台且蓝牙数据新鲜时计入；切到后台、锁屏会暂停记录'}；'
        '断连超过 5 秒的时段不计。'
        '里程由控制器转速与后轮周长换算，载重/胎压/磨损会让实际值有约 ±2–3% 差异。',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontSize: 12, height: 1.35),
      ),
    );
    if (landscape) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.xs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: SingleChildScrollView(
                child: Column(
                  children: [sessionCard, const SizedBox(height: 8), note],
                ),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              flex: 12,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    todayCard,
                    const SizedBox(height: 8),
                    trackCard,
                    const SizedBox(height: 8),
                    trendCard,
                    const SizedBox(height: 8),
                    rangeCard,
                    const SizedBox(height: 8),
                    gpsCard,
                    const SizedBox(height: 8),
                    historyCard,
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          sessionCard,
          const SizedBox(height: 10),
          todayCard,
          const SizedBox(height: 10),
          trackCard,
          const SizedBox(height: 10),
          trendCard,
          const SizedBox(height: 10),
          rangeCard,
          const SizedBox(height: 10),
          gpsCard,
          const SizedBox(height: 10),
          historyCard,
          const SizedBox(height: 8),
          note,
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.title,
    required this.subtitle,
    required this.distance,
    required this.duration,
    required this.facts,
    required this.resetLabel,
    required this.onReset,
  });

  final String title;
  final String subtitle;
  final String distance;
  final String duration;
  final List<(String, String)> facts;
  final String resetLabel;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    distance,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontSize: 34,
                      height: 1.05,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  duration,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _FactGrid(facts: facts),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onReset,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(resetLabel),
            ),
          ),
        ],
      ),
    );
  }
}

class _FactGrid extends StatelessWidget {
  const _FactGrid({required this.facts});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rows = <Widget>[];
    for (var i = 0; i < facts.length; i += 2) {
      rows.add(
        Padding(
          padding: EdgeInsets.only(bottom: i + 2 < facts.length ? 8 : 0),
          child: Row(
            children: [
              for (var j = 0; j < 2; j++) ...[
                if (j > 0) const SizedBox(width: 12),
                Expanded(
                  child: i + j < facts.length
                      ? _Fact(label: facts[i + j].$1, value: facts[i + j].$2)
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DefaultTextStyle.merge(
          style: TextStyle(color: scheme.onSurface),
          child: Column(children: rows),
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: scheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RideHistoryCard extends StatelessWidget {
  const _RideHistoryCard({required this.trip, this.onOpen});

  final TripComputer trip;
  final ValueChanged<RideRecord>? onOpen;

  String _timeLabel(RideRecord record) {
    final start = record.startedAt.toLocal();
    final end = record.endedAt.toLocal();
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final sameDay =
        start.year == now.year &&
        start.month == now.month &&
        start.day == now.day;
    final date = sameDay ? '今天' : '${start.month}-${start.day}';
    final endPart = '${two(end.hour)}:${two(end.minute)}';
    return '$date ${two(start.hour)}:${two(start.minute)}–$endPart';
  }

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空骑行记录？'),
        content: const Text('删除所有已保存的骑行记录（今天的累计与当前进行中的骑行不受影响）。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) await trip.clearRideRecords();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final records = trip.rideRecords;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '骑行记录',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '共 ${records.length} 条 · 仅本机',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (records.isEmpty)
            Text(
              '还没有骑行记录。移动超过 0.2 km、持续 30 秒以上，并在停车 3 分钟后自动保存一程；关闭 App 或重置时会结算符合条件的进行中骑行。',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                height: 1.35,
              ),
            )
          else ...[
            for (var i = 0; i < records.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onOpen == null ? null : () => onOpen!(records[i]),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _timeLabel(records[i]),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (onOpen != null)
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 18,
                              color: scheme.outline,
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${carTripDistanceText(records[i].distanceKm)} · '
                        '${carDurationText(Duration(milliseconds: records[i].movingMs))} · '
                        '平均 ${records[i].avgSpeedKmh?.round() ?? '--'} km/h · '
                        '最高 ${records[i].maxSpeedKmh.round()} km/h',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      Text(
                        '能耗 ${records[i].energyWh.round()} Wh · 电耗 '
                        '${records[i].whPerKm == null ? '--' : '${records[i].whPerKm!.toStringAsFixed(1)} Wh/km'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _confirmClear(context),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('清空记录'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GpsCard extends StatelessWidget {
  const _GpsCard({required this.gps, required this.telemetry});

  final GpsService gps;
  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Widget body;
    if (!gps.enabled) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'GPS 辅助未开启',
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '方向、海拔、GPS 与控制器速度对照、轮周校准参考；仅在本机使用，不上传位置。',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => gps.setEnabled(true),
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: const Text('开启 GPS 辅助'),
          ),
        ],
      );
    } else if (!gps.active) {
      final state = gps.state;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'GPS 辅助',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  gps.status,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (state == GpsState.serviceDisabled)
                OutlinedButton.icon(
                  onPressed: gps.openLocationSettings,
                  icon: const Icon(Icons.location_searching_rounded, size: 18),
                  label: const Text('打开定位开关'),
                ),
              if (state == GpsState.permissionDenied ||
                  state == GpsState.permissionDeniedForever)
                OutlinedButton.icon(
                  onPressed: gps.openAppSettings,
                  icon: const Icon(Icons.settings_rounded, size: 18),
                  label: const Text('打开应用设置'),
                ),
              TextButton.icon(
                onPressed: gps.retry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重试'),
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'GPS 辅助',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '仅本机使用',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _FactGrid(
            facts: <(String, String)>[
              ('方向', gps.headingText),
              ('海拔', gps.altitudeText),
              ('GPS 速度', gps.speedText),
              ('定位精度', gps.accuracyText),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '控制器速度 ${telemetry.speedText} km/h；轮周校准页可对比两者获得周长建议。',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              height: 1.3,
            ),
          ),
          if (!gps.backgroundGranted) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () {
                  unawaited(gps.requestBackgroundPermission());
                },
                icon: const Icon(Icons.location_on_rounded, size: 18),
                label: const Text('允许始终定位（锁屏记录 GPS）'),
              ),
            ),
          ],
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: body,
    );
  }
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({
    required this.samples,
    required this.height,
    required this.onOpen,
  });

  final List<GpsSample> samples;
  final double height;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = samples.isEmpty;
    final segment = RideTrackSegment(samples: samples);
    final minAlt = segment.minAltitudeM;
    final maxAlt = segment.maxAltitudeM;
    final altitude = minAlt == null || maxAlt == null
        ? '--'
        : '约 ${minAlt.round()}–${maxAlt.round()} m';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.route_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Text(
                '最近轨迹',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (!empty)
                TextButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_full_rounded, size: 15),
                  label: const Text('大图'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
            ],
          ),
          if (empty)
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.location_searching_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '开启 GPS 辅助并骑行后，这里会显示最近一段轨迹和高德地图底图（需联网）。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            const SizedBox(height: 6),
            RideTrackMap(
              samples: samples,
              height: height,
              interactive: false,
              currentPosition: samples.last,
              onTap: (_) => onOpen(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _TrackMeta(label: '轨迹点', value: '${segment.sampleCount}'),
                _TrackMeta(
                  label: '时长',
                  value: carDurationText(segment.duration),
                ),
                _TrackMeta(label: '海拔', value: altitude),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrackMeta extends StatelessWidget {
  const _TrackMeta({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.recorder});

  final TelemetryRecorder recorder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: RideTrendCharts(
        samples: recorder.todaySamples,
        title: '今日趋势',
        maxPoints: 120,
        chartHeight: 52,
        emptyText: '开始骑行并记录几秒后，这里会显示功率、母线电流和海拔曲线',
      ),
    );
  }
}

class _TripRangeCard extends StatelessWidget {
  const _TripRangeCard({required this.telemetry, required this.trip});

  final CarTelemetry telemetry;
  final TripComputer trip;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final measured = trip.measuredWhPerKm;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _Fact(label: '预计续航', value: telemetry.rangeText),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Fact(
              label: measured == null ? '电耗（默认 50 Wh/km）' : '实测电耗',
              value: measured == null
                  ? '默认 50 Wh/km'
                  : '${measured.toStringAsFixed(1)} Wh/km',
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ shared

class _SocRing extends StatelessWidget {
  const _SocRing({
    required this.fraction,
    required this.color,
    required this.size,
    required this.label,
  });

  final double? fraction;
  final Color color;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label == '--' ? '电量未知' : '电池电量 $label',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _SocRingPainter(fraction: fraction, color: color),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: kHeroText,
                    fontSize: size * 0.25,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'SOC',
                  style: TextStyle(
                    color: kHeroMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SocRingPainter extends CustomPainter {
  const _SocRingPainter({required this.fraction, required this.color});

  final double? fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = kHeroText.withValues(alpha: 0.14);
    canvas.drawCircle(center, radius, track);
    final f = fraction;
    if (f == null) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * f.clamp(0.0, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _SocRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

class _CarEmptyCard extends StatelessWidget {
  const _CarEmptyCard({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.link_rounded, color: scheme.primary, size: 20),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  '连接车辆',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '在设置里选择彦阳保护板和凌博控制器。仪表数据只来自车辆蓝牙，不接极核云端。',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
              label: const Text('前往设置'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarFooter extends StatelessWidget {
  const _CarFooter();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 5),
          Text(
            '纯本地 · 只读数据 · 无云端',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
