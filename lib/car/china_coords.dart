import 'dart:math' as math;

/// WGS-84 (raw GPS) to GCJ-02 (China "Mars coordinates") conversion.
///
/// The phone's GPS samples and everything saved on disk stay in WGS-84. Only
/// the map display converts them, because Amap (高德) raster tiles are drawn
/// in GCJ-02. On real devices in mainland China the public OpenStreetMap tile
/// server was unreachable, while Amap loaded; without the conversion the track
/// would sit a few hundred metres off the roads on the Amap basemap.
class LatLon {
  const LatLon(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  @override
  String toString() => 'LatLon($latitude, $longitude)';
}

const double _a = 6378245.0;
const double _ee = 0.00669342162296594323;

/// True outside the bounding box where the GCJ-02 offset is applied. Samples
/// abroad are returned untouched by [wgs84ToGcj02].
bool isOutOfChina(double latitude, double longitude) {
  return longitude < 72.004 ||
      longitude > 137.8347 ||
      latitude < 0.8293 ||
      latitude > 55.8271;
}

/// Converts a WGS-84 coordinate to GCJ-02. Coordinates outside mainland China
/// are returned unchanged, matching the common reference implementation.
LatLon wgs84ToGcj02(double latitude, double longitude) {
  if (isOutOfChina(latitude, longitude)) {
    return LatLon(latitude, longitude);
  }
  var dLat = _transformLat(longitude - 105.0, latitude - 35.0);
  var dLon = _transformLon(longitude - 105.0, latitude - 35.0);
  final radLat = latitude / 180.0 * math.pi;
  var magic = math.sin(radLat);
  magic = 1 - _ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / ((_a * (1 - _ee)) / (magic * sqrtMagic) * math.pi);
  dLon = (dLon * 180.0) / (_a / sqrtMagic * math.cos(radLat) * math.pi);
  return LatLon(latitude + dLat, longitude + dLon);
}

double _transformLat(double x, double y) {
  var ret =
      -100.0 +
      2.0 * x +
      3.0 * y +
      0.2 * y * y +
      0.1 * x * y +
      0.2 * math.sqrt(x.abs());
  ret +=
      (20.0 * math.sin(6.0 * x * math.pi) +
          20.0 * math.sin(2.0 * x * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (20.0 * math.sin(y * math.pi) + 40.0 * math.sin(y / 3.0 * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (160.0 * math.sin(y / 12.0 * math.pi) +
          320.0 * math.sin(y * math.pi / 30.0)) *
      2.0 /
      3.0;
  return ret;
}

double _transformLon(double x, double y) {
  var ret =
      300.0 +
      x +
      2.0 * y +
      0.1 * x * x +
      0.1 * x * y +
      0.1 * math.sqrt(x.abs());
  ret +=
      (20.0 * math.sin(6.0 * x * math.pi) +
          20.0 * math.sin(2.0 * x * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (20.0 * math.sin(x * math.pi) + 40.0 * math.sin(x / 3.0 * math.pi)) *
      2.0 /
      3.0;
  ret +=
      (150.0 * math.sin(x / 12.0 * math.pi) +
          300.0 * math.sin(x / 30.0 * math.pi)) *
      2.0 /
      3.0;
  return ret;
}
