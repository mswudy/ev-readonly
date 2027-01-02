import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import '../ui/launch_diagnostics.dart';

/// Diagnostic-log upload defaults. The endpoint is not a secret; the bearer
/// token is injected at build time (`--dart-define=EV_LOG_TOKEN=...` or
/// `--dart-define-from-file=...`) and never written to the repository or log.
const String kDiagnosticUploadEndpoint = String.fromEnvironment(
  'EV_LOG_URL',
  defaultValue: 'https://pc.tajiaozaizai.top/evlogs',
);
const String kDiagnosticUploadToken = String.fromEnvironment(
  'EV_LOG_TOKEN',
  defaultValue: '',
);
const String kDiagnosticUploadDevice = 'android-car';
const String kDiagnosticUploadDeviceCodeKey = 'ev_diag_device_code';
const String kDiagnosticUploadEnabledKey = 'ev_diag_upload_enabled';

/// Uploads the local BLE test diary to the user's N1 over HTTPS.
///
/// It never touches ZEEHO cloud APIs and never changes the car dashboard's
/// local-first behaviour: when the network or server is unavailable the log
/// remains on the phone and the next periodic tick retries only if it changed.
class DiagnosticUploader extends ChangeNotifier {
  DiagnosticUploader({
    String? endpoint,
    String? token,
    String? deviceCode,
    this.client,
    // 60 s instead of 20 s: less mobile-data radio activity while the weak BLE
    // links are active, and the local diary buffer holds ~10 minutes anyway.
    this.interval = const Duration(seconds: 60),
    this.initialDelay = const Duration(seconds: 4),
  }) : endpoint = (endpoint ?? kDiagnosticUploadEndpoint).trim(),
       token = (token ?? kDiagnosticUploadToken).trim(),
       _deviceCodeOverride = deviceCode,
       assert(interval > Duration.zero) {
    _status = configured ? '待上传' : '未配置上传地址或令牌';
  }

  final String endpoint;
  final String token;
  final String? _deviceCodeOverride;
  final Duration interval;
  final Duration initialDelay;
  final http.Client? client;
  http.Client? _runtimeClient;
  Timer? _initialTimer;
  Timer? _periodicTimer;
  bool _started = false;
  bool _disposed = false;
  bool _enabled = true;
  bool _uploading = false;
  String _status = '待上传';
  DateTime? _lastUploadAt;
  String _lastUploadedText = '';
  String _appVersion = '';
  String _deviceCode = '';

  bool get configured => endpoint.isNotEmpty && token.isNotEmpty;
  bool get enabled => configured && _enabled;
  bool get uploading => _uploading;
  String get status => _status;
  DateTime? get lastUploadAt => _lastUploadAt;
  String get uploadUrl =>
      endpoint.endsWith('/') ? '${endpoint}upload' : '$endpoint/upload';
  String get deviceCode => _deviceCode;

  /// Per-device label uploaded as `device`, so several test phones do not
  /// overwrite each other's logs on N1. It is shown in Settings for reference.
  String get deviceLabel => _deviceCode.isEmpty
      ? kDiagnosticUploadDevice
      : '$kDiagnosticUploadDevice-$_deviceCode';

  static const String _deviceCodeAlphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
  static final RegExp _deviceCodePattern = RegExp(
    r'^[A-Za-z0-9][A-Za-z0-9_-]{3,32}$',
  );

  Future<void> _ensureDeviceCode() async {
    if (_deviceCode.isNotEmpty) return;
    final override = _deviceCodeOverride?.trim();
    if (override != null && override.isNotEmpty) {
      _deviceCode = override;
      return;
    }
    // Prefer the phone's own identity so the label is readable and stable
    // across reinstalls: model + last 6 chars of the app-scoped Android ID.
    try {
      final identity = await diagnosticsChannel
          .invokeMapMethod<String, dynamic>('deviceIdentity');
      final androidId = (identity?['androidId'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final model = _deviceModelSlug((identity?['model'] ?? '').toString());
      if (androidId.isNotEmpty) {
        final suffix = androidId.length > 6
            ? androidId.substring(androidId.length - 6)
            : androidId;
        _deviceCode = model.isEmpty ? suffix : '$model-$suffix';
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(kDiagnosticUploadDeviceCodeKey, _deviceCode);
        } catch (_) {
          // The label still works for this run without storage.
        }
        return;
      }
    } catch (_) {
      // No native identity (widget tests / another platform): fall back.
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved =
          prefs.getString(kDiagnosticUploadDeviceCodeKey)?.trim() ?? '';
      if (_deviceCodePattern.hasMatch(saved)) {
        _deviceCode = saved;
      } else {
        _deviceCode = _generateDeviceCode();
        await prefs.setString(kDiagnosticUploadDeviceCodeKey, _deviceCode);
      }
    } catch (_) {
      // Storage unavailable: still upload under a stable-in-this-run code.
      _deviceCode = _generateDeviceCode();
    }
  }

  static String _deviceModelSlug(String raw) {
    final slug = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.length > 18 ? slug.substring(0, 18) : slug;
  }

  static String _generateDeviceCode() {
    final random = Random.secure();
    return List<String>.generate(
      4,
      (_) => _deviceCodeAlphabet[random.nextInt(_deviceCodeAlphabet.length)],
    ).join();
  }

  /// Loads the persisted auto-upload preference, app version and starts the
  /// periodic timers. Safe to call once; no timers run when unconfigured.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    await _ensureDeviceCode();
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(kDiagnosticUploadEnabledKey) ?? true;
    } catch (_) {
      // Keep the default (on) when preferences are unavailable.
    }
    try {
      final info = await PackageInfo.fromPlatform();
      _appVersion = '${info.version}+${info.buildNumber}';
    } catch (_) {
      // Widget tests / unsupported platforms: version is optional metadata.
    }
    if (_disposed) return;
    if (!configured) {
      _status = '未配置上传地址或令牌';
      _notify();
      return;
    }
    _status = _enabled ? '等待上传' : '自动上传已关闭';
    _notify();
    if (_enabled) _scheduleTimers();
  }

  void _scheduleTimers() {
    _cancelTimers();
    if (_disposed || !enabled) return;
    _initialTimer = Timer(initialDelay, () {
      unawaited(uploadNow());
    });
    _periodicTimer = Timer.periodic(interval, (_) {
      unawaited(_maybeUpload());
    });
  }

  void _cancelTimers() {
    _initialTimer?.cancel();
    _initialTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
  }

  Future<void> _maybeUpload() async {
    if (!enabled || _uploading) return;
    final text = TestLog.instance.allText;
    if (text.isEmpty || text == _lastUploadedText) return;
    await uploadNow();
  }

  Future<void> setEnabled(bool value) async {
    if (!configured || _disposed || _enabled == value) return;
    _enabled = value;
    _cancelTimers();
    _status = value ? '等待上传' : '自动上传已关闭';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kDiagnosticUploadEnabledKey, value);
    } catch (_) {
      // The current-session switch still applies when storage is unavailable.
    }
    if (_disposed) return;
    if (value) _scheduleTimers();
    _notify();
  }

  /// Uploads the current test diary. Automatic ticks compare the text with the
  /// last successful upload and skip unchanged logs; [force] is for the manual
  /// "立即上传测试记录" row.
  Future<bool> uploadNow({bool force = false}) async {
    if (!configured) {
      _status = '未配置上传地址或令牌';
      _notify();
      return false;
    }
    if (_disposed || _uploading) return false;
    await _ensureDeviceCode();
    final text = TestLog.instance.allText;
    if (text.isEmpty) {
      _status = '暂无日志可上传';
      _notify();
      return false;
    }
    if (!force && text == _lastUploadedText) return true;
    _uploading = true;
    _status = '正在上传…';
    _notify();
    try {
      final httpClient = client ?? (_runtimeClient ??= http.Client());
      final payload = <String, Object>{
        'device': deviceLabel,
        'appVersion': _appVersion,
        'capturedAt': DateTime.now().toUtc().toIso8601String(),
        'log': text,
      };
      final response = await httpClient
          .post(
            Uri.parse(uploadUrl),
            headers: <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 20));
      var ok = false;
      try {
        final decoded = jsonDecode(response.body);
        ok = decoded is Map && decoded['ok'] == true;
      } catch (_) {
        // Non-JSON error pages (proxy/CDN) are treated as failure below.
      }
      if (response.statusCode == 200 && ok) {
        _lastUploadedText = text;
        _lastUploadAt = DateTime.now();
        _status = '已上传 ${_hhmmss(_lastUploadAt!)}';
        _uploading = false;
        _notify();
        return true;
      }
      _status = '上传失败：HTTP ${response.statusCode}';
    } on TimeoutException {
      _status = '上传失败：超时';
    } catch (_) {
      _status = '上传失败：网络或服务器不可用';
    }
    _uploading = false;
    _notify();
    return false;
  }

  static String _hhmmss(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    final local = time.toLocal();
    return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    _runtimeClient?.close();
    _runtimeClient = null;
    super.dispose();
  }
}
