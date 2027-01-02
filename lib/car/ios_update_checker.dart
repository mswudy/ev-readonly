import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../diagnostics/test_log.dart';
import 'diagnostic_uploader.dart'
    show kDiagnosticUploadEndpoint, kDiagnosticUploadToken;

/// iOS in-app update check only. iOS does not allow an app to download and
/// install its own new IPA, so this checker reads the newest iOS release
/// metadata from the user's N1 and, when a newer build exists, offers a public
/// download link that the browser opens. Installing that IPA stays a manual
/// step in iloader / SideStore. Nothing here installs, downloads the IPA, or
/// asks for any install permission.
enum IosUpdatePhase { idle, checking, upToDate, available, error, unconfigured }

/// Metadata of the newest published iOS build, as served by
/// `GET <endpoint>/app/ios/latest`.
class IosUpdateInfo {
  const IosUpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.notes,
    required this.downloadUrl,
    required this.size,
  });

  final int versionCode;
  final String versionName;
  final String notes;

  /// Public HTTPS link (unguessable bootstrap link) that opens in the browser.
  /// The IPA is never fetched by the app itself.
  final String downloadUrl;

  /// Size in bytes; 0 when the server did not provide it.
  final int size;

  String get label =>
      versionName.isEmpty ? '构建 $versionCode' : '$versionName+$versionCode';

  /// Returns null for malformed metadata, missing versions, or anything that
  /// is not a plain HTTPS download link.
  static IosUpdateInfo? tryParse(Object? decoded) {
    if (decoded is! Map) return null;
    final json = Map<String, dynamic>.from(decoded);
    final code = json['versionCode'];
    if (code is! int || code <= 0) return null;
    final url = json['downloadUrl'];
    if (url is! String) return null;
    final trimmedUrl = url.trim();
    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    final versionName = json['versionName'];
    final notes = json['notes'];
    final size = json['size'];
    return IosUpdateInfo(
      versionCode: code,
      versionName: versionName is String ? versionName.trim() : '',
      notes: notes is String ? notes.trim() : '',
      downloadUrl: trimmedUrl,
      size: size is int ? size : 0,
    );
  }
}

/// Reads the latest iOS release from the user's N1 over HTTPS and compares it
/// with the running build. Manual (user-triggered) checks only; no timer and no
/// network at launch.
class IosUpdateChecker extends ChangeNotifier {
  IosUpdateChecker({
    String? endpoint,
    String? token,
    this.client,
    int versionCodeOverride = 0,
    String versionLabelOverride = '',
    this.timeout = const Duration(seconds: 15),
  }) : endpoint = (endpoint ?? kDiagnosticUploadEndpoint).trim(),
       token = (token ?? kDiagnosticUploadToken).trim(),
       _currentVersionCode = versionCodeOverride,
       _currentVersionLabel = versionLabelOverride.trim();

  final String endpoint;
  final String token;
  final http.Client? client;
  final Duration timeout;

  http.Client? _runtimeClient;
  bool _started = false;
  bool _disposed = false;
  int _currentVersionCode;
  String _currentVersionLabel;
  IosUpdatePhase _phase = IosUpdatePhase.idle;
  String _status = '点击检查更新';
  IosUpdateInfo? _info;

  bool get configured => endpoint.isNotEmpty && token.isNotEmpty;
  IosUpdatePhase get phase => _phase;
  String get status => _status;
  IosUpdateInfo? get info => _info;
  bool get hasUpdate => _phase == IosUpdatePhase.available && _info != null;
  String get currentVersionLabel =>
      _currentVersionLabel.isEmpty ? '当前构建' : _currentVersionLabel;
  String get latestUrl =>
      '${endpoint.endsWith('/') ? endpoint.substring(0, endpoint.length - 1) : endpoint}/app/ios/latest';

  /// Resolves the running build once so the row can show "当前 x.y.z+build".
  /// Makes no network request.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    await _resolveVersion();
    if (_disposed) return;
    _notify();
  }

  Future<void> _resolveVersion() async {
    if (_currentVersionCode > 0 && _currentVersionLabel.isNotEmpty) return;
    try {
      final info = await PackageInfo.fromPlatform();
      if (_currentVersionLabel.isEmpty) {
        _currentVersionLabel = '${info.version}+${info.buildNumber}';
      }
      if (_currentVersionCode == 0) {
        _currentVersionCode = int.tryParse(info.buildNumber) ?? 0;
      }
    } catch (_) {
      // Keep the fallback label; a check can still compare the code if known.
    }
  }

  /// Fetches `<endpoint>/app/ios/latest` with the bearer token. Never follows,
  /// downloads or installs anything from the response.
  Future<void> checkForUpdate() async {
    if (_disposed || _phase == IosUpdatePhase.checking) return;
    if (!configured) {
      _phase = IosUpdatePhase.unconfigured;
      _status = '未配置更新地址或令牌';
      _notify();
      return;
    }
    await _resolveVersion();
    if (_disposed) return;
    _phase = IosUpdatePhase.checking;
    _status = '正在检查更新…';
    _notify();
    try {
      final httpClient = client ?? (_runtimeClient ??= http.Client());
      final response = await httpClient
          .get(
            Uri.parse(latestUrl),
            headers: <String, String>{
              'Authorization': 'Bearer $token',
              'Accept': 'application/json',
            },
          )
          .timeout(timeout);
      if (_disposed) return;
      if (response.statusCode == 404) {
        _info = null;
        _phase = IosUpdatePhase.upToDate;
        _status = '服务器尚未发布 iOS 版本';
        _log('检查更新：服务器尚未发布 iOS 版本');
        _notify();
        return;
      }
      if (response.statusCode != 200) {
        _phase = IosUpdatePhase.error;
        _status = '检查更新失败：HTTP ${response.statusCode}';
        _log(_status);
        _notify();
        return;
      }
      final info = IosUpdateInfo.tryParse(
        jsonDecode(utf8.decode(response.bodyBytes)),
      );
      if (info == null) {
        _phase = IosUpdatePhase.error;
        _status = '检查更新失败：服务器返回的版本信息无效';
        _log(_status);
        _notify();
        return;
      }
      _info = info;
      if (info.versionCode > _currentVersionCode) {
        _phase = IosUpdatePhase.available;
        _status = '发现新版本 ${info.label}';
        _log('检查更新：$_status');
      } else {
        _phase = IosUpdatePhase.upToDate;
        _status = '已是最新版本（$currentVersionLabel）';
        _log('检查更新：$_status');
      }
      _notify();
    } on TimeoutException {
      _phase = IosUpdatePhase.error;
      _status = '检查更新失败：超时';
      _log(_status);
      _notify();
    } catch (_) {
      _phase = IosUpdatePhase.error;
      _status = '检查更新失败：网络或服务器不可用';
      _log(_status);
      _notify();
    }
  }

  /// Test-diary line for the check result. Never includes the token or the
  /// download link (the link carries the random download key).
  void _log(String message) {
    if (_disposed) return;
    TestLog.instance.add('update', message);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _runtimeClient?.close();
    super.dispose();
  }
}
