import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/car/gps_quick_row.dart';
import 'package:evreadonly/car/gps_service.dart';

class _FakeGps extends GpsService {
  _FakeGps({
    required this.enabledValue,
    required this.activeValue,
    required this.statusValue,
    this.altitudeValue,
    this.headingValue,
    this.accuracyValue,
  }) : super(initiallyEnabled: false);

  final bool enabledValue;
  final bool activeValue;
  final String statusValue;
  final String? altitudeValue;
  final String? headingValue;
  final String? accuracyValue;

  @override
  bool get enabled => enabledValue;

  @override
  bool get active => activeValue;

  @override
  String get status => statusValue;

  @override
  String get altitudeText => altitudeValue ?? '--';

  @override
  String get headingText => headingValue ?? '--';

  @override
  String get accuracyText => accuracyValue ?? '--';
}

void main() {
  testWidgets('shows altitude, heading and accuracy when GPS is active', (
    tester,
  ) async {
    final gps = _FakeGps(
      enabledValue: true,
      activeValue: true,
      statusValue: 'GPS 已定位',
      altitudeValue: '21 m',
      headingValue: '西北 318°',
      accuracyValue: '±5 m',
    );
    addTearDown(gps.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GpsQuickRow(gps: gps)),
      ),
    );
    expect(find.textContaining('海拔 21 m'), findsOneWidget);
    expect(find.textContaining('西北 318°'), findsOneWidget);
    expect(find.textContaining('精度 ±5 m'), findsOneWidget);
  });

  testWidgets('shows placeholders when GPS is disabled or waiting', (
    tester,
  ) async {
    final disabled = _FakeGps(
      enabledValue: false,
      activeValue: false,
      statusValue: 'GPS 未开启',
    );
    addTearDown(disabled.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GpsQuickRow(gps: disabled)),
      ),
    );
    expect(find.textContaining('海拔 -- m'), findsOneWidget);
    expect(find.textContaining('GPS 辅助未开启'), findsOneWidget);

    final waiting = _FakeGps(
      enabledValue: true,
      activeValue: false,
      statusValue: '等待 GPS 定位…',
    );
    addTearDown(waiting.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GpsQuickRow(gps: waiting)),
      ),
    );
    expect(find.textContaining('海拔 -- m'), findsOneWidget);
    expect(find.textContaining('等待 GPS 定位'), findsWidgets);
  });
}
