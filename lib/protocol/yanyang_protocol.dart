// Read-only Yanyang (YYBMS) B-generation protocol helpers.
//
// Protocol facts were derived from public reverse engineering:
// - NiuHelper (Kotlin, no license; protocol documentation only)
// - maibms (MIT) / CarWithin (AGPL-3.0, protocol facts only)
// All code below is an independent implementation for this MIT project.

import 'dart:convert';

class YanyangProtocol {
  YanyangProtocol._();

  static const int defaultAddress = 0x01;
  static const int functionReadHoldingRegisters = 0x03;
  static const int functionException = 0x83;
  static const int magicB =
      0x4D444253; // "SBMD" little-endian = "MBDS"? stored as ASCII "SBMD"

  static const int generationRegister = 0x003F; // 63
  static const int generationCount = 4;
  static const int basicRegister = 0x0001; // 1
  static const int basicCount = 79;
  static const int statusRegister = 0x0050; // 80
  static const int statusCount = 80;

  static const List<int> _invalidCellValues = <int>[0, 20, 35, 36];

  /// CRC-16/MODBUS: polynomial 0xA001, init 0xFFFF, no final XOR.
  static int crc16Modbus(List<int> bytes) {
    var crc = 0xFFFF;
    for (final byte in bytes) {
      crc ^= byte & 0xFF;
      for (var bit = 0; bit < 8; bit++) {
        if ((crc & 1) != 0) {
          crc = (crc >> 1) ^ 0xA001;
        } else {
          crc >>= 1;
        }
      }
    }
    return crc & 0xFFFF;
  }

  /// Builds an FC03 read-holding-registers request with CRC-16/MODBUS (low byte first).
  static List<int> buildReadRequest(
    int startRegister,
    int count, {
    int address = defaultAddress,
  }) {
    if (address < 1 || address > 247) {
      throw ArgumentError.value(address, 'address');
    }
    if (startRegister < 0 || startRegister > 0xFFFF) {
      throw ArgumentError.value(startRegister, 'startRegister');
    }
    if (count < 1 || count > 125) {
      throw ArgumentError.value(count, 'count');
    }
    final body = <int>[
      address,
      functionReadHoldingRegisters,
      (startRegister >> 8) & 0xFF,
      startRegister & 0xFF,
      (count >> 8) & 0xFF,
      count & 0xFF,
    ];
    final crc = crc16Modbus(body);
    return <int>[...body, crc & 0xFF, (crc >> 8) & 0xFF];
  }

  /// The only outbound Yanyang frames allowed by this app (B generation only).
  static List<List<int>> get allowedReadRequests => <List<int>>[
    buildReadRequest(generationRegister, generationCount),
    buildReadRequest(basicRegister, basicCount),
    buildReadRequest(statusRegister, statusCount),
  ];

  static bool isAllowedReadRequest(List<int> frame) {
    for (final allowed in allowedReadRequests) {
      if (_bytesEqual(frame, allowed)) return true;
    }
    return false;
  }

  /// True if [frame] is a valid FC03 read request for exactly one of our three blocks.
  static bool isAllowedReadRequestForB(List<int> frame) =>
      isAllowedReadRequest(frame);

  static List<int> buildResponse({
    required List<int> payload,
    int address = defaultAddress,
    int function = functionReadHoldingRegisters,
  }) {
    final body = <int>[address, function, payload.length & 0xFF, ...payload];
    final crc = crc16Modbus(body);
    return <int>[...body, crc & 0xFF, (crc >> 8) & 0xFF];
  }

  /// Decodes a combined B-generation basic (1/79) + status (80/80) snapshot.
  ///
  /// Returns null when the payload is too short, the B magic does not match, or
  /// the cell count is outside a sane range. Fields that are not present or not
  /// plausible are returned as null; they are never replaced with zero.
  static YanyangBReading? decodeB({
    required List<int> basic,
    required List<int> status,
    DateTime? updatedAt,
  }) {
    if (basic.length < 158 || status.length < 160) return null;
    if (_u32LE(basic, 124) != magicB) return null;

    final cellCount = basic[148];
    // Cell i lives at status[2 + 2i]; the MOS temperature byte is at status[64],
    // so a 32nd cell would read the temperature as a voltage. The B layout
    // therefore supports at most 31 cells (the target pack is 24S).
    if (cellCount < 1 || cellCount > 31) return null;

    final voltage = _i32LE(basic, 150) / 1000.0;
    if (!voltage.isFinite || voltage <= 0 || voltage > 200) return null;
    final rawCurrent = _i32LE(basic, 154) / 100.0;
    if (!rawCurrent.isFinite) return null;

    final designCapacity = _u16LE(status, 76) / 10.0;
    final remainingCapacity = _u16LE(status, 78) / 10.0;
    final soc = status[80] <= 100 ? status[80] : null;
    final soh = status[81] <= 100 ? status[81] : null;
    final cycles = status[95];

    // State word lives at payload offset 144; bits 26..27 hold the run state.
    final stateWord = _u32LE(status, 144);
    final stateCode = (stateWord >> 26) & 0x03;
    final current = stateCode == 1
        ? -rawCurrent.abs()
        : stateCode == 2
        ? rawCurrent.abs()
        : rawCurrent;

    final cells = <double?>[];
    for (var i = 0; i < cellCount; i++) {
      final raw = _u16LE(status, 2 + i * 2);
      final valid =
          raw >= 500 && raw <= 5500 && !_invalidCellValues.contains(raw);
      cells.add(valid ? raw / 1000.0 : null);
    }

    final rawMosTemp = status[64];
    final mosTempC = _decodeTemperature(rawMosTemp);

    final hardwareModel = _ascii(basic.sublist(12, 38)).trim();
    final productModel = _ascii(basic.sublist(38, 74)).trim();

    return YanyangBReading(
      model: productModel.isNotEmpty ? productModel : hardwareModel,
      cellCount: cellCount,
      packVoltageVolts: voltage,
      currentAmps: current,
      rawCurrentAmps: rawCurrent,
      socPercent: soc,
      sohPercent: soh,
      designCapacityAh: designCapacity > 0 ? designCapacity : null,
      remainingCapacityAh: remainingCapacity > 0 ? remainingCapacity : null,
      cycles: cycles,
      cellVoltages: List<double?>.unmodifiable(cells),
      mosTemperatureC: mosTempC,
      stateCode: stateCode,
      alarmBits: _u32LE(status, 152),
      stateWord: stateWord,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  static double? _decodeTemperature(int raw) {
    if (raw == 0 || raw == 166 || raw == 0xFF) return null;
    final c = raw - 40.0;
    if (c < -40 || c > 130) return null;
    return c;
  }

  static String _ascii(List<int> bytes) {
    final end = bytes.indexOf(0);
    final slice = end >= 0 ? bytes.sublist(0, end) : bytes;
    return ascii.decode(slice, allowInvalid: true);
  }

  static int _u16LE(List<int> b, int offset) =>
      b[offset] | (b[offset + 1] << 8);

  static int _u32LE(List<int> b, int offset) =>
      b[offset] |
      (b[offset + 1] << 8) |
      (b[offset + 2] << 16) |
      (b[offset + 3] << 24);

  static int _i32LE(List<int> b, int offset) {
    final value = _u32LE(b, offset);
    return (value & 0x80000000) != 0 ? value - 0x100000000 : value;
  }
}

class YanyangResponseFrame {
  const YanyangResponseFrame({
    required this.address,
    required this.function,
    required this.payload,
    this.exceptionCode,
  });

  final int address;
  final int function;
  final List<int> payload;
  final int? exceptionCode;

  bool get isException => function == YanyangProtocol.functionException;
}

/// Reassembles FC03/0x83 responses from arbitrary BLE notification chunks.
class YanyangFrameAssembler {
  final List<int> _buffer = <int>[];
  static const int maxBufferBytes = 1024;

  List<YanyangResponseFrame> addChunk(List<int> chunk) {
    if (chunk.isEmpty) return const <YanyangResponseFrame>[];
    _buffer.addAll(chunk);
    if (_buffer.length > maxBufferBytes) {
      _buffer.removeRange(0, _buffer.length - maxBufferBytes);
    }

    final frames = <YanyangResponseFrame>[];
    while (true) {
      // Find a plausible header: valid slave address and response function code.
      var header = -1;
      for (var i = 0; i < _buffer.length - 1; i++) {
        final addr = _buffer[i];
        final fn = _buffer[i + 1];
        if (addr >= 1 && addr <= 247 && (fn == 0x03 || fn == 0x83)) {
          header = i;
          break;
        }
      }
      if (header < 0) {
        // Keep at most the last byte, which might be the start of an address.
        if (_buffer.length > 1) {
          _buffer.removeRange(0, _buffer.length - 1);
        }
        break;
      }
      if (header > 0) {
        _buffer.removeRange(0, header);
      }
      if (_buffer.length < 3) break;

      final function = _buffer[1];
      final int totalLength;
      if (function == 0x83) {
        totalLength = 5;
      } else {
        final byteCount = _buffer[2];
        if (byteCount < 2 || byteCount > 250 || byteCount.isOdd) {
          _buffer.removeAt(0);
          continue;
        }
        totalLength = byteCount + 5;
      }
      if (_buffer.length < totalLength) break;

      final frame = _buffer.sublist(0, totalLength);
      final expected = YanyangProtocol.crc16Modbus(
        frame.sublist(0, totalLength - 2),
      );
      final actual = frame[totalLength - 2] | (frame[totalLength - 1] << 8);
      if (expected != actual) {
        _buffer.removeAt(0);
        continue;
      }

      final payload = function == 0x03
          ? List<int>.unmodifiable(frame.sublist(3, totalLength - 2))
          : const <int>[];
      frames.add(
        YanyangResponseFrame(
          address: frame[0],
          function: function,
          payload: payload,
          exceptionCode: function == 0x83 ? frame[2] : null,
        ),
      );
      _buffer.removeRange(0, totalLength);
    }
    return frames;
  }

  void reset() => _buffer.clear();
}

class YanyangBReading {
  const YanyangBReading({
    required this.model,
    required this.cellCount,
    required this.packVoltageVolts,
    required this.currentAmps,
    required this.rawCurrentAmps,
    required this.socPercent,
    required this.sohPercent,
    required this.designCapacityAh,
    required this.remainingCapacityAh,
    required this.cycles,
    required this.cellVoltages,
    required this.mosTemperatureC,
    required this.stateCode,
    required this.alarmBits,
    required this.stateWord,
    required this.updatedAt,
  });

  final String model;
  final int cellCount;
  final double packVoltageVolts;

  /// Direction-normalized using the B state word; show as a candidate until
  /// verified against the official app on the target 24S150A pack.
  final double currentAmps;
  final double rawCurrentAmps;
  final int? socPercent;
  final int? sohPercent;
  final double? designCapacityAh;
  final double? remainingCapacityAh;
  final int? cycles;
  final List<double?> cellVoltages;
  final double? mosTemperatureC;
  final int stateCode;
  final int alarmBits;
  final int stateWord;
  final DateTime updatedAt;

  String get operatingStateLabel {
    switch (stateCode) {
      case 1:
        return '充电';
      case 2:
        return '放电';
      default:
        // The run-state bits are not updated reliably on every firmware
        // (observed: state=unknown while 12-33 A were flowing). Fall back to
        // the direction of the measured current instead of showing a
        // misleading "静置".
        if (currentAmps > 0.5) return '放电';
        if (currentAmps < -0.5) return '充电';
        return '静置';
    }
  }
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
