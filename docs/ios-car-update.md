# iOS 车机版：应用内检查更新 + 浏览器下载链接

状态：已实现（0.9.2+37 起）。iOS **不能**像 Android 一样在应用内下载并安装 IPA，因此 iOS 的"网络更新"拆成两步：

1. **App 内联网检查**：设置 → 应用更新 → 检查更新。App 用构建时注入的 `EV_LOG_TOKEN` 读取 N1 的 `GET /evlogs/app/ios/latest`，与当前构建号比较；有新版时显示版本号、更新说明和大小。只读元数据，不下载 IPA、不安装、不申请安装权限、不访问 `/app/latest` 或 `/app/download`。
2. **浏览器下载 → 手动导入**：点"打开下载链接"用系统浏览器（Safari）打开一个带随机 key 的 HTTPS 地址并下载 IPA；"复制下载链接"是把同一地址复制到剪贴板。下载完成后用 **iloader / SideStore** 导入安装（和 CI 产出的 IPA 流程相同）。

## N1 端点（evlogs 服务）

| 路径（公网前缀 `/evlogs`） | 鉴权 | 用途 |
|---|---|---|
| `GET /app/ios/latest` | `Authorization: Bearer <EV_LOG_TOKEN>` | 返回 iOS 最新版本元数据，并附加 `downloadUrl` |
| `GET /app/ios/b/<key>` | 无（随机 key 本身即凭证） | 浏览器下载 IPA；`Content-Disposition: attachment` |

`/app/ios/latest` 响应示例（202 响应中的 `downloadUrl` 由服务器根据 `/etc/evlogs/ios-bootstrap` 动态拼出）：

```json
{
  "ok": true,
  "versionCode": 37,
  "versionName": "0.9.2",
  "fileName": "ev-readonly-ios-37.ipa",
  "sha256": "<64 位十六进制>",
  "size": 7794030,
  "notes": "新增 iOS 应用内检查更新与下载链接",
  "publishedAt": "2027-01-02T16:00:00+08:00",
  "downloadUrl": "https://pc.tajiaozaizai.top/evlogs/app/ios/b/<随机 key>"
}
```

- 尚未发布 iOS 版本：`404 {"ok": false, "error": "no ios app published"}`；App 显示"服务器尚未发布 iOS 版本"。
- 未配置 iOS 下载 key：`503`；App 显示"服务器返回的版本信息无效"（不会给出打不开的链接）。
- 元数据里的 `downloadUrl` 必须是 `https://`，否则 App 按无效元数据拒绝。
- 旧 APK 的 `/app/latest`、`/app/download`、`/app/b/<key>` 均保持不变。
- 数据目录：`/var/lib/evlogs/app/ios/latest.json` 与 `/var/lib/evlogs/app/ios/ev-readonly-ios-<versionCode>.ipa`（只保留最新一个 IPA）。
- 下载 key：`/etc/evlogs/ios-bootstrap`（随机 24 字节 hex，root:evlogs 0640，**不打印、不入库**）。key 轮换即让旧下载链接失效；下次发布时按需轮换。

## 客户端行为

- 入口：`CarHomePage` 在 iOS 上创建 `IosUpdateChecker`（`lib/car/ios_update_checker.dart`），只在 iOS 使用；Android 仍走 `AppUpdater`（下载 APK 并交系统安装器）。
- 检查时机：**仅用户点"检查更新"时**发请求（启动时不检查、不轮询）；请求 15 秒超时。
- 状态：未配置（无 token/地址）→ 点击检查更新 → 正在检查 → 已是最新 / 服务器尚未发布 / 发现新版本 x.y.z+code / 检查失败（HTTP、超时、网络、元数据无效）。
- 发现新版：设置页内显示 `_IosUpdateCard`（版本、更新说明、大小、"打开下载链接"、"复制下载链接"）。`launchUrl(..., LaunchMode.externalApplication)` 用系统浏览器打开；打不开时自动复制链接并提示。
- 设置页底部与更新卡片下方明确写："iOS 不能在应用内自动安装更新：在浏览器下载 IPA 后用 iloader / SideStore 导入安装。" 关于页"版本"卡片显示当前 `EV Readonly x.y.z+code`。
- 不显示 token；测试记录/日志里不写下载链接或 token；不上传任何坐标。

## 发布一个新 iOS 版本

1. 推送 `feat/ios-car`（或合并到 `main`）触发 `.github/workflows/ios-unsigned-ipa.yml`；CI 跑 `flutter analyze` + `flutter test`，`flutter build ios --release --no-codesign --dart-define=EV_LOG_TOKEN=${{ secrets.EV_LOG_TOKEN }}`，ad-hoc 签名打包 IPA，artifact 名 `ios-ipa-v<version>`（`version` 取 `pubspec.yaml` 的 `x.y.z+build` 中的 `x.y.z`）。
2. 下载 artifact 并核对版本/哈希（用 `reports/inspect_ipa.py` 或 `unzip` 看 `Info.plist`）。
3. 发布到 N1（开发者电脑上，工作区 `.tools/`）：

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .tools\publish_ev_ios_update.ps1 `
     -Ipa .\reports\ci-artifacts\v0.9.2-37\ev-readonly-v0.9.2.ipa `
     -VersionCode 37 -VersionName 0.9.2 `
     -Notes "本次更新说明（会显示在 App 的更新卡片里）"
   ```

   脚本会：SSH 到 N1（`C:\dev\ev-tools\n1_keys\id_ed25519`）→ 首次自动生成 `/etc/evlogs/ios-bootstrap` → 上传 IPA 与 `latest.json` 到 `/var/lib/evlogs/app/ios/` → 用 token 校验 `/evlogs/app/ios/latest` 的 `versionCode`/`sha256` → 不带 token 下载 `downloadUrl` 并校验 SHA-256。
4. 已安装旧版 App 的用户：设置 → 应用更新 → 检查更新 → 打开下载链接 → Safari 下载 IPA → iloader / SideStore 导入。新版装上后再次检查会显示"已是最新版本"。

## 版本号

- `pubspec.yaml` 的 `x.y.z+code`：`code` 是构建号（用于比较，必须递增）；`x.y.z` 是显示名。0.9.2+37 是首个带应用内检查的 iOS 车机版。
- 发布到 N1 的 `-VersionCode` 必须等于该构建的 `code`。

## 相关文件

- 客户端：`lib/car/ios_update_checker.dart`、`lib/car/car_settings_page.dart`（`_IosUpdateCard`、`_openIosDownload`/`_copyIosDownloadLink`）、`lib/car/car_home_page.dart`、`lib/car/car_app.dart`。
- 测试：`test/car/ios_update_checker_test.dart`、`test/car/ios_update_ui_test.dart`。
- N1 服务与发布工具（工作区 `.tools/`，不在 App 仓库内）：`evlogs_server.py`（`/app/ios/latest`、`/app/ios/b/<key>`）、`publish_ev_ios_update.ps1`、`test_evlogs_server_ios.py`（本地端到端测试）。
- 交接文档：`docs/ios-parallel-development-handoff.md`。
