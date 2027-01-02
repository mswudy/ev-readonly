# Android 本地构建环境（Windows）

这台电脑已经装好可用的 Android 构建链，并已实际成功跑通一次本地 release 构建。**新开一个终端**后即可使用，不再依赖 GitHub Actions。

> 重要：Android 的 release 构建必须从**纯 ASCII 路径**的 Git 工作树进行。原仓库路径里的中文用户名会让 AGP 拒绝构建，也会让 Dart AOT snapshotter 读到乱码路径而失败（`Unable to read file: ...app.dill`）。因此 Android 工作树放在 `C:\dev\ev-readonly-android`，不要直接在中文路径的原工作区里跑 `flutter build apk --release`（`flutter test`/`flutter analyze` 在中文路径仍可运行）。

## 已安装的工具链

| 组件 | 位置 / 版本 |
|---|---|
| Android 工作树（`feat/android-port`） | `C:\dev\ev-readonly-android` |
| 原主工作区（`main`，iOS 侧在用） | `C:\Users\上汤芥菜\Documents\deepseek-harness\default-workspace\ev-readonly` |
| Flutter / Dart | `C:\dev\flutter`（Flutter 3.50.4 / Dart 3.14.4） |
| JDK | `C:\dev\jdk-17`（Temurin 17.0.21.1） |
| Android SDK | `C:\dev\android-sdk`（已用 `flutter config --android-sdk` 指向） |
| Pub 缓存 | `C:\dev\pub-cache`（`PUB_CACHE` 已指向这里，避开中文用户名路径） |
| Platform | `platforms;android-36`（Flutter 3.50.4 compileSdk/targetSdk 36）；插件另自动装了 `android-35` |
| Build-Tools | `36.0.0`、`36.1.0`（Flutter 默认选 36.1.0） |
| NDK | `28.2.13676358`（Flutter 3.50.4 默认） |
| Platform-Tools | `37.0.3`（adb） |
| CMake | `3.22.1`（插件构建自动安装） |
| minSdk | 24（Flutter 默认） |
| SDK 许可 | 已全部接受 |

用户环境变量已设置（**重开终端生效**）：

- `JAVA_HOME=C:\dev\jdk-17`
- `ANDROID_HOME=C:\dev\android-sdk`
- `ANDROID_SDK_ROOT=C:\dev\android-sdk`
- `PUB_CACHE=C:\dev\pub-cache`
- `PATH` 前置了 `C:\dev\jdk-17\bin`、`C:\dev\android-sdk\platform-tools`、`C:\dev\android-sdk\cmdline-tools\latest\bin`（Flutter/Git/gh 路径原本已有）

验证：

```powershell
flutter doctor -v
java -version
adb version
```

应看到 `Android toolchain` 为 `[√]`、SDK 36.1.0、JDK 17、All Android licenses accepted，且不再报 “Unable to locate Android SDK”。

## 本地签名（与 GitHub Actions 同一发布密钥）

- 主密钥库：`C:\dev\android-keys\ev-readonly-release.jks`（alias `ev-readonly`，仓库外，**不要提交/外传**）
- 私密配置：`C:\dev\android-keys\ev-readonly-keystore.properties`
- 备份也保留在 `C:\Users\上汤芥菜\.android\ev-readonly-release.jks` 与 `ev-readonly-keystore.properties`（旧路径，未删除）。
- `android/key.properties` 已复制到 `C:\dev\ev-readonly-android\android\` 和原主工作区 `...\ev-readonly\android\`，指向 `C:/dev/android-keys/ev-readonly-release.jks`；该文件被 `.gitignore` 忽略。
- 对应 GitHub Secrets：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
- 证书 SHA-256（公开指纹，可用于核对签名一致性）：`d3036f79705b3d50a0299c5e3c173014325009099fab34434e88bbd3addd78c5`。本地 APK 与 CI APK 已核对为同一证书，并且本地包能直接覆盖安装 CI 包（`adb install -r` 成功）。
- 备份 `ev-readonly-release.jks` + 私密 properties；丢失后新包无法覆盖安装旧包。换新工作树时把两个文件（或 `android/key.properties`）带过去。
- 若 `android/key.properties` 不存在，Gradle 会退回 debug 签名以便编译；debug 签名包不能与正式包互相覆盖升级，不适合长期使用。

## 本地构建

在一个新的 PowerShell 中：

```powershell
cd C:\dev\ev-readonly-android
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define-from-file=C:/dev/android-keys/diag-upload.json
```

`--dart-define-from-file` 会注入诊断日志上传的 N1 令牌。不带这个参数也能构建，但 App 的诊断上传会处于“未配置”状态（不联网、不上传）。已实测通过，产物：

```
build\app\outputs\flutter-apk\app-release.apk
```

当前本地构建（2027-01-02，0.9.1+46，含后胎 110/70-12 → 1402 mm、诊断日志上传到 N1、凌博控制器会话修复、安卓彦阳 BMS 连接调优（+37 起与 iOS 同款：带响应写、不请求高优先级，保留一次 MTU 247）、应用内 N1 更新器及更新事件日志、四页新仪表（总览/电池/电机/行程）、续航修正（BMS 剩余容量寄存器恒 78 Ah 不直接采用）、GPS 辅助（方向/海拔/速度对照/轮周校准参考）、骑行记录（前台自动保存最近 20 条）、BMS RSSI/广播探测/重连退避 3–15s、GPS 状态与无信号诊断、方向切换日志、后台锁屏记录（前台服务+CPU 唤醒锁+通知权限+骑行快照恢复）、控制器 RSSI/广播探测/行程日志、BMS 与 iOS 同款参数对照测试版（带响应写、去掉高优先级请求，保留一次 MTU 247）、诊断设备标签（机型 + Android ID 后 6 位，设置页可查看/复制）、Android 9/10 更新签名校验修复、后台 5 分钟无运动自动停、锁屏本机 GPS（ACCESS_BACKGROUND_LOCATION + location FGS + 本机 JSONL 样本）、凌博相电流按 32 位平方值 + 0x20 标定 iBase 计算（不再推断）、首页 GPS 行（海拔/方向/精度）、高德底图轨迹（flutter_map 8.4.0 + latlong2 0.10.1；显示时 WGS-84→GCJ-02，本机存原始 WGS-84）、今日趋势（功率/母线电流/海拔，1 Hz 本机遥测 JSONL）、骑行历史详情、指标下钻底部面板、全屏横屏仪表、日间高对比、海拔平滑（5 点中值 + EMA，垂直精度差于 40 m 丢弃，界面/轨迹标「约」，指标详情显示海拔来源）与气压计融合（有气压传感器时 GPS 锚定 + 气压相对高度 + 慢修正/重锚/断流回退，无传感器回退 GPS 滤波）、横屏自动进入全屏仪表（骑行页自动旋转到横屏即进入沉浸式全屏座舱，转回竖屏自动退出，关闭后留在横屏分栏仪表，手动全屏按钮仍锁横屏）、BMS/控制器活跃会话掉线后重置重连退避（BMS 从 3 秒、控制器从 1 秒重新开始，不再沿用 15 秒））：`√ Built build\app\outputs\flutter-apk\app-release.apk (53.6MB)`，56,176,510 字节，SHA-256 `8e4370ecb75f8e6fc32e20ff8cef7b51c493af3a3285e072ba609528fa8d3499`。依赖在 +40 的 `geolocator: ^14.2.0` 基础上新增 `flutter_map: ^8.4.0`、`latlong2: ^0.10.1`（sensors_plus 7.1.1 为 +40 已有，+44 使用其自带 `barometerEventStream`，无需新增依赖）。首次构建需要下载 Gradle 9.5.0/依赖，耗时约 2–5 分钟；后续会走缓存。已核对编译后的 `libapp.so` 含上传令牌与更新器文案，且 App 的 `DiagnosticUploader` 已通过真实 HTTPS 上传到 N1 并用 `/evlogs/latest` 读回校验。

### BLE 连接修复记录（2027-01-01 真机日志定位）

- 现象：连接彦阳 BMS 正常时，凌博控制器在日志里只有“启动连接流程”，之后既无“BLE 已连接”也无失败/超时。
- 根因：`EvBleController._canRun` 对所有链路都用 `_isCurrentBms(session)` 校验会话号。BMS 与控制器各自递增自己的 session，只要单独连接/重连过其中一个，两个计数便不再相等，控制器连接循环的 `while (_canRun(...))` 直接不进入，连 `connect()` 都不会调用。
- 修复：拆成 `_canRunBms` / `_canRunController`，各自校验自己的 session；补充控制器连接阶段日志（开始连接 → connect 返回 → 发现 GATT → 认证写入 → 订阅通知）和两条链路的断连原因日志（`DisconnectReason` + `isConnected`）。回归测试见 `test/ble/ble_link_session_guard_test.dart`。
- 该缺陷在 `main` 的共享 BLE 代码中同样存在（iOS 侧也只有两条链路 session 始终相等时才连得上控制器），合并共享代码时不要丢失此修复。

### 彦阳 BMS 安卓链路问题（0.9.1+26 起持续排查）

- 第二次真机日志（N1，22:37 收到，665 行）：控制器修复生效，能稳定连上并持续解析 RPM/母线电压/温度/挡位；彦阳 BMS 能连上并读到数据，但每次只稳定 8–30 秒就出现 `writeCharacteristic 133 GATT_ERROR` / `requestMtu Timed out` / `connect 133`，随后频繁重连失败。
- 对照 iOS 同款车测试日志（`reports/device-test-log.txt`，16:45:58–16:48:35）：同一份轮询代码在 iPhone 上稳定 2 分 37 秒，期间一次 3 秒查询超时后自动恢复，说明协议与轮询节奏本身没问题。
- 安卓日志中 BMS 的 RSSI 只有 -92～-96 dBm（控制器 -75～-83 dBm），且每条查询往返约 1 秒，远慢于 iPhone；同时 `connect(mtu: 247)` 在安卓上会在建链后立刻发起 MTU 交换，`discoverServices` 排在后面。判断是弱信号链路上连接间隔过长 + 过大的 MTU 请求，导致 GATT 操作超时并最终断链。
- 处理：安卓上 BMS 改为 `connect(mtu: null)` 建链 → `requestConnectionPriority(high)`（缩短连接间隔）→ 尽力 `requestMtu(247)`（失败不断链，回退到默认 MTU 由分片重组处理）→ `discoverServices()`。新增日志：BMS 开始连接、connect 返回与当前 MTU、高优先级请求结果、MTU 协商结果、FFE1/FFE2 特征属性。回归检查见 `test/ble/ble_android_bms_tuning_test.dart`。**（2027-01-02 晚 +37 起已改为 iOS 同款参数：带响应写、不请求高优先级、保留一次 MTU 247；本段为 +34 历史记录，详见文末 +37 条目。）**
- 若仍不稳定，下一步备选：只在 BMS 上降低 MTU（如 128）或使用默认 23；BMS 的 FFE2 改用 write-without-response（日志会显示其属性）；错峰建链（先 BMS 后控制器）。

**0.9.1+26 真机复测（N1 收到 22:58:32 的 1148 行日志）：**

- 高优先级请求成功，MTU 协商到 247；BMS 与控制器可同时保持连接，控制器全程数据连续。
- BMS 稳定性明显提升：连续稳定时长从 8–30 秒提高到 37 秒、1 分 28 秒、3 分 26 秒；但每次断链仍是同一条链路：`查询 0x0050 超时（3 秒）` → 约 2 秒后重试写入 `writeCharacteristic 133 GATT_ERROR` → 断开，随后重连约 1 分钟后才恢复。两次断链（22:49:24、22:56:39）后控制器也在 3 秒内报 `LINK_SUPERVISION_TIMEOUT`（其中一次随后自行重连），提示手机侧 BLE 链路整体偶发不稳或骑行环境导致信号进一步衰减；BMS RSSI 仅 -92～-96 dBm 仍是最大风险。
- 0.9.1+27：安卓上 BMS 的 FC03 查询改用 `writeWithoutResponse`（FFE2 同时支持带响应/无响应写，日志已确认），去掉每次查询的 ATT 写响应往返，减少带响应写超时并降低查询超时后重试时在写特征处报 133 的机会（效果待真机验证）；iOS 保持带响应写不变。新增日志“查询写入方式”，回归检查加入 `ble_android_bms_tuning_test.dart`。

说明：

- `android/local.properties` 已写入 `sdk.dir=C:\dev\android-sdk` 与 `flutter.sdk=C:\dev\flutter`。
- `android/gradle.properties` 已设 `android.overridePathCheck=true`（对原中文路径的 AGP 检查；AOT 仍要求 ASCII 路径）。
- 旧版 `workmanager` 的 Android 自动初始化已在 `AndroidManifest.xml` 中禁用（纯车机版不用后台云端签到）；否则 release 混淆后启动会因 `WorkDatabase_Impl` 崩溃。
- 构建输出里 KGP 插件弃用提示与 `cmdline-tools;latest` 位置不一致警告目前不影响成功构建。

## 诊断日志上传（N1）

车机版不接极核云端、不登录账号，但可以把 BLE 测试记录上传到你自己的 N1 用于远程排查：

- 公网入口：`https://pc.tajiaozaizai.top/evlogs`（Caddy `handle_path /evlogs/*` → N1 本机 `127.0.0.1:8091`，只由 `evlogs.service` 处理，不影响远程开机服务）。
- 数据位置：N1 上 `/var/lib/evlogs/android-car/latest.json` 和 `history/*.json`（仅 root / evlogs 可读；服务只监听 loopback）。
- 上传与查看接口都需要 `Authorization: Bearer <token>`；`GET /health` 无需鉴权。
- 令牌文件：`C:\dev\android-keys\evlogs-token.txt`（只在本机，不进仓库）以及 `C:\dev\android-keys\diag-upload.json`（构建时 `--dart-define-from-file` 使用）；GitHub Actions 使用同名 Secrets `EV_LOG_TOKEN`。
- App 在「设置 → 诊断日志上传」中有“自动上传测试记录”开关与“立即上传测试记录”按钮。默认开启自动上传：启动约 4 秒后首传，之后每 20 秒检查一次，有新增日志才上传。网络/服务器不可用时保留本机日志，下个周期再试。日志内容不包含密码、验证码或 token。
- 如不想上传：在 App 里关闭开关，或本地构建时不带 `--dart-define-from-file`。
- 读取最新日志（本机带令牌；不会打印令牌）：

```powershell
$t = (Get-Content C:\dev\android-keys\evlogs-token.txt -Raw).Trim()
Invoke-RestMethod -Uri 'https://pc.tajiaozaizai.top/evlogs/latest?device=android-car' -Headers @{ Authorization = "Bearer $t" } | Select-Object -ExpandProperty log
```

> 诊断上传不是极核云端：不会请求车辆云数据、不会签到，也不上传仪表数据；只有你开启时才会发送测试记录文本。

## 应用内更新（通过 N1，0.9.1+28 起）

在外面测试时不用再连电脑：新包发布到 N1 后，手机上的 App 自己检查、下载并调起系统安装器。

- N1 接口（都在现有 `/evlogs` Caddy 路由下，同一个 Bearer 令牌）：`GET /evlogs/app/latest` 返回最新版本元数据；`GET /evlogs/app/download` 流式下载最新 APK。无令牌 401；未发布时 `app/latest` 返回 404。
- N1 数据：`/var/lib/evlogs/app/latest.json` 与 `ev-readonly-<versionCode>.apk`，只保留最新 APK；目录属主 evlogs。原有日志接口与数据不变。
- App 行为：启动约 5 秒后自动检查，回到前台、进入设置页时也会检查（30 秒防抖）；发现新版本时首页弹出 SnackBar（“去更新”跳到设置）。「设置 → 应用更新」显示当前版本、状态和更新说明，一键“下载并安装”，并有下载进度。首次安装系统会要求允许本 App“安装未知应用”，App 会弹出说明并打开对应系统设置页；返回后再点一次“安装更新”即可（不会重新下载）。
- 校验：Dart 端校验文件大小与 `/app/latest` 的 SHA-256，不符就删除并报错；原生端校验包名、versionCode 必须大于当前版本、签名证书 SHA-256 与当前 App 完全一致，并且 APK 必须位于 App 私有 `files/updates` 目录内，否则拒绝调起安装器。最后仍由安卓系统安装确认弹窗由用户确认，不会静默安装。
- 发布命令（本机执行，会自动校验 aapt2 versionCode、SHA-256，并回读 HTTPS 元数据与下载校验）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\dev\ev-tools\publish_ev_update.ps1 `
  -Apk C:\dev\ev-readonly-android\build\app\outputs\flutter-apk\app-release.apk `
  -VersionCode 32 -VersionName 0.9.1 `
  -NotesFile C:\dev\ev-tools\notes-32.txt
```

说明：`C:\dev\ev-tools\publish_ev_update.ps1` 是工作区 `.tools\publish_ev_update.ps1` 的 ASCII 路径副本（同一逻辑），配 ASCII 路径的 N1 私钥 `C:\dev\ev-tools\n1_keys\id_ed25519`（已用 `icacls` 去掉 Users 权限）。用脚本参数直接传中文 Notes 时，从自动化终端经 `powershell.exe -File` 可能出现编码乱码或中文路径被破坏，所以推荐把更新说明写成 UTF-8 文件用 `-NotesFile` 传入；另外脚本里对 ssh/scp 使用 `$ErrorActionPreference='Continue'` 并显式检查 `$LASTEXITCODE`（Windows PowerShell 会把 ssh 的 stderr 警告当成终止错误）。

- 引导下载（仅用于还没装更新器的旧包，如 0.9.1+26）：N1 `/etc/evlogs/bootstrap-key` 是一个随机 32 字符的下载能力密钥，`GET /evlogs/app/b/<key>` 无需 Bearer 即可下载当前发布的 APK（只返回 APK，不开放日志）；本机密钥在 `C:\dev\android-keys\ev-bootstrap-key.txt`。手机浏览器打开 `https://pc.tajiaozaizai.top/evlogs/app/b/<key>` 即可下载安装一次，装上 0.9.1+28 后就由应用内更新接管。验证完成后已执行 `rm /etc/evlogs/bootstrap-key` 关闭该入口；以后需要引导新设备时再把本机密钥 `scp` 回该路径（属主 root:evlogs，0640）即可。
- 注意：只有已安装 **0.9.1+28 或更高**的包才带更新器，所以 +28 用 adb 或上述引导链接安装一次；之后的新版本都可以通过 N1 更新。手机在家用 Wi-Fi 下无法解析 `pc.tajiaozaizai.top`（日志上传也有同样限制），检查更新/下载请用移动数据；在外面测试时不受影响。
- 发布历史与真机状态：0.9.1+28 是第一个带更新器的版本，已通过 adb 装到手机；+29/+30 为更新器验证/日志版本，随后 +31 上线四页新仪表，+32 修正续航，+33 新增 GPS 辅助与骑行记录，+34 为蓝牙稳定性/诊断改进，+35 新增后台锁屏记录，+36 为外出长测后的诊断增强（控制器 RSSI、广播探测、行程日志），+37 为 BMS 与 iOS 同款参数的对照测试版（带响应写、去掉连接时/周期的高优先级请求，保留一次 MTU 247 协商），+38 增加按手机识别码区分日志的设备标签（机型 + Android ID 后 6 位，读不到回退持久化随机码），+39 修复 Android 9/10 应用内更新误报签名不一致，+40 增加后台 5 分钟无运动自动停与锁屏本机 GPS（仅本机保存、不上传）。**当前 N1 最新版是 0.9.1+40**：已发布并通过下载 SHA 校验；+40 已通过应用内更新装到 nova5z（+39→+40：permission_required 后 started，安装成功），18:22:26 实测 5 分钟无运动自动停生效；18:30 权限为 always 后再次锁屏，18:30:32/18:30:48 后台定位成功，锁屏 GPS 验证通过。+41 修正凌博相电流：按 32 位相电流平方 + 0x20 标定 iBase 计算，去掉“推断”标签；nova5z 真机验证 iBase=494，怠速 0.84A、峰值 178.33A，32 位解析与标定生效。+42 为内部构建（首页 GPS、OSM 底图轨迹、趋势图、历史详情、指标下钻、全屏/高对比），未发布：真机发现 `tile.openstreetmap.org` 在国内网络不可达、底图空白。N1 发布记录（+44）：+43 在 +42 基础上把底图换成高德地图瓦片，并把 WGS-84 轨迹在显示时转换为 GCJ-02（本机保存的仍是 GPS 原始坐标），已发布 N1 并通过公网下载 SHA 校验，adb 装到 nova5z（versionCode 43，安装成功）。+44 增加海拔滤波与气压计融合（有气压计的机型自动启用，nova5z 无气压计按预期回退到 GPS 滤波），已发布 N1 并通过公网下载 SHA 校验；构建后手机未接 USB，尚未在真机安装（等待手机在线更新或 adb 安装）。N1 发布记录（+45）：+45 增加横屏自动进入全屏仪表（骑行页横屏自动沉浸全屏、转回竖屏自动退出、关闭后留在横屏分栏仪表，手动全屏按钮仍锁横屏；生产 `CarApp(autoFullscreenOnLandscape: true)` 默认开，测试可关），并包含 +44 的全部内容；558 项测试通过、analyze 干净，已发布 N1 并通过局域网 SHA 校验；随后已通过 adb 安装到 nova5z（日志确认 21:16 安装 +45、21:29:55 自动进入全屏、21:40:45 转竖屏自动退出）。**当前 N1 最新版是 0.9.1+46**：+46 修复 BMS/控制器“活跃会话掉线后仍沿用 15 秒重连退避”的问题（2027-01-02 21:38 日志：BMS 活跃会话 GATT 133 掉线后等 15 秒才开始重连、约 25 秒才恢复），现在活跃会话掉线时重置连续失败计数，BMS 3 秒、控制器 1 秒后重连，连续连接失败仍按原退避递增；563 项测试通过、analyze 干净；已发布 N1 并通过 HTTPS 应用内下载/局域网 SHA 校验，adb 装到 nova5z（versionCode 46，启动正常、无崩溃）；公网短链 `/ev` 目前 403——N1 的 `/etc/caddy/Caddyfile` 在 21:48 被其它操作改动、已不含该路由（与本次发布无关），应用内更新通道 `https://pc.tajiaozaizai.top/evlogs/app/latest` 正常。+33 真机已验证：首页/电池/电机/行程四页与竖/横屏布局（无溢出）、行程页 GPS 卡片与“开启 GPS 辅助”按钮触发系统定位权限弹窗（已选“确切位置/仅在使用时允许”，室内无卫星信号时显示“等待 GPS 定位…”）、骑行记录卡片与清空入口、设置页 GPS 开关。+31 的续航会因 BMS 剩余容量寄存器恒为 78.0 Ah 而高估到约 122 km（SOC 57% 时）；+32 起改为 SOC × 设计容量为主、剩余容量仅在更小时采用，测试含“78 Ah@57% 不抬高续航”。手机端 OTA 的“下载 APK→系统确认安装”整段仍未在真机走完（家宽 Wi-Fi 的 DNS 无法解析域名、室内蜂窝无服务）；下次在外面有移动数据时，打开 App 应显示“发现新版本 …”，点“去更新”/进入设置“应用更新”→“下载并安装”→允许安装未知应用→系统确认安装即可完成端到端验证。更新事件（检查/下载校验/调起安装器）从 +30 起写入测试记录 `[update]` 并随日志上传到 N1，便于远程排查（`[gps]` 记录 GPS 开启事件，不记录坐标）。
- 长时间真机测试分析（2027-01-02 01:36–02:02，+33，N1 日志 1200 行）：BMS 每次都能连上并读数，稳定时长 18 秒–4 分 25 秒（多次 17–51 秒，三次 3 分 15 秒–4 分 18 秒），掉线原因以 `LINK_SUPERVISION_TIMEOUT`（reason 8）为主，随后重连出现 133/15 秒超时；无证据表明旋转/生命周期停止 BLE（此期间没有背景/前台的额外日志，且 BMS 掉线时控制器仍保持连接），骑行中出现的 11 次 `[update] 检查更新` 推测由焦点/恢复类事件触发。+34 因此：去掉非真实后台恢复的更新检查，诊断上传 20s→60s，BMS 每 20 秒重提高优先级、重连等待 3/6/12/15 秒、记录连接 RSSI，并加入方向切换/标签切换日志供下次对照。
- GPS 分析：+33 骑行期间系统位置请求为 1 秒间隔、权限已授予，但 `dumpsys location` 显示本应用 1 小时 35 分前台请求内收到 0 次定位，GNSS KPI 报告整个开机期间 location reports = 0；说明不是 App 没申请定位，而是这台手机/系统当前没有产出任何 GNSS 定位。+34 增加 GPS 状态/首次定位/等待 15/30/60/120 秒无信号的日志与界面提示；若室外仍无定位，需要用其它 GPS 应用/另一台手机对照确认是否为该机 GPS 硬件/ROM 问题。
- 后台记录实现与真机验证（2027-01-02，0.9.1+35）：CarHomePage 监听 EvBleController，当“后台记录”开启且 BMS/控制器处于连接或重连状态时调用原生 `RideKeepAlive` 启动 `RideKeepAliveService`（`connectedDevice` 前台服务，常驻通知“骑行记录中 / 正在本机记录里程、时速与电耗”），断开/关闭开关时停止，回前台用 `isRunning` 校验并在失败时重试；服务期间持有 `PARTIAL_WAKE_LOCK`（`evreadonly:ride_recording`），`MainActivity.onDestroy` 停止服务避免 Back 退出后残留通知。`EvBleController._onBackground` 在后台记录开启且有 wanted 链路时不再断开 BLE、不清空能量积分（日志“App 进入后台，后台记录中（前台服务保活）”；回前台“App 回到前台，后台记录保持连接”）；关闭开关则恢复原“仅前台”逻辑。`TripComputer` 进行中的骑行每秒快照到 `ev_ride_in_progress`，下次 `start()` 结算符合条件的快照（防止划掉/强杀丢一程；今日累计仍每 5 秒落盘）。真机（+35，versionCode 35，无崩溃）adb 验证：自动连接/点击连接后 `RideKeepAliveService` `isForeground=true`、通知标题“骑行记录中 / 正在本机记录里程、时速与电耗”；按 HOME 后服务保持、日志“App 进入后台，后台记录中（前台服务保活）”、BMS/控制器重连循环继续；锁屏 30 秒（`mWakefulness=Asleep`）服务与唤醒锁保持、重连循环期间多次“开始连接”，回前台“App 回到前台，后台记录保持连接”；设置“后台记录（锁屏/切后台继续）”关→“后台记录服务：已停止”、服务/唤醒锁释放，开→“已启动”并恢复通知；通知权限弹窗允许后正常显示，撤销权限/拒绝后服务仍运行（通知被系统隐藏）；按返回键退出后服务、唤醒锁、通知全部释放。测试：413 项全通过，新增 `test/car/background_recording_test.dart`（服务随后台记录开关/链路需求启停、失败只记一次并回前台重试）、BMS 开关持久化、设置开关与行程文案联动、Kotlin 断言（拒绝通知仍启动、onDestroy 停止、唤醒锁）。限制：后台只保 BLE 与行程；GPS 因“仅在使用时允许”在后台/锁屏不采集；任务被划掉时 `stopWithTask` 会停服务（由快照恢复已符合条件的骑行）；若 App 在息屏状态下被系统启动且未真正进入前台，自动连接不会开始，唤醒回到前台后需手动点一次“连接已选设备”（正常从桌面/最近任务打开不受影响）。
- GPS 复核（2027-01-02 02:0x，+35）：权限 granted（fine/coarse foreground），系统 location_mode=3，`dumpsys location` 显示本应用请求 1 秒 HIGH_ACCURACY 但累计 0 次定位，GNSS KPI 整个开机期间 reports=0；行程页 GPS 卡片持续“等待 GPS 定位…（已等待 30/60/120 秒）”。仍需室外用系统地图/其它 GPS App 对照，确认是否为该机 LineageOS GNSS 问题。
- 外出骑行长测分析（2027-01-02 13:00–13:58，+35，N1 日志 1200 行）：13:00:41 启动（自动连接）→ 13:00:55 进入后台/锁屏 → 13:53:20 回前台，后台记录连续约 52 分 25 秒。期间 `[lifecycle]` 为“App 进入后台，后台记录中（前台服务保活）”，BLE 重试循环与 GPS 健康定时器（15/30/60/120 秒）一直运行，进程/服务未掉；13:57:14–13:58:31 再次锁屏 77 秒期间控制器仍保持连接并持续有数据（证明后台/锁屏本身不会断 BLE，手机在车旁时控制器链路可保持）。但整段骑行中 BMS 与控制器一次都没连上：13:00:41–13:53:50 间 BMS 每约 30 秒尝试一次（15 秒连接超时 + 15 秒退避）全部超时，控制器同样全部超时；首轮 15 秒尝试在进入后台之前就已开始且同样超时。回前台后 13:53:50/13:54:00 才分别连上。连上后 BMS 两次连接 RSSI 仅 -92/-97 dBm，分别维持 34.4 秒与 15.4 秒后以 LINK_SUPERVISION_TIMEOUT/查询超时断开；13:56:58、13:57:45 两次 connect 成功但 discoverServices 超时/断开，之后多次 133。控制器 13:54:00–13:55:08 后于 13:55:24 重连并保持到日志结束。结论：这次没有可记录里程不是后台记录没工作，而是骑行全程手机离两路 BLE 都太远/被遮挡，且 BMS 即便近身也仅 -92～-97 dBm 的边缘信号。待验证：手机放口袋/背包 vs 车把/脚踏；以及“车旁连接后锁屏 5 分钟”的对照。当天 13:00–13:58 日志里没有任何 `[ui] 方向切换`（只有切换标签），无法判断本次是否旋转过手机。
- GPS 结论修正（2027-01-02 13:xx）：本次 52 分钟骑行全程处于后台，App 只持有“仅在使用时允许”的位置权限且前台服务类型不是 location，因此 Android 在后台不会给定位——期间的 15/30/60/120 秒等待日志不能用来判断 GPS 硬件；13:00:41–13:00:55 的前台窗口仅 14 秒（冷启动不够），13:53:20 之后是否仍在室外未知，日志中没有出现过任何“定位成功”。需要一次“室外、App 前台停留 1–2 分钟”的测试，或先用系统地图/其它 GPS App 对照；若其它 App 能定位而本 App 不能，再改原生 GPS_PROVIDER 直连。若需要锁屏后台也记录 GPS，需另加 ACCESS_BACKGROUND_LOCATION（始终允许）并把前台服务声明为 location 类型。
- +36 诊断增强（2027-01-02）：控制器连接时/每 60 秒记录 RSSI（异步，不占 3 秒首帧窗口）；BMS 周期 RSSI 改为异步不阻塞轮询；BMS/控制器连续 4 次失败后每 150 秒做一次 4 秒广播探测，日志 `广播探测：彦阳 …；控制器 …`（广播 RSSI 或“未发现广播”，用于区分设备不在范围/未广播与 GATT 连接被拒；手动扫描时跳过）；TripComputer 新增 `[trip]` 日志（会话开始时今日累计/历史条数、保存骑行、恢复上次未结算骑行、重置本次/今日、清空记录）。414 项测试通过、analyze 干净；+36 已发布 N1（53,925,117 字节，SHA-256 `a88dcccab7d6519aaaed7b5837550c801cd8172306d513830d7a25e1208c92fc`），发布时手机未连接 adb，需在手机有移动数据时用应用内更新安装。
- BMS 与 iOS 同款参数对照（2027-01-02 16:xx，+37）：查看 iOS 日志（N1 `device=ios-car`，0.9.2+37，1200 行）发现 1/1 18:58:10–19:18:06 前台约 20 分钟 BMS+控制器连续数据（BMS 最大断档 15.7 秒、控制器 4.2 秒；19:18 是 App 进后台主动停止，不是 BMS 掉线；19:18:16 有一次 writeCharacteristic 5 秒超时）；同一时段 Android 同位置（车把）前台测试 BMS 多则几十秒到 4 分钟就掉（RSSI -92～-99 dBm）。+37 因此把 Android BMS 改为带响应写、删除连接时/每 20 秒的 `requestConnectionPriority(high)` 请求，保留一次尽力 `requestMtu(247)`（iOS 自动协商大 MTU；Android 不请求会把每帧拆成更多小包）以及 RSSI/广播探测。测试 414 项全过、analyze 干净；已 adb 安装到手机（versionCode 37，无崩溃，日志确认“与 iOS 同款：带响应写、不请求高优先级”已生效）并发布 N1（53,925,117 字节，SHA-256 `a88dcccab7d6519aaaed7b5837550c801cd8172306d513830d7a25e1208c92fc`）；短链 `https://pc.tajiaozaizai.top/ev` 与局域网 `http://192.168.5.242:8080/ev.apk` 均指向 +37（临时，约 6 小时自动清理）。对照方法：同一台手机放车把、App 前台，等 BMS/控制器连上后骑约 20 分钟（或停车通电 20 分钟）后上传日志；看 BMS 会话时长、掉线原因、查询超时。若 +37 明显更稳就保留；若不改善，下一版回退并继续排查手机/LineageOS 蓝牙栈或 BMS 天线/位置。注意：iOS 的 20 分钟稳定会话来自旧极核云版（前台），iOS 车机版 0.9.2+37 当日日志两路均未连上（广播探测未发现广播）、且仍出现 Android 风格“前台服务保活”文案与无 `[trip]` 日志，iOS 原生后台（M2）尚未完成；iPhone GPS 正常（±6–35 m）而 Android 手机 GNSS 整机 0 次定位，GPS 问题指向 Android 手机/ROM。
- 按手机识别码区分日志设备（2027-01-02 17:xx，+38）：上传 payload 的 `device` 不再固定为 `android-car`，改为 `android-car-<机型>-<Android ID 后 6 位>`（如 `android-car-M2010J19SG-567890`）。机型取自 `Build.MODEL`，后缀取自 `Settings.Secure.ANDROID_ID` 后 6 位（Android 8+ 在应用签名范围内稳定，重装不变）；Kotlin 通过已有 `evreadonly/diagnostics` 通道新增 `deviceIdentity` 方法返回 androidId/model/manufacturer/sdkInt。Dart 端优先使用手机标识并持久化到 `ev_diag_device_code`；读不到时回退到首次生成的 4 位随机码（同样持久化）。设置 → 诊断日志上传新增“本机设备码”行，显示当前标签并支持点击复制。服务端 `DEVICE_RE` 允许 `[A-Za-z0-9][A-Za-z0-9._-]{0,39}`，因此该格式可被 `/evlogs/list`、`/evlogs/latest?device=...` 直接区分。旧 +37 及更早日志仍在 `android-car` 下；+38 起每台手机各自成桶。测试 416 项全过、analyze 干净；+38 已发布 N1（53,941,573 字节，SHA-256 `b52188c98b83870d38eb7e575bb1ff7936a7ccd673b59604dbe6dd70c57e8c0d`），短链 `https://pc.tajiaozaizai.top/ev` 与局域网 `http://192.168.5.242:8080/ev.apk` 均指向 +38（临时，约 6 小时自动清理）。+38 构建后主力机 adb 离线，尚未 adb 安装；需在手机上用应用内更新安装。BMS 参数与 +37 相同，对照测试仍待 BMS 可见时进行。
- 修复 Android 9/10 应用内更新误报签名不一致（2027-01-02 17:xx，+39）：nova5z（分辨率 360×739，Android 9/10）在 +37 上点“下载并安装”+38，N1 日志显示“下载完成并校验通过：0.9.1+38（53941573 字节）”后“调起系统安装器：signature_mismatch”，界面只有下载状态、没有安装弹窗。核对 N1 与本地的 +37/+38/+39 APK：签名证书均为 SHA-256 `d3036f79705b3d50a0299c5e3c173014325009099fab34434e88bbd3addd78c5`（DN 相同），问题在 `MainActivity.installApk` 的证书读取。Android 9/10 的 `getPackageArchiveInfo` 只有请求 `GET_SIGNATURES` 时才会解析未安装 APK 的证书（Android 11+ 才接受 `GET_SIGNING_CERTIFICATES`），旧代码只请求后者导致 `archiveCerts` 为空而误判。修复：API ≥ P 同时请求 `GET_SIGNING_CERTIFICATES | GET_SIGNATURES`；`signingCertSha256` 在 `signingInfo` 为空时回退到 `PackageInfo.signatures`。测试 416 项全过、analyze 干净；+39 已发布 N1（53,941,577 字节，SHA-256 `13a6a0106ed7da1575d41593d3623c90e41768b8f9c060f55e2014485e2f757d`），短链 `https://pc.tajiaozaizai.top/ev` 与局域网 `http://192.168.5.242:8080/ev.apk` 均指向 +39（临时，约 6 小时自动清理）。因为 nova5z 上旧版仍带旧校验逻辑，需要通过浏览器下载 +39 后到“文件管理 → 下载”点 APK 手动安装一次（签名一致，无需卸载，数据保留）；装上 +39 后后续应用内更新可正常调起系统安装器。
- nova5z 真机对照（2027-01-02 17:28–17:34，+39，N1 `device=android-car-SPN-AL00-606e21`，917 行；含安装前 17:05–17:27 的旧记录）：新设备标签已生效（SPN-AL00 + Android ID 后 6 位 606e21）。+39 手动安装后，17:28:45 BMS 连接成功（连接 RSSI -82 dBm）；到日志结束 17:34:24 保持 **338.0 秒（5 分 38 秒）** 未断开，BMS 数据 101 条、最大间隔 12.1 秒（17:29:31→17:29:43）；仅 17:33:12 一次 `0x0050` 查询超时后恢复。期间 17:33:08–17:33:21 出现 12.8A→0A 的放电脉冲，仍保持连接。控制器 17:29:07 起稳定 315.7 秒、最大间隔 2.7 秒，RSSI -46～-56 dBm。安装前 +37 在 nova5z 上 17:26:21–17:27:01 仅 40 秒后因 `writeCharacteristic` GATT_ERROR 断开。对比主手机（+37，旧 `android-car`）同一时段 BMS RSSI -92～-99 dBm 且 15 秒超时，nova5z 的 BMS RSSI 为 -67～-88 dBm；nova5z GPS 43 次定位成功（±30 m），主手机 0 次。结论：+39 没有改 BMS 参数，改善更可能来自 nova5z 的蓝牙/天线与更好的信号；BMS 在 nova5z 上已能稳定超过 5 分钟，但尚未达到 20 分钟长测，继续用前台 20 分钟验证。
- nova5z 20 分钟长测（2027-01-02 17:28–17:57，+39，N1 同一 `device=android-car-SPN-AL00-606e21`；本次 1200 行覆盖 17:34:19–17:57:47，与上一文件重叠约 5 秒）：BMS 与控制器全程无“连接中断”。BMS 从 17:28:45 连到 17:57:47，连续 **29 分 02 秒（1742 秒）**；本次窗口 BMS 数据 403 条、平均 3.5 秒/条、最大断档 **15.7 秒**（17:34:48→17:35:04）；期间 17:49:13 一次 `0x0050` 查询超时后恢复（前段 17:33:12 另一次）。控制器 17:29:07 起连续 **28 分 40 秒（1720 秒）**；本次窗口 657 条、最大断档 3.3 秒（17:49:13→17:49:16），RSSI -45～-50 dBm。BMS 连接中 RSSI -67～-88 dBm（多数 -73～-84 dBm）。GPS 本次 90 次定位全部成功、精度 ±5 m、海拔 21 m。本次窗口没有 lifecycle/后台行，是前台测试；BMS 表现与旧 iOS 前台 20 分钟（最大断档 15.7 秒、2 次查询超时）同量级，且在 nova5z 上已连续 29 分钟不掉线。结论：+37/+39 的 iOS 同款 BMS 参数在 nova5z 上经前台约 29 分钟验证可行；主力机低 RSSI/无 GNSS 仍指向手机/ROM/天线问题；后台锁屏测试需另行验证。
- 后台 5 分钟无运动自动停 + 锁屏本机 GPS（2027-01-02 18:xx，+40）：后台记录开启且 BMS/控制器仍有连接需求时，每 5 秒用控制器速度（>0.5 km/h）、GPS 速度（>1.0 km/h）和加速度计（sensors_plus 7.1.1，低通重力向量的显著偏差）判断是否仍在运动；连续 5 分钟无运动信号则自动停后台记录服务、断开 BLE 采集并暂停 GPS 流，日志“后台记录自动停止：5 分钟无运动（回前台后继续）”；无最长记录时长上限；回前台自动解除暂停、重连并恢复 GPS。锁屏 GPS 新增 `ACCESS_BACKGROUND_LOCATION`、`FOREGROUND_SERVICE_LOCATION`，`RideKeepAliveService` 的 `foregroundServiceType` 为 `connectedDevice|location`，Dart 按 GPS 已启用且有定位权限决定 `withLocation`；每次定位写入本机 Documents 的 `ev-readonly-gps-YYYY-MM-DD.jsonl`（时间/经纬度/速度/方向/海拔/精度），不上传、不写 TestLog；GPS 权限为“仅使用时”时，设置与 GPS 卡片显示“允许始终定位（锁屏记录 GPS）”入口，需在系统设置改为“始终允许”。新增测试 `background_recording_guard_test.dart`、`gps_track_test.dart`、`gps_service_test.dart`、`motion_detector_test.dart`，并扩展 `background_recording_test.dart`（5 分钟自动停/回前台恢复）、`android_platform_test.dart`（权限/服务类型/withLocation 桥接）；430 项测试全过、analyze 干净。+40 已发布 N1（53,974,481 字节，SHA-256 `9b0afc0e2dde10eaf5c770208ad80b8352a258957ab72902c776a72c4737b259`），短链 `https://pc.tajiaozaizai.top/ev` 与局域网 `http://192.168.5.242:8080/ev.apk` 均指向 +40（临时，约 6 小时自动清理）。**真机验证（2027-01-02 18:16–18:22，nova5z）**：应用内更新 +39→+40 成功（18:16:00 下载校验通过后 permission_required，18:16:07 调起系统安装器 started）；18:17:16 进入后台，BMS/控制器保持到 18:22:26 无断开（后台窗口 BMS 数据 88 条、最大间隔 15.2 秒；控制器 146 条、最大间隔 2.7 秒）；18:22:26 准确触发“后台记录自动停止：5 分钟无运动（回前台后继续）”，后台服务已停止、GPS 状态 waiting→off。锁屏 GPS：18:17:30–18:20:03 在后台收到多次“定位成功”；18:20:16 的 active→waiting 是定位信号丢失，不是权限被拒。18:16:26 的 whileInUse 是更新后首次启动时读到的旧值；18:30:09 回到前台后权限重读为 always（随后 18:30:15/16 切换 GPS 与后台记录，18:30:22 再次锁屏，18:30:32 与 18:30:48 后台仍有“定位成功”）。18:30:09 同时出现“后台记录自动停已解除（回前台继续）”，BMS/控制器 2 秒内重连，进一步验证自动停后的回前台恢复。**18:57 通过 adb 拉取本机 `ev-readonly-gps-2027-01-02.jsonl` 核对**：1751 条有效样本、0 条坏行，字段 `time/latitude/longitude/speedKmh/headingDeg/altitudeM/accuracyM` 全部存在；锁屏/后台窗口样本数：18:17:16–18:22:26 为 158 条、18:30:22–18:31:31 为 66 条、18:42:43–18:50:09 为 407 条、18:50:09–18:53:25 为 189 条、18:53:33–18:57:14 为 220 条（多数窗口最大间隔 2–3 秒；+41 启动时一次 13 秒间隔）。最大缺口 607 秒（18:20:03→18:30:10），对应 18:20:16 定位信号丢失、18:22:26 自动停、18:30:09 回前台恢复。测试日志中没有出现任何样本的坐标前缀，确认位置未进入 TestLog/上传链路。BMS 参数与 +39 相同。
- nova5z +39 锁屏测试（2027-01-02 18:00–18:12，N1 同一设备，1200 行）：18:01:39 App 进入后台/锁屏后，BMS（18:01:32 连上；RSSI 起始 -106 dBm，随后 -78～-83 dBm）与控制器（18:01:35 起）保持到 18:12:43 未再断开；BMS 最大断档 16.0 秒（18:09:01→18:09:17），控制器无大断档。GPS 最后一次“定位成功”为 18:01:46，之后只剩等待 15/30/60/120 秒日志，未再收到定位——符合 +39 没有 `ACCESS_BACKGROUND_LOCATION` / `location` 前台服务类型的预期；+40 正是补充这一点。+39 后台 BLE 约 11 分钟保持不断，说明锁屏/后台保活有效；+40 待安装后验证锁屏 GPS 与 5 分钟自动停。
- 凌博相电流改为控制器原始数据（2027-01-02 18:xx，+41）：旧代码只读取 0x22 实时帧 payload 2..3 的 16 位并直接 `sqrt`，页面/日志标“相电流（推断）”，这是不准确的。按 NinebotDash 凌博驱动：payload 2..5 是 32 位相电流平方 `raw32`，相电流 = `sqrt(raw32) × iBase / 1024`；`iBase` 来自连接时 0x20 标定回复 payload 0..1（u16，LE；不可信时尝试 BE；默认 512）。现在 `_onControllerNotification` 识别 0x60/0x20 标定回复并记录 `标定帧（0x20）：相电流基准=…，相电压基准=…`，0x22 用保存的 `iBase` 计算，范围 0–3200A；页面和日志不再显示“（推断）”。测试 432 项全过、analyze 干净；+41 已发布 N1（54,040,021 字节，SHA-256 `4425771eb3c759c2512bf62619d1400d8f86f7292be6922cbc557429340bd9ed`），短链 `https://pc.tajiaozaizai.top/ev` 与局域网 `http://192.168.5.242:8080/ev.apk` 均指向 +41（临时，约 6 小时自动清理）。**真机验证（2027-01-02 18:42–18:50，nova5z）**：+41 已通过应用内更新安装（18:42:32 启动 0.9.1+41）；18:42:36 日志出现“标定帧（0x20）：相电流基准=494，相电压基准=7200”；之后日志相电流不再带“（推断）”。怠速 0.84A，加速/起步时可见 43.82A、111.43A、136.93A、152.72A、178.33A 等值，随母线电流和 RPM 变化；按 iBase=494 反推 178.33A 对应 raw32≈136,700（超过 16 位），证明 32 位解析与 0x20 标定生效。峰值与母线电流/相电流比例合理（如 18:48:03 母线 60.46A、相电流 152.72A）。




- 车机仪表大版本 +43（2027-01-02 19:xx）：首页总览在车速小字行下新增 GPS 行（`lib/car/gps_quick_row.dart`：海拔/方向/精度，关闭或等待时为 `--`）；行程页在今日卡与预计续航卡之间新增“最近轨迹”（`lib/car/ride_track.dart` 按 >5 分钟间隔切段，`lib/car/gps_track.dart` 按本地日文件 `loadDay/loadRange`，`lib/car/track_map.dart` 用 flutter_map 画底图/折线/起终/当前点，`lib/car/ride_track_page.dart` 为可拖动缩放的全屏轨迹页）与“今日趋势”（`lib/car/telemetry_history.dart` 1 Hz 采样并写 Documents `ev-readonly-telemetry-YYYY-MM-DD.jsonl`，`lib/car/trend_charts.dart` 纯 CustomPainter 画功率/母线电流/海拔三条迷你折线并标最小/最大值）；骑行记录每条可点进 `lib/car/ride_history_detail_page.dart`（汇总 + 该时段轨迹地图 + 该时段趋势，空数据分开说明）；总览/电池/电机页指标卡可点开 `lib/car/metric_detail_sheet.dart`（连接与协议、电池、控制器/电机、GPS，不显示密码/token/坐标）；首页状态条右上角全屏按钮进入 `lib/car/fullscreen_dashboard.dart`（横屏三列、immersiveSticky，返回恢复竖屏与系统栏），`lib/car/high_contrast.dart` + `lib/car/car_theme_controller.dart` 提供设置 → 显示 → 日间高对比（persist `ev_high_contrast`）。**底图选型**：先用 OSM 瓦片构建 +42，nova5z 真机（无 SIM、Wi-Fi 在线，百度可达）上底图只有网格；手机浏览器逐源测试：OSM 不可达、Carto 返回“API KEY REQUIRED”，Amap `wprd01/webrd01` style 6/7/8 均正常返回 256×256 瓦片，故 +43 改用高德 `wprd01.is.autonavi.com/appmaptile?...style=7`，并新增 `lib/car/china_coords.dart`（WGS-84→GCJ-02，境外坐标不变，仅显示转换，文件/内存样本仍为 WGS-84）；`track_map_test.dart` 断言折线/标记/相机坐标等于转换后的 GCJ-02、URL 为高德、署名“© 高德地图”，`china_coords_test.dart` 用 4 组参考向量 + 境外不变 + 深圳偏移量 200–800 m 校验。**真机验证（2027-01-02 19:42–19:45，nova5z SPN-AL00，versionCode 43）**：首页 GPS 行显示“海拔 29 m · 东北 43° · 精度 ±5 m”；指标下钻面板正常；行程页高德底图瓦片加载（可见“观兴市场/皇帝酒店”等中文地名与道路，轨迹折线贴合道路，起点/当前点标记，署名 © 高德地图；轨迹点 4257、时长 1h13m、海拔 −4–37 m）；“大图”进入“骑行轨迹”页（交互地图、轨迹概览：4275 点、1h14m、−4–37 m、GPS 里程 1.93 km）；骑行记录进入“骑行详情”（汇总 0.95 km/3 分、该时段轨迹地图、趋势空态“这次骑行没有趋势数据”，因为该次骑行早于遥测记录上线）；全屏仪表横屏沉浸正常、返回后恢复 1080×2340 竖屏与系统栏；设置 → 显示 → 日间高对比开启后纯白底黑粗字，关闭后恢复常规主题；全流程无 `FATAL EXCEPTION`。**已知未覆盖/未做**：本次真机未连接 BMS/控制器，功率/母线电流曲线按空态验证，有数据路径由 `telemetry_history_test.dart`/`trend_charts_test.dart`/`ride_history_detail_page_test.dart` 覆盖；未接导航 SDK，无转弯/路线规划；高德底图使用网页瓦片端点（非官方 SDK，无 key），仅做本机轨迹展示，需要联网；全屏 `SystemChrome` 在 Android 15/16 可能只隐藏状态栏（已 try/catch 与返回恢复）。测试：536 项全过、`flutter analyze` 无问题；+43 已发布 N1（`notes-43.txt`，56,160,126 字节，SHA-256 `8b9143603c799a603cbf7c44edcc81cae3b6cd783ec766daa93a9432a4ee2f56`），应用内 `/evlogs/app/latest` 与下载、短链 `https://pc.tajiaozaizai.top/ev`、局域网 `http://192.168.5.242:8080/ev.apk`、N1 文件四方 SHA 一致（`shortdl/ev.apk` → `ev-readonly-43.apk`）。

- +43 长测日志观察（2027-01-02 20:20–20:30，N1 上传的 TestLog，nova5z）：控制器与 BMS 在 20:20:15–20:26:36 的运动段内全程有数据（日志可见样本：控制器最大 RPM 300、母线峰值 29.7 A × 75.83 V ≈ 2.25 kW、相电流峰值 104 A、控制器/电机温度最高 31/25 ℃、挡位 3、故障 0；BMS SOC 50→49%、总压 78.6→77.8 V、最大放电 27.2 A、单体 3.209–3.277 V、告警 0、当日实测 61.65→135.38 Wh）。20:27:51/20:27:59 BMS 查询 0x0001/0x0050 超时，20:28:01 `writeCharacteristic` GATT 133 断开、20:28:16 重连（+26 起跟踪的老问题，控制器未受影响）。20:22:40 短暂切后台 3 秒，连接/GPS 保持。更新检查在 20:22:43/20:26:48/20:27:25 报“网络或服务器不可用”，但同分钟日志上传正常，属瞬时网络问题。日志为 1200 行环形缓冲，20:20:31→20:27:40 无上传期间丢了一批行，所以峰值/计数只是可见样本的下界。20:30:31 时该次骑行仍未写入历史：行程要静止满 3 分钟（`_idleFinishSeconds = 180`）才保存，而 20:30:19 又有速度；遥测/轨迹 JSONL 只在本机，手机未接 USB 暂未拉取。
- 海拔更稳：GPS 海拔滤波 + 气压计兼容融合（2027-01-02 20:xx，+44）：问题——海拔原先直接取定位器原始值（且是 WGS-84 椭球高），骑行日志出现 −36~17 m 的尖刺（实时/轨迹/趋势都受影响）。新增 `lib/car/altitude_fusion.dart`：GPS 用 5 点滑动中值剔除单点跳变 + EMA 0.4 平滑；定位器报告了 `hasAltitudeAccuracy` 且垂直精度 > 40 m 的样本直接丢弃、保持上一次估计。`GpsService` 改为把融合结果写入 `_altitudeM`、`GpsSample.altitudeM` 与遥测 `altitudeProvider`，经纬度仍为原始 WGS-84；`altitudeText` 改为「约 xx m」，轨迹卡片/轨迹大页海拔范围改为「约 a–b m」，指标详情 GPS 区新增「海拔来源」（气压计（GPS 校准）/ GPS 滤波）。气压计直接使用 `sensors_plus 7.1.1` 自带 `barometerEventStream(SensorInterval.normalInterval)`（未新增依赖），`GpsService(useBarometer: true, pressureStream: ...)` 由 `CarHomePage` 开启、测试可注入压力流；无传感器机型 sensors_plus 会发 `NO_SENSOR` 错误，`GpsService` 捕获后记一次「气压计不可用（无气压传感器），海拔使用 GPS 滤波」并回退 GPS 滤波（不崩溃）。融合算法：首个气压读数用滤波后的 GPS 海拔做绝对锚点（无 GPS 时先记住气压，首个定位后校准）；之后按 ISA 公式 `44330.77 × (1 − (p/p0)^0.190263)` 由气压变化得相对高度（实测 1000→995 hPa 约 +42.3 m、→900 hPa 约 +879.8 m），EMA 0.25 平滑；每次 GPS 只按 2% 增益把气压高度缓慢拉回 GPS 基准；连续 5 次 GPS 与气压差 > 80 m 时重新锚定；单次气压读数跳变 > 30 m 丢弃；气压 > 15 s 无读数回退 GPS 并待恢复后重锚（`reset()` 清空全部状态，停 GPS/后台自动停/销毁时调用）。测试：新增 `test/car/altitude_fusion_test.dart` 15 项（尖刺中值剔除、垂直精度丢弃、稳定爬升跟随、气压升/降、气压异常跳变丢弃、慢修正、持续大偏差重锚、断流回退与重锚、先气压后 GPS 校准、非法值、reset、ISA 公式），`gps_service_test.dart` 新增 4 项（GPS 尖刺不入库且不影响显示、垂直精度差忽略、注入气压流驱动海拔到「约 63 m」、无气压传感器 NO_SENSOR 回退并只记一次日志；tearDown 增加 `store.loadDay(now)` 等写入队列落盘，修复 Windows 删除临时目录的偶发占用失败），`metric_detail_sheet_test.dart` 更新为「约 21 m」并断言「海拔来源」「GPS 滤波」。全量 **555 项**测试通过、`flutter analyze` 无问题。注意：旧样本不会回溯修正（当天已有 JSONL 仍含原始海拔，+44 之后新写入的才平滑）。构建 `0.9.1+44`（56,176,510 字节，SHA-256 `388d3dd3618934ecc4f1895fc481de90396fb07fa692d386e6d8daf0cefa7d8b`）并已发布 N1（`notes-44.txt`，公网 `/evlogs/app/latest` 与下载、短链 `https://pc.tajiaozaizai.top/ev`、局域网 `http://192.168.5.242:8080/ev.apk`、N1 文件哈希一致，`shortdl/ev.apk` → `ev-readonly-44.apk`）。**真机状态**：构建时手机已拔掉（adb 无设备），+44 尚未安装到 nova5z；nova5z 无气压计（系统报 NO_SENSOR），真机只能验证 GPS 滤波、「约」标注与海拔来源文案，气压计融合路径由注入流的自动化测试覆盖。

- 横屏自动全屏（2027-01-02 21:xx，+45）：用户反馈“横屏的时候应该是要自动变成全屏”。实现：`CarApp` 新增 `autoFullscreenOnLandscape`（默认 `true`，生产开启）→ `CarHomePage` → `CarDashboardPage(autoFullscreenOnLandscape, isActive)`；`CarDashboardPage._syncAutoFullscreen(landscape)` 在 `LayoutBuilder` 内、按当前约束判断横屏：仅当骑行页可见（`isActive`，设置页在 IndexedStack 里常驻所以必须判断）、应用处于 resumed、处于横屏、本横屏会话未处理过且没有已打开的全屏路由时，把 `_autoFullscreenShown=true` 并 post-frame `Navigator.push(FullscreenDashboardPage(lockOrientation: false, autoExitOnPortrait: true))`；非横屏时重置 `_autoFullscreenShown=false`。`FullscreenDashboardPage` 新增 `lockOrientation`（默认 `true`，手动全屏按钮仍锁横屏）与 `autoExitOnPortrait`（默认 `false`）：自动模式不锁方向但仍 `immersiveSticky`，`build` 中检测到 `MediaQuery.orientation == portrait` 时 post-frame `Navigator.maybePop` 自动退出；dispose 照旧恢复全部方向 + `edgeToEdge`。`_openFullscreen({auto})` 用 `_fullscreenRouteOpen` 防重入、`.whenComplete` 复位；自动进入/转竖屏退出写 TestLog `[ui]`（“横屏自动进入全屏仪表”“转回竖屏，自动退出全屏仪表”）。行为：骑行页横屏自动进全屏；点左上角关闭或返回则回到普通横屏分栏仪表（总览/电池/电机/行程标签与设置可用），本横屏会话不再自动弹回，避免想用横屏页面时反复被弹；转回竖屏后再转横屏会再次自动进入；竖屏点右上角按钮仍是手动全屏（强制横屏 + 沉浸，返回恢复）；设置页/后台不触发。测试：`car_mode_test` 原横屏用例改为“横屏自动进入全屏 → 关闭后回到横屏分栏仪表”，新增“竖屏→横屏自动进入全屏→转回竖屏自动退出”；`fullscreen_dashboard_test` 新增“自动模式不锁方向但仍沉浸、销毁恢复 edgeToEdge”和“autoExitOnPortrait 转竖屏自动 pop”；`background_recording_test` 三处 `CarApp` 传 `autoFullscreenOnLandscape: false` 以专注后台服务逻辑。全量 **558 项**测试通过、`flutter analyze` 无问题。已发布 N1 +45（`notes-45.txt`，56,176,510 字节，SHA-256 `66ce171b2735968594d47e4f5ea850e574be601c5b41598a6acc730214a5dbd9`），`/evlogs/app/latest`+下载、短链 `https://pc.tajiaozaizai.top/ev`、局域网 `http://192.168.5.242:8080/ev.apk`、N1 文件四方哈希一致，`shortdl/ev.apk` → `ev-readonly-45.apk`。**真机状态**：构建时手机仍未接回 USB（adb 无设备），+45 尚未在 nova5z 上安装验证；自动全屏行为由上述 widget 测试覆盖，装到真机后需在骑行页实际旋转手机确认。

- BMS 仍偶发断联：21:29–21:40 骑行日志分析与 +46 重连退避修复（2027-01-02 21:xx）：从 N1 拉取 20:45–21:42 共 69 份上传（0.9.1+43/+44/+45）并合并去重（3369 行），另用 adb 从手机 `Android/data/io.github.mswudy.evreadonly/files/Documents` 拉取 `ev-readonly-telemetry-2027-01-02.jsonl`（1,439,846 字节）、`ev-readonly-gps-2027-01-02.jsonl`（2,032,439 字节）。**+45 真机事实**：21:16 安装 +45，21:29:55 `[ui] 横屏自动进入全屏仪表` → 21:40:45 `[ui] 转回竖屏，自动退出全屏仪表`（全屏骑行约 11 分钟）；GPS 日志出现“海拔 约 10/12/15 m”；启动日志出现一次“气压计不可用（无气压传感器），海拔使用 GPS 滤波”。**BMS 断联时间线（+45，21:29:39–21:40:19 运动段）**：BMS RSSI 约 −97 dBm（21:36:11、21:38:39 两次），控制器 −69 dBm；BMS 数据空档 21:36:12.75→21:36:21.63（8.9 s，17.67/21.36 两次查询超时）、21:37:27.42→21:37:34.14（6.7 s）、21:37:58.59→21:38:09.03（10.4 s，08.70 查询 0x0050 超时）、21:38:09.03→21:38:39.98（30.9 s：12.90 查询 0x0001 超时 → 14.906 `writeCharacteristic` GATT 133 断开 → `[bms] 第 27 次连接/读取失败` → 15 s 后才 29.919 `开始连接` → 37.729 connect 返回 → 38.589 MTU 247 → 39.016 BLE 已连接/服务 → 39.136 订阅 → 39.977 首个读数；断开到恢复约 25 s）；21:41:08.907 BMS 再次 GATT 133，21:41:10.137 控制器 `LINK_SUPERVISION_TIMEOUT`，当时 BMS 已“静置/0 A”、控制器 RPM 0（21:41:00 起），更像车辆关机或走远，不是骑行中断联。遥测文件核对：运动段 641 个 1 Hz 样本无 >5 s 空档；21:38:15–21:38:35（BMS 离线窗口）`socPercent`/`bmsCurrentA` 为 null，但 `powerW`/`busCurrentA` 仍由控制器计算并连续记录（−29 W → 535/641/870 W 等），21:38:40 BMS 回来后恢复 BMS 口径（1042 W/13.42 A）；GPS 本段 616 个样本无 >5 s 空档，滤波后海拔 4.0–36.8 m、1 秒最大变化 3.1 m（+43 时 −36~37 m 的尖刺消失），但无气压计时 GPS 垂直慢漂移仍存在（按分钟从 5.6→30.3→36.8→11.9→4.0 m），属硬件限制。**根因判断**：BMS 自身短时无响应（6.7–10.4 s）与弱信号（−97 dBm）导致的掉线，应用层无法消除；BMS 模块/天线位置（手机放得更靠近电池/座桶）值得排查。**+46 修复**：`EvBleController._runBms`/`_runController` 的 `attempt` 只在 `_connectBmsOnce`/`_connectControllerOnce` 正常返回时清零，而掉线抛异常永远走不到，所以成功工作数分钟的会话掉线后仍按累计失败次数等 15 s。现在 catch 里先判断 `_bmsPhase == LinkPhase.active`（控制器同理）并 `if (wasActive) attempt = 0;`，日志记“第 1 次”，退避改为可测的 `reconnectDelaySeconds(attempt, baseSeconds, maxShift)`（BMS base=3/maxShift=3 → 3/6/12/15 s；控制器 base=1/maxShift=4 → 1/2/4/8/15 s，封顶 15 s）；活跃会话掉线后 BMS 3 s、控制器 1 s 即重连，连续连接失败仍递增。预期 21:38 类掉线从约 25 s 缩短到约 12–13 s（3 s 退避 + 连接约 8 s + MTU/服务/识别约 2 s），但 6–10 s 的 BMS 无响应空档与弱信号掉线仍会发生。测试：新增 `test/ble/ble_reconnect_backoff_test.dart`（3/6/12/15 与 1/2/4/8/15 序列、attempt≤0 钳制、`_runBms`/`_runController` 源码断言 active 掉线重置计数并使用新退避）；全量 **563 项**通过、analyze 干净。构建 +46（56,176,510 字节，SHA-256 `8e4370ecb75f8e6fc32e20ff8cef7b51c493af3a3285e072ba609528fa8d3499`）并通过 adb 安装到 nova5z（+45→+46 华为安装器流程通过，versionCode=46，启动正常、无 FATAL；启动日志“气压计不可用（无气压传感器）…”一次、更新检查当前 0.9.1+46）。已发布 N1（`notes-46.txt`），`/evlogs/app/latest`+HTTPS 下载哈希校验通过、局域网 `http://192.168.5.242:8080/ev.apk` 哈希一致、`shortdl/ev.apk` → `ev-readonly-46.apk`；公网短链 `https://pc.tajiaozaizai.top/ev` 目前 403（N1 `/etc/caddy/Caddyfile` 于 21:48 被其它操作改动、已无该路由，与本次发布无关）。真实掉线重连效果需下次骑行后看 N1 日志（掉线后“开始连接”间隔、“第 N 次连接/读取失败”是否从 1 重新计）。

## 安装到已连接的安卓手机

```powershell
cd C:\dev\ev-readonly-android
adb devices -l
adb install -r build\app\outputs\flutter-apk\app-release.apk
adb shell am start -W -n io.github.mswudy.evreadonly/.MainActivity
```

本机设备：`be06028c0221`（Xiaomi M2010J19SG，Android 13 / API 33，1080×2340 / 440 dpi，arm64）。已实测：本地 APK 签名校验通过、覆盖安装成功、启动无崩溃。

蓝牙/通知权限需要真机首次点击允许；测试记录落在应用专属目录，可拉取：

```powershell
adb pull /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/ev-readonly-test-log.txt .
```

## 构建调试小抄

- `flutter doctor -v`：先看 Android toolchain 是否 OK。
- `flutter clean` + `flutter pub get`：Gradle/Flutter 缓存异常时使用；之后重新 `flutter build apk --release`。
- 不要用中文路径做 Android release 构建；如需新工作树，请建在 `C:\dev\` 这类 ASCII 路径，并携带 `android/local.properties` 与 `android/key.properties`。
- Gradle 报缺 SDK/build-tools/NDK：用 `sdkmanager` 安装对应版本（当前 Flutter 3.50.4 默认需求均已安装）。`sdkmanager.bat` 位于 `C:\dev\android-sdk\cmdline-tools\latest\bin`。
- `adb` 报 `cannot open ...\Temp\adb.log: Permission denied`：删掉旧的 `%TEMP%\adb.log` 后重试 `adb start-server`（本机已验证此方法可恢复）。
- 查看完整构建日志：`flutter build apk --release -v > build.log 2>&1`。
- 仅打调试包：`flutter build apk --debug`（debug 签名，与正式包不同；仅用于临时调试）。

## 与 CI 的关系

- `.github/workflows/android-apk.yml` 在 `feat/android-port`/`main` 的相关文件推送时构建签名 release APK，并上传 `android-apk-v<version>` artifact；它读取 `ANDROID_*` Secrets 和 `EV_LOG_TOKEN`，**不注入极核云端凭据**。Android 纯车机版只在诊断日志上传时使用网络，不接极核云端。
- 本地与 CI 使用同一份发布密钥，可直接互相覆盖安装。如果 CI 成功而本地失败，先确认是否在 ASCII 路径构建、`flutter doctor -v` 是否 OK，再看 Gradle 日志。
