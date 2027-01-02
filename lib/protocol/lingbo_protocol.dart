// Read-only Lingbo (LBMC) AA55 protocol helpers.
//
// Protocol facts were derived from public reverse engineering:
// - Cockpit / DataVision (MIT; AA55 framing and realtime fields)
// - NinebotDash LingBoControllerDriver (GPL-3.0; protocol facts only, including
//   the optional FFC0 AT+BOND password flow). No code is copied from it.

import 'dart:convert';
import 'dart:math' as math;

class LingboProtocol {
  LingboProtocol._();

  /// Motor current calibration used before a 0x20 frame is received.
  /// NinebotDash uses 512 as the safe default (`phase = sqrt(phaseSq) * base /
  /// 1024`).
  static const int defaultPhaseCurrentBase = 512;

  static const List<int> readMotorCoefficientsRequest = <int>[
    0xAA,
    0x55,
    0x02,
    0x20,
    0x21,
  ];
  static const List<int> readRealtimeRequest = <int>[
    0xAA,
    0x55,
    0x02,
    0x22,
    0x23,
  ];

  /// The only normal data writes allowed to FFF2.
  static List<List<int>> get allowedReadRequests => const <List<int>>[
    readMotorCoefficientsRequest,
    readRealtimeRequest,
  ];

  static bool isAllowedReadRequest(List<int> frame) {
    for (final allowed in allowedReadRequests) {
      if (_bytesEqual(frame, allowed)) return true;
    }
    return false;
  }

  /// Builds the optional encrypted-connection authentication payload.
  ///
  /// Only an exact six-digit ASCII password is accepted. The returned bytes are
  /// for FFC1 (ATCMD In Out), not for the normal FFF2 data characteristic.
  static List<int>? buildBondPayload(String password) {
    final trimmed = password.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(trimmed)) return null;
    return ascii.encode('AT+BOND=$trimmed\r\n');
  }

  static bool isValidBondPayload(List<int> payload) {
    final text = ascii.decode(payload, allowInvalid: true);
    return RegExp(r'^AT\+BOND=[0-9]{6}\r\n$').hasMatch(text);
  }

  static int sum8(List<int> bytes, [int? length]) {
    final n = length ?? bytes.length;
    var sum = 0;
    for (var i = 0; i < n && i < bytes.length; i++) {
      sum = (sum + bytes[i]) & 0xFF;
    }
    return sum;
  }

  /// Parses a 0x20 motor-coefficients reply.
  ///
  /// Payload bytes 0..1 are the phase-current base (u16, LE on the controllers
  /// seen so far). NinebotDash also accepts a big-endian value when the
  /// little-endian value is implausible. Zero/out-of-range values are ignored
  /// so the caller keeps the previous/default base.
  static LingboCalibration? parseCalibrationResponse(LingboFrame frame) {
    if (frame.isError || !frame.isReply || frame.command != 0x20) return null;
    final payload = frame.payload;
    if (payload.length < 11) return null;

    final leIBase = _i16LE(payload, 0).abs();
    final leVBase = _i16LE(payload, 2).abs();
    final beIBase = _i16BE(payload, 0).abs();
    final beVBase = _i16BE(payload, 2).abs();
    final lePlausible =
        leIBase >= 1 && leIBase <= 8192 && leVBase >= 0 && leVBase <= 19999;
    final bePlausible =
        beIBase >= 1 && beIBase <= 8192 && beVBase >= 1 && beVBase <= 19999;
    final chosenI = !lePlausible && bePlausible ? beIBase : leIBase;
    final chosenV = !lePlausible && bePlausible ? beVBase : leVBase;
    if (chosenI < 1 || chosenI > 8192) return null;
    return LingboCalibration(
      phaseCurrentBase: chosenI,
      phaseVoltageBase: chosenV,
    );
  }

  /// Parses a 0x22 realtime reply. Returns null for any frame that is not a
  /// well-formed successful 0x22 response.
  ///
  /// The phase-current field is a **32-bit** squared raw value at payload 2.
  /// The controller reports phase current as `sqrt(raw) * iBase / 1024`, where
  /// `iBase` comes from the 0x20 calibration frame (default 512). See
  /// NinebotDash's LingBoControllerDriver; this is controller data, not an
  /// estimate derived from bus current.
  static LingboRealtimeReading? parseRealtimeResponse(
    LingboFrame frame, {
    int phaseCurrentBase = defaultPhaseCurrentBase,
  }) {
    if (frame.isError || !frame.isReply || frame.command != 0x22) return null;
    final payload = frame.payload;
    if (payload.length < 18) return null;

    final rawRpm = _i16LE(payload, 0);
    final rpm = rawRpm.abs();

    final phaseSquared = _u32LE(payload, 2);
    final base = phaseCurrentBase >= 1 && phaseCurrentBase <= 8192
        ? phaseCurrentBase
        : defaultPhaseCurrentBase;
    final phaseCurrent = math.sqrt(phaseSquared.toDouble()) * base / 1024.0;
    final validPhase =
        phaseCurrent.isFinite && phaseCurrent >= 0 && phaseCurrent <= 3200
        ? phaseCurrent
        : null;

    final voltageRaw = _u16LE(payload, 6);
    final voltage = voltageRaw / 100.0;
    final currentRaw = _i16LE(payload, 8);
    final current = currentRaw / 50.0;

    // Temperatures are signed 16-bit values in both short and long frames.
    final controllerTempRaw = _i16LE(payload, 10);
    final motorTempRaw = _i16LE(payload, 12);

    final faultBits = _u32LE(payload, 14);
    // Standard 29-byte realtime frame (payload 25 bytes): throttle voltage at
    // payload 18 (u16), status byte at 20, gear low nibble at payload 23.
    // Shorter firmware variants may omit the tail; do not guess a gear there.
    // Reference: Cockpit LingboParser (MIT) field offsets for AA55 0x22.
    final gear = payload.length >= 25 ? (payload[23] & 0x0F) : null;

    double? validTemp(int raw) {
      return raw >= -60 && raw <= 200 ? raw.toDouble() : null;
    }

    return LingboRealtimeReading(
      rawRpm: rawRpm,
      rpm: rpm,
      phaseCurrentAmps: validPhase,
      busVoltageVolts: voltage.isFinite && voltage >= 0 && voltage <= 200
          ? voltage
          : null,
      busCurrentAmps: current.isFinite && current >= -600 && current <= 1000
          ? current
          : null,
      controllerTemperatureC: validTemp(controllerTempRaw),
      motorTemperatureC: validTemp(motorTempRaw),
      faultBits: faultBits,
      gear: gear,
      payloadLength: payload.length,
      updatedAt: DateTime.now(),
    );
  }
}

/// The current/voltage bases reported by a 0x20 motor-coefficient reply.
class LingboCalibration {
  const LingboCalibration({
    required this.phaseCurrentBase,
    required this.phaseVoltageBase,
  });

  final int phaseCurrentBase;
  final int phaseVoltageBase;
}

class LingboFrame {
  const LingboFrame(this.bytes);

  final List<int> bytes;

  int get declaredLength => bytes[2];
  int get status => bytes[3];
  bool get isError => (status & 0x80) != 0;
  bool get isReply => (status & 0x40) != 0;
  int get command => status & 0x3F;
  List<int> get payload =>
      List<int>.unmodifiable(bytes.sublist(4, bytes.length - 1));
}

/// Extracts AA55 frames from arbitrary BLE notification chunks.
class LingboFrameAssembler {
  final List<int> _buffer = <int>[];
  static const int maxBufferBytes = 1024;

  List<LingboFrame> addChunk(List<int> chunk) {
    if (chunk.isEmpty) return const <LingboFrame>[];
    _buffer.addAll(chunk);
    if (_buffer.length > maxBufferBytes) {
      _buffer.removeRange(0, _buffer.length - maxBufferBytes);
    }

    final frames = <LingboFrame>[];
    var i = 0;
    while (i + 2 < _buffer.length) {
      if (_buffer[i] != 0xAA || _buffer[i + 1] != 0x55) {
        i++;
        continue;
      }
      final len = _buffer[i + 2];
      if (len < 2 || len > 128) {
        i++;
        continue;
      }
      final total = len + 3;
      if (_buffer.length - i < total) break;
      final candidate = _buffer.sublist(i, i + total);
      final sum = LingboProtocol.sum8(candidate, total - 1);
      if (sum != candidate[total - 1]) {
        i++;
        continue;
      }
      frames.add(LingboFrame(List<int>.unmodifiable(candidate)));
      i += total;
    }
    if (i > 0) {
      _buffer.removeRange(0, i);
    }
    return frames;
  }

  void reset() => _buffer.clear();
}

class LingboRealtimeReading {
  const LingboRealtimeReading({
    required this.rawRpm,
    required this.rpm,
    required this.phaseCurrentAmps,
    required this.busVoltageVolts,
    required this.busCurrentAmps,
    required this.controllerTemperatureC,
    required this.motorTemperatureC,
    required this.faultBits,
    required this.gear,
    required this.payloadLength,
    required this.updatedAt,
  });

  final int rawRpm;

  /// Absolute mechanical RPM. Reverse direction is kept in [rawRpm].
  final int rpm;

  /// Controller-reported phase current: `sqrt(payload u32 at 2) * iBase /
  /// 1024`, using the 0x20 calibration base (default 512). Null only when the
  /// decoded value is non-finite or outside 0…3200 A.
  final double? phaseCurrentAmps;
  final double? busVoltageVolts;
  final double? busCurrentAmps;
  final double? controllerTemperatureC;
  final double? motorTemperatureC;
  final int faultBits;
  final int? gear;
  final int payloadLength;
  final DateTime updatedAt;
}

int _u16LE(List<int> b, int offset) => b[offset] | (b[offset + 1] << 8);

int _i16LE(List<int> b, int offset) {
  final value = _u16LE(b, offset);
  return (value & 0x8000) != 0 ? value - 0x10000 : value;
}

int _u16BE(List<int> b, int offset) => (b[offset] << 8) | b[offset + 1];

int _i16BE(List<int> b, int offset) {
  final value = _u16BE(b, offset);
  return (value & 0x8000) != 0 ? value - 0x10000 : value;
}

int _u32LE(List<int> b, int offset) =>
    b[offset] |
    (b[offset + 1] << 8) |
    (b[offset + 2] << 16) |
    (b[offset + 3] << 24);

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
