import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/china_coords.dart';

void main() {
  test('matches the reference WGS-84 to GCJ-02 vectors', () {
    const vectors = <List<double>>[
      // [wgsLat, wgsLon, gcjLat, gcjLon]
      [22.5431, 114.0579, 22.540382814, 114.063013999],
      [22.847, 113.241, 22.844202743, 113.246305908],
      [39.908823, 116.39747, 39.910226498, 116.403713582],
      [31.2304, 121.4737, 31.228457738, 121.478223059],
    ];
    for (final v in vectors) {
      final converted = wgs84ToGcj02(v[0], v[1]);
      expect(
        converted.latitude,
        closeTo(v[2], 1e-7),
        reason: 'latitude for ${v[0]},${v[1]}',
      );
      expect(
        converted.longitude,
        closeTo(v[3], 1e-7),
        reason: 'longitude for ${v[0]},${v[1]}',
      );
    }
  });

  test('leaves coordinates outside mainland China untouched', () {
    expect(isOutOfChina(51.5074, -0.1278), isTrue);
    final london = wgs84ToGcj02(51.5074, -0.1278);
    expect(london.latitude, 51.5074);
    expect(london.longitude, -0.1278);

    final tokyo = wgs84ToGcj02(35.6762, 139.6503);
    expect(tokyo.latitude, 35.6762);
    expect(tokyo.longitude, 139.6503);
  });

  test('shifts a Shenzhen sample by a few hundred metres only', () {
    const lat = 22.5431;
    const lon = 114.0579;
    final gcj = wgs84ToGcj02(lat, lon);
    final metersPerDegLat = 111320.0;
    final metersPerDegLon = 111320.0 * math.cos(lat * math.pi / 180.0);
    final dNorth = (gcj.latitude - lat) * metersPerDegLat;
    final dEast = (gcj.longitude - lon) * metersPerDegLon;
    final distance = math.sqrt(dNorth * dNorth + dEast * dEast);
    expect(distance, greaterThan(200));
    expect(distance, lessThan(800));
  });
}
