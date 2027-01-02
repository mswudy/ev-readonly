# Android 版并行开发交接（Handoff）

日期：2027-01-01 · 仓库：`ev-readonly`（Flutter，Flutter 3.50.4 / Dart 3.14.4）
基线：main `3783dc8`（产品行为 = 0.9.0+24；另有一个 **iOS 专用、可丢弃的 QA 后台探针**，pubspec 暂为 0.9.1+25，见 §1.3）
读者：负责 Android 版的开发者 / 代理。目标：**在 iOS 继续开发的同时，把 Android 版并行做出来**。

> 本文自包含：现状、产品范围、骑行功能的完整规则、BLE 协议、Android 实现建议、并行分工与验收。产品规则的"母文档"是 `docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md`（下称**设计文档**），iOS/Android 都遵循同一套产品规则；**后台实现方式按平台各自选择**（iOS 目前走原生 CoreBluetooth；Android 推荐前台服务 + Dart，见 §5.3）。

---

## 0. 先看这里（TL;DR）

1. **已有 Android 脚手架，但只是一个默认空壳**：`android/` 在首个提交就有（`flutter create` 的默认模板）；`applicationId = io.github.mswudy.evreadonly`，`MainActivity.kt` 只有 `class MainActivity : FlutterActivity()`，Manifest **没有任何蓝牙/通知/前台服务权限**，release 用 debug 签名，**没有 Android CI**。`git log -- android` 只有 `6ad814a chore: bootstrap ...`。不要假设它已经能连蓝牙。
2. **Dart 代码可跨平台复用**：`lib/ble`、`lib/protocol`、`lib/cloud`、`lib/ui`、`lib/diagnostics` 都是纯 Dart/Flutter（FBP 2.3.17 本身支持 Android）；业务 UI 在 Android 上直接跑得起来（但要先补齐 §5.1 的权限与 §5.2 的平台通道，否则蓝牙扫描/连接与测试记录文件会失败）。
3. **本次新增的"骑行"功能**：本地实时时速（RPM × 滚动周长）、本地骑行记录（里程/平均/最高/电耗）、本地电耗进续航（不依赖云）。完整规则见设计文档与本文件 §3；用户已拍板：**本地优先；锁屏/后台也必须记录**。iOS 选了原生 Swift 后台；**Android 不需要照搬**：Android 有前台服务，推荐 **前台服务 + Dart/FBP 持续采集**，比 iOS 简单且锁屏不断（见 §5.3）。
4. **iOS 的背景探针（0.9.1）与 Android 无关**：它只是在验证 iOS 被系统挂起后"事件链"能否持续，结果不影响 Android 的前台服务方案。Main 上的 `ios/Runner/AppDelegate.swift` 里的 `RideCaptureSpike`、`lib/ride/ride_capture_spike.dart`、`-evRideCaptureSpike`、`EvBleController.controllerBondPayload` 都是 **iOS QA 临时物**，Android 忽略（不要删除/改动，等 iOS 那边清理）。
5. **并行边界**：Android 方可立即做 `android/**`、权限、诊断通道、前台服务、Android CI 与 Android 真机冒烟（这些是纯 Android 工作）；**共享 Dart 的骑行功能（速度/记录/学习/UI）建议由 iOS 侧（我）落地后再被 Android 复用**，Android 方可以同时按 §3 准备测试/平台层，避免两边同时重写 `lib/ui/ride_page.dart`、`lib/ui/home_page.dart`、`lib/ride/**` 等共享文件造成冲突。若要求完全并行写共享代码，请先看完 §6 的分工与文件清单再开工。

---

## 1. 仓库现状（事实核对，2027-01-01）

### 1.1 产品基线（iOS 0.9.0+24，提交 `095d7c5`）
- 两个底部标签「骑行 / 设置」；设置是一屏 Hub（连接 / 极核云端偏好 / 诊断与关于）；蓝牙设备独立子页；关于与只读声明独立子页；极核云端已登录时为 5 段（概览/电池/骑行/消息积分/更多），未配置/未登录沿用原登录流程；首页首次引导为两行 + 「前往设置」。
- 本地 `flutter analyze` 干净；`flutter test` **341 项全过**。
- 使用说明看 [`README.md`](../README.md)，视觉/令牌/布局看 [`DESIGN.md`](../DESIGN.md)（当前都是 iOS 现状；Android 需补自己的平台说明）。

### 1.2 平台相关代码（Android 必须处理）
| 位置 | 现状 | Android 影响 |
|---|---|---|
| `lib/diagnostics/test_log.dart` | 用 `MethodChannel('evreadonly/diagnostics')` 的 `documentsPath` 取目录并写 `ev-readonly-test-log.txt` | Android 未实现该通道 → `_directory` 为空，**测试记录不落盘/不加载**（不崩，但功能缺）。需在 `MainActivity` 实现或改用 `path_provider`（见 §5.2） |
| `lib/ui/home_page.dart`、`lib/ui/cloud_page.dart` | 读 `launchArguments` 用于 QA 参数（`-evStartTab` 等）；没有时静默回退 | Android 上全部静默回退为默认；如要 QA 参数需在 `MainActivity` 实现（可选，§5.2） |
| `lib/background/background_tasks.dart` | `if (kIsWeb || !Platform.isIOS) return;`；iOS 后台 best-effort 签到（workmanager） | Android 不启用；**后台自动签到在 Android 上等于没有**（前台自动签到/手动签到不受影响）。v1 可不做 Android 后台签到，文档里写清 |
| `pubspec.yaml` | 直接依赖 `workmanager: 0.9.0+3`、`workmanager_apple: 0.9.1+2`、`workmanager_platform_interface: 0.9.1+1`（为 iOS 固定） | 一般不阻塞 Android 构建；如 Gradle 解析异常，先和 iOS 侧协调，不要单方面改版本 |
| `ios/**`、`AppDelegate.swift` | iOS 专用（诊断通道、workmanager 注册、iOS 后台探针） | Android 不编译 `ios/`；不要照搬 Swift |
| `lib/ui/*` 中平台文案 | 多处 iOS 措辞（"钥匙串"、"iOS 不允许 App 自行后台定时…"） | Android 需平台化文案（§5.5 / §2.4），不能原样显示 iOS 字样 |
| `test/**` | 341 项主机测试（含断言 iOS 文案的用例） | 共享代码改动要保持它们通过；Android 文案要可注入/可覆盖（§5.5） |

### 1.3 iOS 0.9.1 QA 探针（可丢弃，Android 不要依赖）
- 提交 `3783dc8` 在 main 上：`ios/Runner/AppDelegate.swift` 新增 `RideCaptureSpike`（`bluetooth-central` 后台模式 + 原始帧日志到 Documents）、`Info.plist` 增加 `bluetooth-central`、`lib/ride/ride_capture_spike.dart`、`EvBleController.controllerBondPayload`、启动参数 `-evRideCaptureSpike timer|chain`、版本 0.9.1+25。CI 触发时状态见提交的 GitHub Actions。
- 它只在验证"iOS 锁屏后回调事件链能否持续"（`timer` = 原生计时器轮询；`chain` = 回调接续）；**不进正式 UI/记录**；探针结果出来前，iOS 骑行功能的正式实现还未开工；设计要求先探针、通过后写实施计划再实施。
- **Android 忽略这些文件/参数**，不要在 Android 分支删除或"顺手清理"，由 iOS 在所有探针结束后处理。Android 的 pubspec 版本号会暂时看到 `0.9.1+25`，那是探针构建号；正式骑行功能目标版本由 iOS 侧统一再定（设计文档写的是 0.10.0+25，可能 +1）。

---

## 2. 产品范围与信息架构（Android 对齐 iOS 0.9.0 + 本次骑行功能）

### 2.1 页面清单
| 页面 / 区域 | 现状（iOS 0.9.0） | Android 要求 |
|---|---|---|
| 首页「骑行」 | 深色圆屏主仪表（SOC 环 144；状态行；功率、预计续航）+ 左右融合实时卡（电池保护板 / 控制器）+ 云端摘要（总里程、位置两行）+ 脚注；无数据时「开始使用」紧凑引导（两行 + 前往设置） | 同构。**本次新增：主仪表右侧增加"时速"读数**（见 §3） |
| 设置 Hub | 大标题「设置」/ 副标题「设备、云端与诊断」；连接（蓝牙设备、极核云端账号，带摘要）；极核云端偏好（自动签到、自动刷新间隔）；诊断与关于（测试记录带行数、关于与只读声明）。默认字号 390×844（含安全区）一屏 | 同构；**不要为骑行功能在 Hub 加行**（会破一屏）。Android 的"iOS 限制"脚注文案改为平台版（§2.4） |
| 蓝牙设备页 | 自动连接开关、两行设备（名字动态 + 角色·协议 + 状态徽标）、凌博 6 位密码（仅 Keychain）、提醒、已连接/连接中只显示"断开连接并清空读数"、未连接显示扫描/连接（1.3× 纵排）、扫描结果与提示 | 同构；密码用 Android 安全存储（`flutter_secure_storage` 的 Android 实现，Keystore 加密） |
| 极核云端页 | 未配置：录入卡；未配置凭据但已配置/未登录：凭据摘要 + 登录卡；已登录：分段 概览/电池/骑行/消息积分/更多；AppBar 仅刷新；全局 error/notice/busy 在分段上方；更多含昵称、凭据、更多数据、退出登录（二次确认）、信息横幅原文、签到页脚原文；每段独立滚动记忆 | 同构。Android 若沿用同一测试套件，注意 iOS 文案断言（"钥匙串"等，§2.4） |
| 关于与只读声明页 | 「只读与隐私」卡 + 两段原文 | 同构，但"钥匙串"→ Android 安全存储措辞 |
| 测试记录页 | BLE 测试日记说明 + 日志列表 + 复制/清空；文件 `ev-readonly-test-log.txt` | 依赖 §5.2 的 `documentsPath` 实现；Android 导出方式见 §5.2 |
| **骑行记录页（新）** | 尚未实现（iOS 设计 §8.2） | Android 本次实现（§3.6）：第三个底部标签「记录」 |
| **车速校准（新）** | 尚未实现（iOS 设计 §8.3） | Android 本次实现（§3.1/§3.6） |

### 2.2 只读与账号边界（两平台一致）
- 车辆/控制器：只读白名单（见 §4）；不写参数、不控车、不刷固件；凌博仅允许 `AT+BOND=<6 位数字>\r\n` 这一条非读写入（每次连接一次）。
- 极核云端：登录/签到/读取；签到是唯一账号写入动作；`cloud/**` 不改。
- 骑行记录、速度、电耗、轮周、活动会话全部只存本机；**不上传、不联网**；Android 版也不能把它接云。
- 现有范围说明里的"锁屏即停止采集/仅前台"：为了本次"锁屏/后台也要记录"的需求，**仅在骑行记录进行时**改为前台服务（Android）/原生后台（iOS）；云端刷新仍只在前台；不新增后台轮询云端。

### 2.3 本轮骑行功能的用户已拍板要点
1. 速度/里程来源：**本地优先**，用现有凌博控制器 RPM + 后轮滚动周长换算；不接官方 App 的中控/OBD 蓝牙。（用 RPM，不是原始 km/h 字段；见 §3.1。）
2. 需要骑行记录：**里程、平均时速、最高时速、电耗**（Wh/km，及 Wh），并可关联续航估算。
3. **离线可用**：不依赖云端/网络。
4. **锁屏/后台也必须记录**：iOS 已选原生 Swift 后台采集（前景待探针验证）；Android 用前台服务（§5.3）。
5. 若 iOS 探针表明无法持续，iOS 侧用户选的兜底是"C 到时另议其它方案"；**Android 不受此影响**，前台服务方案独立成立。

### 2.4 Android 平台化文案（需与 iOS 侧协调，共享 Dart 改动）
以下 iOS 措辞在 Android 上不合适，需要按平台切换（**iOS 原文必须保留，现有 iOS 测试断言依赖它**）：
| iOS 原文（保持） | Android 建议（可在实现时定稿） |
|---|---|
| `iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。` | `系统可能限制后台定时；自动刷新只在 App 前台运行。骑行记录在后台由前台服务继续采集（需通知权限）；签到是唯一的账号写入动作，其余只读。` |
| `登录凭据与密码只保存在本机钥匙串；测试记录仅保存在本机，不记录密码、验证码或账号 token。` | `登录凭据与密码只保存在本机安全存储；测试记录仅保存在本机，不记录密码、验证码或账号 token。` |
| `凭据已保存在本机钥匙串`（极核云端页凭据卡标题） | `凭据已保存在本机安全存储`（或保持"本机"通用措辞） |
| README/DESIGN 中 iPhone 操作说明 | Android 自己的安装/导出（adb/分享）/后台说明；不要改写 iOS 部分 |
- 可行做法（推荐）：新建共享的 `AppPlatformCopy`（或按 `Theme.platform`/注入的 platform 参数）提供两套字符串，默认值保持 iOS（让现有 341 项主机测试继续断言 iOS 文案）；在 Android 构建/运行时选择 Android 套；为 Android 文案补单测/Widget 测试。**注意 `defaultTargetPlatform` 在主机测试里默认为非 iOS，不能直接拿来当默认**——需要显式的默认 iOS + 可覆盖开关，或 `--dart-define`。这是共享 `lib/` 改动，见 §6 分工。
- 云端页"仅在 App 前台刷新…"（`_cloudInfoText`）两平台都成立，保留原文。

---

## 3. 骑行功能规则（产品规则，两平台一致；Android 实现见 §5）

> 完整版见设计文档 §6–§8（含每个阈值/字段/验收）。下面给出 Android 需要落地的最小完整规则；数值以设计文档与实施计划为准。

### 3.1 时速与滚动周长
- 公式：`speedKmh = |rpm| × circumference_mm × 60 / 1_000_000`。仅 `0–160 km/h` 内视为有效；无效样本不触发开始/不参与最高/不积分。
- 轮周设置（记录页 →「车速校准」）：预设（后轮估算滚动周长，默认载重/胎压）：`100/80-12 → 1420 mm`（**默认**，AE4 SE 常见后胎；实现前再确认后轮胎壁字样）、`90/90-12 → 1426 mm`、`80/90-12 → 1371 mm`、自定义 800–2200 mm；持久化键 `ev_ride_wheel_preset`、`ev_ride_wheel_circumference_mm`。
- 说明必须写：由控制器转速×估算滚动周长换算，不是原车表显；载重/胎压/磨损有约 ±2–3% 误差；可实测或 GPS/云端总里程核对后修改（Android 第一版不做自动校准）。
- 无控制器/无有效速度 → 首页显示 `--`；**不能拿 RPM 直接当 km/h**。
- 真机依据：16:46 日志 RPM 最大 468（其余 6/30/66/96…）；按 1.42 m 约 39.9 km/h；Cockpit（MIT）同公式并指出自由周长会让表显虚高约 2.8%。

### 3.2 会话规则（纯逻辑，需单元测试）
- **开始**：控制器样本 `speed ≥ 2 km/h` 连续 ≥1 秒（≥2 个样本）→ 开始一程；`startedAt` = 首次超阈样本时间。
- **在动/停车**：相邻样本间隔内平均 `≥ 1 km/h` 计入行驶时间；`<1 km/h` 停车（不计行驶时间、不积距离；仍可计能量）。
- **里程**（速度积分）：`Δkm = dt × (v0+v1)/2 / 3600`，仅 `0 < dt ≤ 5 s` 且两端有效；不跨缺口、不补零。
- **电量**：BMS 电压×电流梯形积分 `ΔWh = dt × (V0·I0 + V1·I1)/2 / 3600`，仅 `0 < dt ≤ 10 s`、`ΔWh ≥ 0`（放电为正；负值不计）；缺 BMS 的段不计、不估算。
- **配对**：仅当同一时间区间控制器与 BMS 都有效时，同时累计配对里程/配对电量；`pairedCoverage = pairedKm / distanceKm`。展示值 `distanceKm`（控制器覆盖）与 `energyWh`（BMS 覆盖）各自保留。
- **最高时速**：有效速度样本的 1 秒滑动平均的最大值，展示整数 km/h（上限 160）。
- **平均时速**：`distanceKm ÷ (movingSeconds/3600)`（按行驶时间，不含停车）；另展示总时长/行驶时长。展示取整（整数或 1 位小数由实现定，两端保持同规则）。
- **结束**：连续 5 分钟没有在动样本，或控制器断连且重连失败/停止 → 结束（`endedAt` = 最后在动样本时间）；之后再有运动开新一程。
- **缺口**：速度断档 > 5 s、能量断档 > 10 s、前后台切换交接等都记入 `gapCount/gapSeconds`；回放不跨缺口积分。
- **能否进电耗学习**：`pairedKm ≥ 0.2`、`pairedCoverage ≥ 0.95`、`pairedWhPerKm ∈ [10, 250]`、`pairedWh > 0`、单次配对断档 ≤ 10 s；全满足才 `usedForLearning=true`；否则照存记录并标明未计入学习。
- **只有控制器**：可记录里程/平均/最高，但 `energyWh/whPerKm = null`，不进学习（"未接入保护板"）。只有 BMS：没有速度，不能开始。
- **时间**：UTC epoch ms（wall clock）；`dt<0` 或 >10 s 跳变按缺口，不积分。

### 3.3 记录模型与持久化（与 iOS 共用规则；key 名 Android 保持一致，便于两端测试对照）
- `RideRecord` 字段：`id, startedAt, endedAt, movingSeconds, totalSeconds, distanceKm, avgSpeedKmh, maxSpeedKmh, energyWh?, whPerKm?, pairedKm, pairedWh, pairedCoverage, gapCount, gapSeconds, maxPairGapSeconds, hadBackground, usedForLearning, wheelCircumferenceMm, wheelPreset, speedSampleCount, bmsSampleCount, incompleteReasons[]`。
- `SharedPreferences`（Android 即 SharedPreferences/DataStore 等价实现，`shared_preferences` 插件）：`ev_ride_records_v1`（JSON 数组，最新在前，上限建议 1000 条）、`ev_ride_active_v1`（活动会话状态：累加器、最后样本时间等）、`ev_ride_wheel_*`。现有 `range_learn_total_wh/total_km/day/...` 键继续使用（见 3.4）。
- 活动会话节流落盘（≤2 s/若干样本）；进入后台前强制落盘；结束/回放后落盘。记录删除需确认；**删除记录不回滚已学到的电耗**（与 iOS 相同；文案："删除后无法恢复，已学到的电耗不会回滚。"）。

### 3.4 电耗学习与续航（关键：离线）
- `ConsumptionLearning`（`lib/cloud/consumption_learner.dart`）：`totalWh/totalKm`，≥0.5 km 启用，默认 50 Wh/km，合理范围 10–250 Wh/km。**新增**：一程合格骑行把 `pairedWh/pairedKm` 直接并入 `totalWh/totalKm`（新增纯函数，如 `addLocalRideSample`）。
- **停止云端配对**：现在 `RidePage` 里"BMS 实测 Wh ÷ 云端今日里程增量"的 `observeConsumption` 调用要移除（与 iOS 同步改）；旧 `range_learn_total_*` 累计保留为历史种子；云端电耗/里程不再写入学习（避免同一程重复计）。
- 续航优先顺序（改 `ride_page.dart` 现有逻辑）：
  1. 已有 `learnedWhPerKm`（`totalKm ≥ 0.5`）→ `remainingKwh / (learned/1000)`，提示 **按实测电耗**（离线可用，不依赖 `cloudRange`）；
  2. 否则 `estimateRange`（云端本月/今日电耗）可用 → 现有"按本月/今日电耗"；
  3. 否则有 `remainingKwh` → 默认 50 Wh/km，"按默认电耗"；
  4. 否则"数据不足/加载中"。
- 一程结束即并入学习；后台/离线都不影响。未有任何合格骑行时沿用旧种子/云端/默认。
- 续航公式不变：剩余能量 ≈ 设计容量 Ah × SOC% × 电压 / 1000（保护板设计容量优先，兜底 78.0 Ah）。

### 3.5 时速/记录的展示（详见 §8 设计文档）
- **首页主仪表右侧**新增「时速」指标（标签「时速」，数值 `24 km/h` 或 `--`；建议放在状态行下、功率/预计续航一行之上；右侧列高度仍小于 SOC 环，卡片不加高；390×844 一屏/1.3× 要测）。其余不动。
- **第三个底部标签「记录」**（骑行 / 记录 / 设置；记录居中，`Icons.history_rounded` / 选中填充版）：`AppScreenTitle('骑行记录', subtitle: '本机记录 · 不依赖云端')`；有活动骑行时顶部"骑行中"卡（实时累计）；车速校准行（如 `后轮滚动周长 1420 mm ›`，副标题 `按 100/80-12 后胎估算`，活动骑行时只读）；记录列表（最新在前；每条：时间范围、里程大号、平均时速/最高时速/电耗、时长、耗电 Wh、质量标签）；空状态「还没有骑行记录」+「打开 App 并连接控制器后开始骑行，记录会自动保存在本机。」；删除按钮 ≥44pt + 确认框（标题「删除这条骑行记录？」正文「删除后无法恢复，已学到的电耗不会回滚。」按钮「取消」/「删除」错误色）；底部说明（速度换算/误差 + 后台记录边界/缺口不进学习，具体文案 plan 定）。
- 质量标签（至少区分）：`含后台记录`、`前台记录`、`有缺口 · 不计入电耗学习` / `未计入电耗学习`（其他原因）；`未接入保护板`（无 BMS）。
- **车速校准** BottomSheet/对话框：标题「车速校准」；说明"时速由控制器转速 × 后轮滚动周长换算，是估算值，不是原车表显"；预设 `100/80-12（默认，约 1420 mm）`、`90/90-12（约 1426 mm）`、`80/90-12（约 1371 mm）`、`自定义…`（mm，800–2200）；「保存」/「取消」；不写"精准/官方时速"。
- 可访问性：新按钮≥44pt；语义标签（如时速"时速 24 公里每小时"）；明暗主题；1.3× 无溢出；记录页可滚动；深色/1.3× 有 Widget 测试。
- 首页时速只在控制器在线且速度有效时显示数字；纯云端/仅 BMS → `--`。

---

## 4. BLE 协议与只读白名单（Android 复用 `lib/protocol` 与 `lib/ble` 即可）

### 4.1 设备与服务
| 设备 | 广播/服务 | 通知 | 写 | 备注 |
|---|---|---|---|---|
| 彦阳 BMS（YY-BCU14 24S150A） | `FFE0` | `FFE1` | `FFE2`（带响应写） | FC03 读寄存器；B 代（0x0001 含 magic B） |
| 凌博控制器（LB260-SE(U)） | `FFF0`；认证服务 `FFC0` | `FFF1` | `FFF2`（无响应写）；`FFC1`（AT 认证，带响应） | 先写 `AT+BOND=<6 位>\r\n`，订阅 FFF1，再轮询 |

### 4.2 允许的写入帧（仅这些）
- 彦阳（`YanyangProtocol.buildReadRequest(register,count)`；FC03；CRC-16/MODBUS 0xA001 初值 0xFFFF，低字节在前）：
  - `0x003F × 4`（B 代识别；连接时一次；后台回放能量不需要它）
  - `0x0001 × 79`（basic，payload 158 字节，整帧响应 163 字节）
  - `0x0050 × 80`（status，payload 160 字节，整帧响应 165 字节）
- 凌博：`AA 55 02 20 21`（读电机系数，连接后一次）、`AA 55 02 22 23`（实时，轮询）。
- 认证：`FFC1` 写 ASCII `AT+BOND=` + 6 位数字 + `\r\n`（`LingboProtocol.buildBondPayload`）。
- **没有其它写入/扫描需求**（后台时不扫描；Android 前台扫描用 FBP 现有逻辑，Android 12+ 需 `BLUETOOTH_SCAN` 权限）。

### 4.3 凌博 0x22 实时帧（AA 55 len status … checksum）
- `bytes[0..1]=AA 55`，`[2]=len`，`[3]=status`（`0x80` 错误、`0x40` 应答、`0x3F` 命令）；payload = `bytes[4 ..< len+2]`；最后 1 字节为前 `len+2` 字节 sum8。
- payload：`[0..1]` RPM（i16 LE 有符号，取绝对值）；`[2..5]` 相电流平方（u32 → `sqrt(raw32) × iBase / 1024`；`iBase` 来自 0x20 标定 payload `[0..1]`，默认 512；2027-01-02 真机 iBase=494）；`[6..7]` 母线电压 u16/100 V；`[8..9]` 母线电流 i16/50 A；`[10..11]` 控制器温度；`[12..13]` 电机温度；`[14..17]` 故障位 u32；`[18..19]` 转把 u16；`[20]` 状态；`[23]` 低 4 位挡位（仅 payload ≥25）。
- 无车速字段；速度仅由 RPM × 滚动周长换算（§3.1）。实现直接复用 `LingboProtocol.parseRealtimeResponse` / `LingboFrameAssembler`（纯 Dart，Android 可用）。

### 4.4 彦阳 B 代
- `YanyangProtocol.decodeB(basic: ..., status: ..., updatedAt: ...)` → `YanyangBReading`：packVoltageVolts、currentAmps（放电为正）、socPercent、designCapacityAh、温度/单体等。电量积分用 `packVoltageVolts × currentAmps`。
- 响应重组 `YanyangFrameAssembler`；帧格式 `[addr][0x03][byteCount][payload][crc lo][crc hi]`，总长 `byteCount + 5`；异常帧 `[addr][0x83][code][crc lo][crc hi]`。
- 现有 Dart BLE 层按"basic → 等响应 → status → 等响应 → 500 ms"轮询；iOS 后台探针在研究回调事件链；**Android 前台服务下继续用现有 Dart 循环即可**（Android 进程不被挂起，计时器继续跑）。

### 4.5 能量/速度积分
- 能量梯形 dt ≤10 s，ΔWh≥0（放电正）；速度梯形 dt ≤5 s；配对只在两通道都有效的同一区间（详见 §3.2）。现有 `EvBleController._integrateBmsEnergy`（每日）是既有功能；骑行电耗用独立累加器（不要直接拿"今日实测"当一程电耗——它跨多程且跨天清零）。
- 开工前请阅读 `lib/protocol/lingbo_protocol.dart`、`lib/protocol/yanyang_protocol.dart`、`lib/ble/ev_ble_controller.dart`、`test/protocol/*` 作为协议与测试向量的来源。**不要在 Android 分支改这些纯逻辑**，除非是共享功能的一部分并已与 iOS 协调。

---

## 5. Android 实现指南

### 5.1 权限与 Manifest（当前**全都没有**，必须补）
在 `android/app/src/main/AndroidManifest.xml` 增加（按目标 SDK 调整）：
```xml
<uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />
<!-- Android 11 及以下：传统蓝牙 + 扫描定位 -->
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
<!-- Android 12+ -->
<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<!-- 骑行后台记录（前台服务 + 通知） -->
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<!-- 可选：请求忽略电池优化（引导用户加入白名单，见 5.3） -->
<uses-permission android:name="android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" />
```
- **运行时请求**：`flutter_blue_plus` 不会自动请求 Android 权限（iOS 会弹系统蓝牙授权）。需在 Dart 层请求：Android 12+ `BLUETOOTH_SCAN`/`BLUETOOTH_CONNECT`；≤11 `ACCESS_FINE_LOCATION`；Android 13+ `POST_NOTIFICATIONS`。可用 `permission_handler`（新增依赖，与 iOS 侧协调 pubspec）或原生 `MainActivity` 实现；未授权时在扫描/连接/开始骑行前给出明确提示并引导去设置。
- `neverForLocation`：我们的扫描只连已知 BMS/控制器，不推导位置；如扫描结果异常可去掉该 flag 并加定位权限说明（按目标 Android 版本实测）。**云端摘要里的"位置"来自极核云，不是 Android 定位**。
- Android 12+ 后台启动前台服务受限：只在 App 前台时启动/预备服务（见 5.3）；Android 14+ 必须声明 `foregroundServiceType="connectedDevice"` 并使用对应权限。
- `minSdk`：当前 `minSdk = flutter.minSdkVersion`；请对照 `flutter_blue_plus 2.3.17`、`flutter_secure_storage 11.2.0` 的 Android 最低要求，必要时显式设置（如 23/24+）并写进 README。

### 5.2 诊断通道（Android 必须实现，否则测试记录与 QA 参数失效）
在 `MainActivity.kt` 的 `configureFlutterEngine` 注册 `MethodChannel("evreadonly/diagnostics")`：
- `documentsPath` → 返回一个可读写目录（例如 `applicationContext.filesDir.absolutePath`，或 `getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS)` 以便导出）。`TestLog` 会把 `ev-readonly-test-log.txt` 写进去；没有平台通道时现有代码会静默降级（测试记录不落盘）。
  - 推荐：让返回的目录与 iOS 一样持久且不被清理；若希望 `adb pull` 方便，用 `context.getExternalFilesDir(Environment.DIRECTORY_DOCUMENTS)`（路径 `/sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/…`，Android 11+ 可用 `adb pull` 读取）。选择后在 README 写清导出方式。
- `launchArguments`（可选）：从 `intent` extras 映射成 iOS 风格参数数组（如 `--es evStartTab cloud --es evSettingsPage cloud --es evCloudTab messages`），以支持现有 QA 入口（`home_tab_test` 的逻辑、`CloudPage` 的 `-evCloudTab`、`-evCloudScroll` 等）；没有实现时这些读取静默失败、默认行为正常，不影响普通使用。`-evRideCaptureSpike` 是 iOS 探针参数，Android 不实现。
- 不要在这个通道里暴露凭据/账号/密钥；仅目录与参数。
- 其它插件权限：`flutter_secure_storage` Android 默认使用 Keystore 加密存储；`shared_preferences` 无需权限。

### 5.3 骑行后台记录（Android 推荐方案：**前台服务 + Dart 继续采集**）
**为什么不用照搬 iOS**：Android 不会像 iOS 那样在锁屏后很快把带前台服务的进程挂起；`flutter_blue_plus` 在 Android 上继续接收 GATT 通知、Dart 定时器继续跑。因此 Android 只需一个**保持进程存活的前台服务**，骑行逻辑仍完全是 Dart（与 iOS 共享）；不需要 iOS 的预交配置/回调事件链/原始日志回放/双 central 交接，也**没有锁屏交接断档**。这比 iOS 简单、可靠（前提是权限/电池优化处理到位）。

**设计（v1，最小可靠）**
1. 在 `android/app/src/main/kotlin/.../` 新增一个 Kotlin 前台服务（如 `RideKeepAliveService`）：`onStartCommand` 里 `startForeground(NOTIFICATION_ID, notification)`（Android 13+ 通知需 `POST_NOTIFICATIONS`；Android 14+ `ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE`），通知渠道（如 "ride_recording"），通知标题/文案建议「骑行记录中」/「正在本机记录里程、时速与电耗」；`START_STICKY` 或 `START_NOT_STICKY` 由你定；服务本身**不建第二个 Flutter 引擎、不碰蓝牙**，只负责保活和通知；通过 MethodChannel（如 `evreadonly/ride_keepalive` 的 `start`/`stop`）从 Dart 控制；`stopService` 时移除通知。`android:foregroundServiceType="connectedDevice"`、`android:exported="false"`、`android:stopWithTask="false"`（是否保留在任务划掉后继续由实测决定；FlutterActivity 被销毁时 Dart 可能停止，见下）。
2. Dart 侧 `RideStore`/`RidePage` 监听 `WidgetsBindingObserver` 与 BLE：满足 armed 条件时（`auto-connect 开`、已保存控制器、控制器在线或活动骑行中）在**前台**调用 `start` 启动服务；条件不满足（控制器离线且无活动骑行、关闭自动连接、手动断开）时 `stop`。这满足 Android 12+ 不能在后台随意启动 FGS 的限制。
3. 进入后台/锁屏：**不要断开 BLE、不要取消 FBP 订阅、不要停 Dart 循环**（Android 分支与 iOS 不同）；只停止扫描（`FlutterBluePlus.stopScan` 安全）；服务持续运行、通知可见；Dart `RideStore` 继续把 FBP 读数喂给 `RideAccumulator`，到点按 §3.2 结束、落盘、更新学习。
4. 无运动自停：连续 10 分钟无"在动"（`speed <1 km/h`，按现有控制器样本）→ 结束本程 + 停止服务；最长 3 小时兜底；控制器断开 60 s（重连失败）→ 结束/停服务；App 前台手动断开/关闭自动连接 → 停服务。电池代价：前后台记录期间控制器约 5 Hz、BMS 约 1–2 Hz 轮询（同当前前台），会比"锁屏即断开"明显耗电——通知里提示、文档写明。
5. 进程/任务被系统/用户结束：活动会话已节流落盘；下次启动时恢复活动状态，超过 5 分钟没有在动样本就按结束处理，中间无样本区间算缺口（`gapSeconds`，不进学习）。**不伪造连续**。如果 FlutterActivity 被划掉导致 Dart 停止但服务还活着：v1 接受"任务划掉即停止记录（缺口/结束）"，README 明说；如要划掉也记录，需要把采集搬到原生 Kotlin（或独立引擎），作为后续（别在 v1 上把复杂度拉满）。
6. **电池优化/厂商**：引导用户把 App 加入电池优化白名单（`Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, package:...)` 或跳系统列表）；Xiaomi/HyperOS 等还需"自启动/省电策略→无限制"；写进 README，并在真机验证；没有白名单时通知/服务可能被 OEM 杀掉 → 记录缺口（绝不假连续）。
7. **备选（仅在前台服务+Dart 在目标机型不稳时）**：原生 Kotlin 前台服务直接做 CoreBluetooth 等价采集（连接/认证/轮询/原始日志），Dart 回放——与 iOS 的原始帧方案同构；工作量更大，不建议作为第一步。

**与 iOS 设计文档的映射**：Android 的 `RideStore` 不需要 iOS 的"进入后台交出链路/回前台回放原生日志"；它直接把 FBP 读数持续喂给同一个 `RideAccumulator`。建议共享代码里把"平台采集策略"抽象出来（例如 `RideCaptureStrategy` 接口：iOS = 预交原生/回放；Android = 前台服务 + 直接采样），**骑行数学、记录、学习、UI 共用**。这样 iOS 的后台实现不会污染 Android 的简单路径。

### 5.4 存储、隐私、权限边界
- 记录/活动会话/轮周/学习：`shared_preferences`（键见 §3.3）；无数据库、无网络；容量：每条约数百字节 JSON，1000 条约 <1 MB（SharedPreferences 可接受；若担心可改文件，与 iOS 对齐键名/格式）。
- 测试记录文件：`documentsPath` 目录下 `ev-readonly-test-log.txt`（现有 TestLog 逻辑）；Android 导出用 `adb pull` 或 App 内"复制全部"（剪贴板）；README 写清。
- 密码：`flutter_secure_storage` Android（Keystore 加密）；**不要**把 `controllerBondPayload` 写日志/持久化到明文（iOS 的该 getter 只是探针临时用；Android 不需要）。
- 不新增定位权限（GPS 校准不在本轮）；`ACCESS_FINE_LOCATION` 仅 Android ≤11 蓝牙扫描需要，并设 `maxSdkVersion=30`。

### 5.5 UI/平台适配
- 共享 UI（`lib/ui/**`）直接复用；Android 上 `material_ui` + `cupertino_ui` 的组件可用（CupertinoSwitch 在 Android 上也正常显示为 iOS 风格开关——接受或后续换 Material，两端先保持视觉一致）。
- **平台文案**见 §2.4；共享代码需让 Android 文案可切换（协调好再改共享 `lib/`）。
- 系统返回、edge-to-edge、状态栏/安全区：用 Flutter `SafeArea`/`MediaQuery`（现有页面已用）；Android 15 的 edge-to-edge 需在真机检查底部标签栏与安全区；`AppScreenTitle` 等共享 UI 不应写死 iOS padding。
- 首页主仪表"时速"与记录页/校准页是共享 UI 的新增（iOS 侧做还是 Android 侧做见 §6）；两端保持同一套文案与布局规范（DESIGN.md）。
- 深色/1.3× 字号：共享 Widget 测试覆盖；Android 真机截图另做。

### 5.6 构建、签名、CI
- 当前 `android/app/build.gradle.kts`：`applicationId = io.github.mswudy.evreadonly`，Java/Kotlin 17，`compileSdk/targetSdk = flutter.*`，**release 用 debug 签名**（`signingConfig = signingConfigs.getByName("debug")`）。用于个人自用 side-load 可接受；如要可升级安装，固定一个自己的 keystore（不要每次换）并存好；CI 可用 Secrets 注入（可选）。
- 无 Android CI：新增 `.github/workflows/android-apk.yml`（建议 manual/workflow_dispatch 或路径过滤，避免与 iOS 每次 push 双跑）：`ubuntu-latest` + JDK 17 + Flutter 3.50.4（stable）+ `flutter pub get` + `flutter build apk --release`（可 `--split-per-abi` 只发 arm64-v8a；Flutter 会自动改 versionCode 后缀，见 gradle 注释）+ `actions/upload-artifact`；版本名/版本号来自 `pubspec.yaml`（当前探针是 `0.9.1+25`；正式版本号由 iOS 侧统一改，别在 Android 分支单独改共享 `pubspec.yaml` 版本）。
- 注意 `workmanager_apple` 等 iOS 固定依赖：Android 构建一般不受影响；如解析冲突，与 iOS 协调，别在 Android 分支升级/删除它们。
- `flutter build apk` 的可选本地命令（本机目前无 Android 真机/SDK 记录；如本地无 Android SDK 就交给 CI）：`flutter build apk --release --dart-define=APP_PLATFORM=android`（如采用 §2.4 的 define 方案）。
- 安装/分发：`adb install -r app-release.apk`；在 Android 设置允许未知来源/或使用文件管理器；设备要求 Android 8+（具体 minSdk 以构建为准）；目标机型需至少一台真机验证（建议 Android 12+ 并再覆盖一台 OEM 严格的机型，如小米/HyperOS，若用户有）。

### 5.7 现有 Dart/插件在 Android 上的注意点
- `FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice)`（`main.dart`）：Android 支持，保留。
- `FlutterBluePlus.startScan`：Android 12+ 要权限；`timeout` 参数已在用；后台不扫描。
- iOS 的 `workmanager_apple`、`AppDelegate.swift`、`Info.plist`、`ios/Runner` 下的原生代码等不参与 Android 构建。
- `cupertino_icons`、`cupertino_ui`：Android 可用。
- `flutter_secure_storage 11.2.0` / `flutter_blue_plus 2.3.17` 的 Android 构建要求（Kotlin/compileSdk/minSdk/AGP）按当前 Flutter 模板一般满足；首次构建后把实际 minSdk/compileSdk 记进 README。
- `Uri`/http/cloud 模块纯 Dart，Android 直连网络即可（`INTERNET` 权限：Flutter 模板默认已有 `android.permission.INTERNET` 在 debug/profile 清单；**release 清单需要自己加** `INTERNET` 才能登录极核云；当前 main manifest 没有——务必补 `<uses-permission android:name="android.permission.INTERNET" />`）。
- 明文 HTTP？极核/H5 都是 https；不需要 `usesCleartextTraffic`。
- `flutter_blue_plus` 的 Android 后台限制（后台扫描在 Android 7+ 有限制；我们不后台扫描，只保持已连接 + 读/写/通知，配合 FGS 即可）。

### 5.8 测试策略
- 主机/CI：`flutter analyze` + `flutter test`（共享 341 项基线；Android 分支保持全绿）；新增的纯逻辑/Widget 测试（骑行数学、记录、学习、续航、UI）与 iOS 共享同一套（若共享代码由 iOS 侧提供，Android 同步运行）。
- Android 真机清单（需你/Android 开发完成，当前环境没有 Android 真机）：
  1. 首次启动权限流程（12+ / ≤11 / 13+ 通知）与拒绝后的提示/重试；蓝牙关闭/开启恢复。
  2. 扫描 -> 设彦阳/凌博 -> 6 位密码 -> 连接两条链路 -> 首页融合卡实时读数；自动连接开关；断开；测试记录文件落盘/导出。
  3. 云页登录态/未登录/未配置三态、五段切换、更多/退出确认（复用现有测试 + 真机冒烟；登录可用测试账号或只在无网络下核对 UI）。
  4. 骑行：前进 → 首页时速数字合理（可与 GPS/云端当天最高时速对照）；自动开始/结束；记录出现（里程/平均/最高/电耗/时长）；删除；轮周预设/自定义；续航"按实测电耗"在不连网（飞行模式）下可用；≥0.5 km 学习阈值。
  5. **锁屏实骑 10–20 分钟**：FGS 通知存在、锁屏期间里程/时长连续（可看记录与日志/样本计数）、解锁后记录显示"含后台记录"且无大缺口（或如实显示缺口）；多次锁/解锁无重复记录；无骑行时后台服务不启动（锁屏后 BLE 断开或按现有行为）；任务划掉/系统回收后重启的恢复与缺口标注。
  6. 电池：记录 10–20 分钟锁屏前后电量下降；OEM 电池白名单引导是否生效；长时间记录 ≤3h 自动停。
  7. 只有控制器无 BMS：记录无电耗且不进学习；只有 BMS：无速度/不开始。
- 测试证据要求：`flutter analyze` 与全量 `flutter test` 输出；Android 构建日志/CI run、APK 名称/SHA256/版本；真机型号/Android 版本、截图（首页时速、记录页、校准、FGS 通知）、锁屏实骑记录字段与日志；不能验证的项如实列出。

---

## 6. 并行分工与协调（建议，可按你的实际角色调整）

### 6.1 建议的分工（避免共享 Dart 文件冲突）
| 范围 | 所有者（本仓库当前分工） | 文件/目录 |
|---|---|---|
| Android 平台壳、权限、诊断通道、前台服务、Android CI、Android 真机验证 | **Android 开发者** | `android/**`、`.github/workflows/android-*.yml`、Android 专用 Dart 文件（如 `lib/ride/ride_keepalive_android.dart` / 平台实现）、`docs/android-*.md`、Android 平台文案测试 |
| 共享骑行逻辑、首页时速、记录页、校准页、学习/续航改造、iOS 原生后台 | **iOS 侧（我）** | `lib/ride/**`（除 Android 平台文件）、`lib/ui/ride_page.dart`、`lib/ui/home_page.dart`、`lib/ui/ride_records_page.dart`、`lib/cloud/consumption_learner.dart`、`lib/ble/ev_ble_controller.dart`、`ios/**`、共享测试 |
| 需要双方修改的共享文件（先协调、小步提交） | 双方 | `pubspec.yaml` / `pubspec.lock`、`lib/ui/launch_diagnostics.dart`、`lib/ble/ev_ble_controller.dart`、`lib/ui/home_page.dart`、`lib/ui/ride_page.dart`、`lib/ui/app_settings_page.dart`（平台文案）、`README.md`、`DESIGN.md`、`test/widget_test.dart` 等 |
| 纯 Android 的 Dart 平台实现（FGS 通道、权限、平台文案提供者） | Android 开发者 | 新增文件优先，减少对共享文件的直接改写 |

- **并行起步（Android 可立刻做、不需要等 iOS）**：§5.1 权限与 Manifest、§5.2 诊断通道、§5.6 Android CI/构建、§5.3 前台服务（Kotlin + 通道，先用 mock/开关驱动）、§5.5 平台文案机制的 Android 侧、现有 0.9.0 功能的 Android 真机冒烟（扫描/连接/云页/设置/测试记录）。这些文件基本不与 iOS 侧冲突。
- **等待共享骑行代码（或与 iOS 协商由谁先写）**：骑行纯逻辑/记录/学习/续航/UI（`lib/ride/ride_math.dart` 等）。这部分 iOS 侧会按设计文档实施；Android 若要抢先，只能在独立分支写，合并前要重放/对齐 iOS 的实现与测试，避免两套公式。
- **平台策略接口**：共享 `RideStore` 应按平台注入采集策略（如 `RideCaptureStrategy`：`arm/disarm`、`onAppBackgrounded`、`onAppResumed`；Android 实现 = 启停前台服务、采样直接来自 FBP；iOS 实现 = 预交原生 + 回放日志）。Android 不需要提交/实现 iOS 的策略。
- **分支/工作树**：`main` 上已有 iOS 探针提交（`3783dc8`）；建议 Android 从最新 `main` 切分支（如 `feat/android-port`）或在独立 worktree 中开发，**只改自己范围内的文件**；小步提交、频繁 rebase `main`；共享文件改动前先在任务/评论里说明（如果你在本项目 Studio 看板里协作者，可建卡并挂到 `req-aaee94` 或新需求）。
- **版本**：当前 main 的 `pubspec.yaml` 是 `0.9.1+25`（iOS 探针）；正式骑行功能版本由 iOS 侧统一改为 `0.10.0+(+1)` 之类的下一个号；Android 不要单独改 `pubspec.yaml` 的 version，避免冲突；Android 的 versionCode 由同一 build number 派生（Flutter 默认）。
- **文档**：`README.md`/`DESIGN.md` 现在写的是 iOS 行为（包括"锁屏即断开""只显示 RPM"等即将被骑行功能改掉的描述）；iOS 侧会在骑行功能落地时更新。Android 另加 Android 使用/构建/导出/后台说明（例如 `docs/android-usage.md` 或 README 的 Android 小节，避免与 iOS 侧同时大改 README 造成合并冲突——建议先新增独立文档，最后再合并）。

### 6.2 必须保持不变的约束（两平台）
- `lib/protocol/**` 的解析/白名单语义不变；只读边界不变；极核云行为不变（除 §3.4 停止把云数据喂给本地电耗学习）。
- 不改既有持久化键的含义；新增键用 `ev_ride_*`；`range_learn_*` 语义继续（种子保留、云端不再新增）。
- 不新增网络/上传/遥测；新增的只有 Android 权限、FGS/通知，以及共享骑行逻辑/UI。
- 不新增 iOS 平台限制到 Android（如 Android 上显示"iOS 不允许…"）；`Platform.isIOS` 分支之外不要用 iOS-only API。
- 不删除/改动 iOS 探针文件（除非 iOS 侧确认清理）。

---

## 7. Android 版验收清单（建议）

**必须**
1. `flutter analyze` 干净、`flutter test` 全绿（共享测试；Android 新增测试也绿）。
2. Android CI 构建成功并产出可安装 APK；版本号正确（由 pubspec 派生）；APK 可安装到至少一台 Android 12+ 真机。
3. 蓝牙：权限流程完整；能扫描/选择/连接彦阳 BMS 与凌博控制器（6 位密码，Keystore 安全存储）；自动连接开/关有效；实时读数出现在首页融合卡；测试记录能够落盘并在 App 内查看/清空/复制；诊断通道 `documentsPath` 工作。
4. 云页：三态（未配置/未登录/已登录）与五段显示正常（沿用既有测试与真机冒烟；网络登录如无测试账号可只验 UI 与只读边界）。
5. 骑行（前台，飞行模式）：首页时速数值合理；自动开始/结束/暂停；记录字段齐全（里程、平均、最高、时长、电耗/Wh、Wh/km、质量）；校准预设与自定义生效；记录可删除（确认）；本地电耗 ≥0.5 km 后续航显示"按实测电耗"且不依赖云端；不出现虚假速度/电耗（无控制器→`--`/无记录；无 BMS→无电耗且不进学习）。
6. **锁屏/后台**：满足 armed 条件后开始骑行，锁屏 10–20 分钟，前台服务通知持续存在，解锁后记录包含该时段（"含后台记录"）且覆盖充分（或如实标缺口）；多次锁屏/解锁无重复/错计；无骑行时不启动前台服务；强制结束/回收后重启不伪造连续。
7. 平台文案：Android 上不出现"iOS 不允许…""钥匙串"等不适用字样（改用 Android 文案）；iOS 原文保持；相关测试通过。
8. 文档：Android 构建/安装/权限/后台/电池优化/日志导出说明；不破坏 iOS 文档。

**尽量 / 可选**
- 任务划掉后继续记录（需要原生采集 / 独立引擎；v1 可不做，写清边界）。
- Android 后台自动签到（WorkManager；iOS 已有但 Android v1 可不做）。
- Android QA 启动参数（intent extras → diagnostics 通道），便于截图/回归。
- 与云端/官方 App 同一天的 `maxSpeed`、总里程对照（校准验证）；GPS 校准（非目标）。

---

## 8. 留给 Android 负责人的决定（默认/推荐）
1. **跨平台方式**：沿用同一 Flutter 工程 + Dart 业务（推荐，已有 341 测试与全部 UI）；不另起 Kotlin 原生 App。
2. **后台方案**：前台服务（connectedDevice）+ Dart/FBP 持续采集（推荐）；原生 Kotlin 采集作为兜底。
3. **目标 Android 版本/机型**：`minSdk` 按插件要求（≥23/24 的实测）；真机至少 Android 12+，若用户的小米/HyperOS 机型在列需一起验证电池白名单。
4. **平台文案机制**：显式平台选择（默认 iOS 保现有测试）+ 可覆盖；与 iOS 侧共同落地。
5. **应用标识**：沿用 `io.github.mswudy.evreadonly`、应用名 "EV Readonly"；若要与 iOS 安装包共存于同一设备无影响（不同平台）。签名：先用现有 debug 签名或自有固定 keystore；如走 CI 签名用 Secrets。
6. **Android QA 参数与导出目录**：实现 `launchArguments`/`documentsPath` 的 Android 版（推荐）；外部文件目录方便 `adb pull`。
7. **是否做 Android 后台签到 / 任务划掉续记 / native 采集兜底**：v1 建议不做前三项；在 README 里写边界。

---

## 9. 参考（仓库内相对路径）
- 骑行功能设计（产品规则母文档、iOS 后台方案与前置探针）：`docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md`
- 上一轮信息架构/UI 设计：`docs/superpowers/specs/2027-01-01-information-architecture-daily-flow-design.md`；计划：`docs/superpowers/plans/2027-01-01-information-architecture-daily-flow.md`
- 项目使用/范围/验证：`README.md`、`DESIGN.md`
- 协议：`lib/protocol/lingbo_protocol.dart`、`lib/protocol/yanyang_protocol.dart`、`test/protocol/`
- BLE 控制器（FBP 链路、轮询、能量积分）：`lib/ble/ev_ble_controller.dart`
- 现有首页/云端/设置/测试记录：`lib/ui/ride_page.dart`、`lib/ui/cloud_page.dart`、`lib/ui/app_settings_page.dart`、`lib/ui/test_log_page.dart`、`lib/ui/home_page.dart`
- 学习/续航：`lib/cloud/consumption_learner.dart`、`lib/cloud/range_estimator.dart`、`lib/ui/ride_page.dart`（学习逻辑目前在 `_RidePageState`，iOS 侧会迁到共享 `RideStore`）
- 现有 Android 壳：`android/app/src/main/AndroidManifest.xml`、`android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt`、`android/app/build.gradle.kts`、`android/app/src/debug/AndroidManifest.xml`
- 现有 CI：`.github/workflows/ios-unsigned-ipa.yml`；`.github/workflows/` 下尚无 Android 工作流
- 真机控制器日志（RPM 依据）：`reports/device-test-log.txt`（根工作区 `reports/`，不在 `ev-readonly/` 仓库内）

---

## 10. 需要你（用户/Android 负责人）现在或尽早告知的信息
- 你要的"安卓版"是否就是 **同一 App 的 Android 移植（含全部现有功能 + 本次骑行功能）**？本文件按此假设写；如果只是"骑行功能单独一个 Android 小 App"，告诉我可大幅缩小范围（仅需 §3 + BLE 连接 + FGS，不含云/设置等）。
- 目标 Android 机型与系统版本（尤其是否小米/HyperOS）；是否有 Android 真机可做锁屏实骑与日志验证。
- 是否接受新增依赖 `permission_handler`（或允许用原生权限请求）；是否接受前台服务常驻通知与电池白名单引导。
- 共享 Dart（骑行逻辑/UI）由哪边先写：建议 iOS 侧写共享、Android 先做平台层（§6）。
- 后轮胎壁的规格（如 `100/80-12`），用于默认滚动周长（两端同一默认）。
