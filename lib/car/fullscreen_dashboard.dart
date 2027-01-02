import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import 'car_telemetry.dart';
import 'gps_service.dart';
import 'high_contrast.dart';
import 'trip_computer.dart';

/// Cockpit palette for the full-screen instrument: near-black panels with
/// pure white text and bright accents so it stays readable in direct sun.
/// Kept local to the instrument so the rest of the car UI is untouched.
const Color _kBackground = Color(0xFF000000);
const Color _kPanel = Color(0xFF101315);
const Color _kPanelBorder = Color(0xFF3F464A);
const Color _kTrack = Color(0xFF2B3134);
const Color _kText = Color(0xFFFFFFFF);
const Color _kMuted = Color(0xFFD7DBDD);
const Color _kAccent = Color(0xFF5CFFE1);
const Color _kOnAccent = Color(0xFF000000);
const Color _kWarning = Color(0xFFFFD60A);
const Color _kDanger = Color(0xFFFF7A70);

const TextStyle _kLabelStyle = TextStyle(
  color: _kMuted,
  fontSize: 13,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.6,
);

TextStyle _valueStyle({double fontSize = 32}) {
  return TextStyle(
    color: _kText,
    fontSize: fontSize,
    height: 1.05,
    fontWeight: FontWeight.w900,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );
}

Color _linkColor(CarLinkState state) => switch (state) {
  CarLinkState.live => _kAccent,
  CarLinkState.connecting => _kWarning,
  CarLinkState.stale => _kDanger,
  CarLinkState.offline => _kMuted,
};

BoxDecoration _panelDecoration({double radius = 20, Color? borderColor}) {
  return BoxDecoration(
    color: _kPanel,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor ?? _kPanelBorder, width: 1.2),
  );
}

/// Full-screen, high-contrast instrument cluster for the car edition.
///
/// The page is a self-contained route: pass the same [ble], [gps], [trip] and
/// [wheelCircumferenceMm] instances the car home page already owns, so the
/// full-screen view shows the same live data and keeps the trip computer
/// running:
///
/// ```dart
/// Navigator.of(context).push(
///   MaterialPageRoute<void>(
///     builder: (_) => FullscreenDashboardPage(
///       ble: ble,
///       gps: gps,
///       trip: trip,
///       wheelCircumferenceMm: wheelCircumferenceMm,
///     ),
///   ),
/// );
/// ```
///
/// Layout: landscape uses a three-column cockpit (large speed, 2x2 metrics,
/// altitude/GPS/BMS/controller status); portrait and very short windows use a
/// scrollable stack, so no screen size overflows. Everything rebuilds from
/// [AnimatedBuilder] on the BLE controller, GPS service, trip computer and
/// wheel-circumference notifier.
///
/// System UI: on entry it tries to lock landscape and go immersive
/// ([SystemChrome.setPreferredOrientations] +
/// [SystemChrome.setEnabledSystemUIMode] with
/// [SystemUiMode.immersiveSticky]); on dispose it restores all orientations
/// and [SystemUiMode.edgeToEdge]. Platform failures are swallowed so widget
/// tests and platforms without the channel never crash. Pass
/// `lockSystemUi: false` (for example in widget tests or when a host already
/// owns the system UI) to skip those platform calls entirely.
///
/// Closing: tapping the top-left close button calls [onClose] when provided,
/// otherwise it pops the current route (`Navigator.maybePop`); the system back
/// gesture also pops the route and then triggers the dispose restore.
///
/// Auto mode (rotating the phone to landscape with auto-rotate on): the car
/// dashboard pushes this page with `lockOrientation: false` and
/// `autoExitOnPortrait: true`. The device keeps its own orientation so rotating
/// back to portrait pops the page automatically; the page is still immersive.
class FullscreenDashboardPage extends StatefulWidget {
  const FullscreenDashboardPage({
    super.key,
    required this.ble,
    required this.gps,
    required this.trip,
    required this.wheelCircumferenceMm,
    this.onClose,
    this.lockSystemUi = true,
    this.lockOrientation = true,
    this.autoExitOnPortrait = false,
  });

  final EvBleController ble;
  final GpsService gps;
  final TripComputer trip;
  final ValueListenable<int> wheelCircumferenceMm;

  /// Called when the close button is tapped. When null the page pops itself.
  final VoidCallback? onClose;

  /// Whether to lock landscape + immersive mode on entry and restore the
  /// system UI on dispose. Disable in widget tests to avoid platform calls.
  final bool lockSystemUi;

  /// Whether entering locks the device to landscape. The manual fullscreen
  /// button keeps this true; the automatic landscape entry keeps it false so
  /// the device can rotate back to portrait.
  final bool lockOrientation;

  /// When true (automatic landscape entry), rotating back to portrait pops
  /// this page automatically. Manual fullscreen keeps this false and waits
  /// for the close button / back gesture.
  final bool autoExitOnPortrait;

  @override
  State<FullscreenDashboardPage> createState() =>
      _FullscreenDashboardPageState();
}

class _FullscreenDashboardPageState extends State<FullscreenDashboardPage> {
  bool _autoExitScheduled = false;

  @override
  void initState() {
    super.initState();
    if (widget.lockSystemUi) {
      unawaited(_enterFullscreen());
    }
  }

  @override
  void didUpdateWidget(covariant FullscreenDashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lockSystemUi != oldWidget.lockSystemUi) {
      if (widget.lockSystemUi) {
        unawaited(_enterFullscreen());
      } else {
        unawaited(_restoreSystemUi());
      }
    }
  }

  /// Locks landscape and immersive-sticky. Each platform call is isolated in
  /// its own try/catch: a missing channel (widget tests, desktop) must never
  /// break the instrument or leave the other call un-attempted.
  Future<void> _enterFullscreen() async {
    if (widget.lockOrientation) {
      try {
        await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } catch (_) {
        // Platform channel unavailable: keep whatever orientation we are in.
      }
    }
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {
      // Platform channel unavailable or immersive mode unsupported.
    }
  }

  Future<void> _restoreSystemUi() async {
    try {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    } catch (_) {
      // Restoring is best effort.
    }
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {
      // Restoring is best effort.
    }
  }

  @override
  void dispose() {
    if (widget.lockSystemUi) {
      unawaited(_restoreSystemUi());
    }
    super.dispose();
  }

  void _handleClose() {
    final onClose = widget.onClose;
    if (onClose != null) {
      onClose();
      return;
    }
    Navigator.maybePop(context);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.autoExitOnPortrait &&
        MediaQuery.orientationOf(context) == Orientation.portrait &&
        !_autoExitScheduled) {
      _autoExitScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (MediaQuery.orientationOf(context) == Orientation.portrait) {
          try {
            TestLog.instance.add('ui', '转回竖屏，自动退出全屏仪表');
          } catch (_) {}
          Navigator.maybePop(context);
        } else {
          _autoExitScheduled = false;
        }
      });
    }
    return Theme(
      data: buildHighContrastTheme(dark: true),
      child: Scaffold(
        backgroundColor: _kBackground,
        body: SafeArea(
          child: AnimatedBuilder(
            animation: Listenable.merge(<Listenable>[
              widget.ble,
              widget.gps,
              widget.trip,
              widget.wheelCircumferenceMm,
            ]),
            builder: (context, _) {
              final telemetry = CarTelemetry.from(
                ble: widget.ble,
                wheelCircumferenceMm: widget.wheelCircumferenceMm.value,
                measuredWhPerKm: widget.trip.measuredWhPerKm,
              );
              return LayoutBuilder(
                builder: (context, constraints) {
                  final landscape =
                      constraints.maxWidth > constraints.maxHeight;
                  // The split cockpit needs a minimum height to keep its
                  // bounded tiles comfortable; below that (or in portrait) use
                  // the scrollable stack, which cannot overflow.
                  final split = landscape && constraints.maxHeight >= 300;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TopBar(onExit: _handleClose),
                      Expanded(
                        child: split
                            ? MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.2,
                                child: _SplitCockpit(
                                  telemetry: telemetry,
                                  gps: widget.gps,
                                  trip: widget.trip,
                                ),
                              )
                            : SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  4,
                                  14,
                                  14,
                                ),
                                child: _StackedCockpit(
                                  telemetry: telemetry,
                                  gps: widget.gps,
                                  trip: widget.trip,
                                  landscape: landscape,
                                ),
                              ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- top bar

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 12, 0),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey<String>('fullscreen-close'),
            onPressed: onExit,
            tooltip: '退出全屏',
            iconSize: 28,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 46, height: 44),
            style: IconButton.styleFrom(foregroundColor: _kText),
            icon: const Icon(Icons.fullscreen_exit_rounded),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              '全屏仪表',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _kText,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- split body

class _SplitCockpit extends StatelessWidget {
  const _SplitCockpit({
    required this.telemetry,
    required this.gps,
    required this.trip,
  });

  final CarTelemetry telemetry;
  final GpsService gps;
  final TripComputer trip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 5, child: _SpeedPanel(telemetry: telemetry)),
          const SizedBox(width: 10),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _SocTile(telemetry: telemetry)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ValueTile(
                          label: '预计续航',
                          value: telemetry.rangeText,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _ValueTile(
                          label: '实时功率',
                          value: telemetry.powerText,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ValueTile(
                          label: '今日里程',
                          value: trip.todayDistanceText,
                          hint: trip.todayDurationText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _PanelCell(
                    child: _MiniStat(label: '海拔', value: gps.altitudeText),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _PanelCell(
                    child: _MiniStat(label: 'GPS 方向', value: gps.headingText),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _PanelCell(
                    child: _StatusBlock(
                      label: '保护板',
                      link: telemetry.bmsLink,
                      detail: telemetry.bms == null
                          ? '--'
                          : telemetry.bmsStateText,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: _PanelCell(
                    child: _StatusBlock(
                      label: '控制器',
                      link: telemetry.controllerLink,
                      detail: telemetry.faultText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- stacked body

class _StackedCockpit extends StatelessWidget {
  const _StackedCockpit({
    required this.telemetry,
    required this.gps,
    required this.trip,
    required this.landscape,
  });

  final CarTelemetry telemetry;
  final GpsService gps;
  final TripComputer trip;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _SocTile(telemetry: telemetry),
      _ValueTile(label: '预计续航', value: telemetry.rangeText),
      _ValueTile(label: '实时功率', value: telemetry.powerText),
      _ValueTile(
        label: '今日里程',
        value: trip.todayDistanceText,
        hint: trip.todayDurationText,
      ),
      _ValueTile(label: '海拔', value: gps.altitudeText),
      _ValueTile(label: 'GPS 方向', value: gps.headingText),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: landscape ? 176 : 204,
          child: _SpeedPanel(telemetry: telemetry),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < tiles.length; i += 2) ...[
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 10),
                Expanded(
                  child: i + 1 < tiles.length
                      ? tiles[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          if (i + 2 < tiles.length) const SizedBox(height: 10),
        ],
        const SizedBox(height: 10),
        _StatusCard(telemetry: telemetry),
      ],
    );
  }
}

// ---------------------------------------------------------------- speed panel

class _SpeedPanel extends StatelessWidget {
  const _SpeedPanel({required this.telemetry});

  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: _kPanel,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: _kAccent.withValues(alpha: 0.6), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('车速', style: _kLabelStyle),
              const Spacer(),
              const Text(
                'km/h',
                style: TextStyle(
                  color: _kMuted,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          Expanded(
            child: Semantics(
              label: '车速 ${telemetry.speedText} 公里每小时',
              excludeSemantics: true,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: Text(
                    telemetry.speedText,
                    maxLines: 1,
                    style: const TextStyle(
                      color: _kText,
                      fontSize: 180,
                      height: 1.0,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -3,
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _kAccent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '挡位 ${telemetry.gearText}',
                  maxLines: 1,
                  style: const TextStyle(
                    color: _kOnAccent,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _LinkPill(label: '保护板', state: telemetry.bmsLink),
              _LinkPill(label: '控制器', state: telemetry.controllerLink),
            ],
          ),
        ],
      ),
    );
  }
}

class _LinkPill extends StatelessWidget {
  const _LinkPill({required this.label, required this.state});

  final String label;
  final CarLinkState state;

  @override
  Widget build(BuildContext context) {
    final color = _linkColor(state);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _kBackground,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.9), width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label ${state.label}',
            maxLines: 1,
            style: const TextStyle(
              color: _kText,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------------- tiles

class _ValueTile extends StatelessWidget {
  const _ValueTile({required this.label, required this.value, this.hint});

  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: _panelDecoration(radius: 20),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, maxLines: 1, style: _kLabelStyle),
            const SizedBox(height: 2),
            Text(value, maxLines: 1, style: _valueStyle(fontSize: 32)),
            if (hint != null) ...[
              const SizedBox(height: 2),
              Text(
                hint!,
                maxLines: 1,
                style: const TextStyle(
                  color: _kMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SocTile extends StatelessWidget {
  const _SocTile({required this.telemetry});

  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    final soc = telemetry.socPercent;
    final fraction = soc == null
        ? null
        : (soc.clamp(0, 100) / 100.0).toDouble();
    final barColor = soc == null
        ? _kMuted
        : (soc <= kCarLowSocSeverePercent
              ? _kDanger
              : (soc <= kCarLowSocWarnPercent ? _kWarning : _kAccent));
    final text = soc == null ? '--' : '${soc.clamp(0, 100)}%';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: _panelDecoration(radius: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '电量',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _kLabelStyle,
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(text, maxLines: 1, style: _valueStyle(fontSize: 32)),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 7,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth * (fraction ?? 0);
                return ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Stack(
                    children: [
                      const Positioned.fill(child: ColoredBox(color: _kTrack)),
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: width,
                        child: ColoredBox(color: barColor),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PanelCell extends StatelessWidget {
  const _PanelCell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: _panelDecoration(radius: 18),
      // FittedBox guarantees the bounded side cells never overflow, whatever
      // the text scale or the window height.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: child,
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, maxLines: 1, style: _kLabelStyle),
        const SizedBox(height: 2),
        Text(value, maxLines: 1, style: _valueStyle(fontSize: 22)),
      ],
    );
  }
}

class _StatusBlock extends StatelessWidget {
  const _StatusBlock({
    required this.label,
    required this.link,
    required this.detail,
  });

  final String label;
  final CarLinkState link;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final color = _linkColor(link);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, maxLines: 1, style: _kLabelStyle),
            const SizedBox(width: 6),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              link.label,
              maxLines: 1,
              style: const TextStyle(
                color: _kText,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(detail, maxLines: 1, style: _valueStyle(fontSize: 20)),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.telemetry});

  final CarTelemetry telemetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: _panelDecoration(radius: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _StatusBlock(
                label: '保护板',
                link: telemetry.bmsLink,
                detail: telemetry.bms == null ? '--' : telemetry.bmsStateText,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: _StatusBlock(
                label: '控制器',
                link: telemetry.controllerLink,
                detail: telemetry.faultText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
