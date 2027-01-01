import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import 'h5_credentials_extractor.dart';
import 'zeeho_api.dart';
import 'zeeho_build_credentials.dart';

/// App-level state for the ZEEHO cloud side of EV Readonly.
///
/// Scope boundaries (deliberate):
/// - the only write endpoints are SMS code, phone login and the daily sign-in;
/// - messages are read only (never marked read / deleted);
/// - no vehicle control, no OTA, no settings writes, no social actions;
/// - optional foreground auto-refresh at a configurable interval and an auto
///   sign-in switch (both default on), plus refresh on open/resume. There is
///   still no background polling: iOS only lets the app refresh in the
///   foreground; the background sign-in task remains best-effort.
///   All credentials stay in the iOS Keychain.
class ZeehoCloudController extends ChangeNotifier with WidgetsBindingObserver {
  /// [httpClient] is injectable for tests/offline verification. In production
  /// it is left null and an owned [http.Client] is created on first use.
  ZeehoCloudController({
    FlutterSecureStorage? storage,
    http.Client? httpClient,
    this.buildCredentials = ZeehoBuildCredentials.current,
  }) : _http = httpClient,
       _storage =
           storage ??
           const FlutterSecureStorage(
             // The iOS background sign-in task may run while the phone is
             // locked; "first unlock" keeps the Keychain readable after the
             // user's first unlock since boot, while still binding it to this
             // device (no backup migration).
             iOptions: IOSOptions(
               accessibility: KeychainAccessibility.first_unlock_this_device,
             ),
           );

  static const String _kAppId = 'zeeho_app_id';
  static const String _kAppSecret = 'zeeho_app_secret';
  static const String _kBasic = 'zeeho_basic';
  static const String _kToken = 'zeeho_token';
  static const String _kRefreshToken = 'zeeho_refresh_token';
  static const String _kTokenExpires = 'zeeho_token_expires_ms';
  static const String _kUserId = 'zeeho_user_id';
  static const String _kPhone = 'zeeho_phone';
  static const String _kVin = 'zeeho_vin';
  static const String _kH5AppId = 'zeeho_h5_app_id';
  static const String _kH5AppSecret = 'zeeho_h5_app_secret';
  static const String _kH5UserAgent = 'zeeho_h5_user_agent';
  static const String _kH5ZeehoUserAgent = 'zeeho_h5_zeeho_user_agent';
  static const String _kAutoSignin = 'zeeho_auto_signin';
  static const String _kAutoRefreshMin = 'zeeho_auto_refresh_minutes';

  /// Foreground refresh intervals (minutes); `0` means off.
  static const List<int> autoRefreshOptions = <int>[0, 1, 3, 5, 15];

  static const String h5SigninPageUrl =
      'https://h5.zeehoev.com/activity/signin';

  final FlutterSecureStorage _storage;
  final ZeehoBuildCredentials buildCredentials;
  http.Client? _http;

  bool _started = false;
  bool _disposed = false;
  bool _autoSignin = true;
  int _autoRefreshMinutes = 5;
  Timer? _autoRefreshTimer;
  Future<void>? _settingsReady;
  bool _lifecycleAttached = false;
  bool _appInForeground = true;
  String? _autoSigninDayKey;

  String? _appId;
  String? _appSecret;
  String? _basic;
  String? _token;
  String? _refreshToken;
  int? _tokenExpiresMs;
  String? _userId;
  String? _phone;
  String? _selectedVin;
  String? _h5AppId;
  String? _h5AppSecret;
  String? _h5UserAgent;
  String? _h5ZeehoUserAgent;
  bool _usingBuiltInAppCredentials = false;

  ZeehoApi? _api;

  bool _busy = false;
  bool _signinBusy = false;
  bool _autoSigninAttempted = false;
  String? _error;
  String? _notice;
  String? _signinMessage;
  String? _smsNotice;
  bool _smsSent = false;

  List<ZeehoVehicle> _vehicles = const <ZeehoVehicle>[];
  ZeehoVehicle? _selectedVehicle;
  ZeehoVehicleHome? _home;
  ZeehoSigninStatus? _signinStatus;
  ZeehoSigninCalendar? _signinCalendar;
  int? _unreadCount;
  ZeehoMessagePage? _messages;
  int? _totalPoints;
  List<ZeehoPointsTask> _pointsTasks = const <ZeehoPointsTask>[];
  ZeehoRideSummary? _rideSummary;
  ZeehoMonthRide? _monthRide;
  ZeehoProfile? _profile;
  ZeehoVehicleWidgets? _widgets;
  ZeehoBatteryInfo? _batteryInfo;
  ZeehoTirePressure? _tirePressure;
  final Map<String, String> _sectionErrors = <String, String>{};

  // ---------------------------------------------------------------------------
  // Read-only getters used by the UI
  // ---------------------------------------------------------------------------

  bool get isConfigured =>
      (_appId?.trim().isNotEmpty ?? false) &&
      (_appSecret?.trim().isNotEmpty ?? false) &&
      (_basic?.trim().isNotEmpty ?? false);

  bool get isLoggedIn => _token != null && _token!.isNotEmpty;

  /// True when the active signing pair comes from build-time injection rather
  /// than a value saved by the user.
  bool get usingBuiltInAppCredentials => _usingBuiltInAppCredentials;
  bool get isBusy => _busy;
  bool get isSigninBusy => _signinBusy;
  bool get smsSent => _smsSent;
  bool get hasH5Credentials =>
      (_h5AppId?.trim().isNotEmpty ?? false) &&
      (_h5AppSecret?.trim().isNotEmpty ?? false);

  String? get error => _error;
  String? get notice => _notice;
  String? get signinMessage => _signinMessage;
  String? get smsNotice => _smsNotice;
  String? get phone => _phone;
  String? get userId => _userId;
  String? get selectedVin => _selectedVin;

  List<ZeehoVehicle> get vehicles => _vehicles;
  ZeehoVehicle? get selectedVehicle => _selectedVehicle;
  ZeehoVehicleHome? get home => _home;
  ZeehoSigninStatus? get signinStatus => _signinStatus;
  ZeehoSigninCalendar? get signinCalendar => _signinCalendar;
  int? get unreadCount => _unreadCount;
  ZeehoMessagePage? get messages => _messages;
  int? get totalPoints => _totalPoints;
  List<ZeehoPointsTask> get pointsTasks => _pointsTasks;
  ZeehoRideSummary? get rideSummary => _rideSummary;
  ZeehoMonthRide? get monthRide => _monthRide;
  ZeehoProfile? get profile => _profile;
  ZeehoVehicleWidgets? get widgets => _widgets;
  ZeehoBatteryInfo? get batteryInfo => _batteryInfo;
  ZeehoTirePressure? get tirePressure => _tirePressure;
  Map<String, String> get sectionErrors => Map.unmodifiable(_sectionErrors);

  bool get hasSnapshot => _home != null;
  int get refreshGeneration => _refreshGeneration;
  int _refreshGeneration = 0;

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await _loadPersisted();
    } catch (_) {
      // Storage may be unavailable (e.g. widget tests). Stay usable.
    }
    _applyBuildDefaults();
    _rebuildApi();
    _attachLifecycleObserver();
    _safeNotify();
    if (isConfigured && isLoggedIn) {
      unawaited(_openAppRefresh());
    }
    final settings = _loadCloudSettings();
    _settingsReady = settings;
    unawaited(
      settings.then((_) {
        if (_disposed) return;
        _syncAutoRefreshTimer();
        _safeNotify();
      }),
    );
  }

  Future<void> _openAppRefresh() async {
    final settings = _settingsReady;
    if (settings != null) await settings;
    await refreshAll();
    await tryAutoSignIn();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    if (_lifecycleAttached) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _lifecycleAttached = false;
    }
    _http?.close();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Cloud preferences, foreground auto-refresh and lifecycle
  // ---------------------------------------------------------------------------

  bool get autoSignin => _autoSignin;
  int get autoRefreshMinutes => _autoRefreshMinutes;
  String get autoRefreshLabel =>
      _autoRefreshMinutes <= 0 ? '关闭' : '每 $_autoRefreshMinutes 分钟';

  /// Test hook: whether the foreground periodic refresh timer is running.
  @visibleForTesting
  bool get hasAutoRefreshTimer => _autoRefreshTimer?.isActive ?? false;

  Future<void> _loadCloudSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _autoSignin = prefs.getBool(_kAutoSignin) ?? true;
      final minutes = prefs.getInt(_kAutoRefreshMin) ?? 5;
      _autoRefreshMinutes = autoRefreshOptions.contains(minutes) ? minutes : 5;
    } catch (_) {
      // Storage unavailable (tests): keep the defaults in memory.
    }
  }

  Future<void> setAutoSignin(bool value) async {
    if (_autoSignin == value) return;
    _autoSignin = value;
    _safeNotify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAutoSignin, value);
    } catch (_) {}
    if (value && isLoggedIn) unawaited(tryAutoSignIn());
  }

  Future<void> setAutoRefreshMinutes(int minutes) async {
    if (!autoRefreshOptions.contains(minutes)) return;
    if (_autoRefreshMinutes == minutes) return;
    _autoRefreshMinutes = minutes;
    _syncAutoRefreshTimer();
    _safeNotify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kAutoRefreshMin, minutes);
    } catch (_) {}
  }

  void _attachLifecycleObserver() {
    if (_lifecycleAttached) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleAttached = true;
    } catch (_) {
      // No widgets binding (pure background isolate): stay timer-free.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_appInForeground) return;
      _appInForeground = true;
      _syncAutoRefreshTimer();
      if (isLoggedIn && !_busy) unawaited(_resumeRefresh());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _appInForeground = false;
      _autoRefreshTimer?.cancel();
      _autoRefreshTimer = null;
    }
  }

  void _syncAutoRefreshTimer() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    if (_disposed || !_appInForeground || !isLoggedIn) return;
    final minutes = _autoRefreshMinutes;
    if (minutes <= 0) return;
    _autoRefreshTimer = Timer.periodic(Duration(minutes: minutes), (_) {
      if (_disposed || !_appInForeground || !isLoggedIn) return;
      unawaited(_autoRefreshOnce());
    });
  }

  Future<void> _autoRefreshOnce() async {
    if (_busy) return;
    await refreshAll();
    if (_autoSignin) await tryAutoSignIn();
  }

  Future<void> _resumeRefresh() async {
    if (_busy) return;
    await refreshAll();
    if (_autoSignin) await tryAutoSignIn();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _loadPersisted() async {
    _appId = await _storage.read(key: _kAppId);
    _appSecret = await _storage.read(key: _kAppSecret);
    _basic = await _storage.read(key: _kBasic);
    _token = await _storage.read(key: _kToken);
    _refreshToken = await _storage.read(key: _kRefreshToken);
    final expiresText = await _storage.read(key: _kTokenExpires);
    _tokenExpiresMs = int.tryParse(expiresText ?? '');
    _userId = await _storage.read(key: _kUserId);
    _phone = await _storage.read(key: _kPhone);
    _selectedVin = await _storage.read(key: _kVin);
    _h5AppId = await _storage.read(key: _kH5AppId);
    _h5AppSecret = await _storage.read(key: _kH5AppSecret);
    _h5UserAgent = await _storage.read(key: _kH5UserAgent);
    _h5ZeehoUserAgent = await _storage.read(key: _kH5ZeehoUserAgent);
  }

  /// Applies build-time defaults when no complete user override is stored.
  /// Precedence: user-saved Keychain override -> build-time default -> none.
  void _applyBuildDefaults() {
    final storedApp =
        (_appId?.trim().isNotEmpty ?? false) &&
        (_appSecret?.trim().isNotEmpty ?? false) &&
        (_basic?.trim().isNotEmpty ?? false);
    if (!storedApp && buildCredentials.hasAppCredentials) {
      _appId = buildCredentials.appId.trim();
      _appSecret = buildCredentials.appSecret.trim();
      _basic = buildCredentials.basic.trim();
      _usingBuiltInAppCredentials = true;
    } else {
      _usingBuiltInAppCredentials = false;
    }
    final storedH5 =
        (_h5AppId?.trim().isNotEmpty ?? false) &&
        (_h5AppSecret?.trim().isNotEmpty ?? false);
    if (!storedH5 && buildCredentials.hasH5Credentials) {
      _h5AppId = buildCredentials.h5AppId.trim();
      _h5AppSecret = buildCredentials.h5AppSecret.trim();
    }
  }

  Future<void> _persistSession() async {
    try {
      Future<void> set(String key, String? value) async {
        if (value == null || value.isEmpty) {
          await _storage.delete(key: key);
        } else {
          await _storage.write(key: key, value: value);
        }
      }

      await set(_kToken, _token);
      await set(_kRefreshToken, _refreshToken);
      await set(_kTokenExpires, _tokenExpiresMs?.toString());
      await set(_kUserId, _userId);
      await set(_kPhone, _phone);
      await set(_kVin, _selectedVin);
    } catch (_) {
      // A failed persistence should not break an otherwise usable session.
    }
  }

  void _rebuildApi() {
    if (!isConfigured) {
      _api = null;
      return;
    }
    _http ??= http.Client();
    final session = _session();
    final h5 = hasH5Credentials
        ? ZeehoH5Credentials(
            appId: _h5AppId!,
            appSecret: _h5AppSecret!,
            userAgent: _h5UserAgent,
            zeehoUserAgent: _h5ZeehoUserAgent,
          )
        : null;
    _api = ZeehoApi(
      client: _http!,
      credentials: ZeehoCredentials(
        appId: _appId!,
        appSecret: _appSecret!,
        basic: _basic,
      ),
      h5Credentials: h5,
      session: session,
    );
  }

  ZeehoSession? _session() {
    final token = _token;
    if (token == null || token.isEmpty) return null;
    return ZeehoSession(
      token: token,
      userId: _userId,
      refreshToken: _refreshToken,
      expiresAt: _tokenExpiresMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(_tokenExpiresMs!),
    );
  }

  // ---------------------------------------------------------------------------
  // Credentials & login
  // ---------------------------------------------------------------------------

  /// Saves the native App credentials entered by the user into the Keychain.
  /// They are app-level identifiers extracted by the user from their own copy
  /// of the official client; this project ships none of them.
  Future<bool> saveAppCredentials({
    required String appId,
    required String appSecret,
    required String basic,
  }) async {
    final id = appId.trim();
    final secret = appSecret.trim();
    var basicValue = basic.trim();
    if (id.isEmpty || secret.isEmpty || basicValue.isEmpty) {
      _error = 'App 凭据不完整：需要 appId、appSecret 与登录用 Basic。';
      _safeNotify();
      return false;
    }
    if (RegExp(r'^Basic\s+', caseSensitive: false).hasMatch(basicValue)) {
      basicValue = basicValue.replaceFirst(
        RegExp(r'^Basic\s+', caseSensitive: false),
        '',
      );
    }
    try {
      await _storage.write(key: _kAppId, value: id);
      await _storage.write(key: _kAppSecret, value: secret);
      await _storage.write(key: _kBasic, value: basicValue);
    } catch (_) {
      _error = '无法写入系统钥匙串，凭据未保存。';
      _safeNotify();
      return false;
    }
    _appId = id;
    _appSecret = secret;
    _basic = basicValue;
    _usingBuiltInAppCredentials = false;
    _error = null;
    _notice = '凭据已保存到本机钥匙串。';
    _rebuildApi();
    _safeNotify();
    return true;
  }

  Future<void> forgetAppCredentials() async {
    try {
      await _storage.delete(key: _kAppId);
      await _storage.delete(key: _kAppSecret);
      await _storage.delete(key: _kBasic);
      await _storage.delete(key: _kToken);
      await _storage.delete(key: _kRefreshToken);
      await _storage.delete(key: _kTokenExpires);
      await _storage.delete(key: _kUserId);
      await _storage.delete(key: _kPhone);
      await _storage.delete(key: _kVin);
      await _storage.delete(key: _kH5AppId);
      await _storage.delete(key: _kH5AppSecret);
      await _storage.delete(key: _kH5UserAgent);
      await _storage.delete(key: _kH5ZeehoUserAgent);
    } catch (_) {
      // Clearing in-memory state below is still the safe outcome.
    }
    _appId = null;
    _appSecret = null;
    _basic = null;
    _phone = null;
    _h5AppId = null;
    _h5AppSecret = null;
    _h5UserAgent = null;
    _h5ZeehoUserAgent = null;
    _clearSessionMemory();
    _applyBuildDefaults();
    _rebuildApi();
    _notice = _usingBuiltInAppCredentials
        ? '已清除自定义凭据与登录状态，改用内置 App 级凭据。'
        : '已清除凭据、令牌与手机号。';
    _safeNotify();
  }

  Future<bool> sendSmsCode(String phone) async {
    final normalized = _normalizePhone(phone);
    if (normalized == null) {
      _error = '请输入 11 位手机号。';
      _safeNotify();
      return false;
    }
    final api = _api;
    if (api == null) {
      _error = '请先填写并保存 App 凭据。';
      _safeNotify();
      return false;
    }
    _busy = true;
    _error = null;
    _smsNotice = null;
    _smsSent = false;
    _safeNotify();
    try {
      await api.sendSmsCode(normalized);
      _phone = normalized;
      _smsSent = true;
      _smsNotice = '验证码已请求发送，请查看手机短信。';
      return true;
    } on ZeehoException catch (e) {
      _error = '发送验证码失败：${e.message}';
      return false;
    } catch (_) {
      _error = '发送验证码失败，请检查网络或凭据。';
      return false;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  Future<bool> loginWithSms({
    required String phone,
    required String code,
  }) async {
    final normalized = _normalizePhone(phone);
    final authCode = code.trim();
    if (normalized == null) {
      _error = '请输入 11 位手机号。';
      _safeNotify();
      return false;
    }
    if (authCode.isEmpty) {
      _error = '请输入短信验证码。';
      _safeNotify();
      return false;
    }
    final api = _api;
    if (api == null) {
      _error = '请先填写并保存 App 凭据。';
      _safeNotify();
      return false;
    }
    _busy = true;
    _error = null;
    _notice = null;
    _safeNotify();
    try {
      final result = await api.loginByPhone(
        phone: normalized,
        authCode: authCode,
      );
      final session = result.session;
      _token = session.token;
      _refreshToken = session.refreshToken;
      _tokenExpiresMs = session.expiresAt?.millisecondsSinceEpoch;
      _userId = session.userId;
      _phone = normalized;
      _autoSigninAttempted = false;
      _autoSigninDayKey = null;
      await _persistSession();
      _syncAutoRefreshTimer();
      _notice = '登录成功。';
      return true;
    } on ZeehoException catch (e) {
      _error = '登录失败：${e.message}';
      return false;
    } catch (_) {
      _error = '登录失败，请检查网络。';
      return false;
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  Future<void> logout() async {
    _clearSessionMemory();
    await _persistSession();
    _notice = '已退出登录，凭据仍保留在本机钥匙串。';
    _syncAutoRefreshTimer();
    _safeNotify();
  }

  void _clearSessionMemory() {
    _token = null;
    _refreshToken = null;
    _tokenExpiresMs = null;
    _userId = null;
    _selectedVin = null;
    _vehicles = const <ZeehoVehicle>[];
    _selectedVehicle = null;
    _home = null;
    _signinStatus = null;
    _signinCalendar = null;
    _unreadCount = null;
    _messages = null;
    _totalPoints = null;
    _pointsTasks = const <ZeehoPointsTask>[];
    _rideSummary = null;
    _monthRide = null;
    _profile = null;
    _widgets = null;
    _batteryInfo = null;
    _tirePressure = null;
    _sectionErrors.clear();
    _signinMessage = null;
    _smsSent = false;
    _error = null;
    _notice = null;
    _autoSigninAttempted = false;
    _autoSigninDayKey = null;
    _rebuildApi();
  }

  String? _normalizePhone(String input) {
    final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 10) return null;
    return digits;
  }

  // ---------------------------------------------------------------------------
  // Data refresh
  // ---------------------------------------------------------------------------

  String? _lastRangeLogSignature;

  Future<void> refreshAll() async {
    if (!isLoggedIn || _api == null) {
      _error = '尚未登录极核账号。';
      _safeNotify();
      return;
    }
    if (_busy) return;
    _busy = true;
    _error = null;
    _sectionErrors.clear();
    _safeNotify();
    await _refreshVehiclesAndHome();
    await _refreshAccountSections();
    _logRangeInputs();
    _busy = false;
    _refreshGeneration++;
    _safeNotify();
  }

  /// Diagnostic (numbers only): raw cloud fields behind the estimated-range
  /// feature. Lets a real-device test log confirm whether this vehicle's
  /// cloud actually reports energy consumption.
  void _logRangeInputs() {
    String num(double? v, [int digits = 2]) =>
        v == null ? 'null' : v.toStringAsFixed(digits);
    final b = _batteryInfo;
    final r = _rideSummary;
    final m = _monthRide;
    final s = _home?.snapshot;
    final w = _widgets;
    final line =
        '续航原始值：用电今日=${num(b?.powerUseToday, 3)}kWh '
        '本月=${num(b?.powerUseMonth, 3)}kWh '
        '充电月=${num(b?.powerChargeMonth, 3)}kWh '
        '充电次数=${b?.chargeCount ?? 'null'}；'
        '里程今日=${num(r?.todayMileageKm, 2)}km '
        '本月=${num(m?.totalMileageKm, 2)}km '
        '最近=${num(r?.lastRideMileageKm, 2)}km；'
        '云端续航 首页=${num(s?.rangeKm, 1)} '
        '组件=${num(w?.rangeKm, 1)} 电池=${num(b?.rangeKm, 1)}；'
        'SOC 电池=${num(b?.socPercent, 0)} 组件=${num(w?.socPercent, 0)} '
        '首页=${num(s?.soc, 0)}；电压 电池=${num(b?.voltageVolts, 2)}V';
    if (line == _lastRangeLogSignature) return;
    _lastRangeLogSignature = line;
    TestLog.instance.add('cloud', line);
  }

  Future<void> selectVehicle(ZeehoVehicle vehicle) async {
    final vin = vehicle.vinNo;
    if (vin == null || vin.isEmpty) return;
    _selectedVin = vin;
    _selectedVehicle = vehicle;
    _home = null;
    _widgets = null;
    _batteryInfo = null;
    _tirePressure = null;
    _sectionErrors.clear();
    _safeNotify();
    try {
      await _persistSession();
    } catch (_) {}
    if (_busy || !isLoggedIn) return;
    _busy = true;
    _error = null;
    _safeNotify();
    try {
      await _refreshVehiclesAndHome();
      await _refreshAccountSections();
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  Future<void> _refreshVehiclesAndHome() async {
    final api = _api!;
    try {
      final list = await api.fetchVehicles();
      _vehicles = list;
      ZeehoVehicle? picked;
      for (final v in list) {
        if (v.vinNo != null && v.vinNo == _selectedVin) {
          picked = v;
          break;
        }
      }
      if (picked == null) {
        for (final v in list) {
          if (v.vinNo != null && v.vinNo!.isNotEmpty) {
            picked = v;
            break;
          }
        }
      }
      _selectedVehicle = picked;
      _selectedVin = picked?.vinNo;
      if (picked?.vinNo == null) {
        _sectionErrors['home'] = '账号下没有可用车辆。';
        return;
      }
      final vin = picked!.vinNo!;
      try {
        final home = await api.fetchVehicleHome(vin);
        _home = home;
        final uid = home.bindingUserId;
        if (uid != null &&
            uid.isNotEmpty &&
            (_userId == null || _userId!.isEmpty)) {
          _userId = uid;
          final current = api.session;
          if (current != null) {
            api.setSession(current.copyWith(userId: uid));
          }
          await _persistSession();
        }
      } on ZeehoAuthException {
        rethrow;
      } on ZeehoException catch (e) {
        _sectionErrors['home'] = e.message;
      }
    } on ZeehoAuthException {
      _handleAuthExpired();
    } on ZeehoException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = '刷新车辆数据失败，请检查网络。';
    }
  }

  Future<void> _refreshAccountSections() async {
    final api = _api!;
    final vin = _selectedVin;
    final hasUid = _userId != null && _userId!.isNotEmpty;

    Future<void> section(String key, Future<void> Function() body) async {
      try {
        await body();
        _sectionErrors.remove(key);
      } on ZeehoAuthException {
        _handleAuthExpired();
      } on ZeehoException catch (e) {
        _sectionErrors[key] = e.message;
      } catch (_) {
        _sectionErrors[key] = '请求失败，请稍后重试。';
      }
    }

    await section('signin', () async {
      _signinStatus = await api.fetchSigninStatus();
    });
    await section('messages', () async {
      _unreadCount = await api.fetchUnreadMessageCount();
    });
    if (hasUid) {
      await section('messageList', () async {
        _messages = await api.fetchMessages(page: 1, pageSize: 20);
      });
    } else {
      _messages = null;
    }
    await section('points', () async {
      _totalPoints = await api.fetchTotalPoints();
    });
    if (hasUid) {
      // Secondary data: a parse/request failure here must not hide the
      // already fetched total points or blank the visible cards.
      await section('pointsTasks', () async {
        _pointsTasks = await api.fetchPointsTasks();
      });
      await section('profile', () async {
        _profile = await api.fetchProfile();
      });
    }
    if (vin != null && vin.isNotEmpty) {
      final now = DateTime.now();
      // Widget summary and battery telemetry are optional extras; a failure
      // there must not blank the snapshot or other sections.
      _widgets = null;
      await section('widgets', () async {
        _widgets = await api.fetchVehicleWidgets(vin);
      });
      _batteryInfo = null;
      await section('battery', () async {
        _batteryInfo = await api.fetchBatteryInfo(vin);
      });
      _tirePressure = null;
      await section('tires', () async {
        _tirePressure = await api.fetchTirePressure(vin);
      });
      await section('rides', () async {
        _rideSummary = await api.fetchHomeRideInfo(vin);
        _monthRide = await api.fetchMyRideInfo(
          vin: vin,
          year: now.year,
          month: now.month,
        );
      });
    }
  }

  void _handleAuthExpired() {
    _error = '登录已失效（401），请重新用短信验证码登录。';
    _token = null;
    _refreshToken = null;
    _tokenExpiresMs = null;
    _rebuildApi();
    // Do not keep a rejected token in the Keychain; the next app launch must
    // start from the logged-out state instead of retrying the dead session.
    unawaited(_persistSession());
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
  }

  // ---------------------------------------------------------------------------
  // Daily sign-in
  // ---------------------------------------------------------------------------

  /// Headless entry point used by the iOS background sign-in task.
  ///
  /// It never touches BLE or the UI and never performs a full data refresh.
  /// It loads the Keychain state, and if a configured session exists, runs one
  /// best-effort sign-in attempt (status check -> SMART -> H5 fallback ->
  /// verification). Returns a short status for the background task; the task
  /// itself treats a handled attempt as success.
  Future<String> runBackgroundCheckin() async {
    if (_started) return 'skipped';
    _started = true;
    try {
      await _loadPersisted();
    } catch (_) {
      return 'storage-unavailable';
    }
    _applyBuildDefaults();
    _rebuildApi();
    if (!isConfigured || !isLoggedIn) return 'skipped';
    await _runSignIn(auto: true);
    return _signinMessage ?? 'done';
  }

  /// Auto attempt when the app opens (once per session). Prefers the SMART
  /// endpoint with the native App credentials; falls back to the H5 sign-in
  /// after extracting H5 credentials from the sign-in page JS at runtime.
  Future<void> tryAutoSignIn() async {
    if (!_autoSignin || !isLoggedIn) return;
    final now = DateTime.now();
    final todayKey = '${now.year}-${now.month}-${now.day}';
    if (_autoSigninAttempted && _autoSigninDayKey == todayKey) return;
    _autoSigninAttempted = true;
    _autoSigninDayKey = todayKey;
    await _runSignIn(auto: true);
  }

  Future<void> manualSignIn() async {
    if (_signinBusy || !isLoggedIn) return;
    await _runSignIn(auto: false);
  }

  Future<void> _runSignIn({required bool auto}) async {
    if (_signinBusy || _api == null || !isLoggedIn) return;
    _signinBusy = true;
    _signinMessage = null;
    _safeNotify();
    try {
      final api = _api!;
      // 0. App-side status is the fastest idempotency check.
      ZeehoSigninStatus? before;
      try {
        before = await api.fetchSigninStatus();
        _signinStatus = before;
      } on ZeehoException catch (e) {
        if (e is ZeehoAuthException) {
          _handleAuthExpired();
          _signinMessage = '签到失败：登录已失效，请重新登录。';
          return;
        }
      }
      if (before?.signedToday == true) {
        _signinMessage = _signedMessage(before?.consecutiveDays);
        return;
      }

      // 1. Current server flow (matches the H5 sign-in page used by the
      // ZEEHO app): H5 info -> H5 sign-in (empty body, server_name=SMART) ->
      // verify by re-reading the H5 calendar, then refresh the App-side count.
      String? h5Error;
      final now = DateTime.now();
      final uid = _userId;
      if (uid == null || uid.isEmpty) {
        h5Error = '缺少用户 ID';
      } else {
        try {
          final h5Ready = await _ensureH5Credentials();
          if (!h5Ready) {
            h5Error = 'H5 签到凭据获取失败';
          } else {
            final apiH5 = _api!;
            final calendar = await apiH5.fetchH5SigninCalendar(
              year: now.year,
              month: now.month,
            );
            _signinCalendar = calendar;
            if (calendar.dayOn(now)?.status == ZeehoSigninDayStatus.signed) {
              await _refreshStatusAfter();
              _signinMessage = _signedMessage(
                _signinStatus?.consecutiveDays ?? calendar.progressCount,
              );
              return;
            }
            final result = await apiH5.h5Signin();
            bool? confirmed;
            String? dayMessage;
            try {
              final after = await apiH5.fetchH5SigninCalendar(
                year: now.year,
                month: now.month,
              );
              _signinCalendar = after;
              final day = after.dayOn(now);
              confirmed = day?.status == ZeehoSigninDayStatus.signed;
              if (confirmed) {
                dayMessage = day?.integralScore == null
                    ? null
                    : '签到 +${day!.integralScore} 积分';
              }
            } catch (_) {}
            await _refreshStatusAfter();
            if (confirmed == true || _signinStatus?.signedToday == true) {
              final days =
                  _signinStatus?.consecutiveDays ?? calendar.progressCount;
              _signinMessage = result.newlySigned
                  ? '签到成功，已连续 ${days ?? '--'} 天'
                        '${dayMessage == null ? '' : '，$dayMessage'}'
                  : _signedMessage(days);
              return;
            }
            h5Error = '签到结果未确认';
          }
        } on ZeehoAuthException {
          _handleAuthExpired();
          _signinMessage = '签到失败：登录已失效，请重新登录。';
          return;
        } on ZeehoException catch (e) {
          h5Error = e.message;
        } catch (_) {
          h5Error = 'H5 签到请求失败';
        }
      }

      // 2. Legacy fallback: SMART endpoints with App credentials. Kept for
      // compatibility with older gateways; the H5 flow above is primary.
      final apiSmart = _api!;
      String? smartError;
      try {
        final status = await apiSmart.fetchSmartSigninStatus();
        if (status.signedToday == true) {
          await _refreshStatusAfter();
          _signinMessage = _signedMessage(status.consecutiveDays);
          return;
        }
        await apiSmart.smartSignin();
        final verified = await apiSmart.fetchSmartSigninStatus();
        if (verified.signedToday == true) {
          await _refreshStatusAfter();
          _signinMessage = _signedMessage(verified.consecutiveDays);
          return;
        }
        smartError = '签到请求已发送，但未能确认今日状态';
      } on ZeehoAuthException {
        await _refreshStatusAfter();
        _signinMessage = '签到失败：登录已失效，请重新登录。';
        return;
      } on ZeehoException catch (e) {
        smartError = e.message;
      } catch (_) {
        smartError = 'SMART 签到请求失败';
      }

      _signinMessage = '签到失败：$smartError（H5：$h5Error）';
    } finally {
      _signinBusy = false;
      _safeNotify();
    }
  }

  Future<void> _refreshStatusAfter() async {
    try {
      final status = await _api!.fetchSigninStatus();
      _signinStatus = status;
    } catch (_) {
      // The verification already gave us an answer; a status refresh failure
      // should not turn a confirmed sign-in into a failure.
    }
  }

  String _signedMessage(int? days) {
    final suffix = days == null ? '' : '，已连续 $days 天';
    return '今日已签到$suffix';
  }

  Future<bool> _ensureH5Credentials() async {
    if (hasH5Credentials) return true;
    try {
      final client = _http!;
      final pageUri = Uri.parse(h5SigninPageUrl);
      final page = await client.get(
        pageUri,
        headers: const <String, String>{
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36 Zeeho/3.0.6',
          'Accept-Language': 'zh-CN',
        },
      );
      if (page.statusCode < 200 || page.statusCode >= 300) return false;
      final html = utf8.decode(page.bodyBytes, allowMalformed: true);
      final scriptUrl = pickH5AppScriptUrl(html, pageUrl: h5SigninPageUrl);
      if (scriptUrl == null) return false;
      final jsResponse = await client.get(Uri.parse(scriptUrl));
      if (jsResponse.statusCode < 200 || jsResponse.statusCode >= 300) {
        return false;
      }
      final js = utf8.decode(jsResponse.bodyBytes, allowMalformed: true);
      final creds = parseProductionH5Credentials(js);
      if (creds == null) return false;
      _h5AppId = creds.appId;
      _h5AppSecret = creds.appSecret;
      try {
        await _storage.write(key: _kH5AppId, value: creds.appId);
        await _storage.write(key: _kH5AppSecret, value: creds.appSecret);
      } catch (_) {}
      _rebuildApi();
      return true;
    } catch (_) {
      return false;
    }
  }
}
