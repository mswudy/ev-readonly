import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/read_only_gate.dart';
import '../protocol/yanyang_protocol.dart';

enum LinkPhase { idle, connecting, connected, active, error }

class ScannedDevice {
  const ScannedDevice({
    required this.id,
    required this.name,
    required this.rssi,
    this.services = const <String>[],
  });

  final String id;
  final String name;
  final int rssi;

  /// Short advertised service UUIDs (e.g. `FFF0`), sorted and de-duplicated.
  final List<String> services;
}

/// Placeholder name used until a scan result carries a real name.
const String unnamedDeviceName = '未命名设备';

/// Maps one platform scan result to a list entry.
///
/// Advertisements may alternate between packets with and without a local
/// name; once a name has been seen it is kept for this scan instead of being
/// overwritten by a later nameless packet (which used to turn the controller
/// into "未命名设备" intermittently).
ScannedDevice scannedDeviceFromResult(
  ScanResult result, {
  ScannedDevice? previous,
}) {
  final advName = result.advertisementData.advName.trim();
  final platformName = result.device.platformName.trim();
  final previousName = previous?.name;
  final name = advName.isNotEmpty
      ? advName
      : platformName.isNotEmpty
      ? platformName
      : (previousName != null &&
            previousName.isNotEmpty &&
            previousName != unnamedDeviceName)
      ? previousName
      : unnamedDeviceName;
  final services =
      result.advertisementData.serviceUuids
          .map((guid) => guid.str.toUpperCase())
          .toSet()
          .toList()
        ..sort();
  return ScannedDevice(
    id: result.device.remoteId.str,
    name: name,
    rssi: result.rssi,
    services: List<String>.unmodifiable(services),
  );
}

class _PendingBms {
  _PendingBms(this.expectedLength, this.completer);

  final int expectedLength;
  final Completer<YanyangResponseFrame> completer;
}

/// Foreground-only, read-only BLE controller for the Yanyang BMS and Lingbo
/// LB260-SE(U). It owns the scan bus, the two independent links and the small
/// amount of persisted device/auth state.
class EvBleController extends ChangeNotifier with WidgetsBindingObserver {
  static const String _prefsBmsId = 'bms_remote_id';
  static const String _prefsBmsName = 'bms_remote_name';
  static const String _prefsCtrlId = 'controller_remote_id';
  static const String _prefsCtrlName = 'controller_remote_name';
  static const String _prefsAutoConnect = 'ble_auto_connect';
  static const String _prefsBackgroundRecording = 'ev_background_recording';
  static const String _prefsBmsCapacityAh = 'bms_design_capacity_ah';
  static const String _prefsEnergyDay = 'range_energy_day';
  static const String _prefsEnergyWh = 'range_energy_wh';
  static const String _secureCtrlPassword = 'lingbo_bond_password';

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  bool _started = false;
  bool _disposed = false;
  bool _foreground = true;
  bool _autoConnect = true;
  bool _backgroundRecording = true;
  bool _appInBackground = false;
  double? _lastDesignCapacityAh;
  String? _energyDayKey;
  double _measuredEnergyWh = 0;
  DateTime? _energyLastAt;
  double? _energyLastVolts;
  double? _energyLastAmps;
  DateTime? _energyLastPersistAt;

  // Scan state.
  bool _isScanning = false;
  String? _scanError;
  final Map<String, ScannedDevice> _scanMap = <String, ScannedDevice>{};
  StreamSubscription<List<ScanResult>>? _scanSub;

  // Selected devices.
  String? _bmsId;
  String? _bmsName;
  String? _controllerId;
  String? _controllerName;
  String? _controllerPassword;
  String? _setupError;

  // BMS link state.
  LinkPhase _bmsPhase = LinkPhase.idle;
  String? _bmsError;
  YanyangBReading? _bmsReading;
  bool _bmsWanted = false;
  int _bmsSession = 0;
  BluetoothDevice? _bmsDevice;
  StreamSubscription<List<int>>? _bmsNotifySub;
  _PendingBms? _bmsPending;
  final YanyangFrameAssembler _bmsAssembler = YanyangFrameAssembler();

  // Controller link state.
  LinkPhase _controllerPhase = LinkPhase.idle;
  String? _controllerError;
  LingboRealtimeReading? _controllerReading;
  bool _controllerWanted = false;
  int _controllerSession = 0;
  BluetoothDevice? _controllerDevice;
  StreamSubscription<List<int>>? _controllerNotifySub;
  final LingboFrameAssembler _lingboAssembler = LingboFrameAssembler();
  int _lingboPhaseCurrentBase = LingboProtocol.defaultPhaseCurrentBase;
  DateTime? _controllerLastFrameAt;
  bool _rssiReadInFlight = false;
  bool _radioProbeInFlight = false;
  DateTime? _lastRadioProbeAt;

  // Test-diary throttling / de-duplication state.
  DateTime _bmsLastLogAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _bmsLastLogSignature = '';
  bool _bmsFirstReadingLogged = false;
  String? _bmsLastLoggedError;
  DateTime _controllerLastLogAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _controllerLastLogSignature = '';
  bool _controllerFirstFrameLogged = false;
  String? _controllerLastLoggedError;

  // ---------------------------------------------------------------- getters

  bool get isScanning => _isScanning;
  bool get autoConnect => _autoConnect;
  bool get backgroundRecording => _backgroundRecording;

  /// Design capacity of the Yanyang pack (Ah), remembered from the last live
  /// BMS reading so the estimated range can still be computed from cloud SOC
  /// when the phone is not connected to the bike.
  double? get lastKnownDesignCapacityAh => _lastDesignCapacityAh;

  /// Energy used today as measured by this app from live BMS readings
  /// (trapezoidal integration of pack voltage × current). Only accumulates
  /// while the BMS link is live in the foreground. Persisted per day.
  double get todayMeasuredEnergyWh {
    final key = _localDayKey(DateTime.now());
    return _energyDayKey == key ? _measuredEnergyWh : 0;
  }

  String? get scanError => _scanError;
  String? get setupError => _setupError;

  List<ScannedDevice> get scanResults {
    final list = _scanMap.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return List<ScannedDevice>.unmodifiable(list);
  }

  String? get bmsId => _bmsId;
  String? get bmsName => _bmsName;
  String? get controllerId => _controllerId;
  String? get controllerName => _controllerName;
  bool get hasControllerPassword => _controllerPassword != null;

  /// QA-only (0.9.1 background capture spike): the exact AT+BOND payload for
  /// the stored controller password, so the native probe can authenticate.
  /// Callers must never log or persist it. This getter is replaced when the
  /// final background capture bridge lands.
  List<int>? get controllerBondPayload {
    final password = _controllerPassword;
    return password == null ? null : LingboProtocol.buildBondPayload(password);
  }

  LinkPhase get bmsPhase => _bmsPhase;
  LinkPhase get controllerPhase => _controllerPhase;
  String? get bmsError => _bmsError;
  String? get controllerError => _controllerError;
  YanyangBReading? get bmsReading => _bmsReading;
  LingboRealtimeReading? get controllerReading => _controllerReading;
  bool get bmsWanted => _bmsWanted;
  bool get controllerWanted => _controllerWanted;

  // ------------------------------------------------------------- lifecycle

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _foreground = true;
    WidgetsBinding.instance.addObserver(this);
    await _loadBindings();
    _notify();
    if (_autoConnect && (_bmsId != null || _controllerId != null)) {
      unawaited(_autoConnectOnStart());
    }
  }

  /// Remembers whether the app should reconnect the previously selected BLE
  /// devices automatically when it is launched.
  Future<void> setAutoConnect(bool value) async {
    if (_autoConnect == value) return;
    _autoConnect = value;
    _log('ble', '自动连接开关：${value ? '开' : '关'}');
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsAutoConnect, value);
    } catch (_) {}
  }

  /// Whether BLE links and trip statistics should keep running while the app
  /// is in the background / screen is off. A foreground service started by
  /// the car shell keeps the process alive in that case.
  Future<void> setBackgroundRecording(bool value) async {
    if (_disposed || _backgroundRecording == value) return;
    _backgroundRecording = value;
    _log('ble', '后台记录：${value ? '开' : '关'}');
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsBackgroundRecording, value);
    } catch (_) {}
  }

  Future<void> _autoConnectOnStart() async {
    if (!_autoConnect || _disposed || !_foreground) return;
    if (_bmsId == null && _controllerId == null) return;
    _log(
      'ble',
      '自动连接已选设备（App 启动）：彦阳=${_bmsName ?? '未选'}；'
          '控制器=${_controllerName ?? '未选'}',
    );
    final ready = await _waitForBluetoothReady();
    if (!ready) {
      _log('ble', '自动连接等待蓝牙就绪超时，仍尝试连接');
    }
    if (!_autoConnect || _disposed || !_foreground) return;
    if (!(_bmsWanted || _controllerWanted)) {
      await connectSelected();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onForeground();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _onBackground();
    }
  }

  void _onBackground() {
    if (!_foreground || _appInBackground) return;
    _appInBackground = true;
    if (_backgroundRecording && (_bmsWanted || _controllerWanted)) {
      // The Android foreground service keeps this process alive; keep the
      // link loops, timers and energy integration running instead of tearing
      // the BLE links down.
      _log('lifecycle', 'App 进入后台，后台记录中（前台服务保活）');
      return;
    }
    _foreground = false;
    _log('lifecycle', 'App 进入后台/锁屏，停止前台采集');
    _stopForegroundCollection();
    _notify();
  }

  /// A background recording has been stationary for five minutes. Tear down
  /// the active links exactly like foreground-only recording; returning to the
  /// app will start them again through [_onForeground].
  void suspendBackgroundRecordingForIdle() {
    if (_disposed || !_appInBackground || !_foreground) return;
    _foreground = false;
    _stopForegroundCollection();
    _notify();
  }

  void _stopForegroundCollection() {
    _energyLastAt = null;
    _energyLastVolts = null;
    _energyLastAmps = null;
    _scanSub?.cancel();
    _scanSub = null;
    _isScanning = false;
    unawaited(FlutterBluePlus.stopScan().catchError((_) {}));

    _bmsSession++;
    _controllerSession++;
    _abortBmsPending(StateError('应用已进入后台'));
    unawaited(_bmsNotifySub?.cancel().catchError((_) {}));
    _bmsNotifySub = null;
    unawaited(_controllerNotifySub?.cancel().catchError((_) {}));
    _controllerNotifySub = null;

    final oldBms = _bmsDevice;
    final oldController = _controllerDevice;
    _bmsDevice = null;
    _controllerDevice = null;
    _safeDisconnect(oldBms);
    _safeDisconnect(oldController);

    _bmsPhase = LinkPhase.idle;
    _controllerPhase = LinkPhase.idle;
  }

  void _onForeground() {
    if (_foreground) {
      if (_appInBackground) {
        _appInBackground = false;
        _log('lifecycle', 'App 回到前台，后台记录保持连接');
      }
      return;
    }
    _appInBackground = false;
    _foreground = true;
    _log('lifecycle', 'App 回到前台，自动重连已选设备');
    if (_bmsWanted && _bmsId != null) {
      _restartBms();
    }
    if (_controllerWanted &&
        _controllerId != null &&
        LingboProtocol.buildBondPayload(_controllerPassword ?? '') != null) {
      _restartController();
    }
    _notify();
  }

  // ----------------------------------------------------------- persistence

  Future<void> _loadBindings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _bmsId = prefs.getString(_prefsBmsId);
      _bmsName = prefs.getString(_prefsBmsName);
      _controllerId = prefs.getString(_prefsCtrlId);
      _controllerName = prefs.getString(_prefsCtrlName);
      _autoConnect = prefs.getBool(_prefsAutoConnect) ?? true;
      _backgroundRecording = prefs.getBool(_prefsBackgroundRecording) ?? true;
      _lastDesignCapacityAh = prefs.getDouble(_prefsBmsCapacityAh);
      _energyDayKey = prefs.getString(_prefsEnergyDay);
      _measuredEnergyWh = prefs.getDouble(_prefsEnergyWh) ?? 0;
    } catch (_) {
      // Storage not available (e.g. a pure widget test); keep in-memory state.
    }
    try {
      final p = await _secureStorage.read(key: _secureCtrlPassword);
      _controllerPassword =
          (p != null && LingboProtocol.buildBondPayload(p) != null) ? p : null;
    } catch (_) {
      _controllerPassword = null;
    }
  }

  Future<void> _saveBindings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_bmsId == null) {
        await prefs.remove(_prefsBmsId);
        await prefs.remove(_prefsBmsName);
      } else {
        await prefs.setString(_prefsBmsId, _bmsId!);
        await prefs.setString(_prefsBmsName, _bmsName ?? '');
      }
      if (_controllerId == null) {
        await prefs.remove(_prefsCtrlId);
        await prefs.remove(_prefsCtrlName);
      } else {
        await prefs.setString(_prefsCtrlId, _controllerId!);
        await prefs.setString(_prefsCtrlName, _controllerName ?? '');
      }
    } catch (_) {
      // Non-fatal: the selection still works in memory.
    }
  }

  // --------------------------------------------------------------- scanning

  Future<void> startScan() async {
    if (_isScanning) return;
    if (_bmsWanted || _controllerWanted) {
      _scanError = '请先断开当前连接再扫描';
      _notify();
      return;
    }
    _scanError = null;
    _setupError = null;
    _scanMap.clear();
    _isScanning = true;
    _log('scan', '开始扫描附近蓝牙（15 秒，不按名称/服务过滤）');
    _notify();

    await _scanSub?.cancel();
    _scanSub = FlutterBluePlus.onScanResults.listen(
      _onScanResults,
      onError: (Object e) {
        _scanError = '扫描失败：${_friendlyError(e)}';
        _log('scan', _scanError!);
        _notify();
      },
    );

    try {
      // iOS returns CBManagerStateUnknown briefly after launch; tapping scan
      // in that window used to fail with "bluetooth must be turned on".
      final ready = await _waitForBluetoothReady();
      if (!ready) {
        _scanError = '蓝牙尚未就绪：请打开系统蓝牙并允许本 App 使用蓝牙后再扫描。';
        _log('scan', _scanError!);
      } else {
        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 15),
          continuousUpdates: true,
          androidUsesFineLocation: false,
        );
        await FlutterBluePlus.isScanning
            .where((value) => value == false)
            .first
            .timeout(const Duration(seconds: 19));
      }
    } catch (e) {
      _scanError = '扫描失败：${_friendlyError(e)}';
      _log('scan', _scanError!);
    } finally {
      _isScanning = false;
      await _scanSub?.cancel();
      _scanSub = null;
      final devices = scanResults;
      if (devices.isEmpty) {
        _log('scan', '扫描结束：未发现任何蓝牙设备');
      } else {
        _log('scan', '扫描结束：共发现 ${devices.length} 台设备（按信号强度排序）：');
        for (final d in devices) {
          _log(
            'scan',
            '· ${d.name} | RSSI ${d.rssi} dBm | '
                '服务 ${d.services.isEmpty ? '(未广播)' : d.services.join('/')} | '
                'ID尾 ${_deviceTail(d.id)}',
          );
        }
        final lbmc = devices
            .where((d) => d.name.toUpperCase().contains('LBMC'))
            .toList();
        _log(
          'scan',
          lbmc.isEmpty
              ? '扫描结论：未发现名称含 LBMC 的设备；请对照上面的未命名设备与广播服务判断控制器是否在场'
              : '扫描结论：发现名称含 LBMC 的设备 → '
                    '${lbmc.map((d) => d.name).join('、')}',
        );
      }
      _notify();
    }
  }

  /// Waits (bounded) until the system Bluetooth adapter reports powered-on.
  Future<bool> _waitForBluetoothReady({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    try {
      await FlutterBluePlus.adapterState
          .where((state) => state == BluetoothAdapterState.on)
          .first
          .timeout(timeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
    await _scanSub?.cancel();
    _scanSub = null;
    _isScanning = false;
    _notify();
  }

  void _onScanResults(List<ScanResult> results) {
    var changed = false;
    for (final r in results) {
      final id = r.device.remoteId.str;
      final previous = _scanMap[id];
      final next = scannedDeviceFromResult(r, previous: previous);
      if (previous == null ||
          previous.name != next.name ||
          previous.rssi != next.rssi ||
          !_sameStrings(previous.services, next.services)) {
        if (previous == null) {
          _log(
            'scan',
            '发现 ${next.name} | RSSI ${next.rssi} dBm | '
                '服务 ${next.services.isEmpty ? '(未广播)' : next.services.join('/')} | '
                'ID尾 ${_deviceTail(next.id)}',
          );
        } else {
          if (previous.name != next.name && next.name != unnamedDeviceName) {
            _log('scan', '设备名称识别：${next.name}（ID尾 ${_deviceTail(next.id)}）');
          }
          if (!_sameStrings(previous.services, next.services)) {
            _log(
              'scan',
              '设备广播服务变化：${next.name} → '
                  '${next.services.isEmpty ? '(未广播)' : next.services.join('/')}'
                  '（ID尾 ${_deviceTail(next.id)}）',
            );
          }
        }
        _scanMap[id] = next;
        changed = true;
      }
    }
    if (changed) _notify();
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // --------------------------------------------------------- device choice

  Future<void> selectBms(ScannedDevice device) async {
    if (device.id == _controllerId) {
      _setupError = '保护板与控制器不能选择同一台设备';
      _notify();
      return;
    }
    _log(
      'select',
      '选择为彦阳 BMS：${device.name}（RSSI ${device.rssi} dBm，'
          '服务 ${device.services.isEmpty ? '(未广播)' : device.services.join('/')}，'
          'ID尾 ${_deviceTail(device.id)}）',
    );
    await stopScan();
    _bmsWanted = false;
    _bmsSession++;
    _abortBmsPending(StateError('已切换保护板'));
    unawaited(_bmsNotifySub?.cancel().catchError((_) {}));
    _bmsNotifySub = null;
    final old = _bmsDevice;
    _bmsDevice = null;
    await _safeDisconnectAsync(old);
    _bmsId = device.id;
    _bmsName = device.name;
    _bmsReading = null;
    _bmsPhase = LinkPhase.idle;
    _bmsError = null;
    _setupError = null;
    await _saveBindings();
    _notify();
  }

  Future<void> selectController(ScannedDevice device) async {
    if (device.id == _bmsId) {
      _setupError = '保护板与控制器不能选择同一台设备';
      _notify();
      return;
    }
    _log(
      'select',
      '选择为凌博控制器：${device.name}（RSSI ${device.rssi} dBm，'
          '服务 ${device.services.isEmpty ? '(未广播)' : device.services.join('/')}，'
          'ID尾 ${_deviceTail(device.id)}）',
    );
    await stopScan();
    _controllerWanted = false;
    _controllerSession++;
    unawaited(_controllerNotifySub?.cancel().catchError((_) {}));
    _controllerNotifySub = null;
    final old = _controllerDevice;
    _controllerDevice = null;
    await _safeDisconnectAsync(old);
    _controllerId = device.id;
    _controllerName = device.name;
    _controllerReading = null;
    _controllerPhase = LinkPhase.idle;
    _controllerError = null;
    _setupError = null;
    await _saveBindings();
    _notify();
  }

  /// Returns true when the password is exactly six ASCII digits and was stored.
  Future<bool> setControllerPassword(String value) async {
    final trimmed = value.trim();
    if (LingboProtocol.buildBondPayload(trimmed) == null) {
      _controllerError = '凌博连接密码必须是恰好 6 位数字';
      _notify();
      return false;
    }
    try {
      await _secureStorage.write(key: _secureCtrlPassword, value: trimmed);
    } catch (_) {
      // Report failure rather than pretending it will survive a restart.
      _controllerError = '无法写入系统钥匙串，密码未保存';
      _notify();
      return false;
    }
    _controllerPassword = trimmed;
    _controllerError = null;
    _notify();
    return true;
  }

  // --------------------------------------------------------- user commands

  Future<void> connectSelected() async {
    await stopScan();
    _setupError = null;
    _log(
      'ble',
      '点击连接已选设备：彦阳=${_bmsName ?? '未选'}；'
          '控制器=${_controllerName ?? '未选'}；'
          '控制器密码已保存=${_controllerPassword != null ? '是' : '否'}',
    );
    if (_bmsId == null && _controllerId == null) {
      _setupError = '请先扫描并选择至少一个设备';
      _log('ble', '未选择任何设备，连接未开始');
      _notify();
      return;
    }

    _bmsWanted = _bmsId != null;
    if (_controllerId != null) {
      if (LingboProtocol.buildBondPayload(_controllerPassword ?? '') == null) {
        _controllerWanted = false;
        _controllerError = '请先输入凌博的 6 位数字连接密码';
        _log('controller', '缺少合法的 6 位数字密码，控制器连接未开始');
      } else {
        _controllerWanted = true;
        _controllerError = null;
      }
    } else {
      _controllerWanted = false;
    }

    if (_bmsWanted) _restartBms();
    if (_controllerWanted) _restartController();
    _log(
      'ble',
      '连接请求：彦阳=${_bmsWanted ? '启动' : '跳过'}；'
          '控制器=${_controllerWanted ? '启动' : '跳过'}',
    );
    _notify();
  }

  Future<void> disconnect() async {
    _log('ble', '手动断开并清空读数');
    _bmsWanted = false;
    _controllerWanted = false;
    _bmsSession++;
    _controllerSession++;
    _abortBmsPending(StateError('已断开'));
    await _bmsNotifySub?.cancel();
    _bmsNotifySub = null;
    await _controllerNotifySub?.cancel();
    _controllerNotifySub = null;
    final bd = _bmsDevice;
    final cd = _controllerDevice;
    _bmsDevice = null;
    _controllerDevice = null;
    await _safeDisconnectAsync(bd);
    await _safeDisconnectAsync(cd);
    _bmsPhase = LinkPhase.idle;
    _controllerPhase = LinkPhase.idle;
    _bmsReading = null;
    _controllerReading = null;
    _bmsError = null;
    _controllerError = null;
    _setupError = null;
    _notify();
  }

  // ----------------------------------------------------------- BMS link

  void _restartBms() {
    _bmsSession++;
    _bmsFirstReadingLogged = false;
    _bmsLastLoggedError = null;
    _bmsLastLogSignature = '';
    _log('bms', '启动连接流程（设备=${_bmsName ?? _bmsId}）');
    _abortBmsPending(StateError('重新连接保护板'));
    unawaited(_bmsNotifySub?.cancel().catchError((_) {}));
    _bmsNotifySub = null;
    final old = _bmsDevice;
    _bmsDevice = null;
    _bmsReading = null;
    _bmsAssembler.reset();
    final session = _bmsSession;
    _bmsPhase = LinkPhase.connecting;
    _bmsError = null;
    unawaited(_runBms(session, previousDevice: old));
  }

  Future<void> _runBms(int session, {BluetoothDevice? previousDevice}) async {
    // Serialize the old connection's teardown before the next connect: both
    // wrap the same remoteId, so an overlapping disconnect could kill the new
    // connection.
    await _safeDisconnectAsync(previousDevice);
    var attempt = 0;
    while (_canRunBms(session)) {
      try {
        _bmsPhase = LinkPhase.connecting;
        _bmsError = null;
        _notify();
        await _connectBmsOnce(session);
        attempt = 0;
      } catch (e) {
        if (!_isCurrentBms(session)) break;
        // A link that was actually up and delivering readings and later
        // dropped (e.g. GATT 133 on a weak BMS signal) is not a failed
        // connect attempt: restart the backoff so the next retry uses the
        // shortest delay instead of inheriting 15 s from earlier connect
        // failures. Observed 21:38 on 2027-01-02: after 26 earlier failures a
        // drop of a working link waited 15 s before even reconnecting.
        final wasActive = _bmsPhase == LinkPhase.active;
        if (wasActive) attempt = 0;
        _bmsReading = null;
        _bmsPhase = LinkPhase.error;
        _bmsError = _bmsFriendlyError(e);
        if (_bmsError != _bmsLastLoggedError) {
          _bmsLastLoggedError = _bmsError;
          _log('bms', '第 ${attempt + 1} 次连接/读取失败：$_bmsError');
        }
        _notify();
      }
      if (!_canRunBms(session)) break;
      attempt++;
      if (attempt >= 4 && attempt % 4 == 0 && _canRunBms(session)) {
        await _probeAdvertisementsIfDue();
      }
      // After a supervision-timeout drop the BMS/phone GATT stack usually
      // rejects immediate retries with 133. Give it a slightly longer cool-off
      // than the controller link (3/6/12/15 s instead of 1/2/4/8/15 s).
      final delaySeconds = reconnectDelaySeconds(
        attempt,
        baseSeconds: 3,
        maxShift: 3,
      );
      await Future<void>.delayed(Duration(seconds: delaySeconds));
    }
    if (_isCurrentBms(session) && _bmsPhase != LinkPhase.error) {
      _bmsPhase = LinkPhase.idle;
      _notify();
    }
  }

  bool _isCurrentBms(int session) => !_disposed && session == _bmsSession;

  /// A link attempt may only keep working while the app is in the foreground,
  /// the link is still wanted and its own session is current. BMS and
  /// controller own separate session counters: restarting one link must never
  /// cancel the other link's connection attempt. Using the BMS counter for the
  /// controller here made the controller silently skip every connection after
  /// the two counters diverged (for example after connecting only the BMS).
  @visibleForTesting
  static bool canRunLink({
    required bool disposed,
    required bool foreground,
    required bool wanted,
    required int session,
    required int currentSession,
  }) {
    if (disposed || !foreground || !wanted) return false;
    return session == currentSession;
  }

  /// Exponential reconnect backoff for consecutive *connect* failures.
  ///
  /// [attempt] is the 1-based consecutive-failure count. The delay is
  /// `baseSeconds << min(attempt - 1, maxShift)`, capped at 15 s. A link that
  /// was active and later dropped restarts at attempt 1, so it retries at the
  /// shortest delay; repeated connect failures still escalate.
  @visibleForTesting
  static int reconnectDelaySeconds(
    int attempt, {
    required int baseSeconds,
    required int maxShift,
    int maxSeconds = 15,
  }) {
    final shift = (attempt - 1).clamp(0, maxShift);
    final delay = baseSeconds << shift;
    return delay > maxSeconds ? maxSeconds : delay;
  }

  bool _canRunBms(int session) => canRunLink(
    disposed: _disposed,
    foreground: _foreground,
    wanted: _bmsWanted,
    session: session,
    currentSession: _bmsSession,
  );

  bool _canRunController(int session) => canRunLink(
    disposed: _disposed,
    foreground: _foreground,
    wanted: _controllerWanted,
    session: session,
    currentSession: _controllerSession,
  );

  Future<void> _connectBmsOnce(int session) async {
    final id = _bmsId;
    if (id == null) throw StateError('未选择保护板');
    final device = BluetoothDevice.fromId(id);
    _bmsDevice = device;
    StreamSubscription<List<int>>? notifySub;
    final android = Platform.isAndroid;
    try {
      _log(
        'bms',
        '开始连接（15 秒超时${android ? '；安卓：建链后尽力协商 MTU 247（与 iOS 同款：带响应写、不请求高优先级）' : ''}）',
      );
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        // On Android the BMS link negotiates its MTU after connecting on a
        // best-effort basis. Since 2027-01-02 it no longer requests a
        // high-priority (shorter interval) connection and writes with
        // response, matching the parameters that stayed stable on iOS.
        mtu: android ? null : 247,
      );
      _log('bms', 'connect 返回（已连接=${device.isConnected}，MTU=${device.mtuNow}）');
      if (!_canRunBms(session)) return;
      if (android) {
        await _negotiateAndroidBmsMtu(device);
        if (!_canRunBms(session)) return;
      }

      final services = await device.discoverServices();
      _log('bms', 'BLE 已连接；GATT 服务：${_describeServices(services)}');
      final ffe0 = _findService(services, 'ffe0');
      if (ffe0 == null) throw StateError('未找到彦阳 FFE0 服务');
      final notify = _findCharacteristic(ffe0, 'ffe1');
      final write = _findCharacteristic(ffe0, 'ffe2');
      if (notify == null) throw StateError('未找到彦阳 FFE1 通知特征');
      if (write == null) throw StateError('未找到彦阳 FFE2 写入特征');

      _bmsAssembler.reset();
      _abortBmsPending(StateError('重新订阅保护板通知'));
      notifySub = notify.onValueReceived.listen(
        (value) => _onBmsNotification(value, session),
      );
      _bmsNotifySub = notifySub;
      await notify.setNotifyValue(true);
      if (!_canRunBms(session)) return;
      _log('bms', '已找到 FFE0/FFE1/FFE2；订阅通知并开始只读 FC03 查询');
      _log(
        'bms',
        '链路参数：MTU=${device.mtuNow}；'
            'FFE1 通知=${notify.properties.notify}/指示=${notify.properties.indicate}；'
            'FFE2 写=${write.properties.write}/无响应写=${write.properties.writeWithoutResponse}',
      );
      _log('bms', '查询写入方式：带响应写（与 iOS 一致）');
      final initialRssi = await _readConnectedRssi(device);
      if (initialRssi != null) {
        _log('bms', '连接 RSSI=$initialRssi dBm');
      } else {
        _log('bms', '连接 RSSI 暂不可读');
      }
      _bmsPhase = LinkPhase.connected;
      _notify();

      // Identify the B generation once; the 1/79 block repeats the magic, so a
      // missing/exception response here is not fatal by itself.
      try {
        await _bmsQuery(write, 0x003F, 4, 8, session);
      } catch (e) {
        if (!_canRunBms(session)) return;
      }

      var lastRssiLogAt = DateTime.now();
      while (_canRunBms(session) && device.isConnected) {
        if (android) {
          final now = DateTime.now();
          if (now.difference(lastRssiLogAt) >= const Duration(seconds: 60)) {
            lastRssiLogAt = now;
            // Never block the 1 Hz polling on a diagnostics read: on a weak
            // link readRssi can take its full 5 s timeout.
            unawaited(_logConnectedRssi(device, 'bms'));
          }
        }
        final basic = await _bmsQuery(write, 0x0001, 79, 158, session);
        final status = await _bmsQuery(write, 0x0050, 80, 160, session);
        final reading = YanyangProtocol.decodeB(basic: basic, status: status);
        if (reading == null) {
          throw StateError('彦阳 B 代数据格式不匹配，请确认板型/固件');
        }
        _bmsReading = reading;
        final designAh = reading.designCapacityAh;
        if (designAh != null) _rememberBmsCapacity(designAh);
        _integrateBmsEnergy(reading);
        _bmsLastLoggedError = null;
        if (!_bmsFirstReadingLogged) {
          _bmsFirstReadingLogged = true;
          _log('bms', '首帧读数解析成功（B 代，${reading.cellCount} 串）');
        }
        _maybeLogBmsReading(reading);
        _bmsPhase = LinkPhase.active;
        _bmsError = null;
        _notify();
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      if (_canRunBms(session)) {
        throw StateError('彦阳蓝牙连接已断开（BMS 可能已进入休眠）');
      }
    } catch (e) {
      // Record what the phone's Bluetooth stack says about the link when an
      // attempt fails, so a remote log can tell a weak/ dropped link (e.g.
      // reason 8 = supervision timeout, android-code 133 = GATT_ERROR) apart
      // from a protocol timeout on a healthy link.
      if (_isCurrentBms(session)) {
        final reason = device.disconnectReason;
        if (!device.isConnected || reason != null) {
          _log(
            'bms',
            '连接中断：${_friendlyError(e)}；已连接=${device.isConnected}'
                '${reason == null ? '' : '；断开原因=${reason.code ?? '-'} ${reason.description ?? ''}'}',
          );
        }
      }
      rethrow;
    } finally {
      await notifySub?.cancel();
      if (identical(_bmsNotifySub, notifySub)) _bmsNotifySub = null;
      if (identical(_bmsDevice, device)) _bmsDevice = null;
      if (_isCurrentBms(session)) {
        _abortBmsPending(StateError('保护板连接结束'));
        await _safeDisconnectAsync(device);
      }
    }
  }

  Future<List<int>> _bmsQuery(
    BluetoothCharacteristic writeChar,
    int register,
    int count,
    int expectedLength,
    int session,
  ) async {
    if (_bmsPending != null) {
      throw StateError('保护板同时只能有一条查询');
    }
    final request = YanyangProtocol.buildReadRequest(register, count);
    if (!ReadOnlyGate.allowsYanyangBmsWrite(request)) {
      throw StateError('已拒绝非白名单彦阳写入帧');
    }
    Object? lastError;
    // One missed notification used to tear down the whole BMS connection and
    // wait through the reconnect backoff. Retry the same register on the same
    // connection once before giving up; a late reply to the same register is
    // still valid data, and other lengths are rejected by the pending filter.
    for (var attempt = 1; attempt <= 2; attempt++) {
      if (!_bmsWanted || _disposed) throw StateError('已断开');
      final completer = Completer<YanyangResponseFrame>();
      final pending = _PendingBms(expectedLength, completer);
      _bmsPending = pending;
      try {
        await writeChar.write(request, withoutResponse: false, timeout: 5);
        return (await completer.future.timeout(const Duration(seconds: 3)))
            .payload;
      } on TimeoutException catch (e) {
        lastError = e;
        if (attempt == 1) {
          _log(
            'bms',
            '查询 0x${register.toRadixString(16).padLeft(4, '0').toUpperCase()} '
                '超时（3 秒未收到完整回应），保留连接并重试一次',
          );
        }
      } finally {
        if (identical(_bmsPending, pending)) _bmsPending = null;
      }
    }
    throw lastError ?? StateError('彦阳查询失败');
  }

  /// Android-only BMS link tuning (2027-01-02: iOS-parity parameters).
  ///
  /// The 2026 experiment requested a high-priority connection (11.25–15 ms
  /// interval) and used write-without-response; field logs still showed the
  /// BMS dropping every few seconds, while the same pack stayed connected on
  /// iOS foreground for 20+ minutes. This build keeps the one-time best-effort
  /// MTU 247 request (iOS negotiates a large ATT MTU automatically) and leaves
  /// the connection interval and write type at the stack defaults.
  Future<void> _negotiateAndroidBmsMtu(BluetoothDevice device) async {
    try {
      final mtu = await device.requestMtu(247, timeout: 8);
      _log('bms', 'MTU 请求完成：$mtu（当前 MTU=${device.mtuNow}）');
    } catch (e) {
      _log('bms', 'MTU 请求失败（继续使用当前 MTU=${device.mtuNow}）：${_friendlyError(e)}');
    }
  }

  /// Best-effort connected RSSI, used only for diagnostics and never allowed
  /// to break an otherwise healthy link.
  Future<int?> _readConnectedRssi(BluetoothDevice device) async {
    try {
      return await device.readRssi(timeout: 5);
    } catch (_) {
      return null;
    }
  }

  Future<void> _logConnectedRssi(
    BluetoothDevice device,
    String category, {
    String label = '连接中 RSSI',
  }) async {
    if (_rssiReadInFlight || _disposed) return;
    _rssiReadInFlight = true;
    try {
      final rssi = await _readConnectedRssi(device);
      if (_disposed) return;
      _log(category, '$label=${rssi ?? '--'} dBm');
    } finally {
      _rssiReadInFlight = false;
    }
  }

  /// Diagnostic only: when a link keeps failing, briefly listen for the
  /// selected devices' advertisements. Seeing the device (and at what RSSI)
  /// separates "peripheral not advertising / out of range" from "advertising
  /// but GATT connect rejects". Throttled so it never turns into a scan loop,
  /// and skipped while the user is scanning from the settings page.
  Future<void> _probeAdvertisementsIfDue() async {
    if (_disposed || _radioProbeInFlight || _isScanning || _scanSub != null) {
      return;
    }
    final now = DateTime.now();
    final last = _lastRadioProbeAt;
    if (last != null && now.difference(last) < const Duration(seconds: 150)) {
      return;
    }
    final ids = <String>[
      if (_bmsId != null && _bmsWanted) _bmsId!,
      if (_controllerId != null && _controllerWanted) _controllerId!,
    ];
    if (ids.isEmpty) return;
    _lastRadioProbeAt = now;
    _radioProbeInFlight = true;
    StreamSubscription<List<ScanResult>>? sub;
    try {
      final found = <String, int>{};
      sub = FlutterBluePlus.onScanResults.listen((results) {
        for (final r in results) {
          final id = r.device.remoteId.str;
          if (ids.contains(id) && !found.containsKey(id)) {
            found[id] = r.rssi;
          }
        }
      });
      await FlutterBluePlus.startScan(
        withRemoteIds: ids,
        timeout: const Duration(seconds: 4),
        androidUsesFineLocation: false,
      );
      await Future<void>.delayed(const Duration(seconds: 5));
      if (_disposed) return;
      String describe(String? id) {
        if (id == null) return '未选择';
        final rssi = found[id];
        return rssi == null ? '未发现广播' : '广播 RSSI=$rssi dBm';
      }

      _log(
        'ble',
        '广播探测：彦阳 ${describe(_bmsWanted ? _bmsId : null)}；'
            '控制器 ${describe(_controllerWanted ? _controllerId : null)}',
      );
    } catch (e) {
      if (!_disposed) _log('ble', '广播探测失败：${_friendlyError(e)}');
    } finally {
      await sub?.cancel();
      if (!_isScanning) {
        try {
          await FlutterBluePlus.stopScan();
        } catch (_) {}
      }
      _radioProbeInFlight = false;
    }
  }

  void _onBmsNotification(List<int> value, int session) {
    // A late notification from a previous connection/subscription must never
    // touch the assembler or complete a pending query of the current session.
    if (!_isCurrentBms(session)) return;
    final frames = _bmsAssembler.addChunk(value);
    for (final frame in frames) {
      final pending = _bmsPending;
      if (pending == null || pending.completer.isCompleted) continue;
      if (frame.address != YanyangProtocol.defaultAddress) continue;
      if (frame.isException) {
        _bmsPending = null;
        pending.completer.completeError(
          StateError(
            '彦阳返回异常码 0x${(frame.exceptionCode ?? 0).toRadixString(16)}',
          ),
        );
      } else if (frame.payload.length == pending.expectedLength) {
        _bmsPending = null;
        pending.completer.complete(frame);
      }
    }
  }

  void _abortBmsPending(Object error) {
    final pending = _bmsPending;
    _bmsPending = null;
    if (pending != null && !pending.completer.isCompleted) {
      pending.completer.completeError(error);
    }
  }

  String _bmsFriendlyError(Object e) {
    final text = _friendlyError(e);
    if (text.contains('已断开') || text.contains('disconnected')) {
      return '连接已断开，正在等待重连：$text';
    }
    return '连接失败：$text';
  }

  // ------------------------------------------------------- controller link

  void _restartController() {
    _controllerSession++;
    _controllerFirstFrameLogged = false;
    _controllerLastLoggedError = null;
    _controllerLastLogSignature = '';
    _log(
      'controller',
      '启动连接流程（设备=${_controllerName ?? _controllerId}；'
          '密码已保存=${_controllerPassword != null ? '是' : '否'}）',
    );
    unawaited(_controllerNotifySub?.cancel().catchError((_) {}));
    _controllerNotifySub = null;
    final old = _controllerDevice;
    _controllerDevice = null;
    _controllerReading = null;
    _lingboPhaseCurrentBase = LingboProtocol.defaultPhaseCurrentBase;
    _lingboAssembler.reset();
    _controllerLastFrameAt = null;
    final session = _controllerSession;
    _controllerPhase = LinkPhase.connecting;
    _controllerError = null;
    unawaited(_runController(session, previousDevice: old));
  }

  Future<void> _runController(
    int session, {
    BluetoothDevice? previousDevice,
  }) async {
    await _safeDisconnectAsync(previousDevice);
    var attempt = 0;
    while (_canRunController(session)) {
      try {
        _controllerPhase = LinkPhase.connecting;
        _controllerError = null;
        _notify();
        await _connectControllerOnce(session);
        attempt = 0;
      } catch (e) {
        if (!_isCurrentController(session)) break;
        // Same as the BMS link: a drop of an active controller session should
        // retry at the shortest delay instead of a 15 s connect-failure delay.
        final wasActive = _controllerPhase == LinkPhase.active;
        if (wasActive) attempt = 0;
        _controllerReading = null;
        _controllerPhase = LinkPhase.error;
        final friendly = _controllerFriendlyError(e);
        _controllerError = friendly;
        if (friendly != _controllerLastLoggedError) {
          _controllerLastLoggedError = friendly;
          _log('controller', '第 ${attempt + 1} 次连接/读取失败：$friendly');
        }
        _notify();
      }
      if (!_canRunController(session)) break;
      attempt++;
      if (attempt >= 4 && attempt % 4 == 0 && _canRunController(session)) {
        await _probeAdvertisementsIfDue();
      }
      final delaySeconds = reconnectDelaySeconds(
        attempt,
        baseSeconds: 1,
        maxShift: 4,
      );
      await Future<void>.delayed(Duration(seconds: delaySeconds));
    }
    if (_isCurrentController(session) && _controllerPhase != LinkPhase.error) {
      _controllerPhase = LinkPhase.idle;
      _notify();
    }
  }

  bool _isCurrentController(int session) =>
      !_disposed && session == _controllerSession;

  Future<void> _connectControllerOnce(int session) async {
    final id = _controllerId;
    if (id == null) throw StateError('未选择凌博控制器');
    final bond = LingboProtocol.buildBondPayload(_controllerPassword ?? '');
    if (bond == null) throw StateError('凌博连接密码必须是恰好 6 位数字');
    final device = BluetoothDevice.fromId(id);
    _controllerDevice = device;
    StreamSubscription<List<int>>? notifySub;
    try {
      _log('controller', '开始连接（15 秒超时，之后请求 MTU 并发现 GATT 服务）');
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: 247,
      );
      _log(
        'controller',
        'connect 返回（已连接=${device.isConnected}，MTU=${device.mtuNow}），开始发现 GATT 服务',
      );
      if (!_canRunController(session)) return;

      final services = await device.discoverServices();
      _log('controller', 'BLE 已连接；GATT 服务：${_describeServices(services)}');
      final fff0 = _findService(services, 'fff0');
      if (fff0 == null) throw StateError('未找到凌博 FFF0 服务');
      final rx = _findCharacteristic(fff0, 'fff1');
      final tx = _findCharacteristic(fff0, 'fff2');
      if (rx == null) throw StateError('未找到凌博 FFF1 通知特征');
      if (tx == null) throw StateError('未找到凌博 FFF2 写入特征');
      final ffc0 = _findService(services, 'ffc0');
      final at = ffc0 == null ? null : _findCharacteristic(ffc0, 'ffc1');
      if (at == null) throw StateError('未找到凌博 FFC1 加密认证特征');
      _log('controller', '已找到 FFF0(FFF1 通知/FFF2 写) 与 FFC0(FFC1 认证)');

      // Authentication write first; this is the only non-read write allowed.
      if (!ReadOnlyGate.allowsLingboBondWrite(bond)) {
        throw StateError('加密认证载荷未通过白名单');
      }
      await at.write(bond, withoutResponse: false, timeout: 5);
      _log('controller', 'AT+BOND 认证写入完成（带响应，密码已隐藏）');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!_canRunController(session)) return;

      _lingboAssembler.reset();
      _lingboPhaseCurrentBase = LingboProtocol.defaultPhaseCurrentBase;
      _controllerLastFrameAt = null;
      _controllerReading = null;
      notifySub = rx.onValueReceived.listen(
        (value) => _onControllerNotification(value, session),
      );
      _controllerNotifySub = notifySub;
      await rx.setNotifyValue(true);
      if (!_canRunController(session)) return;
      _log('controller', '已订阅 FFF1 通知，开始请求实时数据');
      _controllerPhase = LinkPhase.connected;
      _notify();
      // Diagnostics only, never awaited here: the first 3 s window is for
      // real telemetry, so a slow readRssi must not cause a false data timeout.
      unawaited(_logConnectedRssi(device, 'controller', label: '连接 RSSI'));

      await _lingboWrite(tx, LingboProtocol.readMotorCoefficientsRequest);
      await Future<void>.delayed(const Duration(milliseconds: 120));

      final firstDeadline = DateTime.now().add(const Duration(seconds: 3));
      var lastRssiAt = DateTime.now();
      while (_canRunController(session) && device.isConnected) {
        await _lingboWrite(tx, LingboProtocol.readRealtimeRequest);
        final now = DateTime.now();
        if (now.difference(lastRssiAt) >= const Duration(seconds: 60)) {
          lastRssiAt = now;
          unawaited(_logConnectedRssi(device, 'controller'));
        }
        if (_controllerLastFrameAt == null) {
          if (now.isAfter(firstDeadline)) {
            throw StateError('未收到凌博数据：请确认 6 位密码正确且加密连接已启用');
          }
        } else if (now.difference(_controllerLastFrameAt!) >
            const Duration(seconds: 5)) {
          throw StateError('凌博数据超时');
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (_canRunController(session)) {
        throw StateError('凌博蓝牙连接已断开');
      }
    } catch (e) {
      if (_isCurrentController(session)) {
        final reason = device.disconnectReason;
        if (!device.isConnected || reason != null) {
          _log(
            'controller',
            '连接中断：${_friendlyError(e)}；已连接=${device.isConnected}'
                '${reason == null ? '' : '；断开原因=${reason.code ?? '-'} ${reason.description ?? ''}'}',
          );
        }
      }
      rethrow;
    } finally {
      await notifySub?.cancel();
      if (identical(_controllerNotifySub, notifySub)) {
        _controllerNotifySub = null;
      }
      if (identical(_controllerDevice, device)) _controllerDevice = null;
      if (_isCurrentController(session)) {
        await _safeDisconnectAsync(device);
      }
    }
  }

  Future<void> _lingboWrite(
    BluetoothCharacteristic writeChar,
    List<int> frame,
  ) async {
    if (!ReadOnlyGate.allowsLingboDataWrite(frame)) {
      throw StateError('已拒绝非白名单凌博写入帧');
    }
    // FFF2 on the LB260-SE(U) only supports write-without-response.
    await writeChar.write(frame, withoutResponse: true, timeout: 5);
  }

  void _onControllerNotification(List<int> value, int session) {
    if (!_isCurrentController(session)) return;
    final frames = _lingboAssembler.addChunk(value);
    for (final frame in frames) {
      if (!frame.isReply || frame.isError) continue;
      if (frame.command == 0x20) {
        final calibration = LingboProtocol.parseCalibrationResponse(frame);
        if (calibration != null) {
          _lingboPhaseCurrentBase = calibration.phaseCurrentBase;
          _log(
            'controller',
            '标定帧（0x20）：相电流基准=${calibration.phaseCurrentBase}，'
                '相电压基准=${calibration.phaseVoltageBase}',
          );
        }
        continue;
      }
      if (frame.command != 0x22) continue;
      final reading = LingboProtocol.parseRealtimeResponse(
        frame,
        phaseCurrentBase: _lingboPhaseCurrentBase,
      );
      if (reading == null) continue;
      _controllerReading = reading;
      if (!_controllerFirstFrameLogged) {
        _controllerFirstFrameLogged = true;
        final hex = frame.bytes
            .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join(' ');
        _log('controller', '首帧原始字节（${frame.bytes.length} 字节）: $hex');
        _log('controller', '首帧实时数据解析成功（AA55 0x22，RPM=${reading.rpm}）');
      }
      _controllerLastLoggedError = null;
      _maybeLogControllerReading(reading);
      _controllerLastFrameAt = DateTime.now();
      _controllerPhase = LinkPhase.active;
      _controllerError = null;
      _notify();
    }
  }

  String _controllerFriendlyError(Object e) {
    final text = _friendlyError(e);
    if (text.contains('密码') || text.contains('加密')) {
      return '加密连接认证可能失败：$text';
    }
    return '连接失败：$text';
  }

  // ---------------------------------------------------------------- helpers

  // ------------------------------------------------------------- test diary

  /// Integrates the live BMS pack voltage × current over time into a daily
  /// "measured energy" total. Gaps longer than 10 s (background, reconnect)
  /// are ignored so idle time is never counted as riding.
  void _integrateBmsEnergy(YanyangBReading reading) {
    final now = reading.updatedAt;
    final dayKey = _localDayKey(now);
    if (_energyDayKey != dayKey) {
      _energyDayKey = dayKey;
      _measuredEnergyWh = 0;
      _energyLastAt = null;
      _energyLastVolts = null;
      _energyLastAmps = null;
      _energyLastPersistAt = null;
    }
    final volts = reading.packVoltageVolts;
    final amps = reading.currentAmps;
    final lastAt = _energyLastAt;
    final lastV = _energyLastVolts;
    final lastI = _energyLastAmps;
    if (lastAt != null && lastV != null && lastI != null) {
      final dt = now.difference(lastAt).inMilliseconds / 1000.0;
      if (dt > 0 && dt <= 10) {
        final p0 = lastV * lastI;
        final p1 = volts * amps;
        final wh = (p0 + p1) / 2 * dt / 3600.0;
        if (wh.isFinite) {
          _measuredEnergyWh = math.max(0, _measuredEnergyWh + wh);
        }
      }
    }
    _energyLastAt = now;
    _energyLastVolts = volts;
    _energyLastAmps = amps;
    final lastPersist = _energyLastPersistAt;
    if (lastPersist != null &&
        now.difference(lastPersist) < const Duration(seconds: 15)) {
      return;
    }
    _energyLastPersistAt = now;
    final day = _energyDayKey;
    final wh = _measuredEnergyWh;
    if (day == null) return;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefsEnergyDay, day);
        await prefs.setDouble(_prefsEnergyWh, wh);
      } catch (_) {
        // Diagnostics/learning inputs are best effort.
      }
    }());
  }

  static String _localDayKey(DateTime time) =>
      '${time.year}-${time.month}-${time.day}';

  void _rememberBmsCapacity(double capacityAh) {
    if (!capacityAh.isFinite || capacityAh <= 0) return;
    final previous = _lastDesignCapacityAh;
    if (previous != null && (previous - capacityAh).abs() < 0.05) return;
    _lastDesignCapacityAh = capacityAh;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setDouble(_prefsBmsCapacityAh, capacityAh);
      } catch (_) {
        // Persisting the estimate input is best effort.
      }
    }());
  }

  void _log(String category, String message) {
    TestLog.instance.add(category, message);
  }

  String _deviceTail(String id) {
    if (id.length <= 8) return id;
    return id.substring(id.length - 8);
  }

  String _describeServices(List<BluetoothService> services) {
    final parts = <String>[];
    for (final service in services.take(12)) {
      final chars = service.characteristics
          .take(8)
          .map((c) => c.uuid.str.toUpperCase())
          .join('/');
      parts.add('${service.uuid.str.toUpperCase()}[$chars]');
    }
    if (services.length > 12) parts.add('…+${services.length - 12}');
    return parts.isEmpty ? '(无)' : parts.join(' ');
  }

  void _maybeLogBmsReading(YanyangBReading reading) {
    final now = DateTime.now();
    final cells = reading.cellVoltages.whereType<double>().toList()..sort();
    final minCell = cells.isEmpty ? '--' : cells.first.toStringAsFixed(3);
    final maxCell = cells.isEmpty ? '--' : cells.last.toStringAsFixed(3);
    final signature = [
      reading.socPercent,
      reading.packVoltageVolts.toStringAsFixed(2),
      reading.currentAmps.toStringAsFixed(2),
      minCell,
      maxCell,
      reading.mosTemperatureC?.toStringAsFixed(0),
      reading.alarmBits,
    ].join('|');
    final sinceLast = now.difference(_bmsLastLogAt);
    if (sinceLast < const Duration(seconds: 2)) return;
    if (signature == _bmsLastLogSignature &&
        sinceLast < const Duration(seconds: 15)) {
      return;
    }
    _bmsLastLogAt = now;
    _bmsLastLogSignature = signature;
    _log(
      'bms',
      'SOC=${reading.socPercent ?? '--'}% '
          '总压=${reading.packVoltageVolts.toStringAsFixed(2)}V '
          '电流=${reading.currentAmps.toStringAsFixed(2)}A '
          '状态=${reading.operatingStateLabel} '
          '单体=${reading.cellCount}串 $minCell~${maxCell}V '
          '容量=${reading.remainingCapacityAh?.toStringAsFixed(1) ?? '--'}/'
          '${reading.designCapacityAh?.toStringAsFixed(1) ?? '--'}Ah '
          'SOH=${reading.sohPercent ?? '--'}% 循环=${reading.cycles ?? '--'} '
          'MOS=${reading.mosTemperatureC?.toStringAsFixed(0) ?? '--'}℃ '
          '告警=0x${reading.alarmBits.toRadixString(16).toUpperCase()} '
          '今日实测=${_measuredEnergyWh.toStringAsFixed(2)}Wh',
    );
  }

  void _maybeLogControllerReading(LingboRealtimeReading reading) {
    final now = DateTime.now();
    final signature = [
      reading.rpm,
      reading.busVoltageVolts?.toStringAsFixed(2),
      reading.busCurrentAmps?.toStringAsFixed(2),
      reading.gear,
      reading.faultBits,
    ].join('|');
    final sinceLast = now.difference(_controllerLastLogAt);
    if (sinceLast < const Duration(seconds: 2)) return;
    if (signature == _controllerLastLogSignature &&
        sinceLast < const Duration(seconds: 15)) {
      return;
    }
    _controllerLastLogAt = now;
    _controllerLastLogSignature = signature;
    _log(
      'controller',
      'RPM=${reading.rpm} '
          '母线=${reading.busVoltageVolts?.toStringAsFixed(2) ?? '--'}V/'
          '${reading.busCurrentAmps?.toStringAsFixed(2) ?? '--'}A '
          '相电流=${reading.phaseCurrentAmps?.toStringAsFixed(2) ?? '--'}A '
          '控制器温度=${reading.controllerTemperatureC?.toStringAsFixed(0) ?? '--'}℃ '
          '电机温度=${reading.motorTemperatureC?.toStringAsFixed(0) ?? '--'}℃ '
          '挡位=${reading.gear ?? '--'} '
          '故障=0x${reading.faultBits.toRadixString(16).toUpperCase()}',
    );
  }

  BluetoothService? _findService(
    List<BluetoothService> services,
    String shortUuid,
  ) {
    for (final s in services) {
      if (_uuidMatches(s.uuid, shortUuid)) return s;
    }
    return null;
  }

  BluetoothCharacteristic? _findCharacteristic(
    BluetoothService service,
    String shortUuid,
  ) {
    for (final c in service.characteristics) {
      if (_uuidMatches(c.uuid, shortUuid)) return c;
    }
    return null;
  }

  bool _uuidMatches(Guid uuid, String shortUuid) {
    final wanted = shortUuid.toLowerCase();
    final s = uuid.str.toLowerCase();
    if (s == wanted) return true;
    final full16 = '0000$wanted-0000-1000-8000-00805f9b34fb';
    return uuid.str128.toLowerCase() == full16;
  }

  Future<void> _safeDisconnectAsync(BluetoothDevice? device) async {
    if (device == null) return;
    try {
      await device.disconnect();
    } catch (_) {}
  }

  void _safeDisconnect(BluetoothDevice? device) {
    if (device != null) unawaited(_safeDisconnectAsync(device));
  }

  String _friendlyError(Object e) {
    var text = e.toString();
    text = text.replaceAll('Exception: ', '');
    // Never risk surfacing an auth payload in an error string.
    text = text.replaceAll(RegExp(r'AT\+BOND=[0-9]{6}'), 'AT+BOND=******');
    final password = _controllerPassword;
    if (password != null && password.length >= 6) {
      text = text.replaceAll(password, '******');
    }
    return text;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _bmsSession++;
    _controllerSession++;
    _abortBmsPending(StateError('已关闭'));
    unawaited(_scanSub?.cancel().catchError((_) {}));
    unawaited(_bmsNotifySub?.cancel().catchError((_) {}));
    unawaited(_controllerNotifySub?.cancel().catchError((_) {}));
    _safeDisconnect(_bmsDevice);
    _safeDisconnect(_controllerDevice);
    super.dispose();
  }
}
