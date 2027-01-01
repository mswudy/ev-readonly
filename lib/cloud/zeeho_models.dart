/// Tolerant value parsing and read-only data models for the ZEEHO cloud
/// client.
///
/// The gateway is inconsistent about types (numbers arrive as strings, flags
/// as `0`/`1`/`"true"`, dates as epoch milliseconds or text), so every model
/// is built from loose parsing helpers. Missing or unparseable values stay
/// `null`; nothing is invented. Each model keeps the original JSON map in
/// `raw` so the UI can reach fields that are not modelled here.
library;

import 'dart:convert';

/// Tolerant conversion helpers shared by all models.
abstract final class ZeehoParse {
  /// Converts a number or numeric string to a finite double; otherwise `null`.
  static double? toDouble(Object? value) {
    if (value == null || value is bool) {
      return null;
    }
    if (value is num) {
      final result = value.toDouble();
      return result.isFinite ? result : null;
    }
    if (value is String) {
      final text = value.trim();
      if (text.isEmpty) {
        return null;
      }
      final result = double.tryParse(text);
      return (result != null && result.isFinite) ? result : null;
    }
    return null;
  }

  /// Converts a number or numeric string to an int (fractions truncate);
  /// otherwise `null`.
  static int? toInt(Object? value) {
    if (value == null || value is bool) {
      return null;
    }
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.isFinite ? value.truncate() : null;
    }
    if (value is String) {
      final text = value.trim();
      if (text.isEmpty) {
        return null;
      }
      final asInt = int.tryParse(text);
      if (asInt != null) {
        return asInt;
      }
      final asDouble = double.tryParse(text);
      return (asDouble != null && asDouble.isFinite)
          ? asDouble.truncate()
          : null;
    }
    return null;
  }

  /// Converts booleans, `0`/`1` numbers and common flag words to a bool.
  /// Unrecognized values become `null` rather than a guessed `false`.
  static bool? toBool(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is bool) {
      return value;
    }
    if (value is num) {
      return value != 0;
    }
    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
        case 'y':
        case 'on':
        case 'online':
        case '在线':
          return true;
        case 'false':
        case '0':
        case 'no':
        case 'n':
        case 'off':
        case 'offline':
        case '离线':
          return false;
        default:
          return null;
      }
    }
    return null;
  }

  /// Returns a trimmed non-empty string, or the string form of a number/bool.
  /// Anything else (including empty or whitespace-only strings) is `null`.
  static String? toText(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }
    if (value is num || value is bool) {
      return value.toString();
    }
    return null;
  }

  /// Converts a map (or a JSON object string) to `Map<String, dynamic>`.
  static Map<String, dynamic>? toMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries) entry.key.toString(): entry.value,
      };
    }
    if (value is String) {
      final text = value.trim();
      if (text.startsWith('{') && text.endsWith('}')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map) {
            return <String, dynamic>{
              for (final entry in decoded.entries)
                entry.key.toString(): entry.value,
            };
          }
        } on FormatException {
          return null;
        }
      }
    }
    return null;
  }

  /// Keeps only the map elements of a JSON list.
  static List<Map<String, dynamic>> toMapList(Object? value) {
    final list = value is List ? value : tryDecodeJsonList(value);
    if (list == null) return const [];
    final result = <Map<String, dynamic>>[];
    for (final item in list) {
      final map = toMap(item);
      if (map != null) {
        result.add(map);
      }
    }
    return result;
  }

  /// Returns [value] when it is a JSON list, or decodes a JSON array text.
  /// Anything else (including a JSON object text) yields `null`.
  static List<Object?>? tryDecodeJsonList(Object? value) {
    if (value is List) return value.cast<Object?>();
    if (value is! String) return null;
    final text = value.trim();
    if (!(text.startsWith('[') && text.endsWith(']'))) return null;
    try {
      final decoded = jsonDecode(text);
      return decoded is List ? decoded.cast<Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  /// Finds the first list of objects inside [value], looking through JSON
  /// array/object texts and nested wrapper objects (up to [maxDepth] levels).
  ///
  /// Some cloud endpoints change their wrapper field names between app
  /// versions (`list`/`records`/`vos`/...). This fallback keeps those
  /// responses readable without inventing a fixed schema. A non-empty list of
  /// objects wins over an empty list; `null` means no list was found.
  static List<Object?>? findObjectList(Object? value, {int maxDepth = 3}) {
    List<Object?>? emptyCandidate;

    List<Object?>? search(Object? node, int depth) {
      if (node == null || depth > maxDepth) return null;
      if (node is String) {
        final text = node.trim();
        if (!((text.startsWith('[') && text.endsWith(']')) ||
            (text.startsWith('{') && text.endsWith('}')))) {
          return null;
        }
        try {
          node = jsonDecode(text);
        } on FormatException {
          return null;
        }
      }
      if (node is List) {
        if (node.any((item) => item is Map)) return node.cast<Object?>();
        if (node.isEmpty) emptyCandidate ??= node.cast<Object?>();
        return null;
      }
      if (node is Map) {
        for (final item in node.values) {
          if (item is List && item.any((e) => e is Map)) {
            return item.cast<Object?>();
          }
        }
        for (final item in node.values) {
          if (item is List && item.isEmpty) {
            emptyCandidate ??= item.cast<Object?>();
          } else if (item is Map || item is String) {
            final found = search(item, depth + 1);
            if (found != null) return found;
          }
        }
      }
      return null;
    }

    return search(value, 0) ?? emptyCandidate;
  }

  /// Parses epoch milliseconds/seconds, ISO-like text or `yyyy.MM.dd` dates.
  /// The returned value is always in the local time zone. Unparseable input
  /// yields `null`.
  static DateTime? toDateTime(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is DateTime) {
      return value;
    }
    if (value is num) {
      return _fromEpoch(value);
    }
    if (value is! String) {
      return null;
    }
    final text = value.trim();
    if (text.isEmpty) {
      return null;
    }
    // Compact yyyyMMdd must be checked before the all-digits epoch branch:
    // "20261023" is a date, not an epoch timestamp.
    final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(text);
    if (compact != null) {
      return _localDate(
        int.parse(compact.group(1)!),
        int.parse(compact.group(2)!),
        int.parse(compact.group(3)!),
      );
    }
    if (RegExp(r'^-?\d+(\.\d+)?$').hasMatch(text)) {
      return _fromEpoch(num.parse(text));
    }
    var normalized = text.replaceAll('/', '-').replaceFirst(' ', 'T');
    normalized = normalized.replaceFirstMapped(
      RegExp(r'^(\d{4})\.(\d{1,2})\.(\d{1,2})'),
      (match) =>
          '${match.group(1)}-${match.group(2)!.padLeft(2, '0')}-${match.group(3)!.padLeft(2, '0')}',
    );
    // "+0800" after a time part -> "+08:00" so DateTime.parse accepts it.
    // Only a time part may be followed by an offset: a bare date such as
    // "2026-10-23" must not be mistaken for "...-10" + "23".
    normalized = normalized.replaceFirstMapped(
      RegExp(r'(\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?)([+-]\d{2})(\d{2})$'),
      (match) => '${match.group(1)}${match.group(2)}:${match.group(3)}',
    );
    // DateTime.parse normalizes overflow (month 13, day 40). Validate an
    // explicit calendar date prefix so invalid dates become null instead.
    final datePrefix = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:$|T)')
        .firstMatch(normalized);
    if (datePrefix != null) {
      final year = int.parse(datePrefix.group(1)!);
      final month = int.parse(datePrefix.group(2)!);
      final day = int.parse(datePrefix.group(3)!);
      final probe = DateTime(year, month, day);
      if (probe.year != year || probe.month != month || probe.day != day) {
        return null;
      }
    }
    final parsed = DateTime.tryParse(normalized);
    if (parsed == null) {
      return null;
    }
    return parsed.isUtc ? parsed.toLocal() : parsed;
  }

  /// Parses a date and drops the time part (local midnight).
  static DateTime? toDay(Object? value) {
    final dateTime = toDateTime(value);
    if (dateTime == null) {
      return null;
    }
    return DateTime(dateTime.year, dateTime.month, dateTime.day);
  }

  /// True when both instants fall on the same local calendar day.
  static bool sameDay(DateTime left, DateTime right) {
    final a = left.isUtc ? left.toLocal() : left;
    final b = right.isUtc ? right.toLocal() : right;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  /// Parses the unread-message response: a number, a numeric string, or a map
  /// holding the count under one of the usual names.
  static int? unreadCount(Object? data) {
    if (data == null || data is bool) {
      return null;
    }
    final direct = toInt(data);
    if (direct != null) {
      return direct;
    }
    final map = toMap(data);
    if (map == null) {
      return null;
    }
    return _pick<int>(map, const [
          'count',
          'unreadCount',
          'unReadCount',
          'unread',
          'total',
          'num',
          'allUnRead',
          'messageCount',
          'unreadNum',
          'unreadTotal',
          'totalCount',
          'unreadMessageCount',
        ], toInt) ??
        _firstScalarInt(map);
  }

  /// Parses the total-points response: a number, a numeric string, or a map
  /// holding the value under one of the usual names.
  static int? totalIntegral(Object? data) {
    if (data == null || data is bool) {
      return null;
    }
    final direct = toInt(data);
    if (direct != null) {
      return direct;
    }
    final map = toMap(data);
    if (map == null) {
      return null;
    }
    return _pick<int>(map, const [
          'totalIntegral',
          'integral',
          'integralTotal',
          'score',
          'points',
          'total',
          'num',
          'totalScore',
          'totalPoints',
          'availableIntegral',
          'count',
          'value',
        ], toInt) ??
        _firstScalarInt(map);
  }

  static DateTime? _fromEpoch(num value) {
    if (!value.isFinite || value < 0) {
      return null;
    }
    final magnitude = value.abs();
    if (magnitude >= 1e11) {
      return DateTime.fromMillisecondsSinceEpoch(value.round());
    }
    if (magnitude >= 1e9) {
      return DateTime.fromMillisecondsSinceEpoch((value * 1000).round());
    }
    return null;
  }

  static DateTime? _localDate(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  static int? _firstScalarInt(Map<String, dynamic> map) {
    for (final value in map.values) {
      final parsed = toInt(value);
      if (parsed != null) {
        return parsed;
      }
    }
    return null;
  }
}

T? _pick<T>(
  Map<String, dynamic> map,
  List<String> keys,
  T? Function(Object? value) convert,
) {
  for (final key in keys) {
    if (!map.containsKey(key)) {
      continue;
    }
    final converted = convert(map[key]);
    if (converted != null) {
      return converted;
    }
  }
  return null;
}

double? _pickNumber(
  Map<String, dynamic> map,
  List<String> keys, {
  double? min,
}) {
  for (final key in keys) {
    if (!map.containsKey(key)) {
      continue;
    }
    final value = ZeehoParse.toDouble(map[key]);
    if (value != null && (min == null || value >= min)) {
      return value;
    }
  }
  return null;
}

Object? _firstPresent(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final value = map[key];
    if (value != null) {
      return value;
    }
  }
  return null;
}

/// One entry of `vehicle/list`.
class ZeehoVehicle {
  const ZeehoVehicle({
    this.vinNo,
    this.vehicleName,
    this.vehicleType,
    this.vehicleTypeName,
    this.virtualFlag,
    this.sharedFlag,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoVehicle.fromMap(Map<String, dynamic> map) {
    return ZeehoVehicle(
      vinNo: _pick<String>(map, const ['vinNo', 'vin'], ZeehoParse.toText),
      vehicleName: _pick<String>(map, const [
        'vehicleName',
        'name',
      ], ZeehoParse.toText),
      vehicleType: _pick<String>(map, const ['vehicleType'], ZeehoParse.toText),
      vehicleTypeName: _pick<String>(map, const [
        'vehicleTypeName',
      ], ZeehoParse.toText),
      virtualFlag: _pick<bool>(map, const [
        'virtualFlag',
        'virtual',
      ], ZeehoParse.toBool),
      sharedFlag: _pick<bool>(map, const [
        'sharedFlag',
        'shared',
      ], ZeehoParse.toBool),
      raw: map,
    );
  }

  /// Vehicle identification number. Never include it in logs or errors.
  final String? vinNo;
  final String? vehicleName;
  final String? vehicleType;
  final String? vehicleTypeName;
  final bool? virtualFlag;
  final bool? sharedFlag;

  /// The untouched `vehicle/list` item.
  final Map<String, dynamic> raw;

  @override
  String toString() => 'ZeehoVehicle(vehicleName: $vehicleName)';
}

/// A safe, typed subset of `vehicleHomePageV2`. Missing fields stay `null`.
class ZeehoVehicleSnapshot {
  const ZeehoVehicleSnapshot({
    this.vinNo,
    this.vehicleName,
    this.bindingUserId,
    this.soc,
    this.rangeKm,
    this.online,
    this.mileageKm,
    this.charging,
    this.chargeState,
    this.lockState,
    this.latitude,
    this.longitude,
    this.updatedAt,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoVehicleSnapshot.fromMap(Map<String, dynamic> map) {
    final rawSoc = _pickNumber(map, const [
      'bmssoc',
      'soc',
      'batterySoc',
      'socPercent',
      'batteryPercent',
    ], min: 0);
    final coordinates = _extractLatLng(map);
    return ZeehoVehicleSnapshot(
      vinNo: _pick<String>(map, const ['vinNo', 'vin'], ZeehoParse.toText),
      vehicleName: _pick<String>(map, const [
        'vehicleName',
        'name',
      ], ZeehoParse.toText),
      bindingUserId: _pick<String>(map, const [
        'bindingUserId',
        'userId',
        'uid',
      ], ZeehoParse.toText),
      soc: (rawSoc != null && rawSoc <= 100) ? rawSoc : null,
      rangeKm: _pickNumber(map, const [
        'hmiRidableMile',
        'ridableMile',
        'rangeKm',
        'remainRideMile',
        'remainMileage',
        'enduranceMileage',
      ], min: 0),
      online: _pick<bool>(map, const [
        'onlineStatus',
        'online',
        'isOnline',
        'onlineFlag',
      ], ZeehoParse.toBool),
      mileageKm: _pickNumber(map, const [
        'totalRideMile',
        'totalMileage',
        'mileage',
        'odometer',
        'totalMile',
      ], min: 0),
      charging: _pick<bool>(map, const [
        'whetherChargeState',
        'isCharging',
        'charging',
        'chargeFlag',
      ], ZeehoParse.toBool),
      chargeState: _firstPresent(map, const ['chargeState']),
      lockState: _firstPresent(map, const [
        'seatLockState',
        'vcuLockStatus',
        'lockStatus',
        'lockState',
        'vehicleLockState',
      ]),
      latitude: coordinates.latitude,
      longitude: coordinates.longitude,
      updatedAt: _pick<DateTime>(map, const [
        'updatedAt',
        'updateTime',
        'refreshTime',
        'lastUpdateTime',
        'locationUpdateTime',
        'gpsTime',
        'dataUpdateTime',
        'lastRefreshTime',
      ], ZeehoParse.toDateTime),
      raw: map,
    );
  }

  /// Vehicle identification number. Never include it in logs or errors.
  final String? vinNo;
  final String? vehicleName;

  /// Account id carried by the vehicle home page (`bindingUserId`); useful as
  /// the `userId` for message / points / profile endpoints.
  final String? bindingUserId;

  /// State of charge in percent (0-100); `null` when absent or out of range.
  final double? soc;

  /// Remaining range in kilometres; `null` when absent or negative.
  final double? rangeKm;

  /// Whether the vehicle is online; `null` when the flag is unrecognized.
  final bool? online;

  /// Total mileage in kilometres; `null` when absent or negative.
  final double? mileageKm;

  /// Whether the vehicle reports charging; `null` when absent/unrecognized.
  final bool? charging;

  /// Uninterpreted `chargeState` value (semantics vary by model).
  final Object? chargeState;

  /// Uninterpreted lock state (prefers `seatLockState`; semantics vary).
  final Object? lockState;

  /// Latitude / longitude in degrees, only when within valid ranges.
  final double? latitude;
  final double? longitude;

  /// Update timestamp normalized to local time; `null` when absent.
  final DateTime? updatedAt;

  /// The untouched vehicle home page payload.
  final Map<String, dynamic> raw;

  @override
  String toString() =>
      'ZeehoVehicleSnapshot(soc: $soc, rangeKm: $rangeKm, online: $online, '
      'mileageKm: $mileageKm, charging: $charging)';
}

/// Result of `vehicleHomePageV2`: the raw map plus the typed snapshot.
class ZeehoVehicleHome {
  const ZeehoVehicleHome({required this.raw, required this.snapshot});

  /// The complete `data` object (140+ fields); hand it to the UI as needed.
  final Map<String, dynamic> raw;

  /// Typed, null-safe subset of [raw].
  final ZeehoVehicleSnapshot snapshot;

  String? get bindingUserId => snapshot.bindingUserId;

  @override
  String toString() => 'ZeehoVehicleHome(snapshot: $snapshot)';
}

({double? latitude, double? longitude}) _extractLatLng(
  Map<String, dynamic> map,
) {
  for (final key in const [
    'location',
    'lastLocation',
    'gpsLocation',
    'position',
    'lastPosition',
  ]) {
    final value = map[key];
    if (value is Map) {
      final nested = _latLngFromMap(ZeehoParse.toMap(value)!);
      if (nested.latitude != null || nested.longitude != null) {
        return nested;
      }
    } else if (value is String) {
      final text = value.trim();
      if (text.isEmpty) {
        continue;
      }
      if (text.startsWith('{')) {
        final decoded = ZeehoParse.toMap(text);
        if (decoded != null) {
          final nested = _latLngFromMap(decoded);
          if (nested.latitude != null || nested.longitude != null) {
            return nested;
          }
        }
      } else {
        final parts = text.split(RegExp(r'[,\s]+'));
        if (parts.length >= 2) {
          final coordinates = _validatedLatLng(
            ZeehoParse.toDouble(parts[0]),
            ZeehoParse.toDouble(parts[1]),
          );
          if (coordinates.latitude != null || coordinates.longitude != null) {
            return coordinates;
          }
        }
      }
    }
  }
  return _validatedLatLng(
    _pickNumber(map, const [
      'lat',
      'latitude',
      'latValue',
      'latVal',
      'locationLat',
      'gpsLat',
    ]),
    _pickNumber(map, const [
      'lng',
      'lon',
      'long',
      'longitude',
      'lngValue',
      'lngVal',
      'locationLng',
      'gpsLng',
    ]),
  );
}

({double? latitude, double? longitude}) _latLngFromMap(
  Map<String, dynamic> map,
) {
  return _validatedLatLng(
    _pickNumber(map, const [
      'lat',
      'latitude',
      'latValue',
      'latVal',
      'locationLat',
      'gpsLat',
    ]),
    _pickNumber(map, const [
      'lng',
      'lon',
      'long',
      'longitude',
      'lngValue',
      'lngVal',
      'locationLng',
      'gpsLng',
    ]),
  );
}

({double? latitude, double? longitude}) _validatedLatLng(
  double? latitude,
  double? longitude,
) {
  return (
    latitude: (latitude != null && latitude >= -90 && latitude <= 90)
        ? latitude
        : null,
    longitude: (longitude != null && longitude >= -180 && longitude <= 180)
        ? longitude
        : null,
  );
}

/// Result of `signin/count`.
class ZeehoSigninStatus {
  const ZeehoSigninStatus({
    this.consecutiveDays,
    this.signedToday,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoSigninStatus.fromMap(Map<String, dynamic> map) {
    final signRaw = _firstPresent(map, const [
      'signStatus',
      'signInStatus',
      'signed',
      'isSign',
    ]);
    bool? signedToday;
    if (signRaw is bool) {
      signedToday = signRaw;
    } else {
      final signCode = ZeehoParse.toInt(signRaw);
      if (signCode == 1) {
        signedToday = true;
      } else if (signCode == 0) {
        signedToday = false;
      }
    }
    return ZeehoSigninStatus(
      consecutiveDays: _pick<int>(map, const [
        'count',
        'continueDays',
        'consecutiveDays',
        'signCount',
        'days',
      ], ZeehoParse.toInt),
      signedToday: signedToday,
      raw: map,
    );
  }

  /// Consecutive signed-in days (`data.count`); `null` when absent.
  final int? consecutiveDays;

  /// `true` when `signStatus == 1` (signed today), `false` for `0`, otherwise
  /// `null` when the server value is missing or not understood.
  final bool? signedToday;

  final Map<String, dynamic> raw;
}

/// Meaning of one day in a sign-in calendar.
enum ZeehoSigninDayStatus { signed, missed, future, unknown }

/// Maps the H5 `signStatue` code to a status: `3`, `5`, `0` = signed,
/// `4` = missed, `2` = future; anything else is [ZeehoSigninDayStatus.unknown].
ZeehoSigninDayStatus zeehoSigninDayStatus(Object? rawStatus) {
  switch (ZeehoParse.toInt(rawStatus)) {
    case 3:
    case 5:
    case 0:
      return ZeehoSigninDayStatus.signed;
    case 4:
      return ZeehoSigninDayStatus.missed;
    case 2:
      return ZeehoSigninDayStatus.future;
    default:
      return ZeehoSigninDayStatus.unknown;
  }
}

/// One entry of `nowSignDetailVos`.
class ZeehoSigninDay {
  const ZeehoSigninDay({
    this.date,
    this.day,
    this.status = ZeehoSigninDayStatus.unknown,
    this.statusCode,
    this.integralScore,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoSigninDay.fromMap(Map<String, dynamic> map) {
    final dateRaw = _firstPresent(map, const [
      'createDate',
      'date',
      'signDate',
      'day',
    ]);
    final statusRaw = _firstPresent(map, const [
      'signStatue',
      'signStatus',
      'status',
      'signState',
    ]);
    return ZeehoSigninDay(
      date: ZeehoParse.toText(dateRaw),
      day: ZeehoParse.toDay(dateRaw),
      status: zeehoSigninDayStatus(statusRaw),
      statusCode: ZeehoParse.toInt(statusRaw),
      integralScore: _pick<int>(map, const [
        'integralScore',
        'integral',
        'score',
      ], ZeehoParse.toInt),
      raw: map,
    );
  }

  /// Raw date text from the server (format varies).
  final String? date;

  /// Parsed local date without the time part.
  final DateTime? day;

  /// Tolerant interpretation of `signStatue`.
  final ZeehoSigninDayStatus status;

  /// The raw numeric status when it was numeric.
  final int? statusCode;

  /// Points granted on this day, when present.
  final int? integralScore;

  final Map<String, dynamic> raw;
}

/// Sign-in calendar shared by the H5 `H5/signin/info` endpoint and the
/// historical SMART `signin/info` endpoint.
class ZeehoSigninCalendar {
  const ZeehoSigninCalendar({
    this.days = const <ZeehoSigninDay>[],
    this.progressCount,
    this.integralScore,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoSigninCalendar.fromData(Object? data) {
    if (data is List) {
      return ZeehoSigninCalendar(
        days: ZeehoParse.toMapList(data)
            .map(ZeehoSigninDay.fromMap)
            .toList(growable: false),
      );
    }
    final map = ZeehoParse.toMap(data) ?? const <String, dynamic>{};
    final listRaw = _firstPresent(map, const [
      'nowSignDetailVos',
      'signDetailVos',
      'signList',
      'records',
      'list',
    ]);
    return ZeehoSigninCalendar(
      days: ZeehoParse.toMapList(listRaw)
          .map(ZeehoSigninDay.fromMap)
          .toList(growable: false),
      progressCount: _pick<int>(map, const [
        'signCount',
        'count',
        'continueDays',
      ], ZeehoParse.toInt),
      integralScore: _pick<int>(map, const [
        'integralScore',
        'integral',
        'score',
      ], ZeehoParse.toInt),
      raw: map,
    );
  }

  final List<ZeehoSigninDay> days;

  /// Reward progress (`data.signCount`), not necessarily the consecutive-day
  /// count; `null` when absent.
  final int? progressCount;

  /// Top-level `integralScore` when the server puts one there.
  final int? integralScore;

  final Map<String, dynamic> raw;

  /// The record whose date falls on [when]'s local calendar day, if any.
  ZeehoSigninDay? dayOn(DateTime when) {
    for (final entry in days) {
      final day = entry.day;
      if (day != null && ZeehoParse.sameDay(day, when)) {
        return entry;
      }
    }
    return null;
  }
}

/// Result of the SMART status endpoint (`GET /cfmotoservermine/signin`).
class ZeehoSmartSigninStatus {
  const ZeehoSmartSigninStatus({
    this.lastTime,
    this.lastTimeAt,
    this.consecutiveDays,
    this.signedToday,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoSmartSigninStatus.fromData(
    Object? data, {
    required DateTime now,
  }) {
    final map = ZeehoParse.toMap(data) ?? const <String, dynamic>{};
    final lastRaw = _firstPresent(map, const [
      'lastTime',
      'lastSignTime',
      'signTime',
    ]);
    final lastText = ZeehoParse.toText(lastRaw);
    final lastAt = ZeehoParse.toDateTime(lastRaw);
    // No timestamp at all -> never signed (server said 10000). A timestamp
    // that cannot be parsed leaves the answer unknown instead of guessing.
    final bool? signedToday = lastAt != null
        ? ZeehoParse.sameDay(lastAt, now)
        : (lastText == null ? false : null);
    return ZeehoSmartSigninStatus(
      lastTime: lastText,
      lastTimeAt: lastAt,
      consecutiveDays: _pick<int>(map, const [
        'continueDays',
        'count',
        'consecutiveDays',
        'signCount',
        'days',
      ], ZeehoParse.toInt),
      signedToday: signedToday,
      raw: map,
    );
  }

  /// Raw `lastTime` value as text.
  final String? lastTime;

  /// Parsed `lastTime`, normalized to local time.
  final DateTime? lastTimeAt;

  /// Consecutive signed-in days (`continueDays`).
  final int? consecutiveDays;

  /// Whether [lastTimeAt] falls on today's local date. `null` means the server
  /// returned a timestamp that could not be parsed.
  final bool? signedToday;

  final Map<String, dynamic> raw;
}

/// Result of a sign-in write (`H5/signin` or the SMART `signin` endpoint).
class ZeehoSigninResult {
  const ZeehoSigninResult({
    required this.newlySigned,
    this.integralScore,
    this.data = const <String, dynamic>{},
  });

  /// `true` when the server answered `code == "10000"`, `false` for the
  /// idempotent `repeatedly_operation` answer.
  final bool newlySigned;

  /// Points reported by this response, when present.
  final int? integralScore;

  /// The `data` object of the response.
  final Map<String, dynamic> data;
}

/// One message from `app/Message/list_v2`. Read-only: the client never sends
/// any message state-changing request.
class ZeehoMessage {
  const ZeehoMessage({
    this.id,
    this.title,
    this.content,
    this.createdAt,
    this.isRead,
    this.kind,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoMessage.fromMap(Map<String, dynamic> map) {
    return ZeehoMessage(
      id: _pick<String>(map, const [
        'id',
        'messageId',
        'msgId',
        'message_id',
        'msg_id',
      ], ZeehoParse.toText),
      title: _pick<String>(map, const [
        'title',
        'messageTitle',
        'msgTitle',
        'name',
      ], ZeehoParse.toText),
      content: _pick<String>(map, const [
        'content',
        'messageContent',
        'msgContent',
        'body',
        'text',
        'description',
        'summary',
      ], ZeehoParse.toText),
      createdAt: _pick<DateTime>(map, const [
        'createTime',
        'createDate',
        'sendTime',
        'createdAt',
        'pushTime',
        'time',
        'created_at',
        'msgTime',
      ], ZeehoParse.toDateTime),
      isRead: _pick<bool>(map, const [
        'isRead',
        'readFlag',
        'read',
        'hasRead',
        'is_read',
        'readStatus',
      ], ZeehoParse.toBool),
      kind: _pick<int>(map, const [
        'messageKind',
        'kind',
        'type',
        'messageType',
        'msgType',
        'message_type',
      ], ZeehoParse.toInt),
      raw: map,
    );
  }

  final String? id;
  final String? title;
  final String? content;
  final DateTime? createdAt;
  final bool? isRead;
  final int? kind;
  final Map<String, dynamic> raw;
}

/// One page of `app/Message/list_v2`.
class ZeehoMessagePage {
  const ZeehoMessagePage({
    required this.items,
    this.total,
    required this.page,
    required this.pageSize,
    this.hasMore,
    this.raw,
  });

  /// Parses the `data` field: a list, a JSON array text, or a paged object
  /// holding the items under a common key (or a nested wrapper). Throws
  /// [FormatException] when no item list can be found and the object does not
  /// declare a zero total.
  factory ZeehoMessagePage.fromData(
    Object? data, {
    required int page,
    required int pageSize,
  }) {
    if (data == null) {
      return ZeehoMessagePage(
        items: const <ZeehoMessage>[],
        page: page,
        pageSize: pageSize,
      );
    }
    final listText = ZeehoParse.tryDecodeJsonList(data);
    if (listText != null) {
      return ZeehoMessagePage(
        items: ZeehoParse.toMapList(listText)
            .map(ZeehoMessage.fromMap)
            .toList(growable: false),
        page: page,
        pageSize: pageSize,
      );
    }
    final map = ZeehoParse.toMap(data);
    if (map == null) {
      throw const FormatException(
        'message list is neither a list nor an object',
      );
    }
    List<Object?>? rawItems;
    for (final key in const [
      'list',
      'records',
      'rows',
      'vos',
      'messages',
      'messageList',
      'items',
      'data',
      'content',
      'messageVoList',
    ]) {
      final value = map[key];
      final list = ZeehoParse.tryDecodeJsonList(value);
      if (list != null) {
        rawItems = list;
        break;
      }
    }
    rawItems ??= ZeehoParse.findObjectList(map);
    final total = _pick<int>(map, const [
      'total',
      'totalCount',
      'count',
      'totalNum',
      'totalSize',
      'totalElements',
    ], ZeehoParse.toInt);
    if (rawItems == null) {
      if (total == 0) {
        rawItems = const <Object?>[];
      } else {
        throw const FormatException('message list object has no list field');
      }
    }
    final items = ZeehoParse.toMapList(rawItems)
        .map(ZeehoMessage.fromMap)
        .toList(growable: false);
    bool? hasMore = _pick<bool>(map, const [
      'hasMore',
      'hasNext',
      'isMore',
    ], ZeehoParse.toBool);
    hasMore ??= total != null
        ? page * pageSize < total
        : (items.length < pageSize ? false : null);
    return ZeehoMessagePage(
      items: items,
      total: total,
      page: page,
      pageSize: pageSize,
      hasMore: hasMore,
      raw: map,
    );
  }

  final List<ZeehoMessage> items;
  final int? total;
  final int page;
  final int pageSize;

  /// Best-effort "another page exists" flag; `null` when it cannot be known.
  final bool? hasMore;

  /// The paged object, or `null` when the server returned a bare list.
  final Map<String, dynamic>? raw;
}

/// One entry of the points task list (`integral/getByUserId`).
class ZeehoPointsTask {
  const ZeehoPointsTask({
    this.code,
    this.name,
    this.rewardPoints,
    this.lastCompletedAt,
    this.remark,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoPointsTask.fromMap(Map<String, dynamic> map) {
    return ZeehoPointsTask(
      code: _pick<String>(map, const [
        'code',
        'integralCode',
        'ruleCode',
        'taskCode',
        'integralType',
        'id',
      ], ZeehoParse.toText),
      name: _pick<String>(map, const [
        'name',
        'ruleName',
        'taskName',
        'title',
        'integralName',
        'typeName',
        'remark',
      ], ZeehoParse.toText),
      rewardPoints: _pick<int>(map, const [
        'integralNumber',
        'integral',
        'points',
        'score',
        'reward',
        'integralNum',
      ], ZeehoParse.toInt),
      lastCompletedAt: _pick<DateTime>(map, const [
        'createDate',
        'updateDate',
        'completeDate',
        'finishTime',
        'lastTime',
        'createTime',
        'lastFinishTime',
      ], ZeehoParse.toDateTime),
      remark: _pick<String>(map, const [
        'remark',
        'description',
        'desc',
        'ruleDesc',
      ], ZeehoParse.toText),
      raw: map,
    );
  }

  /// Parses the `data` of `integral/getByUserId`: a list, a JSON array text,
  /// an object holding a list under one of the usual keys (or a nested
  /// wrapper), or a map of task objects keyed by task code.
  static List<ZeehoPointsTask> listFromData(Object? data) {
    List<ZeehoPointsTask> parse(Object? value) =>
        ZeehoParse.toMapList(value)
            .map(ZeehoPointsTask.fromMap)
            .toList(growable: false);
    final listText = ZeehoParse.tryDecodeJsonList(data);
    if (listText != null) return parse(listText);
    final map = ZeehoParse.toMap(data);
    if (map == null) {
      throw const FormatException(
        'expected a list or an object holding a list',
      );
    }
    for (final key in const [
      'list',
      'records',
      'rows',
      'vos',
      'tasks',
      'integralList',
      'integralRuleList',
      'ruleList',
      'items',
      'data',
    ]) {
      final list = ZeehoParse.tryDecodeJsonList(map[key]);
      if (list != null) return parse(list);
    }
    // A nested wrapper (e.g. `{result: {integralRuleList: [...]}}`) must be
    // unwrapped before the "map of tasks keyed by code" fallback below.
    final found = ZeehoParse.findObjectList(map);
    if (found != null) return parse(found);
    if (map.isNotEmpty && map.values.every((value) => value is Map)) {
      final tasks = <ZeehoPointsTask>[];
      map.forEach((key, value) {
        final task = ZeehoParse.toMap(value);
        if (task != null) {
          tasks.add(
            ZeehoPointsTask.fromMap(<String, dynamic>{'code': key, ...task}),
          );
        }
      });
      return tasks;
    }
    final total = _pick<int>(map, const [
      'total',
      'totalCount',
      'totalNum',
    ], ZeehoParse.toInt);
    if (total == 0) return const <ZeehoPointsTask>[];
    throw const FormatException('expected a list or an object holding a list');
  }

  final String? code;
  final String? name;

  /// Points granted per completion (`integralNumber`).
  final int? rewardPoints;

  /// When the task was last completed (creation time of the rule row).
  final DateTime? lastCompletedAt;

  final String? remark;
  final Map<String, dynamic> raw;
}

/// `setting/other/{uid}` profile subset.
class ZeehoProfile {
  const ZeehoProfile({
    this.uid,
    this.nickname,
    this.avatarUrl,
    this.score,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoProfile.fromMap(Map<String, dynamic> map) {
    return ZeehoProfile(
      uid: _pick<String>(map, const [
        'uid',
        'userId',
        'user_id',
        'id',
      ], ZeehoParse.toText),
      nickname: _pick<String>(map, const [
        'nickname',
        'nickName',
        'nick_name',
        'userName',
        'name',
      ], ZeehoParse.toText),
      avatarUrl: _pick<String>(map, const [
        'avatar',
        'avatarUrl',
        'headImg',
        'headPic',
        'portrait',
        'headUrl',
        'profilePhoto',
      ], ZeehoParse.toText),
      score: _pick<int>(map, const [
        'score',
        'integral',
        'totalIntegral',
        'points',
        'integralTotal',
      ], ZeehoParse.toInt),
      raw: map,
    );
  }

  final String? uid;
  final String? nickname;
  final String? avatarUrl;

  /// Available points (`score`), when present.
  final int? score;
  final Map<String, dynamic> raw;
}

/// `homeRideInfo`: recent riding summary (about the last ten days).
class ZeehoRideSummary {
  const ZeehoRideSummary({
    this.todayMileageKm,
    this.todayDurationMinutes,
    this.lastRideMileageKm,
    this.lastRideDurationMinutes,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoRideSummary.fromMap(Map<String, dynamic> map) {
    return ZeehoRideSummary(
      todayMileageKm: _pickNumber(map, const [
        'rideMileageDay',
        'todayMileage',
        'todayRideMileage',
        'todayDistance',
      ], min: 0),
      todayDurationMinutes: _pickNumber(map, const [
        'ridingTimeDayUnitMinute',
        'todayRidingTime',
        'todayDurationMinutes',
        'todayDuration',
      ], min: 0),
      lastRideMileageKm: _pickNumber(map, const [
        'lastRideMileage',
        'lastRidingMile',
        'lastMileage',
      ], min: 0),
      lastRideDurationMinutes: _pickNumber(map, const [
        'lastRidingTimeUnitMinute',
        'lastRideDuration',
        'lastRidingTime',
      ], min: 0),
      raw: map,
    );
  }

  final double? todayMileageKm;
  final double? todayDurationMinutes;
  final double? lastRideMileageKm;
  final double? lastRideDurationMinutes;
  final Map<String, dynamic> raw;
}

/// One day of `rideRecordList` from `myRideInfo`.
class ZeehoRideDay {
  const ZeehoRideDay({
    this.date,
    this.day,
    this.mileageKm,
    this.durationMinutes,
    this.maxSpeedKmh,
    this.avgSpeedKmh,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoRideDay.fromMap(Map<String, dynamic> map) {
    final dateRaw = _firstPresent(map, const [
      'date',
      'createDate',
      'day',
      'rideDate',
    ]);
    return ZeehoRideDay(
      date: ZeehoParse.toText(dateRaw),
      day: ZeehoParse.toDay(dateRaw),
      mileageKm: _pickNumber(map, const [
        'rideMileage',
        'mileage',
        'rideMileageDay',
        'distance',
      ], min: 0),
      durationMinutes: _pickNumber(map, const [
        'ridingTimeDayUnitMinute',
        'ridingTime',
        'duration',
        'durationMinutes',
      ], min: 0),
      maxSpeedKmh: _pickNumber(map, const [
        'maxSpeed',
        'maxSpeedKmh',
        'topSpeed',
      ], min: 0),
      avgSpeedKmh: _pickNumber(map, const [
        'avgSpeed',
        'averageSpeed',
        'avgSpeedKmh',
      ], min: 0),
      raw: map,
    );
  }

  /// Raw date text, e.g. `2026.10.24`.
  final String? date;

  /// Parsed local date without the time part.
  final DateTime? day;
  final double? mileageKm;
  final double? durationMinutes;
  final double? maxSpeedKmh;
  final double? avgSpeedKmh;
  final Map<String, dynamic> raw;
}

/// `myRideInfo`: one month of daily riding records.
class ZeehoMonthRide {
  const ZeehoMonthRide({
    this.days = const <ZeehoRideDay>[],
    this.totalMileageKm,
    this.totalDurationMinutes,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoMonthRide.fromMap(Map<String, dynamic> map) {
    List<Map<String, dynamic>> rawDays = const [];
    for (final key in const [
      'rideRecordList',
      'rideRecords',
      'dailyList',
      'list',
    ]) {
      final value = map[key];
      if (value is List) {
        rawDays = ZeehoParse.toMapList(value);
        break;
      }
    }
    final days = rawDays.map(ZeehoRideDay.fromMap).toList(growable: false);
    // `rideMileageTotal` / `ridingTimeTotal*` in myRideInfo are all-time
    // vehicle totals (they match the odometer), NOT this month's totals.
    // Use explicit month fields when the server sends them; otherwise sum the
    // daily rows that belong to the requested month. Missing stays `null`.
    final explicitMileage = _pickNumber(map, const [
      'rideMileageMonth',
      'monthMileage',
    ], min: 0);
    final explicitDuration = _pickNumber(map, const [
      'ridingTimeMonthUnitMinute',
      'ridingTimeMonth',
      'monthDurationMinutes',
    ], min: 0);
    double? sumOf(double? Function(ZeehoRideDay day) pick) {
      double total = 0;
      var seen = false;
      for (final day in days) {
        final value = pick(day);
        if (value != null) {
          total += value;
          seen = true;
        }
      }
      return seen ? total : null;
    }

    return ZeehoMonthRide(
      days: days,
      totalMileageKm: explicitMileage ?? sumOf((day) => day.mileageKm),
      totalDurationMinutes:
          explicitDuration ?? sumOf((day) => day.durationMinutes),
      raw: map,
    );
  }

  final List<ZeehoRideDay> days;
  final double? totalMileageKm;
  final double? totalDurationMinutes;
  final Map<String, dynamic> raw;
}

/// Typed subset of `vehicle/widgets/{vinNo}` (the data source used by the
/// official app's widgets). Field names follow the public ZEEHO reference
/// implementations; unknown/missing values stay `null`.
///
/// `batteryLevel` is deliberately ignored: on this account it is a constant
/// 100 (battery presence/health flag), not state of charge. SOC comes from
/// `bmssoc` (or `soc`).
class ZeehoVehicleWidgets {
  const ZeehoVehicleWidgets({
    this.socPercent,
    this.rangeKm,
    this.voltageVolts,
    this.address,
    this.locationTime,
    this.latitude,
    this.longitude,
    this.batteryPulledOut,
    this.headLockState,
    this.vehicleName,
    this.imageUrl,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoVehicleWidgets.fromMap(Map<String, dynamic> map) {
    final location = ZeehoParse.toMap(map['location']);
    final rawSoc = _pickNumber(map, const [
      'bmssoc',
      'bmssocStr',
      'soc',
    ], min: 0);
    return ZeehoVehicleWidgets(
      socPercent: _percentOrNull(rawSoc),
      rangeKm: _pickNumber(map, const [
        'hmiRidableMile',
        'vehicleRidableMile',
        'ridableMileage',
      ], min: 0),
      voltageVolts: _pickNumber(map, const [
        'voltage',
        'batteryVoltage',
        'bmsVoltage',
        'totalVoltage',
        'batteryTotalVoltage',
      ], min: 0),
      address: ZeehoParse.toText(map['address']),
      locationTime: location == null
          ? null
          : ZeehoParse.toDateTime(
              _firstPresent(location, const [
                'locationTime',
                'time',
                'updateTime',
                'gpsTime',
              ]),
            ),
      latitude: location == null
          ? null
          : _validLatitude(
              ZeehoParse.toDouble(location['latitude'] ?? location['lat']),
            ),
      longitude: location == null
          ? null
          : _validLongitude(
              ZeehoParse.toDouble(location['longitude'] ?? location['lng']),
            ),
      batteryPulledOut: ZeehoParse.toBool(
        _firstPresent(map, const ['batteryPullOutFlag', 'batteryPullOut']),
      ),
      headLockState: ZeehoParse.toText(map['headLockState']),
      vehicleName: ZeehoParse.toText(
        _firstPresent(map, const ['vehicleName', 'name']),
      ),
      imageUrl: ZeehoParse.toText(
        _firstPresent(map, const [
          'vehicleScalePicUrl',
          'vehiclePicUrl',
          'vehiclePic3dUrl',
        ]),
      ),
      raw: map,
    );
  }

  final double? socPercent;
  final double? rangeKm;
  final double? voltageVolts;
  final String? address;
  final DateTime? locationTime;
  final double? latitude;
  final double? longitude;
  final bool? batteryPulledOut;
  final String? headLockState;
  final String? vehicleName;
  final String? imageUrl;
  final Map<String, dynamic> raw;
}

/// Typed subset of `batteryInfo/{vinNo}` (cloud battery/charging telemetry).
class ZeehoBatteryInfo {
  const ZeehoBatteryInfo({
    this.chargeStateText,
    this.charging,
    this.voltageVolts,
    this.currentAmps,
    this.batteryTempC,
    this.socPercent,
    this.rangeKm,
    this.powerUseToday,
    this.powerUseMonth,
    this.powerChargeMonth,
    this.chargeCount,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoBatteryInfo.fromMap(Map<String, dynamic> map) {
    final stateText = ZeehoParse.toText(
      _firstPresent(map, const ['chargeStateStr', 'chargeState']),
    );
    bool? charging;
    final stateStr = ZeehoParse.toText(map['chargeStateStr']);
    if (stateStr != null && stateStr.trim().isNotEmpty) {
      // Match the reference client: the string field is authoritative and
      // "未充电" means not charging.
      charging = stateStr.trim() != '未充电';
    } else {
      charging = ZeehoParse.toBool(
        _firstPresent(map, const [
          'whetherChargeState',
          'isCharging',
          'charging',
        ]),
      );
    }
    final rawSoc = _pickNumber(map, const ['soc', 'bmssoc'], min: 0);
    return ZeehoBatteryInfo(
      chargeStateText: stateText,
      charging: charging,
      voltageVolts: _pickNumber(map, const [
        'voltage',
        'batteryVoltage',
        'bmsVoltage',
        'totalVoltage',
        'batteryTotalVoltage',
        'batVoltage',
        'batteryVol',
      ], min: 0),
      currentAmps: _pickNumber(map, const [
        'current',
        'batteryCurrent',
        'bmsCurrent',
        'batteryCur',
      ]),
      batteryTempC: _pickNumber(map, const [
        'batteryTemp',
        'batTemp',
        'bmsTemp',
        'batteryTemperature',
        'temperature',
      ]),
      socPercent: _percentOrNull(rawSoc),
      rangeKm: _pickNumber(map, const [
        'hmiRidableMile',
        'vehicleRidableMile',
        'ridableMileage',
        'residualRange',
      ], min: 0),
      powerUseToday: _pickNumber(map, const ['powerUseToday']),
      powerUseMonth: _pickNumber(map, const ['powerUseMonth']),
      powerChargeMonth: _pickNumber(map, const ['powerChargeMonth']),
      chargeCount: _pick(map, const ['chargeCount'], ZeehoParse.toInt),
      raw: map,
    );
  }

  final String? chargeStateText;
  final bool? charging;
  final double? voltageVolts;
  final double? currentAmps;
  final double? batteryTempC;
  final double? socPercent;
  final double? rangeKm;
  final double? powerUseToday;
  final double? powerUseMonth;
  final double? powerChargeMonth;
  final int? chargeCount;
  final Map<String, dynamic> raw;
}

double? _percentOrNull(double? value) {
  if (value == null || value < 0 || value > 100) return null;
  return value;
}

/// One TPMS sensor reading. `warningType != 0` means the sensor is not bound
/// (or warning); pressure/temperature are then withheld, matching the
/// reference client, which shows "未绑定" for such sensors.
class ZeehoTireReading {
  const ZeehoTireReading({this.pressureBar, this.tempC, this.warningType});

  final double? pressureBar;
  final double? tempC;
  final int? warningType;
}

/// Typed subset of `GET app/vehicle/tire/monitoring?vinNo=&timePeriodType=1`.
/// Front is `sensorPosition == 1`, rear is `sensorPosition == 2`; when the
/// positions are missing, the first/second entry is used as a fallback.
class ZeehoTirePressure {
  const ZeehoTirePressure({
    this.front,
    this.rear,
    this.raw = const <String, dynamic>{},
  });

  factory ZeehoTirePressure.fromMap(Map<String, dynamic> map) {
    final list = ZeehoParse.toMapList(
      map['realTimeData'] ?? map['list'] ?? map['records'],
    );
    final byPosition = <int, Map<String, dynamic>>{};
    for (final item in list) {
      final position = ZeehoParse.toInt(item['sensorPosition']);
      if (position != null && position != 0) byPosition[position] = item;
    }
    return ZeehoTirePressure(
      front: _tireReading(
        byPosition[1] ?? (list.isNotEmpty ? list.first : null),
      ),
      rear: _tireReading(byPosition[2] ?? (list.length > 1 ? list[1] : null)),
      raw: map,
    );
  }

  final ZeehoTireReading? front;
  final ZeehoTireReading? rear;
  final Map<String, dynamic> raw;
}

ZeehoTireReading? _tireReading(Map<String, dynamic>? item) {
  if (item == null) return null;
  final warning = ZeehoParse.toInt(item['warningType']);
  if (warning != null && warning != 0) {
    return ZeehoTireReading(warningType: warning);
  }
  final pressure = ZeehoParse.toDouble(item['tirePressure']);
  final temp = ZeehoParse.toDouble(item['tireTemp']);
  return ZeehoTireReading(
    pressureBar: pressure != null && pressure > 0 ? pressure : null,
    tempC: temp != null && temp > 0 ? temp : null,
    warningType: warning,
  );
}

double? _validLatitude(double? value) {
  if (value == null || value < -90 || value > 90) return null;
  return value;
}

double? _validLongitude(double? value) {
  if (value == null || value < -180 || value > 180) return null;
  return value;
}
