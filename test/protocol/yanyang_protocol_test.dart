import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/protocol/read_only_gate.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';

void main() {
  group('Yanyang read requests', () {
    test('known B-generation request frames match public captures', () {
      expect(YanyangProtocol.buildReadRequest(0x003F, 4), <int>[
        0x01,
        0x03,
        0x00,
        0x3F,
        0x00,
        0x04,
        0x74,
        0x05,
      ]);
      expect(YanyangProtocol.buildReadRequest(0x0001, 79), <int>[
        0x01,
        0x03,
        0x00,
        0x01,
        0x00,
        0x4F,
        0x55,
        0xFE,
      ]);
      expect(YanyangProtocol.buildReadRequest(0x0050, 80), <int>[
        0x01,
        0x03,
        0x00,
        0x50,
        0x00,
        0x50,
        0x45,
        0xE7,
      ]);
    });

    test('CRC-16/MODBUS standard vector', () {
      expect(YanyangProtocol.crc16Modbus(ascii.encode('123456789')), 0x4B37);
    });

    test('read-only gate accepts only the whitelisted FC03 requests', () {
      for (final frame in YanyangProtocol.allowedReadRequests) {
        expect(YanyangProtocol.isAllowedReadRequest(frame), isTrue);
        expect(ReadOnlyGate.allowsYanyangBmsWrite(frame), isTrue);
      }
      // Write switch command (FC 0x11) from NiuHelper's captured frames.
      expect(
        ReadOnlyGate.allowsYanyangBmsWrite(<int>[
          0x01,
          0x11,
          0x03,
          0xF4,
          0x00,
          0x02,
          0x01,
          0x00,
          0x91,
          0x70,
        ]),
        isFalse,
      );
      final altered = List<int>.from(
        YanyangProtocol.buildReadRequest(0x0001, 79),
      );
      altered[5] = 0x4E; // change count without updating CRC
      expect(ReadOnlyGate.allowsYanyangBmsWrite(altered), isFalse);
    });
  });

  group('Yanyang response assembler', () {
    test('reassembles fragmented responses with leading noise', () {
      final payload = List<int>.generate(158, (i) => i & 0xFF);
      final frame = YanyangProtocol.buildResponse(payload: payload);
      final assembler = YanyangFrameAssembler();
      expect(assembler.addChunk(<int>[0xAA, 0x00, 0x01, 0x03]), isEmpty);
      expect(assembler.addChunk(frame.sublist(0, 17)), isEmpty);
      final frames = assembler.addChunk(frame.sublist(17));
      expect(frames, hasLength(1));
      expect(frames.single.address, 1);
      expect(frames.single.function, 0x03);
      expect(frames.single.payload, payload);
    });

    test('drops a frame with a bad CRC and can resynchronise', () {
      final payload = List<int>.filled(8, 0x11);
      final bad = YanyangProtocol.buildResponse(payload: payload);
      bad[bad.length - 1] ^= 0xFF;
      final good = YanyangProtocol.buildResponse(
        payload: <int>[1, 2, 3, 4, 5, 6],
      );
      final frames = YanyangFrameAssembler().addChunk(<int>[...bad, ...good]);
      expect(frames, hasLength(1));
      expect(frames.single.payload, <int>[1, 2, 3, 4, 5, 6]);
    });

    test('decodes a modbus exception frame', () {
      final body = <int>[0x01, 0x83, 0x02];
      final crc = YanyangProtocol.crc16Modbus(body);
      final exception = <int>[...body, crc & 0xFF, (crc >> 8) & 0xFF];
      final frames = YanyangFrameAssembler().addChunk(exception);
      expect(frames, hasLength(1));
      expect(frames.single.isException, isTrue);
      expect(frames.single.exceptionCode, 0x02);
    });
  });

  group('Yanyang B-generation decoding', () {
    test('decodes voltage, current, SOC, cells and capacity', () {
      final basic = List<int>.filled(158, 0);
      final status = List<int>.filled(160, 0);
      _writeAscii(basic, 12, 'YY-BCU14-TEST-HW');
      _writeAscii(basic, 38, 'YY-BCU14-MOS-24S150A-NEC-T');
      _setU32LE(basic, 124, YanyangProtocol.magicB);
      basic[148] = 24;
      _setI32LE(basic, 150, 79140); // mV
      _setI32LE(basic, 154, 1250); // 12.50 A raw

      for (var i = 0; i < 24; i++) {
        _setU16LE(status, 2 + i * 2, 3300 + i);
      }
      status[64] = 70; // 30 degrees C
      _setU16LE(status, 76, 680); // 68.0 Ah design
      _setU16LE(status, 78, 500); // 50.0 Ah remaining
      status[80] = 72; // SOC
      status[81] = 99; // SOH
      status[95] = 63; // cycles
      _setU32LE(status, 144, 2 << 26); // discharging state
      _setU32LE(status, 152, 0);

      final reading = YanyangProtocol.decodeB(
        basic: basic,
        status: status,
        updatedAt: DateTime.utc(2026, 12, 31),
      );
      expect(reading, isNotNull);
      expect(reading!.model, 'YY-BCU14-MOS-24S150A-NEC-T');
      expect(reading.cellCount, 24);
      expect(reading.packVoltageVolts, closeTo(79.14, 1e-9));
      expect(reading.currentAmps, closeTo(12.5, 1e-9));
      expect(reading.rawCurrentAmps, closeTo(12.5, 1e-9));
      expect(reading.operatingStateLabel, '放电');
      expect(reading.socPercent, 72);
      expect(reading.sohPercent, 99);
      expect(reading.cycles, 63);
      expect(reading.designCapacityAh, 68.0);
      expect(reading.remainingCapacityAh, 50.0);
      expect(reading.mosTemperatureC, 30);
      expect(reading.cellVoltages, hasLength(24));
      expect(reading.cellVoltages.first, closeTo(3.3, 1e-9));
      expect(reading.cellVoltages.last, closeTo(3.323, 1e-9));
      expect(reading.alarmBits, 0);
    });

    test(
      'normalizes current sign from charging state; unknown state keeps raw',
      () {
        final basic = _minimalBasic();
        final status = List<int>.filled(160, 0);
        _setI32LE(basic, 154, 1000);

        _setU32LE(status, 144, 1 << 26);
        final charging = YanyangProtocol.decodeB(basic: basic, status: status);
        expect(charging!.currentAmps, closeTo(-10.0, 1e-9));
        expect(charging.operatingStateLabel, '充电');

        _setU32LE(status, 144, 0);
        final unknown = YanyangProtocol.decodeB(basic: basic, status: status);
        expect(unknown!.currentAmps, closeTo(10.0, 1e-9));
        expect(unknown.operatingStateLabel, '放电');

        _setI32LE(basic, 154, 0);
        final rest = YanyangProtocol.decodeB(basic: basic, status: status);
        expect(rest!.currentAmps, closeTo(0.0, 1e-9));
        expect(rest.operatingStateLabel, '静置');

        _setI32LE(basic, 154, -800);
        final chargingUnknown = YanyangProtocol.decodeB(
          basic: basic,
          status: status,
        );
        expect(chargingUnknown!.operatingStateLabel, '充电');
      },
    );

    test(
      'rejects wrong magic, bad cell count and short/long-invalid inputs',
      () {
        final basic = _minimalBasic();
        final status = List<int>.filled(160, 0);
        _setU32LE(basic, 124, 0x12345678);
        expect(YanyangProtocol.decodeB(basic: basic, status: status), isNull);

        final valid = _minimalBasic();
        valid[148] = 0;
        expect(YanyangProtocol.decodeB(basic: valid, status: status), isNull);

        expect(
          YanyangProtocol.decodeB(basic: _minimalBasic(), status: <int>[0]),
          isNull,
        );
      },
    );

    test(
      'accepts 31 cells but rejects a 32nd slot that overlaps MOS temperature',
      () {
        final status = List<int>.filled(160, 0);
        final thirtyOne = _minimalBasic()..[148] = 31;
        expect(
          YanyangProtocol.decodeB(basic: thirtyOne, status: status),
          isNotNull,
        );
        final thirtyTwo = _minimalBasic()..[148] = 32;
        expect(
          YanyangProtocol.decodeB(basic: thirtyTwo, status: status),
          isNull,
        );
      },
    );

    test(
      'invalid cell values and implausible temperatures become null, not zero',
      () {
        final basic = _minimalBasic();
        final status = List<int>.filled(160, 0);
        for (var i = 0; i < 24; i++) {
          _setU16LE(status, 2 + i * 2, 3300);
        }
        _setU16LE(status, 2, 0); // invalid empty slot
        _setU16LE(status, 4, 3500);
        status[64] = 166; // treated as missing temp marker
        final reading = YanyangProtocol.decodeB(basic: basic, status: status)!;
        expect(reading.cellVoltages[0], isNull);
        expect(reading.cellVoltages[1], closeTo(3.5, 1e-9));
        expect(reading.mosTemperatureC, isNull);
      },
    );
  });
}

List<int> _minimalBasic() {
  final basic = List<int>.filled(158, 0);
  _writeAscii(basic, 38, 'YY-BCU14-MOS-24S150A-NEC-T');
  _setU32LE(basic, 124, YanyangProtocol.magicB);
  basic[148] = 24;
  _setI32LE(basic, 150, 79140);
  _setI32LE(basic, 154, 0);
  return basic;
}

void _writeAscii(List<int> target, int offset, String value) {
  final bytes = ascii.encode(value);
  for (var i = 0; i < bytes.length && offset + i < target.length; i++) {
    target[offset + i] = bytes[i];
  }
}

void _setU16LE(List<int> target, int offset, int value) {
  target[offset] = value & 0xFF;
  target[offset + 1] = (value >> 8) & 0xFF;
}

void _setU32LE(List<int> target, int offset, int value) {
  target[offset] = value & 0xFF;
  target[offset + 1] = (value >> 8) & 0xFF;
  target[offset + 2] = (value >> 16) & 0xFF;
  target[offset + 3] = (value >> 24) & 0xFF;
}

void _setI32LE(List<int> target, int offset, int value) {
  final unsigned = value < 0 ? value + 0x100000000 : value;
  _setU32LE(target, offset, unsigned);
}
