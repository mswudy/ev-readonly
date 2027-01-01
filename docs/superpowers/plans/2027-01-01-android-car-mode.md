# Android 纯车机版 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> 本计划取代 `2027-01-01-android-platform-layer.md` 中“Android 保留极核云端/后台签到”的部分；平台权限、诊断通道、前台服务、签名与 CI 的通用工作仍有效。

**Goal:** 把 Android 版做成**纯本地车机**：不登录、不联网、不依赖极核云端，打开即本地仪表盘；只通过 BLE 连接彦阳 BMS 与凌博控制器，本地显示实时车况、时速、预计续航并记录骑行；竖屏和横屏都能用。

**Architecture:** Android 是独立车机形态，iOS 与共享云端代码保持原样。Android 车机外壳由 `CarMode` 判定（Android 上启用，主机测试默认关闭以保持现有 iOS 测试语义），不创建/启动 `ZeehoCloudController`，界面只组合本地数据与共享骑行逻辑（`RideStore`、速度/记录/电耗学习、记录/校准 UI 由 iOS 侧先落到 main 后复用）。平台层保留诊断通道、BLE 权限、前台服务与常亮，新增 Android CI/固定签名；`android/**` 不声明 `INTERNET`，CI 不注入 ZEEHO 凭据。UI 用 `LayoutBuilder` 分别为竖屏（约 393×851 dp）和横屏（约 851×393 dp）排版。

**Tech Stack:** Flutter 3.50.4 / Dart 3.14.4；Android Gradle Plugin 9.3.1、Gradle 9.5.0、Kotlin 2.4.20；现有 `flutter_blue_plus 2.3.17`、`flutter_secure_storage 11.2.0`、`shared_preferences`；前台服务用原生 Kotlin + MethodChannel `evreadonly/ride_keepalive`；CI 用 GitHub Actions `ubuntu-latest`。

**Spec:** `docs/android-parallel-development-handoff.md`（平台事实/BLE 协议/骑行规则）与 `docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md`（骑行产品规则）。本计划记录的新决定：**Android 端不接极核云端；竖屏和横屏都要支持；iOS 保持现状。**

## Global Constraints

- Android 版不登录极核账号、不请求云端数据、不自动签到/刷新、不显示云端位置/里程/电池/胎压/续航，不创建云端控制器；不注入 `ZEEHO_*` 构建凭据，不启用 Android WorkManager 后台签到。唯一例外是可选的**诊断日志上传**（仅 BLE 测试记录，发送到用户自己的 N1；需 `INTERNET` 与 `EV_LOG_TOKEN`，可在设置关闭）。
- iOS 版、`ios/**`、`lib/cloud/**` 与 iOS 现有云端测试保持原样；仅 Android 车机模式隐藏/跳过云端，不能删除共享云端实现。
- `lib/protocol/**` 的只读白名单与解析不变；`lib/ride/**` 的速度/记录/学习产品规则沿用设计文档；共享骑行 UI/逻辑由 iOS 侧先落地，Android 不并行重写，只做 Android 车机外壳与平台集成。
- 打开 App 直接进入车机仪表，不显示云端登录/凭据/开始使用云端引导；无 BLE 设备时显示本地连接引导（前往设置的蓝牙设备页）。
- 竖屏与横屏都必须一屏显示核心车况、无横向溢出/重叠；至少测试 393×851 与 851×393 逻辑尺寸、1.3× 字号、明暗主题；可点区域 ≥44 dp。
- 前台仪表默认保持屏幕常亮（车机插电使用）；锁屏/后台骑行记录由前台服务保活，停止或划掉任务后不伪造连续记录（记缺口/结束）。
- 发布签名用仓库外保存的专用 keystore + GitHub Secrets；不提交 `*.jks` / `key.properties` / 密码；Android CI 不再使用仓库里的 ZEEHO 凭据 Secrets。
- 不改 `pubspec.yaml` 版本号/不抢 iOS 的发布节奏；Android 的 versionCode 由同一 build number 派生。当前分支已有提交 `6de7aa7`（旧范围，含 Android 后台签到和 INTERNET），实施时先纠正它再继续。
- 保留现有只读/隐私边界：无遥测、无上传、日志不含密码/验证码/token；`documentsPath` 只返回应用专属目录。

## Review Focus

- **竖横屏切换时的持续状态**：骑行中旋转屏幕不能重开 BLE/骑行会话、不能丢活动记录或重置续航；布局切换只重建视图。
- **无云端时的空/断/加载状态**：从未连接、蓝牙关闭、只连 BMS、只连控制器、权限被拒、骑行中掉线，都显示真实状态与本地引导，不出现登录/云端占位或假数据；无 BMS 时续航 `--`，只有 BMS 时无速度不开始记录。
- **纯本地边界**：Android APK 不能发起极核请求；飞行模式下权限、BLE、记录、校准、本地学习仍可用；Android 设置/关于文案不出现 iOS/钥匙串/云端账号。
- **车机前台服务与常亮**：开始记录后锁屏/熄屏过程通知存在、数据继续积累；拒绝通知权限时启停行为明确、不崩溃；划掉任务后不残留“骑行记录中”僵尸通知；常亮只在车机前台生效，不阻止系统锁屏意图。
- **横屏可读性**：851×393 下大号速度/SOC/功率/续航与电池/控制器重点值不互相挤压；字体放大 1.3× 仍不溢出；底部/侧边导航不遮挡安全区。

---

### Task 1: 纠正旧范围并落 Android 纯车机平台壳

**Files:** `android/app/src/main/AndroidManifest.xml`、`MainActivity.kt`、`lib/background/background_tasks.dart`、`test/android_platform_test.dart`

- [ ] 移除 Android 清单 `INTERNET` 权限/不再需要的云端引导；不要把 `Platform.isAndroid` 加进 WorkManager 签到（Android 不跑云端签到，iOS 保持原逻辑）。更新测试断言为“Android 无 INTERNET；后台签到仅 iOS”。
- [ ] 保留/验证：BLE 权限（Android 12+ `BLUETOOTH_SCAN`+`BLUETOOTH_CONNECT`；≤11 FINE_LOCATION+legacy）、`POST_NOTIFICATIONS`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_CONNECTED_DEVICE`、`WAKE_LOCK`、BLE `uses-feature`；诊断通道 `documentsPath` 与 QA `launchArguments`（Intent extras 映射 `evStartTab`/`evSettingsPage`/`evCloudTab` 不再用于车机新 UI 时保留不破坏旧测试）。
- [ ] 新增 `CarMode` 判定（Android 运行启用；主机测试默认关闭且可测试覆盖，见 Task 3），为后续外壳做基础；先在 `test/android_platform_test.dart` 写失败测试（Android 无 INTERNET、后台签到不启 Android、CarMode 默认/覆盖）。
- [ ] `flutter analyze` 干净、全量 `flutter test` 通过；提交 `feat(android): scope Android shell to offline car mode`。

### Task 2: 纯车机入口、前台常亮与无云端装配

**Files:** 新增 `lib/car/**`（Android-only 外壳、常亮/前台服务桥等）；必要时最小改动 `lib/main.dart`；`android/**`；新增 widget 测试。

**Precondition:** iOS 侧共享 `RideStore`/骑行 UI 已在主线或可同步的提交中（见 Task 5）；若尚未落地，本任务只做不依赖骑行 UI 的车机入口/常亮/服务壳，并使用占位测试，不重写共享骑行逻辑。

- [ ] Android 运行走车机外壳：不创建/启动 `ZeehoCloudController`、不注入云端数据；默认直接进入仪表（无登录/云端引导）。iOS 路径不变。
- [ ] 前台保持屏幕常亮：Android 原生 `FLAG_KEEP_SCREEN_ON`（仅车机前台；退后台/锁屏释放）；通过桥接或 Activity 生命周期实现并测试/真机核对。
- [ ] 诊断通道和通知权限保持可用；设置/关于的 Android 文案改为纯本地措辞（不出现“iPhone/iOS/钥匙串/极核云端”），文案通过可注入平台文案实现，默认保持 iOS 原文使现有测试通过。
- [ ] Widget 测试：Android 车机模式无云端入口/无 `连接极核账号`/无 `极核云端`；普通（iOS 默认）模式仍保留云端入口与现有测试断言。`flutter analyze`/`flutter test` 全绿并提交。

### Task 3: 竖屏 + 横屏车机仪表盘

**Files:** `lib/car/**` 仪表组件/布局；复用 `app_theme.dart` 的色彩/间距/文字令牌与共享实时数据组件；新增 golden/widget 测试。

- [ ] **竖屏（393×851）**：圆屏主仪表（SOC、时速、功率、预计续航来源、连接状态）+ 左右融合实时卡（彦阳：总电压/压差/MOS 温度；凌博：母线电压/母线电流/相电流/温度）+ 本地底部状态/脚注；无云端摘要/无云端回退。确保一屏看完，缺数据/断连显示 `--`/未连接。
- [ ] **横屏（851×393）**：车机式横向仪表台。建议三区：左侧大号时速+SOC 环+连接状态；中间/右侧功率、预计续航、BMS/控制器重点读数；卡内不滚动，底部/侧边只保留紧凑导航（骑行/记录/设置）或图标入口。使用 `SafeArea` 与 `LayoutBuilder`，不能嵌套滚动溢出。
- [ ] 旋转保持状态：布局切换不重连/不重建 BLE/记录（由共享状态持有者驱动视图）；测试中旋转后状态不丢。
- [ ] 可访问性：44 dp 触控、语义标签（如“时速 24 公里每小时”）、1.3× 字号、明暗主题；widget 测试覆盖两个方向、1.3×、空/连接中/已连接状态。提交 `feat(android): car dashboard for portrait and landscape`。

### Task 4: 本地骑行记录/校准/设置（Android 车机版）

**Files:** `lib/car/**` 或复用 iOS 共享骑行记录/校准页（按实际落地选择，不复制公式）；`docs/android-usage.md`；测试。

- [ ] 记录页复用共享 `RideRecord`/`RideStore` 的里程、平均/最高时速、电耗/Wh、质量标签；Android 车机样式适配两方向；删除确认与“已学到的电耗不回滚”文案沿用设计。
- [ ] 校准：后胎实测规格为 **110/70-12**，默认滚动周长 **1402 mm**（名义周长 1441.4 mm × 与其它预设同一 0.9724 承载系数）；预设 110/70-12(1402) / 100/80-12(1420) / 90/90-12(1426) / 80/90-12(1371) 与自定义 800–2200 mm；当前活动骑行只读，说明“转速×估算周长，不是原车表显”；双方向可用。
- [ ] 设置只保留：蓝牙设备（扫描/连接/密码/自动连接/断开）、车速校准、测试记录/导出说明、关于与只读声明；移除极核云端账号/自动登录/自动刷新/云端凭据入口；关于页 Android 文案为“本机安全存储/本机记录”。
- [ ] 测试覆盖本地续航不依赖云端（无网络/无云数据时按实测/默认电耗），原有共享学习算法测试保持通过；提交。

### Task 5: 集成共享骑行逻辑与后台记录

**Precondition:** iOS 侧已落地 `lib/ride/**`（速度/记录/学习/UI）与平台策略接口；rebase 到最新 `origin/main` 后再动共享文件。

- [ ] 将共享 `RideStore` 接到 Android 车机外壳；仅 Android 使用前台服务保活（前台服务原生层见下），iOS 策略/探针不删不改。
- [ ] 实现 `RideKeepAliveService` 与 `evreadonly/ride_keepalive`（start/stop/isRunning）：通知渠道 `ride_recording`、标题“骑行记录中”、正文“正在本机记录里程、时速与电耗”；Android 13+ 请求 POST_NOTIFICATIONS，未授权时明确返回 false；`START_NOT_STICKY`、`stopWithTask=true`、任务移除停止并写缺口/结束，不留僵尸通知。
- [ ] 触发：车机进入可记录状态（已选控制器、自动连接开/控制器在线/活动骑行中）在前台启动/预备服务；进入后台不解绑 BLE、不取消订阅（Android 与 iOS 不同）；无运动自停/最长 3h/控制器断连 60s 等阈值沿用产品设计文档；服务仅保活与通知，不建第二个 Flutter 引擎、不碰 BLE。
- [ ] 真实设备验证：权限流程（蓝牙/通知允许与拒绝）、扫描/连接/自动连接、测试记录 `documentsPath` 落盘 + `adb pull`、飞行模式本地骑行/记录/续航、锁屏 10–20 分钟前台服务通知与记录连续性/缺口标注、旋转屏幕不重连、无云端文案/无网络访问。
- [ ] 更新 `docs/android-usage.md`（Android 构建/安装/权限/后台/电池优化/日志导出/版本/验证记录）并提交。

### Task 6: Android CI、固定签名与最终安装

- [ ] 创建专用 release keystore（仓库外，如 `~/.android/ev-readonly-release.jks`）与私密 properties；设置 GitHub Secrets（KeyStore base64/alias/密码），不写进仓库/日志；Android 构建不再传 `ZEEHO_*`。
- [ ] `android/app/build.gradle.kts` 读取 `android/key.properties`（缺失回退 debug）；新增 `.github/workflows/android-apk.yml`：`ubuntu-latest` + JDK 17 + Flutter 3.50.4；构建 APK（`--dart-define=EV_CAR_MODE=true` 若采用该开关），上传 artifact；分支构建仅用于验证，正式合并/版本由项目统一安排。
- [ ] CI 成功后下载 APK，核对版本/签名/SHA256；`adb install -r` 到已连接手机；真机截图核对竖屏与横屏、无云端入口、离线可用；保留验证记录，清理临时截图/密钥输出。
- [ ] 提交；与 iOS 侧协调后再合并 `main`；不自行打 tag/Release。

---

## 验收清单（收敛版）

1. Android 纯车机模式全局无云端登录/数据/签到/刷新/位置/电池/胎压/云端续航/云端回退；无 `INTERNET` 权限，无 ZEEHO 凭据注入，无后台云端签到。
2. 打开即本地仪表，自动连接、BLE 双链路、实时车速（RPM × 轮周）、本地骑行记录/校准/电耗学习/本地续航齐全；权限被拒/断连有真实状态。
3. 竖屏 393×851 与横屏 851×393 均一屏可读、不溢出/不遮挡；旋转不丢会话；1.3×/明暗/语义/44dp 测试通过。
4. 锁屏/后台记录：前台服务通知、持续记录、无虚假连续；划掉任务后无僵尸通知；必要时缺口/结束如实显示；后台/常亮耗电说明。
5. iOS 与共享云端代码不受影响（现有 341+ 测试全绿）；Android CI 构建、签字、安装成功；截图与日志证据保留；不擅自发 Release。
