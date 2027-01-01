import 'dart:convert';

import 'package:flutter/services.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';

/// QA-only, throwaway (0.9.1): native iOS background capture probe.
///
/// Once both links are live in the foreground, this hands the two known
/// devices to the native spike engine (AppDelegate.swift) and releases the
/// FlutterBluePlus links. The native engine then either polls with timers
/// ("timer") or chains each request off the previous CoreBluetooth callback
/// ("chain"), writing raw frames to `Documents/ride-spike-<mode>.jsonl`.
/// The spike never feeds the UI or the ride records; it is removed or
/// replaced when the real background engine is implemented.
class RideCaptureSpike {
  RideCaptureSpike({required this.ble, required this.mode});

  final EvBleController ble;
  final String mode;

  static const MethodChannel _channel = MethodChannel(
    'evreadonly/ride_capture',
  );

  bool _started = false;

  void start() {
    ble.addListener(_onBle);
    _onBle();
  }

  Future<void> _onBle() async {
    if (_started) return;
    if (ble.bmsPhase != LinkPhase.active ||
        ble.controllerPhase != LinkPhase.active) {
      return;
    }
    final bmsId = ble.bmsId;
    final controllerId = ble.controllerId;
    final bond = ble.controllerBondPayload;
    if (bmsId == null || controllerId == null || bond == null) return;
    _started = true;
    ble.removeListener(_onBle);

    final arguments = <String, Object>{
      'mode': mode,
      'bmsId': bmsId,
      'controllerId': controllerId,
      'bondB64': base64Encode(bond),
      'bmsFrames': <String, String>{
        'basic': base64Encode(
          YanyangProtocol.buildReadRequest(
            YanyangProtocol.basicRegister,
            YanyangProtocol.basicCount,
          ),
        ),
        'status': base64Encode(
          YanyangProtocol.buildReadRequest(
            YanyangProtocol.statusRegister,
            YanyangProtocol.statusCount,
          ),
        ),
      },
      'controllerFrames': <String, String>{
        'realtime': base64Encode(LingboProtocol.readRealtimeRequest),
      },
    };

    try {
      // Free the two peripherals before the native central manager connects.
      await ble.disconnect();
      await _channel.invokeMethod<void>('spikeStart', arguments);
      TestLog.instance.add('ride-spike', '原生后台采集探针已启动（$mode）');
    } catch (e) {
      TestLog.instance.add('ride-spike', '探针启动失败：$e');
    }
  }
}
