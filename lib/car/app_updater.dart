import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../diagnostics/test_log.dart';
import 'diagnostic_uploader.dart';

/// State of the in-app N1 updater.
enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  installing,
  error,
}

/// Metadata of the newest APK published on the user's N1.
class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.fileName,
    required this.sha256,
    required this.size,
    required this.notes,
    required this.publishedAt,
  });

  final int versionCode;
  final String versionName;
  final String fileName;
  final String sha256;
  final int size;
  final String notes;
  final String publishedAt;

  String get label =>
      versionName.isEmpty ? '构建 $versionCode' : '$versionName+$versionCode';

  static final RegExp _apkName = RegExp(r'^[A-Za-z0-9._-]+\.apk$');
  static final RegExp _sha256 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Parses `/app/latest`; invalid or incomplete metadata is rejected instead
  /// of installing an unverifiable package.
  static UpdateInfo? tryParse(Object? decoded) {
    if (decoded is! Map) return null;
    final json = Map<String, dynamic>.from(decoded);
    final code = json['versionCode'];
    final sha = json['sha256'];
    final fileName = json['fileName'];
    final size = json['size'];
    if (code is! int || code <= 0) return null;
    if (sha is! String || !_sha256.hasMatch(sha)) return null;
    if (fileName is! String || !_apkName.hasMatch(fileName)) return null;
    if (size is! int || size <= 0) return null;
    final versionName = json['versionName'];
    final notes = json['notes'];
    final publishedAt = json['publishedAt'];
    return UpdateInfo(
      versionCode: code,
      versionName: versionName is String ? versionName.trim() : '',
      fileName: fileName,
      sha256: sha.toLowerCase(),
      size: size,
      notes: notes is String ? notes.trim() : '',
      publishedAt: publishedAt is String ? publishedAt : '',
    );
  }
}

/// Downloads release APKs from the user's N1 and hands them to the Android
/// package installer.
///
/// The endpoint and bearer token reuse the diagnostic-log settings injected at
/// build time. A downloaded APK is accepted only when its size and SHA-256
/// match `/app/latest`; the native installer additionally checks that the APK
/// is newer, has the same package name and is signed by the same release key
/// as the running app. Nothing is installed silently: Android always shows its
/// own confirmation dialog.
class AppUpdater extends ChangeNotifier {
  AppUpdater({
    String? endpoint,
    String? token,
    this.client,
    int versionCodeOverride = 0,
    String versionLabelOverride = '',
    Future<String> Function()? updatesDirectoryResolver,
    Future<String> Function(String path)? apkInstaller,
    Future<bool> Function()? installSettingsOpener,
    this.initialDelay = const Duration(seconds: 5),
  }) : endpoint = (endpoint ?? kDiagnosticUploadEndpoint).trim(),
       token = (token ?? kDiagnosticUploadToken).trim(),
       _currentVersionCode = versionCodeOverride,
       _currentVersionLabel = versionLabelOverride,
       _resolveUpdatesDir = updatesDirectoryResolver,
       _installer = apkInstaller,
       _openInstallSettings = installSettingsOpener;

  final String endpoint;
  final String token;
  final Duration initialDelay;
  final http.Client? client;
  final Future<String> Function()? _resolveUpdatesDir;
  final Future<String> Function(String path)? _installer;
  final Future<bool> Function()? _openInstallSettings;

  static const MethodChannel _channel = MethodChannel('evreadonly/updater');

  http.Client? _runtimeClient;
  Timer? _initialTimer;
  bool _started = false;
  bool _disposed = false;
  int _currentVersionCode;
  String _currentVersionLabel;
  UpdatePhase _phase = UpdatePhase.idle;
  UpdateInfo? _info;
  String _status = '尚未检查';
  double _progress = 0;
  String? _downloadedPath;
  bool _needsInstallPermission = false;
  DateTime? _lastCheckedAt;

  bool get configured => endpoint.isNotEmpty && token.isNotEmpty;
  int get currentVersionCode => _currentVersionCode;
  String get currentVersionLabel => _currentVersionLabel.isEmpty
      ? '构建 $_currentVersionCode'
      : _currentVersionLabel;
  UpdatePhase get phase => _phase;
  UpdateInfo? get info => _info;
  String get status => _status;
  double get progress => _progress;
  bool get needsInstallPermission => _needsInstallPermission;
  bool get hasUpdate =>
      _info != null && _info!.versionCode > _currentVersionCode;
  bool get busy =>
      _phase == UpdatePhase.checking ||
      _phase == UpdatePhase.downloading ||
      _phase == UpdatePhase.installing;
  bool get downloaded =>
      _downloadedPath != null && File(_downloadedPath!).existsSync();

  String get _base => endpoint.endsWith('/')
      ? endpoint.substring(0, endpoint.length - 1)
      : endpoint;
  String get latestUrl => '$_base/app/latest';
  String get downloadUrl => '$_base/app/download';

  /// Resolves the installed version and checks shortly after launch. Safe to
  /// call once; unconfigured builds never touch the network.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (!configured) {
      _status = '未配置更新地址或令牌';
      _phase = UpdatePhase.error;
      _notify();
      return;
    }
    try {
      if (_currentVersionCode == 0) {
        final native = await _channel.invokeMethod<int>('currentVersionCode');
        if (native != null && native > 0) _currentVersionCode = native;
      }
    } catch (_) {
      // Fall back to package_info_plus below when the channel is unavailable.
    }
    if (_currentVersionCode == 0 || _currentVersionLabel.isEmpty) {
      try {
        final info = await PackageInfo.fromPlatform();
        if (_currentVersionLabel.isEmpty) {
          _currentVersionLabel = '${info.version}+${info.buildNumber}';
        }
        if (_currentVersionCode == 0) {
          _currentVersionCode = int.tryParse(info.buildNumber) ?? 0;
        }
      } catch (_) {
        if (_currentVersionLabel.isEmpty) _currentVersionLabel = '当前构建';
      }
    }
    if (_disposed) return;
    _log('更新器就绪：当前 $currentVersionLabel，更新源 ${Uri.parse(latestUrl).host}');
    _status = '等待检查更新';
    _notify();
    _initialTimer = Timer(initialDelay, () {
      unawaited(checkForUpdate());
    });
  }

  /// Fetches `/app/latest` and compares its versionCode with this build.
  /// Automatic calls are debounced; the manual button passes [force].
  Future<void> checkForUpdate({bool force = false}) async {
    if (_disposed) return;
    if (!configured) {
      _status = '未配置更新地址或令牌';
      _phase = UpdatePhase.error;
      _notify();
      return;
    }
    if (_phase == UpdatePhase.checking ||
        _phase == UpdatePhase.downloading ||
        _phase == UpdatePhase.installing) {
      return;
    }
    final now = DateTime.now();
    final last = _lastCheckedAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _lastCheckedAt = now;
    _log('检查更新（当前 $currentVersionLabel）');
    _phase = UpdatePhase.checking;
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
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        _phase = UpdatePhase.upToDate;
        _info = null;
        _status = '已是最新版本（$currentVersionLabel）';
        _log('检查更新：服务器尚未发布任何版本');
        _notify();
        return;
      }
      if (response.statusCode != 200) {
        _phase = UpdatePhase.error;
        _status = '检查更新失败：HTTP ${response.statusCode}';
        _log('检查更新失败：HTTP ${response.statusCode}');
        _notify();
        return;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final info = UpdateInfo.tryParse(decoded);
      if (info == null) {
        _phase = UpdatePhase.error;
        _status = '检查更新失败：服务器返回的版本信息无效';
        _log('检查更新失败：版本信息无效');
        _notify();
        return;
      }
      _info = info;
      if (info.versionCode > _currentVersionCode) {
        _phase = UpdatePhase.available;
        _status = '发现新版本 ${info.label}';
        _log('检查更新：发现新版本 ${info.label}（${info.size} 字节）');
      } else {
        _phase = UpdatePhase.upToDate;
        _status = '已是最新版本（$currentVersionLabel）';
        _log('检查更新：已是最新版本（服务器 ${info.label}）');
      }
    } on TimeoutException {
      _phase = UpdatePhase.error;
      _status = '检查更新失败：超时';
      _log('检查更新失败：超时');
    } catch (_) {
      _phase = UpdatePhase.error;
      _status = '检查更新失败：网络或服务器不可用';
      _log('检查更新失败：网络或服务器不可用');
    }
    _notify();
  }

  /// Downloads the newest APK (if needed), verifies it and opens the Android
  /// installer. If the package was already downloaded, it is installed
  /// directly, which lets the user return from the permission screen and tap
  /// "安装更新" again without downloading 50 MB once more.
  Future<void> downloadAndInstall() async {
    final info = _info;
    if (_disposed ||
        info == null ||
        info.versionCode <= _currentVersionCode ||
        _phase == UpdatePhase.downloading ||
        _phase == UpdatePhase.installing) {
      return;
    }
    final existing = _downloadedPath;
    if (existing != null && File(existing).existsSync()) {
      await _installDownloaded();
      return;
    }
    _phase = UpdatePhase.downloading;
    _progress = 0;
    _needsInstallPermission = false;
    _status = '正在下载 ${info.label}…';
    _log(
      '开始下载更新 ${info.label}（${(info.size / 1048576).toStringAsFixed(1)} MB，SHA-256 已发布）',
    );
    _notify();
    File? target;
    IOSink? sink;
    try {
      final dir = await (_resolveUpdatesDir ?? _defaultUpdatesDir)();
      final directory = Directory(dir);
      await directory.create(recursive: true);
      target = File('${directory.path}/ev-readonly-${info.versionCode}.apk');
      // Remove stale packages, but never the one this run is about to fetch.
      try {
        await for (final entity in directory.list()) {
          if (entity is File &&
              entity.path.endsWith('.apk') &&
              entity.path != target.path) {
            await entity.delete();
          }
        }
      } catch (_) {
        // Leaving an old file behind is harmless; it is never installed.
      }
      final httpClient = client ?? (_runtimeClient ??= http.Client());
      final request = http.Request('GET', Uri.parse(downloadUrl));
      request.headers['Authorization'] = 'Bearer $token';
      final response = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final total =
          response.contentLength != null && response.contentLength! > 0
          ? response.contentLength!
          : info.size;
      sink = target.openWrite();
      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      var received = 0;
      var lastNotifyAt = DateTime.fromMillisecondsSinceEpoch(0);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 30),
      )) {
        if (_disposed) break;
        sink.add(chunk);
        hasher.add(chunk);
        received += chunk.length;
        if (total > 0) {
          _progress = (received / total).clamp(0.0, 1.0).toDouble();
        }
        final now = DateTime.now();
        if (now.difference(lastNotifyAt) > const Duration(milliseconds: 150)) {
          lastNotifyAt = now;
          final progressText = total > 0
              ? '${(100 * _progress).round()}%'
              : '${(received / 1048576).toStringAsFixed(1)} MB';
          _status = '正在下载 ${info.label}… $progressText';
          _notify();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      hasher.close();
      final actual = digestSink.digest?.toString() ?? '';
      if (_disposed) {
        await _deleteQuietly(target);
        return;
      }
      if (received != info.size || actual != info.sha256) {
        await _deleteQuietly(target);
        target = null;
        _phase = UpdatePhase.error;
        _progress = 0;
        _status = '下载校验失败（文件不完整或被篡改），请重试';
        _log(
          '下载校验失败：收到 $received/${info.size} 字节，'
          'SHA-256 ${actual == info.sha256 ? '一致' : '不一致'}',
        );
        _notify();
        return;
      }
      _downloadedPath = target.path;
      _phase = UpdatePhase.downloaded;
      _progress = 1;
      _status = '下载完成，等待安装';
      _log('下载完成并校验通过：${info.label}（$received 字节）');
      _notify();
      await _installDownloaded();
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (target != null) await _deleteQuietly(target);
      _downloadedPath = null;
      _progress = 0;
      _phase = UpdatePhase.error;
      _status = '下载失败：网络或服务器不可用';
      _log('下载失败：${e.runtimeType}');
      _notify();
    }
  }

  Future<void> _installDownloaded() async {
    final path = _downloadedPath;
    if (path == null || !File(path).existsSync()) {
      _downloadedPath = null;
      _phase = UpdatePhase.error;
      _status = '安装包不存在，请重新下载';
      _notify();
      return;
    }
    _phase = UpdatePhase.installing;
    _needsInstallPermission = false;
    _status = '正在打开系统安装器…';
    _notify();
    String result;
    try {
      result = await (_installer ?? _defaultInstaller)(path);
    } catch (_) {
      result = 'channel_error';
    }
    if (_disposed) return;
    _log('调起系统安装器：$result（${_info?.label ?? '未知版本'}）');
    switch (result) {
      case 'started':
        _phase = UpdatePhase.downloaded;
        _status = '已打开系统安装器，请确认安装';
        break;
      case 'permission_required':
        _needsInstallPermission = true;
        _phase = UpdatePhase.downloaded;
        _status = '需要允许本应用安装未知来源应用';
        break;
      case 'signature_mismatch':
      case 'invalid_apk':
      case 'wrong_package':
      case 'invalid_path':
        _phase = UpdatePhase.error;
        _status = '安装包校验失败，已拒绝安装';
        _downloadedPath = null;
        await _deleteQuietly(File(path));
        break;
      case 'not_newer':
        _phase = UpdatePhase.upToDate;
        _status = '安装包版本不高于当前版本';
        break;
      default:
        _phase = UpdatePhase.error;
        _status = '无法打开系统安装器';
        break;
    }
    _notify();
  }

  /// Opens the system "install unknown apps" screen for this app. Used after
  /// [downloadAndInstall] reports that the permission is missing.
  Future<bool> openInstallPermissionSettings() async {
    try {
      return await (_openInstallSettings ?? _defaultOpenInstallSettings)();
    } catch (_) {
      return false;
    }
  }

  Future<String> _defaultUpdatesDir() async {
    final dir = await _channel.invokeMethod<String>('updatesDir');
    if (dir == null || dir.trim().isEmpty) {
      throw StateError('updates directory unavailable');
    }
    await Directory(dir).create(recursive: true);
    return dir;
  }

  Future<String> _defaultInstaller(String path) async {
    final result = await _channel.invokeMethod<String>(
      'installApk',
      <String, Object>{'path': path},
    );
    return result ?? 'channel_error';
  }

  Future<bool> _defaultOpenInstallSettings() async {
    return await _channel.invokeMethod<bool>('openInstallPermissionSettings') ??
        false;
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Update events go into the same local test diary as BLE logs, so a failed
  /// remote update can be diagnosed from the log uploaded to N1. The bearer
  /// token is never written here.
  void _log(String message) {
    try {
      TestLog.instance.add('update', message);
    } catch (_) {
      // Logging must never break the update flow.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _initialTimer?.cancel();
    _initialTimer = null;
    _runtimeClient?.close();
    _runtimeClient = null;
    super.dispose();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}
