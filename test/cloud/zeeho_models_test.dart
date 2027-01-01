import 'dart:convert';

import 'package:evreadonly/cloud/zeeho_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ZeehoParse.toDouble', () {
    test('accepts numbers and numeric strings (trimmed)', () {
      expect(ZeehoParse.toDouble(12), 12.0);
      expect(ZeehoParse.toDouble(12.5), 12.5);
      expect(ZeehoParse.toDouble('69'), 69.0);
      expect(ZeehoParse.toDouble(' 12.5 '), 12.5);
      expect(ZeehoParse.toDouble('-3'), -3.0);
      expect(ZeehoParse.toDouble('1e3'), 1000.0);
    });

    test('returns null for empty, junk, bool and non-finite values', () {
      expect(ZeehoParse.toDouble(null), isNull);
      expect(ZeehoParse.toDouble(''), isNull);
      expect(ZeehoParse.toDouble('   '), isNull);
      expect(ZeehoParse.toDouble('--'), isNull);
      expect(ZeehoParse.toDouble('abc'), isNull);
      expect(ZeehoParse.toDouble(true), isNull);
      expect(ZeehoParse.toDouble(double.nan), isNull);
      expect(ZeehoParse.toDouble(double.infinity), isNull);
      expect(ZeehoParse.toDouble(<String, Object?>{}), isNull);
    });
  });

  group('ZeehoParse.toInt', () {
    test('accepts ints, doubles and numeric strings', () {
      expect(ZeehoParse.toInt(3), 3);
      expect(ZeehoParse.toInt(3.0), 3);
      expect(ZeehoParse.toInt(3.9), 3);
      expect(ZeehoParse.toInt('3'), 3);
      expect(ZeehoParse.toInt(' 42 '), 42);
      expect(ZeehoParse.toInt('-1'), -1);
      expect(ZeehoParse.toInt('3.9'), 3);
    });

    test('returns null for empty, junk, bool and non-finite values', () {
      expect(ZeehoParse.toInt(null), isNull);
      expect(ZeehoParse.toInt(''), isNull);
      expect(ZeehoParse.toInt('abc'), isNull);
      expect(ZeehoParse.toInt(true), isNull);
      expect(ZeehoParse.toInt(double.nan), isNull);
      expect(ZeehoParse.toInt(<Object?>[]), isNull);
    });
  });

  group('ZeehoParse.toBool', () {
    test('accepts booleans and 0/1 numbers', () {
      expect(ZeehoParse.toBool(true), isTrue);
      expect(ZeehoParse.toBool(false), isFalse);
      expect(ZeehoParse.toBool(1), isTrue);
      expect(ZeehoParse.toBool(0), isFalse);
      expect(ZeehoParse.toBool(2), isTrue);
      expect(ZeehoParse.toBool(0.0), isFalse);
    });

    test('accepts flag words case-insensitively and trimmed', () {
      for (final truthy in <String>[
        'true',
        'TRUE',
        '1',
        'yes',
        'y',
        'on',
        'online',
        ' Online ',
        '在线',
      ]) {
        expect(ZeehoParse.toBool(truthy), isTrue, reason: truthy);
      }
      for (final falsy in <String>[
        'false',
        'FALSE',
        '0',
        'no',
        'n',
        'off',
        'offline',
        '离线',
      ]) {
        expect(ZeehoParse.toBool(falsy), isFalse, reason: falsy);
      }
    });

    test('does not guess for unrecognized values', () {
      expect(ZeehoParse.toBool(null), isNull);
      expect(ZeehoParse.toBool(''), isNull);
      expect(ZeehoParse.toBool('maybe'), isNull);
      expect(ZeehoParse.toBool('2'), isNull);
      expect(ZeehoParse.toBool(<Object?>[]), isNull);
    });
  });

  group('ZeehoParse.toText', () {
    test(
      'trims strings, keeps numbers and bools, rejects empties and containers',
      () {
        expect(ZeehoParse.toText('  hello '), 'hello');
        expect(ZeehoParse.toText(5), '5');
        expect(ZeehoParse.toText(1.5), '1.5');
        expect(ZeehoParse.toText(true), 'true');
        expect(ZeehoParse.toText(''), isNull);
        expect(ZeehoParse.toText('   '), isNull);
        expect(ZeehoParse.toText(null), isNull);
        expect(ZeehoParse.toText(<Object?>[]), isNull);
        expect(ZeehoParse.toText(<String, Object?>{}), isNull);
      },
    );
  });

  group('ZeehoParse.toMap / toMapList', () {
    test('passes maps through and parses JSON object strings', () {
      final source = <String, Object?>{'a': 1};
      expect(identical(ZeehoParse.toMap(source), source), isTrue);
      expect(ZeehoParse.toMap('{"a":1,"b":"x"}'), <String, dynamic>{
        'a': 1,
        'b': 'x',
      });
      expect(ZeehoParse.toMap('  {"a":1}  '), <String, dynamic>{'a': 1});
    });

    test('converts non-string keys and rejects non-objects', () {
      expect(ZeehoParse.toMap(<Object?, Object?>{1: 'a'}), <String, dynamic>{
        '1': 'a',
      });
      expect(ZeehoParse.toMap('[1,2]'), isNull);
      expect(ZeehoParse.toMap('{oops}'), isNull);
      expect(ZeehoParse.toMap('text'), isNull);
      expect(ZeehoParse.toMap(null), isNull);
    });

    test('toMapList keeps only map elements', () {
      final list = <Object?>[
        <String, Object?>{'a': 1},
        'text',
        null,
        <Object?, Object?>{2: 'b'},
      ];
      expect(ZeehoParse.toMapList(list), <Map<String, dynamic>>[
        <String, dynamic>{'a': 1},
        <String, dynamic>{'2': 'b'},
      ]);
      expect(ZeehoParse.toMapList('not a list'), isEmpty);
      expect(ZeehoParse.toMapList(null), isEmpty);
    });
  });

  group('ZeehoParse.toDateTime', () {
    test('epoch milliseconds', () {
      expect(
        ZeehoParse.toDateTime(1792770000000),
        DateTime.fromMillisecondsSinceEpoch(1792770000000),
      );
      expect(
        ZeehoParse.toDateTime('1792770000000'),
        DateTime.fromMillisecondsSinceEpoch(1792770000000),
      );
    });

    test('epoch seconds (number and numeric string)', () {
      expect(
        ZeehoParse.toDateTime(1792770000),
        DateTime.fromMillisecondsSinceEpoch(1792770000 * 1000),
      );
      expect(
        ZeehoParse.toDateTime('1792770000'),
        DateTime.fromMillisecondsSinceEpoch(1792770000 * 1000),
      );
    });

    test('date-time texts in several layouts', () {
      expect(
        ZeehoParse.toDateTime('2026-10-23 21:00:00'),
        DateTime(2026, 10, 23, 21),
      );
      expect(
        ZeehoParse.toDateTime('2026-10-23T21:00:00'),
        DateTime(2026, 10, 23, 21),
      );
      expect(
        ZeehoParse.toDateTime('2026/10/23 21:00:00'),
        DateTime(2026, 10, 23, 21),
      );
      expect(
        ZeehoParse.toDateTime('2026.10.23 21:00:00'),
        DateTime(2026, 10, 23, 21),
      );
      expect(ZeehoParse.toDateTime('2026.10.23'), DateTime(2026, 10, 23));
      expect(ZeehoParse.toDateTime('2026-10-23'), DateTime(2026, 10, 23));
      expect(ZeehoParse.toDateTime('20261023'), DateTime(2026, 10, 23));
    });

    test('UTC text is normalized to local time', () {
      final local = ZeehoParse.toDateTime('2026-10-23T04:00:00Z');
      expect(local, DateTime.utc(2026, 10, 23, 4).toLocal());
      expect(local!.isUtc, isFalse);
    });

    test('explicit offsets are honored', () {
      expect(
        ZeehoParse.toDateTime('2026-10-23T12:00:00+08:00'),
        DateTime.utc(2026, 10, 23, 4).toLocal(),
      );
      expect(
        ZeehoParse.toDateTime('2026-10-23T12:00:00+0800'),
        DateTime.utc(2026, 10, 23, 4).toLocal(),
      );
    });

    test('returns null for tiny numbers, junk and invalid dates', () {
      expect(ZeehoParse.toDateTime(123), isNull);
      expect(ZeehoParse.toDateTime(-1792770000000), isNull);
      expect(ZeehoParse.toDateTime('abc'), isNull);
      expect(ZeehoParse.toDateTime(''), isNull);
      expect(ZeehoParse.toDateTime(null), isNull);
      expect(ZeehoParse.toDateTime('2026-13-40'), isNull);
      expect(ZeehoParse.toDateTime('2026-02-31'), isNull);
      expect(ZeehoParse.toDateTime(true), isNull);
    });
  });

  group('ZeehoParse.toDay / sameDay', () {
    test('toDay drops the time part', () {
      expect(ZeehoParse.toDay('2026-10-23 21:00:00'), DateTime(2026, 10, 23));
      expect(ZeehoParse.toDay('2026.10.23'), DateTime(2026, 10, 23));
      expect(ZeehoParse.toDay(null), isNull);
    });

    test('sameDay compares local calendar dates', () {
      expect(
        ZeehoParse.sameDay(
          DateTime(2026, 10, 23, 0, 0, 1),
          DateTime(2026, 10, 23, 23, 59, 59),
        ),
        isTrue,
      );
      expect(
        ZeehoParse.sameDay(
          DateTime(2026, 10, 23, 12),
          DateTime(2026, 10, 24, 0, 0, 1),
        ),
        isFalse,
      );
      final utcNoon = DateTime.utc(2026, 10, 23, 12);
      expect(
        ZeehoParse.sameDay(utcNoon.toLocal(), DateTime(2026, 10, 23, 0, 0, 1)),
        isTrue,
      );
    });
  });

  group('ZeehoParse.unreadCount', () {
    test('parses numbers, numeric strings and common map keys', () {
      expect(ZeehoParse.unreadCount(15), 15);
      expect(ZeehoParse.unreadCount('7'), 7);
      expect(ZeehoParse.unreadCount(<String, Object?>{'count': '7'}), 7);
      expect(ZeehoParse.unreadCount(<String, Object?>{'unreadCount': 3}), 3);
      expect(ZeehoParse.unreadCount(<String, Object?>{'unread': 2}), 2);
      expect(ZeehoParse.unreadCount(<String, Object?>{'other': 4}), 4);
    });

    test('returns null when nothing numeric can be found', () {
      expect(ZeehoParse.unreadCount(null), isNull);
      expect(ZeehoParse.unreadCount('many'), isNull);
      expect(
        ZeehoParse.unreadCount(<String, Object?>{
          'nested': {'x': 1},
        }),
        isNull,
      );
      expect(ZeehoParse.unreadCount(true), isNull);
    });
  });

  group('ZeehoParse.totalIntegral', () {
    test('parses numbers, strings and common map keys', () {
      expect(ZeehoParse.totalIntegral(208), 208);
      expect(ZeehoParse.totalIntegral('99'), 99);
      expect(
        ZeehoParse.totalIntegral(<String, Object?>{'totalIntegral': 150}),
        150,
      );
      expect(ZeehoParse.totalIntegral(<String, Object?>{'score': '12'}), 12);
      expect(ZeehoParse.totalIntegral(<String, Object?>{'points': 6}), 6);
      expect(ZeehoParse.totalIntegral(<String, Object?>{'other': 5}), 5);
    });

    test('returns null for junk', () {
      expect(ZeehoParse.totalIntegral(null), isNull);
      expect(ZeehoParse.totalIntegral('lots'), isNull);
      expect(ZeehoParse.totalIntegral(<String, Object?>{'x': 'y'}), isNull);
    });
  });

  group('sign-in day status mapping', () {
    test('3, 5 and 0 are signed; 4 missed; 2 future', () {
      expect(zeehoSigninDayStatus(3), ZeehoSigninDayStatus.signed);
      expect(zeehoSigninDayStatus('5'), ZeehoSigninDayStatus.signed);
      expect(zeehoSigninDayStatus(0), ZeehoSigninDayStatus.signed);
      expect(zeehoSigninDayStatus(4), ZeehoSigninDayStatus.missed);
      expect(zeehoSigninDayStatus('4'), ZeehoSigninDayStatus.missed);
      expect(zeehoSigninDayStatus(2), ZeehoSigninDayStatus.future);
    });

    test('unknown or missing codes stay unknown', () {
      for (final raw in <Object?>[null, '', 'abc', 1, 6, 7, -1, true]) {
        expect(
          zeehoSigninDayStatus(raw),
          ZeehoSigninDayStatus.unknown,
          reason: '$raw',
        );
      }
    });
  });

  group('ZeehoSigninCalendar', () {
    test('parses nowSignDetailVos, signCount and top-level integralScore', () {
      final calendar = ZeehoSigninCalendar.fromData(<String, Object?>{
        'signCount': '12',
        'integralScore': 1,
        'nowSignDetailVos': <Object?>[
          <String, Object?>{
            'createDate': '2026-10-01',
            'signStatue': 3,
            'integralScore': '1',
            'extra': true,
          },
          <String, Object?>{'createDate': '2026-10-02', 'signStatue': 4},
        ],
      });
      expect(calendar.progressCount, 12);
      expect(calendar.integralScore, 1);
      expect(calendar.days, hasLength(2));
      final first = calendar.days.first;
      expect(first.date, '2026-10-01');
      expect(first.day, DateTime(2026, 10, 1));
      expect(first.status, ZeehoSigninDayStatus.signed);
      expect(first.statusCode, 3);
      expect(first.integralScore, 1);
      expect(first.raw['extra'], isTrue);
      expect(calendar.days[1].integralScore, isNull);
      expect(
        calendar.dayOn(DateTime(2026, 10, 2))!.status,
        ZeehoSigninDayStatus.missed,
      );
      expect(calendar.dayOn(DateTime(2026, 10, 3)), isNull);
    });

    test('accepts a bare list of day records', () {
      final calendar = ZeehoSigninCalendar.fromData(<Object?>[
        <String, Object?>{'createDate': '2026-10-01', 'signStatue': 5},
      ]);
      expect(calendar.days.single.status, ZeehoSigninDayStatus.signed);
      expect(calendar.progressCount, isNull);
    });

    test('is empty for null or unrelated data', () {
      expect(ZeehoSigninCalendar.fromData(null).days, isEmpty);
      expect(ZeehoSigninCalendar.fromData('junk').days, isEmpty);
      expect(
        ZeehoSigninCalendar.fromData(<String, Object?>{}).progressCount,
        isNull,
      );
      expect(const ZeehoSigninCalendar().days, isEmpty);
    });
  });

  group('ZeehoSigninStatus', () {
    test('reads count and signStatus', () {
      final status = ZeehoSigninStatus.fromMap(<String, Object?>{
        'count': 4,
        'signStatus': 1,
      });
      expect(status.consecutiveDays, 4);
      expect(status.signedToday, isTrue);
    });

    test('unknown signStatus stays null; missing count stays null', () {
      final status = ZeehoSigninStatus.fromMap(<String, Object?>{
        'signStatus': 7,
      });
      expect(status.consecutiveDays, isNull);
      expect(status.signedToday, isNull);
      final empty = ZeehoSigninStatus.fromMap(const <String, dynamic>{});
      expect(empty.consecutiveDays, isNull);
      expect(empty.signedToday, isNull);
    });

    test('accepts a boolean signStatus', () {
      expect(
        ZeehoSigninStatus.fromMap(<String, Object?>{'signed': false})
            .signedToday,
        isFalse,
      );
    });
  });

  group('ZeehoSmartSigninStatus', () {
    final now = DateTime(2026, 10, 23, 12);

    test('parses lastTime and continueDays', () {
      final status = ZeehoSmartSigninStatus.fromData(<String, Object?>{
        'lastTime': '2026-10-23 08:00:00',
        'continueDays': '6',
      }, now: now);
      expect(status.lastTime, '2026-10-23 08:00:00');
      expect(status.lastTimeAt, DateTime(2026, 10, 23, 8));
      expect(status.consecutiveDays, 6);
      expect(status.signedToday, isTrue);
    });

    test('yesterday is not today', () {
      final status = ZeehoSmartSigninStatus.fromData(<String, Object?>{
        'lastTime': '2026-10-22 23:59:59',
        'continueDays': 5,
      }, now: now);
      expect(status.signedToday, isFalse);
    });

    test('missing lastTime means not signed; unparseable means unknown', () {
      expect(
        ZeehoSmartSigninStatus.fromData(null, now: now).signedToday,
        isFalse,
      );
      expect(
        ZeehoSmartSigninStatus.fromData(
          <String, Object?>{},
          now: now,
        ).signedToday,
        isFalse,
      );
      final unclear = ZeehoSmartSigninStatus.fromData(<String, Object?>{
        'lastTime': 'not-a-date',
      }, now: now);
      expect(unclear.signedToday, isNull);
      expect(unclear.lastTime, 'not-a-date');
    });

    test('accepts epoch milliseconds', () {
      final status = ZeehoSmartSigninStatus.fromData(<String, Object?>{
        'lastTime': DateTime(2026, 10, 23, 9).millisecondsSinceEpoch,
      }, now: now);
      expect(status.lastTimeAt, DateTime(2026, 10, 23, 9));
      expect(status.signedToday, isTrue);
      expect(status.consecutiveDays, isNull);
    });
  });

  group('ZeehoVehicleSnapshot', () {
    test('extracts location from a JSON string', () {
      final snapshot = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'location': '{"lat":30.5,"lng":120.25}',
      });
      expect(snapshot.latitude, 30.5);
      expect(snapshot.longitude, 120.25);
    });

    test('extracts location from a nested map with alternate keys', () {
      final snapshot = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'lastLocation': <String, Object?>{
          'latitude': '31.25',
          'longitude': '121.5',
        },
      });
      expect(snapshot.latitude, 31.25);
      expect(snapshot.longitude, 121.5);
    });

    test('extracts location from flat fields and a comma separated string', () {
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'lat': '30.5',
          'lng': '120.25',
        }).latitude,
        30.5,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'lon': 120.25})
            .longitude,
        120.25,
      );
      final fromString = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'location': '30.5, 120.25',
      });
      expect(fromString.latitude, 30.5);
      expect(fromString.longitude, 120.25);
    });

    test('validates coordinate ranges per component', () {
      final both = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'location': <String, Object?>{'lat': 91, 'lng': 181},
      });
      expect(both.latitude, isNull);
      expect(both.longitude, isNull);
      final partial = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'location': <String, Object?>{'lat': 89.9, 'lng': 180.1},
      });
      expect(partial.latitude, 89.9);
      expect(partial.longitude, isNull);
    });

    test('zero coordinates are kept (not treated as missing)', () {
      final snapshot = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'location': <String, Object?>{'lat': 0, 'lng': 0},
      });
      expect(snapshot.latitude, 0);
      expect(snapshot.longitude, 0);
    });

    test('soc and range bounds', () {
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'bmssoc': 0}).soc,
        0,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'bmssoc': 100}).soc,
        100,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'bmssoc': 100.1}).soc,
        isNull,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'bmssoc': -1}).soc,
        isNull,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'hmiRidableMile': 0})
            .rangeKm,
        0,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'hmiRidableMile': -0.5})
            .rangeKm,
        isNull,
      );
    });

    test('online / charging flag variants', () {
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'onlineStatus': 'ONLINE',
        }).online,
        isTrue,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'onlineStatus': 'offline',
        }).online,
        isFalse,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'onlineStatus': 'maybe'})
            .online,
        isNull,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'isCharging': 1})
            .charging,
        isTrue,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'chargeFlag': '0'})
            .charging,
        isFalse,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'whetherChargeState': '',
        }).charging,
        isNull,
      );
    });

    test('lock state prefers seatLockState and falls back to other keys', () {
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'seatLockState': 1,
          'lockStatus': 0,
        }).lockState,
        1,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'vcuLockStatus': 'LOCKED',
        }).lockState,
        'LOCKED',
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(const <String, dynamic>{}).lockState,
        isNull,
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'chargeState': 3})
            .chargeState,
        3,
      );
    });

    test('updatedAt accepts epoch seconds, epoch millis and text', () {
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'updateTime': 1792770000,
        }).updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1792770000 * 1000),
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'updatedAt': 1792770000000,
        }).updatedAt,
        DateTime.fromMillisecondsSinceEpoch(1792770000000),
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{
          'refreshTime': '2026-10-23 21:00:00',
        }).updatedAt,
        DateTime(2026, 10, 23, 21),
      );
      expect(
        ZeehoVehicleSnapshot.fromMap(<String, Object?>{'refreshTime': 'later'})
            .updatedAt,
        isNull,
      );
    });

    test('toString hides VIN and coordinates', () {
      final snapshot = ZeehoVehicleSnapshot.fromMap(<String, Object?>{
        'vinNo': 'TESTVIN0000000001',
        'vehicleName': 'Bike',
        'bmssoc': 50,
        'location': <String, Object?>{'lat': 30.5, 'lng': 120.25},
      });
      final text = snapshot.toString();
      expect(text, contains('soc: 50.0'));
      expect(text, isNot(contains('TESTVIN0000000001')));
      expect(text, isNot(contains('30.5')));
      expect(text, isNot(contains('120.25')));
    });

    test('ZeehoVehicleHome exposes the raw map and the snapshot', () {
      final raw = <String, dynamic>{
        'vinNo': 'TESTVIN0000000001',
        'bindingUserId': 'user-42',
        'bmssoc': '70',
      };
      final home = ZeehoVehicleHome(
        raw: raw,
        snapshot: ZeehoVehicleSnapshot.fromMap(raw),
      );
      expect(identical(home.raw, raw), isTrue);
      expect(home.bindingUserId, 'user-42');
      expect(home.toString(), isNot(contains('TESTVIN0000000001')));
    });
  });

  group('ZeehoVehicle', () {
    test('fromMap tolerates flags as strings, numbers and bools', () {
      final vehicle = ZeehoVehicle.fromMap(<String, Object?>{
        'vinNo': ' TESTVIN0000000001 ',
        'vehicleName': 'Bike',
        'vehicleType': 'AE4',
        'vehicleTypeName': 'AE4 SE',
        'virtualFlag': '1',
        'sharedFlag': 0,
      });
      expect(vehicle.vinNo, 'TESTVIN0000000001');
      expect(vehicle.vehicleName, 'Bike');
      expect(vehicle.vehicleType, 'AE4');
      expect(vehicle.vehicleTypeName, 'AE4 SE');
      expect(vehicle.virtualFlag, isTrue);
      expect(vehicle.sharedFlag, isFalse);
      expect(vehicle.raw['vehicleName'], 'Bike');
    });

    test('missing fields stay null and toString hides the VIN', () {
      final vehicle = ZeehoVehicle.fromMap(<String, Object?>{
        'vinNo': 'TESTVIN0000000001',
      });
      expect(vehicle.vehicleName, isNull);
      expect(vehicle.virtualFlag, isNull);
      expect(vehicle.toString(), isNot(contains('TESTVIN0000000001')));
    });
  });

  group('ZeehoMessage / ZeehoMessagePage', () {
    test('message field fallbacks for alternate key names', () {
      final message = ZeehoMessage.fromMap(<String, Object?>{
        'messageId': 22,
        'msgTitle': 'Second',
        'msgContent': 'Body',
        'sendTime': 1792770000000,
        'readFlag': '0',
        'messageType': 5,
      });
      expect(message.id, '22');
      expect(message.title, 'Second');
      expect(message.content, 'Body');
      expect(
        message.createdAt,
        DateTime.fromMillisecondsSinceEpoch(1792770000000),
      );
      expect(message.isRead, isFalse);
      expect(message.kind, 5);
    });

    test('page from a bare list has no total and unknown hasMore', () {
      final page = ZeehoMessagePage.fromData(
        <Object?>[
          <String, Object?>{'id': '1'},
        ],
        page: 1,
        pageSize: 20,
      );
      expect(page.items.single.id, '1');
      expect(page.total, isNull);
      expect(page.hasMore, isNull);
      expect(page.raw, isNull);
    });

    test('null data is an empty page', () {
      final page = ZeehoMessagePage.fromData(null, page: 1, pageSize: 20);
      expect(page.items, isEmpty);
      expect(page.hasMore, isNull);
    });

    test('paged map uses total, explicit hasMore and item count', () {
      final fromTotal = ZeehoMessagePage.fromData(
        <String, Object?>{
          'list': <Object?>[
            <String, Object?>{'id': '1'},
          ],
          'total': 30,
        },
        page: 1,
        pageSize: 20,
      );
      expect(fromTotal.hasMore, isTrue);
      expect(fromTotal.total, 30);
      expect(fromTotal.raw!['total'], 30);

      final explicit = ZeehoMessagePage.fromData(
        <String, Object?>{
          'rows': <Object?>[],
          'hasNext': 'false',
          'total': 100,
        },
        page: 1,
        pageSize: 20,
      );
      expect(explicit.hasMore, isFalse);

      final short = ZeehoMessagePage.fromData(
        <String, Object?>{
          'records': <Object?>[
            <String, Object?>{'id': '1'},
          ],
        },
        page: 1,
        pageSize: 20,
      );
      expect(short.hasMore, isFalse);

      final full = ZeehoMessagePage.fromData(
        <String, Object?>{
          'records': <Object?>[
            <String, Object?>{'id': '1'},
            <String, Object?>{'id': '2'},
          ],
        },
        page: 1,
        pageSize: 2,
      );
      expect(full.hasMore, isNull);
    });

    test('rejects shapes that are not a list or a paged object', () {
      expect(
        () => ZeehoMessagePage.fromData('junk', page: 1, pageSize: 20),
        throwsFormatException,
      );
      expect(
        () => ZeehoMessagePage.fromData(
          <String, Object?>{'total': 1},
          page: 1,
          pageSize: 20,
        ),
        throwsFormatException,
      );
    });

    test('finds the item list in a nested wrapper or a JSON array text', () {
      final nested = ZeehoMessagePage.fromData(
        <String, Object?>{
          'page': <String, Object?>{
            'messageVoList': <Object?>[
              <String, Object?>{
                'msgId': 'm1',
                'msgTitle': '公告',
                'msgContent': '内容',
              },
            ],
            'total': 1,
          },
        },
        page: 1,
        pageSize: 20,
      );
      expect(nested.items.single.title, '公告');
      expect(nested.items.single.content, '内容');

      final jsonArray = ZeehoMessagePage.fromData(
        jsonEncode(<Object?>[
          <String, Object?>{'id': 'm2', 'messageTitle': '标题'},
        ]),
        page: 1,
        pageSize: 20,
      );
      expect(jsonArray.items.single.id, 'm2');
    });

    test(
      'a pagination object declaring total 0 without rows is an empty page',
      () {
        final page = ZeehoMessagePage.fromData(
          <String, Object?>{'total': 0, 'pageNum': 1, 'pageSize': 20},
          page: 1,
          pageSize: 20,
        );
        expect(page.items, isEmpty);
        expect(page.hasMore, isFalse);
      },
    );
  });

  group('ZeehoPointsTask', () {
    test('parses code, reward, completion date and remark', () {
      final task = ZeehoPointsTask.fromMap(<String, Object?>{
        'code': 1023,
        'remark': '每日首次发帖',
        'integralNumber': '1',
        'createDate': '2026-10-23 08:30:00',
        'description': 'longer text',
      });
      expect(task.code, '1023');
      expect(task.name, '每日首次发帖');
      expect(task.rewardPoints, 1);
      expect(task.lastCompletedAt, DateTime(2026, 10, 23, 8, 30));
      expect(task.remark, '每日首次发帖');
    });

    test(
      'listFromData handles lists and wrapped lists, rejects other shapes',
      () {
        expect(
          ZeehoPointsTask.listFromData(<Object?>[
            <String, Object?>{'name': 'a'},
          ]).single.name,
          'a',
        );
        expect(
          ZeehoPointsTask.listFromData(<String, Object?>{
            'integralRuleList': <Object?>[
              <String, Object?>{'name': 'b'},
            ],
          }).single.name,
          'b',
        );
        expect(
          () => ZeehoPointsTask.listFromData('junk'),
          throwsFormatException,
        );
        expect(() => ZeehoPointsTask.listFromData(null), throwsFormatException);
        expect(
          () => ZeehoPointsTask.listFromData(<String, Object?>{'total': 1}),
          throwsFormatException,
        );
      },
    );

    test('listFromData accepts JSON array text, nested wrappers and code-keyed maps', () {
      final fromArray = ZeehoPointsTask.listFromData(
        jsonEncode(<Object?>[
          <String, Object?>{'name': 'A', 'integral': 2},
        ]),
      );
      expect(fromArray.single.name, 'A');
      final nested = ZeehoPointsTask.listFromData(<String, Object?>{
        'result': <String, Object?>{
          'integralRuleList': <Object?>[
            <String, Object?>{'remark': 'B'},
          ],
        },
      });
      expect(nested.single.name, 'B');
      final keyed = ZeehoPointsTask.listFromData(<String, Object?>{
        'sign': <String, Object?>{'remark': '签到', 'integralNumber': 5},
        'share': <String, Object?>{'remark': '分享', 'integralNumber': 2},
      });
      expect(keyed.map((t) => t.code), <String>['sign', 'share']);
      expect(keyed.first.name, '签到');
      expect(keyed.first.rewardPoints, 5);
      expect(
        ZeehoPointsTask.listFromData(<String, Object?>{'total': 0}),
        isEmpty,
      );
    });
  });

  group('ZeehoProfile', () {
    test('parses nickname, avatar, score and uid with fallbacks', () {
      final profile = ZeehoProfile.fromMap(<String, Object?>{
        'userId': 'u-1',
        'nickName': 'Tester',
        'headImg': 'https://example.test/a.png',
        'score': 208,
      });
      expect(profile.uid, 'u-1');
      expect(profile.nickname, 'Tester');
      expect(profile.avatarUrl, 'https://example.test/a.png');
      expect(profile.score, 208);
    });

    test('missing fields are null', () {
      final profile = ZeehoProfile.fromMap(const <String, dynamic>{});
      expect(profile.uid, isNull);
      expect(profile.nickname, isNull);
      expect(profile.avatarUrl, isNull);
      expect(profile.score, isNull);
    });
  });

  group('ZeehoRideSummary / ZeehoMonthRide', () {
    test('homeRideInfo summary uses real bandwidth of field names', () {
      final summary = ZeehoRideSummary.fromMap(<String, Object?>{
        'rideMileageDay': '12.5',
        'ridingTimeDayUnitMinute': 30,
        'lastRideMileage': 3,
        'lastRidingTimeUnitMinute': '15',
        'rideMileageTotal': 400,
      });
      expect(summary.todayMileageKm, 12.5);
      expect(summary.todayDurationMinutes, 30);
      expect(summary.lastRideMileageKm, 3);
      expect(summary.lastRideDurationMinutes, 15);
    });

    test('last ride duration never masquerades as today duration', () {
      final summary = ZeehoRideSummary.fromMap(<String, Object?>{
        'lastRidingTimeUnitMinute': 20,
      });
      expect(summary.todayDurationMinutes, isNull);
      expect(summary.lastRideDurationMinutes, 20);
      expect(summary.todayMileageKm, isNull);
    });

    test('negative or junk ride numbers become null', () {
      final summary = ZeehoRideSummary.fromMap(<String, Object?>{
        'rideMileageDay': -2,
        'ridingTimeDayUnitMinute': 'abc',
      });
      expect(summary.todayMileageKm, isNull);
      expect(summary.todayDurationMinutes, isNull);
    });

    test(
      'month ride parses daily rows and sums them instead of all-time totals',
      () {
        final month = ZeehoMonthRide.fromMap(<String, Object?>{
          'rideMileageTotal': '123.4',
          'ridingTimeTotalUnitMinute': 300,
          'rideRecordList': <Object?>[
            <String, Object?>{
              'date': '2026.10.01',
              'rideMileage': '12.5',
              'ridingTimeDayUnitMinute': 30,
              'maxSpeed': 45,
              'avgSpeed': '30.5',
            },
            'not a map',
          ],
        });
        // rideMileageTotal / ridingTimeTotalUnitMinute are all-time vehicle
        // totals (they match the odometer), not this month's totals.
        expect(month.totalMileageKm, 12.5);
        expect(month.totalDurationMinutes, 30);
        expect(month.days, hasLength(1));
        final day = month.days.single;
        expect(day.date, '2026.10.01');
        expect(day.day, DateTime(2026, 10, 1));
        expect(day.mileageKm, 12.5);
        expect(day.durationMinutes, 30);
        expect(day.maxSpeedKmh, 45);
        expect(day.avgSpeedKmh, 30.5);
      },
    );

    test('explicit month totals win over summing daily rows', () {
      final month = ZeehoMonthRide.fromMap(<String, Object?>{
        'rideMileageMonth': '88.8',
        'ridingTimeMonthUnitMinute': 120,
        'rideRecordList': <Object?>[
          <String, Object?>{
            'date': '2026.10.01',
            'rideMileage': '12.5',
            'ridingTimeDayUnitMinute': 30,
          },
        ],
      });
      expect(month.totalMileageKm, 88.8);
      expect(month.totalDurationMinutes, 120);
    });

    test('month ride without a record list has no days', () {
      final month = ZeehoMonthRide.fromMap(const <String, dynamic>{
        'rideMileageTotal': '6889.1',
        'ridingTimeTotalUnitMinute': 9999,
      });
      expect(month.days, isEmpty);
      expect(month.totalMileageKm, isNull);
      expect(month.totalDurationMinutes, isNull);
      expect(const ZeehoMonthRide().days, isEmpty);
    });
  });

  group('JSON string acceptance (for H5 payloads stored as text)', () {
    test('day records can come from a JSON string field', () {
      final decoded = ZeehoParse.toMap(
        jsonEncode(<String, Object?>{
          'nowSignDetailVos': <Object?>[
            <String, Object?>{'createDate': '2026-10-01', 'signStatue': 3},
          ],
        }),
      );
      expect(decoded, isNotNull);
      expect(
        ZeehoSigninCalendar.fromData(decoded).days.single.status,
        ZeehoSigninDayStatus.signed,
      );
    });
  });
}
