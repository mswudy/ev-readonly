import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/read_only_gate.dart';

void main() {
  group('Lingbo read-only frames', () {
    test('accepts only the 0x20 and 0x22 read frames on the data channel', () {
      expect(
        ReadOnlyGate.allowsLingboDataWrite(
          LingboProtocol.readMotorCoefficientsRequest,
        ),
        isTrue,
      );
      expect(
        ReadOnlyGate.allowsLingboDataWrite(LingboProtocol.readRealtimeRequest),
        isTrue,
      );
      // Parameter/control-looking frame must not pass the data-channel gate.
      expect(
        ReadOnlyGate.allowsLingboDataWrite(<int>[0xAA, 0x55, 0x02, 0x10, 0x11]),
        isFalse,
      );
      expect(
        ReadOnlyGate.allowsLingboDataWrite(<int>[0x00, 0x01, 0x02, 0x22, 0x23]),
        isFalse,
      );
    });

    test('bond payload requires exactly six ASCII digits', () {
      expect(
        LingboProtocol.buildBondPayload('123456'),
        ascii.encode('AT+BOND=123456\r\n'),
      );
      expect(
        LingboProtocol.buildBondPayload(' 123456 '),
        ascii.encode('AT+BOND=123456\r\n'),
      );
      expect(LingboProtocol.buildBondPayload('12345'), isNull);
      expect(LingboProtocol.buildBondPayload('1234567'), isNull);
      expect(LingboProtocol.buildBondPayload('12345a'), isNull);
      expect(LingboProtocol.buildBondPayload('１２３４５６'), isNull);
    });

    test('only a valid six-digit bond payload passes the AT gate', () {
      expect(
        ReadOnlyGate.allowsLingboBondWrite(ascii.encode('AT+BOND=123456\r\n')),
        isTrue,
      );
      expect(
        ReadOnlyGate.allowsLingboBondWrite(ascii.encode('AT+BOND=12345\r\n')),
        isFalse,
      );
      expect(
        ReadOnlyGate.allowsLingboBondWrite(LingboProtocol.readRealtimeRequest),
        isFalse,
      );
    });
  });

  group('Lingbo AA55 realtime parser', () {
    test('parses a long 0x22 frame', () {
      final payload = List<int>.filled(36, 0);
      _setU16LE(payload, 0, 1500); // RPM
      _setU32LE(payload, 2, 152); // phase-current² raw
      _setU16LE(payload, 6, 7914); // 79.14 V
      _setI16LE(payload, 8, 625); // 12.50 A
      _setU16LE(payload, 10, 24);
      _setU16LE(payload, 12, 25);
      _setU32LE(payload, 14, 0x00010002);
      payload[22] = 0x07; // throttle/status tail byte: must NOT be read as gear
      payload[23] = 0xF2; // gear lives here, low nibble only
      final frame = LingboFrame(_replyFrame(0x22, payload));
      expect(frame.isReply, isTrue);
      expect(frame.isError, isFalse);
      expect(frame.command, 0x22);

      final reading = LingboProtocol.parseRealtimeResponse(
        frame,
        phaseCurrentBase: 1024,
      );
      expect(reading, isNotNull);
      expect(reading!.rpm, 1500);
      expect(reading.rawRpm, 1500);
      expect(reading.phaseCurrentAmps, closeTo(math.sqrt(152), 1e-9));
      expect(reading.busVoltageVolts, closeTo(79.14, 1e-9));
      expect(reading.busCurrentAmps, closeTo(12.5, 1e-9));
      expect(reading.controllerTemperatureC, 24);
      expect(reading.motorTemperatureC, 25);
      expect(reading.faultBits, 0x00010002);
      expect(reading.gear, 2);
      expect(reading.payloadLength, 36);
    });

    test(
      'phase current is 32-bit squared raw times the motor calibration base',
      () {
        final payload = List<int>.filled(36, 0);
        _setU16LE(payload, 6, 7914);
        _setU32LE(payload, 2, 70000); // needs the full 32-bit field

        final defaultReading = LingboProtocol.parseRealtimeResponse(
          LingboFrame(_replyFrame(0x22, payload)),
        );
        expect(
          defaultReading!.phaseCurrentAmps,
          closeTo(math.sqrt(70000) * 512 / 1024, 1e-9),
        );

        final calibrated = LingboProtocol.parseRealtimeResponse(
          LingboFrame(_replyFrame(0x22, payload)),
          phaseCurrentBase: 640,
        );
        expect(
          calibrated!.phaseCurrentAmps,
          closeTo(math.sqrt(70000) * 640 / 1024, 1e-9),
        );
      },
    );

    test('parses the 0x20 motor calibration frame for the current base', () {
      final payload = List<int>.filled(11, 0);
      _setU16LE(payload, 0, 640);
      _setU16LE(payload, 2, 7200);
      final calibration = LingboProtocol.parseCalibrationResponse(
        LingboFrame(_replyFrame(0x20, payload)),
      );
      expect(calibration, isNotNull);
      expect(calibration!.phaseCurrentBase, 640);
      expect(calibration.phaseVoltageBase, 7200);

      // Big-endian fallback when the little-endian base is implausible.
      final bePayload = List<int>.filled(11, 0);
      bePayload[0] = 0x02;
      bePayload[1] = 0x80; // BE 0x0280 = 640; LE would be 32770
      bePayload[2] = 0x1C;
      bePayload[3] = 0x20; // BE 0x1C20 = 7200
      final be = LingboProtocol.parseCalibrationResponse(
        LingboFrame(_replyFrame(0x20, bePayload)),
      );
      expect(be?.phaseCurrentBase, 640);
      expect(be?.phaseVoltageBase, 7200);

      expect(
        LingboProtocol.parseCalibrationResponse(
          LingboFrame(_replyFrame(0x20, List<int>.filled(5, 0))),
        ),
        isNull,
      );
    });

    test(
      'reads gear only from payload byte 23 when the frame has the tail',
      () {
        final short = List<int>.filled(24, 0);
        short[22] = 0x0A;
        short[23] = 0x02;
        _setU16LE(short, 6, 7900);
        expect(
          LingboProtocol.parseRealtimeResponse(
            LingboFrame(_replyFrame(0x22, short)),
          )!.gear,
          isNull,
        );

        final standard = List<int>.filled(25, 0);
        standard[22] = 0x0F;
        standard[23] = 0x05;
        _setU16LE(standard, 6, 7900);
        expect(
          LingboProtocol.parseRealtimeResponse(
            LingboFrame(_replyFrame(0x22, standard)),
          )!.gear,
          5,
        );
      },
    );

    test('keeps negative temperature readings in long frames', () {
      final payload = List<int>.filled(36, 0);
      _setU16LE(payload, 6, 7900);
      _setI16LE(payload, 10, -5);
      _setI16LE(payload, 12, -10);
      final reading = LingboProtocol.parseRealtimeResponse(
        LingboFrame(_replyFrame(0x22, payload)),
      );
      expect(reading, isNotNull);
      expect(reading!.controllerTemperatureC, -5);
      expect(reading.motorTemperatureC, -10);
    });

    test('parses a short frame, keeps reverse RPM in rawRpm, and displays magnitude', () {
      final payload = List<int>.filled(18, 0);
      _setI16LE(payload, 0, -500);
      _setU16LE(payload, 6, 7914);
      _setI16LE(payload, 8, -250);
      _setI16LE(payload, 10, 25);
      _setI16LE(payload, 12, 30);
      final reading = LingboProtocol.parseRealtimeResponse(
        LingboFrame(_replyFrame(0x22, payload)),
      );
      expect(reading, isNotNull);
      expect(reading!.rpm, 500);
      expect(reading.rawRpm, -500);
      expect(reading.busCurrentAmps, closeTo(-5.0, 1e-9));
      expect(reading.phaseCurrentAmps, 0);
      expect(reading.gear, isNull);
    });

    test('rejects error replies, other commands, short payloads and unsupported status', () {
      final payload = List<int>.filled(18, 0);
      final error = _replyFrame(0x22, payload, error: true);
      expect(LingboProtocol.parseRealtimeResponse(LingboFrame(error)), isNull);

      final other = _replyFrame(0x20, payload);
      expect(LingboProtocol.parseRealtimeResponse(LingboFrame(other)), isNull);

      final tooShort = _replyFrame(0x22, <int>[0, 0, 0]);
      expect(
        LingboProtocol.parseRealtimeResponse(LingboFrame(tooShort)),
        isNull,
      );

      final noReply = _replyFrame(0x22, payload, reply: false);
      expect(
        LingboProtocol.parseRealtimeResponse(LingboFrame(noReply)),
        isNull,
      );
    });
  });

  group('Lingbo frame assembler', () {
    test(
      'reassembles fragmented frame with noise and ignores a bad checksum',
      () {
        final payload = List<int>.filled(36, 0);
        _setU16LE(payload, 0, 1500);
        _setU16LE(payload, 6, 7914);
        _setU16LE(payload, 10, 24);
        _setU16LE(payload, 12, 25);
        final good = _replyFrame(0x22, payload);
        final bad = List<int>.from(good)..[good.length - 1] ^= 0xFF;

        final assembler = LingboFrameAssembler();
        expect(
          assembler.addChunk(<int>[0x00, 0x13, ...good.sublist(0, 9)]),
          isEmpty,
        );
        final frames = assembler.addChunk(<int>[
          ...good.sublist(9),
          ...bad,
          ...good,
        ]);
        expect(frames, hasLength(2));
        expect(frames.every((f) => f.command == 0x22), isTrue);
        expect(frames.first.bytes, good);
        expect(frames.last.bytes, good);
      },
    );

    test('checksum is sum of all previous bytes low 8 bits', () {
      final frame = _replyFrame(0x22, <int>[1, 2, 3]);
      expect(frame.last, LingboProtocol.sum8(frame, frame.length - 1));
    });
  });
}

List<int> _replyFrame(
  int command,
  List<int> payload, {
  bool reply = true,
  bool error = false,
}) {
  final status = (error ? 0x80 : 0) | (reply ? 0x40 : 0) | (command & 0x3F);
  final frame = <int>[
    0xAA,
    0x55,
    (payload.length + 2) & 0xFF,
    status,
    ...payload,
  ];
  frame.add(LingboProtocol.sum8(frame));
  return frame;
}

void _setU16LE(List<int> target, int offset, int value) {
  target[offset] = value & 0xFF;
  target[offset + 1] = (value >> 8) & 0xFF;
}

void _setI16LE(List<int> target, int offset, int value) {
  final unsigned = value < 0 ? value + 0x10000 : value;
  _setU16LE(target, offset, unsigned);
}

void _setU32LE(List<int> target, int offset, int value) {
  target[offset] = value & 0xFF;
  target[offset + 1] = (value >> 8) & 0xFF;
  target[offset + 2] = (value >> 16) & 0xFF;
  target[offset + 3] = (value >> 24) & 0xFF;
}
