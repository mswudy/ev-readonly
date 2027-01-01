/// Pure helpers for the optional phone-GPS assistance.
const List<String> _compassNames = <String>[
  '北',
  '东北',
  '东',
  '东南',
  '南',
  '西南',
  '西',
  '西北',
];

/// Converts a heading in degrees (0 = north) to an 8-point Chinese compass
/// label. `-1`/non-finite values are treated as unknown.
String compassLabel(double? degrees) {
  if (degrees == null || !degrees.isFinite || degrees < 0) return '--';
  final normalized = ((degrees % 360) + 360) % 360;
  return _compassNames[((normalized / 45).round()) % 8];
}

String gpsHeadingText(double? degrees) {
  if (degrees == null || !degrees.isFinite || degrees < 0) return '--';
  final normalized = ((degrees % 360) + 360) % 360;
  return '${compassLabel(normalized)} ${normalized.round()}°';
}

/// Derives a wheel-circumference suggestion from a steady GPS speed compared
/// with the controller's RPM-derived speed.
///
/// Deliberately conservative: both speeds must be at least 15 km/h, the GPS fix
/// must be accurate to 25 m, and the ratio must be within 0.85–1.18. Returns
/// null when the sample is not trustworthy enough to suggest a calibration.
int? gpsSuggestedWheelCircumference({
  required double? gpsSpeedKmh,
  required double? controllerSpeedKmh,
  required double? accuracyM,
  required int currentWheelMm,
}) {
  final gps = gpsSpeedKmh;
  final controller = controllerSpeedKmh;
  final accuracy = accuracyM;
  if (gps == null || controller == null || accuracy == null) return null;
  if (!gps.isFinite || !controller.isFinite || !accuracy.isFinite) return null;
  if (gps < 15 || controller < 15 || accuracy > 25) return null;
  final ratio = gps / controller;
  if (ratio < 0.85 || ratio > 1.18) return null;
  final candidate = (currentWheelMm * ratio).round();
  if (candidate < 800 || candidate > 2200) return null;
  return candidate;
}
