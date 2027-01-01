import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evreadonly/car/app_updater.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

Map<String, Object> _infoJson({
  int versionCode = 42,
  String versionName = '0.9.2',
  String fileName = 'ev-readonly-42.apk',
  String sha256Hex =
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  int size = 10,
  String notes = '修复 BLE 连接',
}) {
  return <String, Object>{
    'versionCode': versionCode,
    'versionName': versionName,
    'fileName': fileName,
    'sha256': sha256Hex,
    'size': size,
    'notes': notes,
    'publishedAt': '2027-01-01T23:00:00+08:00',
  };
}

http.Response _jsonResponse(Object body, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

void main() {
  test('update metadata rejects malformed or unsafe fields', () {
    expect(UpdateInfo.tryParse(_infoJson()), isNotNull);
    expect(UpdateInfo.tryParse(_infoJson(fileName: '../escaped.apk')), isNull);
    expect(UpdateInfo.tryParse(_infoJson(fileName: 'update.zip')), isNull);
    expect(UpdateInfo.tryParse(_infoJson(sha256Hex: 'not-a-hash')), isNull);
    expect(UpdateInfo.tryParse(_infoJson(size: 0)), isNull);
    expect(UpdateInfo.tryParse(_infoJson(versionCode: 0)), isNull);
    expect(UpdateInfo.tryParse(<String, Object>{}), isNull);
  });

  test('checkForUpdate reports a newer build with bearer auth', () async {
    http.Request? seen;
    final client = MockClient((request) async {
      seen = request;
      return _jsonResponse(_infoJson());
    });
    final updater = AppUpdater(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-token',
      client: client,
      versionCodeOverride: 41,
      versionLabelOverride: '0.9.1+41',
    );
    addTearDown(updater.dispose);

    await updater.checkForUpdate(force: true);

    expect(seen, isNotNull);
    expect(
      seen!.url.toString(),
      'https://pc.tajiaozaizai.top/evlogs/app/latest',
    );
    expect(seen!.headers['Authorization'], 'Bearer test-token');
    expect(updater.hasUpdate, isTrue);
    expect(updater.info!.versionCode, 42);
    expect(updater.phase, UpdatePhase.available);
    expect(updater.status, contains('发现新版本 0.9.2+42'));
  });

  test(
    'checkForUpdate is up to date when server version is not newer',
    () async {
      final client = MockClient(
        (request) async => _jsonResponse(_infoJson(versionCode: 41)),
      );
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-token',
        client: client,
        versionCodeOverride: 41,
        versionLabelOverride: '0.9.1+41',
      );
      addTearDown(updater.dispose);

      await updater.checkForUpdate(force: true);

      expect(updater.hasUpdate, isFalse);
      expect(updater.phase, UpdatePhase.upToDate);
      expect(updater.status, contains('已是最新版本'));
    },
  );

  test(
    'checkForUpdate rejects malformed metadata and reports network errors',
    () async {
      var mode = 'bad';
      final client = MockClient((request) async {
        if (mode == 'bad') {
          return _jsonResponse(_infoJson(sha256Hex: 'bad'));
        }
        throw const SocketException('offline');
      });
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-token',
        client: client,
        versionCodeOverride: 41,
        versionLabelOverride: '0.9.1+41',
      );
      addTearDown(updater.dispose);

      await updater.checkForUpdate(force: true);
      expect(updater.phase, UpdatePhase.error);
      expect(updater.status, contains('版本信息无效'));

      mode = 'offline';
      await updater.checkForUpdate(force: true);
      expect(updater.phase, UpdatePhase.error);
      expect(updater.status, contains('网络或服务器不可用'));
    },
  );

  test('downloads, verifies SHA-256 and opens the installer', () async {
    final bytes = utf8.encode('fake-apk-bytes-for-the-updater-test');
    final digest = sha256.convert(bytes).toString();
    final temp = Directory.systemTemp.createTempSync('ev-updater-test-');
    addTearDown(() => temp.deleteSync(recursive: true));

    var downloads = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/app/latest')) {
        return _jsonResponse(
          _infoJson(
            versionCode: 43,
            sha256Hex: digest,
            size: bytes.length,
            fileName: 'ev-readonly-43.apk',
          ),
        );
      }
      if (request.url.path.endsWith('/app/download')) {
        downloads++;
        expect(request.headers['Authorization'], 'Bearer test-token');
        return http.Response.bytes(bytes, 200);
      }
      return http.Response('not found', 404);
    });

    String? installedPath;
    final updater = AppUpdater(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-token',
      client: client,
      versionCodeOverride: 41,
      versionLabelOverride: '0.9.1+41',
      updatesDirectoryResolver: () async => temp.path,
      apkInstaller: (path) async {
        installedPath = path;
        return 'started';
      },
      initialDelay: Duration.zero,
    );
    addTearDown(updater.dispose);

    await updater.checkForUpdate(force: true);
    expect(updater.hasUpdate, isTrue);
    await updater.downloadAndInstall();

    expect(downloads, 1);
    expect(installedPath, isNotNull);
    expect(File(installedPath!).readAsBytesSync(), bytes);
    expect(installedPath, endsWith('ev-readonly-43.apk'));
    expect(updater.downloaded, isTrue);
    expect(updater.progress, 1);
    expect(updater.phase, UpdatePhase.downloaded);
    expect(updater.status, contains('系统安装器'));
  });

  test(
    'a corrupted download is deleted and never handed to the installer',
    () async {
      final bytes = utf8.encode('fake-apk-bytes');
      final temp = Directory.systemTemp.createTempSync('ev-updater-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/app/latest')) {
          return _jsonResponse(
            _infoJson(
              versionCode: 43,
              // Deliberately a different hash than the downloaded bytes.
              sha256Hex: sha256.convert(utf8.encode('other')).toString(),
              size: bytes.length,
              fileName: 'ev-readonly-43.apk',
            ),
          );
        }
        return http.Response.bytes(bytes, 200);
      });

      var installerCalls = 0;
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-token',
        client: client,
        versionCodeOverride: 41,
        versionLabelOverride: '0.9.1+41',
        updatesDirectoryResolver: () async => temp.path,
        apkInstaller: (path) async {
          installerCalls++;
          return 'started';
        },
      );
      addTearDown(updater.dispose);

      await updater.checkForUpdate(force: true);
      await updater.downloadAndInstall();

      expect(installerCalls, 0);
      expect(updater.phase, UpdatePhase.error);
      expect(updater.status, contains('校验失败'));
      expect(updater.downloaded, isFalse);
      expect(
        temp.listSync().whereType<File>().where((f) => f.path.endsWith('.apk')),
        isEmpty,
      );
    },
  );

  test(
    'install permission flow keeps the download and installs on retry',
    () async {
      final bytes = utf8.encode('fake-apk-bytes');
      final digest = sha256.convert(bytes).toString();
      final temp = Directory.systemTemp.createTempSync('ev-updater-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      var downloads = 0;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/app/latest')) {
          return _jsonResponse(
            _infoJson(
              versionCode: 43,
              sha256Hex: digest,
              size: bytes.length,
              fileName: 'ev-readonly-43.apk',
            ),
          );
        }
        downloads++;
        return http.Response.bytes(bytes, 200);
      });

      var installResult = 'permission_required';
      var installerCalls = 0;
      var openedSettings = 0;
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-token',
        client: client,
        versionCodeOverride: 41,
        versionLabelOverride: '0.9.1+41',
        updatesDirectoryResolver: () async => temp.path,
        apkInstaller: (path) async {
          installerCalls++;
          return installResult;
        },
        installSettingsOpener: () async {
          openedSettings++;
          return true;
        },
      );
      addTearDown(updater.dispose);

      await updater.checkForUpdate(force: true);
      await updater.downloadAndInstall();

      expect(downloads, 1);
      expect(installerCalls, 1);
      expect(updater.needsInstallPermission, isTrue);
      expect(updater.downloaded, isTrue);
      expect(await updater.openInstallPermissionSettings(), isTrue);
      expect(openedSettings, 1);

      // User returns from system settings and taps install again.
      installResult = 'started';
      await updater.downloadAndInstall();

      expect(downloads, 1, reason: 'must reuse the verified download');
      expect(installerCalls, 2);
      expect(updater.needsInstallPermission, isFalse);
      expect(updater.phase, UpdatePhase.downloaded);
      expect(updater.status, contains('系统安装器'));
    },
  );

  test('native installer rejections surface as errors', () async {
    final bytes = utf8.encode('fake-apk-bytes');
    final digest = sha256.convert(bytes).toString();
    final temp = Directory.systemTemp.createTempSync('ev-updater-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/app/latest')) {
        return _jsonResponse(
          _infoJson(
            versionCode: 43,
            sha256Hex: digest,
            size: bytes.length,
            fileName: 'ev-readonly-43.apk',
          ),
        );
      }
      return http.Response.bytes(bytes, 200);
    });
    final updater = AppUpdater(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-token',
      client: client,
      versionCodeOverride: 41,
      versionLabelOverride: '0.9.1+41',
      updatesDirectoryResolver: () async => temp.path,
      apkInstaller: (path) async => 'signature_mismatch',
    );
    addTearDown(updater.dispose);

    await updater.checkForUpdate(force: true);
    await updater.downloadAndInstall();

    expect(updater.phase, UpdatePhase.error);
    expect(updater.status, contains('校验失败'));
    expect(updater.downloaded, isFalse);
  });

  test('unconfigured updater never touches the network', () async {
    var requests = 0;
    final updater = AppUpdater(
      endpoint: '',
      token: '',
      client: MockClient((request) async {
        requests++;
        return http.Response('unexpected', 500);
      }),
    );
    addTearDown(updater.dispose);
    expect(updater.configured, isFalse);

    await updater.start();
    await updater.checkForUpdate(force: true);

    expect(requests, 0);
    expect(updater.phase, UpdatePhase.error);
    expect(updater.status, contains('未配置'));
  });

  test('server 404 means nothing published yet', () async {
    final client = MockClient(
      (request) async => http.Response('{"ok":false}', 404),
    );
    final updater = AppUpdater(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-token',
      client: client,
      versionCodeOverride: 41,
      versionLabelOverride: '0.9.1+41',
    );
    addTearDown(updater.dispose);

    await updater.checkForUpdate(force: true);

    expect(updater.hasUpdate, isFalse);
    expect(updater.phase, UpdatePhase.upToDate);
  });

  test(
    'update events are written to the local test diary without the token',
    () async {
      await TestLog.instance.clear();
      addTearDown(() async => TestLog.instance.clear());
      final client = MockClient(
        (request) async => _jsonResponse(_infoJson(versionCode: 44)),
      );
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'super-secret-token',
        client: client,
        versionCodeOverride: 41,
        versionLabelOverride: '0.9.1+41',
      );
      addTearDown(updater.dispose);

      await updater.checkForUpdate(force: true);

      final log = TestLog.instance.allText;
      expect(log, contains('[update]'));
      expect(log, contains('发现新版本 0.9.2+44'));
      expect(log, isNot(contains('super-secret-token')));
    },
  );
}
