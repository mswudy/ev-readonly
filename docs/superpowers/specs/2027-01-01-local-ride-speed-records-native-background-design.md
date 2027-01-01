# 本地骑行遥测、骑行记录与离线续航（原生 Swift 后台采集）— 设计文档

日期：2027-01-01 · 基线版本：0.9.0+24（main `095d7c5`）· 目标版本：0.10.0+25
状态：**待批准**（批准前不写实现代码）。

## 0. 已由用户拍板的事项

1. 用户问：极核官方 App 能蓝牙实时显示时速，能否把“实时时速”加进来，让续航估算更准且不依赖云端；并要加**骑行记录**（里程、平均时速、最高时速、电耗），也能关联续航、离线可用。
2. 方案选择：在“A 本地优先 / B 先研究官方蓝牙 / C GPS”中选了 **A 本地优先**（用现有凌博控制器 RPM + 彦阳 BMS 电量，离线做时速、记录与续航）。
3. 骑行记录时机：用户明确要求 **锁屏/后台也必须记录**（不再维持“锁屏即断开 BLE”）。
4. 后台实现：在解释“iOS 后台只能尽力而为、原生不会绕过系统强杀/重启/低电量”之后，用户选择 **直接上原生 Swift 后台采集**，而不是先试 Dart 后台模式。
5. 用户已了解并在需求里接受：原生 Swift 引擎仍有 iOS 的系统边界（用户上滑强杀、重启手机、低电量/系统回收可能中断），不能承诺 100% 连续。

> 本文件把上述决定落成边界、结构、规则与验收；**不写逐文件实现步骤**（留给批准后的实施计划）。带“本文决定/我的判断”的段落是设计取舍，用户可在批准时纠正。

## 1. 现状事实（决定了可行方案）

- 我们连接的是两条 BLE 链路：彦阳 BMS（`FFE0/FFE1` 通知、`FFE0/FFE2` 写，读 0x0001×79 与 0x0050×80）与凌博控制器（`FFF0/FFF1` 通知、`FFF0/FFF2` 写，认证 `FFC0/FFC1` 写 `AT+BOND=<6 位>`）。
- 凌博 0x22 实时帧只给 **电机 RPM**、母线电压/电流、温度、挡位、故障位；**没有 km/h 字段**（`lib/protocol/lingbo_protocol.dart`）。我们的真机 16:46 日志 RPM 最大 **468**，其余样本 6/30/66/96/…（`reports/device-test-log.txt`）。按滚动周长约 1.42 m 计，468 RPM ≈ 39.9 km/h——量级合理。
- 公开的凌博蓝牙仪表 Cockpit（MIT）同样用 `v = rpm × (2π·R_roll) × 60 ÷ 1,000,000`，并指出自由周长会比滚动周长大约 2.8%（载重/胎压），模型误差约 ±2%。说明“RPM 换算时速”不是我们的猜测，而是这类控制器仪表的通行做法；**但必须配置滚动周长并可校准，不能凭空把 RPM 当 km/h**。
- 官方极核 App 的蓝牙时速不在我们这两条链路上：第三方项目 ZYNPJ 的实时速度/扭矩/转速来自外接的极核 I6328A OBD 透传模块（`FFE0/FFE2`），官方 App 的链路则没有公开协议。接入需要另抓包/可能加硬件，不在本轮。
- 电量：BMS 每轮询周期约 0.5 s 间隔（再加查询耗时）；`EvBleController._integrateBmsEnergy` 已用“电压×电流”梯形积分得到每日实测 Wh（真机 119 Wh 量级，放电电流为正）。控制器约每 0.2 s 写一次 0x22 并收到回复。
- 现在的续航：云端电耗（本车恒为 0）优先；否则用 `RidePage` 里的 `ConsumptionLearning`——“BMS 实测 Wh”与“**云端今日里程**增量”配对，用 `SharedPreferences` 的 `range_learn_*` 键累计；≥0.5 km 后启用，否则默认 50 Wh/km。当前真机已学到约 45 Wh/km（首页 80 km 按实测电耗）。**唯一依赖网络的是距离那一半**。
- 现在的生命周期：`EvBleController._onBackground` 会取消扫描、断开两条 BLE、清空能量积分状态；回到前台再自动重连（`_onForeground`）。`Info.plist` 的 `UIBackgroundModes` 只有 `fetch`。`flutter_blue_plus` 2.3.17 的文档承认 iOS 后台是“高级用法”：加 `bluetooth-central`、`setOptions(restoreState: true)` 可被系统为 BLE 事件唤醒（每次约 10 s，过度活跃会被限流/杀），且“可能需要 fork”。
- 首页（390×844 一屏）是：深色主仪表（SOC 环 144 + 状态行 + 功率/预计续航）、融合实时卡（BMS/控制器）、云端摘要、脚注；底部两个标签（骑行/设置）。

## 2. 目标（做完是什么样）

1. **实时时速**：控制器在线且有轮周配置时，首页主仪表显示由 RPM 换算的 **km/h**（保留整数或 1 位小数；无有效样本显示 `--`）。没有控制器时不显示任何假速度。
2. **本地骑行记录**：自动识别一程骑行（开始/结束、停车暂停），记录 **里程、平均时速、最高时速、骑行时长、电耗（Wh/km 与 Wh）**、起止时间、数据质量；全部保存在本机，可查看、可删除；不联网也能看。
3. **离线续航**：完整且合理的本地骑行把“本机实测电量 Wh + 本机积分里程 km”作为新样本喂给 `ConsumptionLearning`；本地学习值 ≥0.5 km 后，续航以它为首选来源（“按实测电耗”），不需要云端电量/里程/网络；学不到时退回云端电耗（若可用）→ 默认 50 Wh/km。
4. **锁屏/后台继续记录**：App 离开前台时，如果控制器在线或有进行中的骑行，把两条 BLE 链路交给 **原生 Swift 采集引擎**（CoreBluetooth + `bluetooth-central` 后台模式），继续轮询、写原始帧日志；回到前台由 Dart 解析/合并这些原始帧并继续记录。系统回收/重启后引擎靠 CoreBluetooth 状态恢复尽量续采；中断处如实标缺口。
5. 不破坏现有功能：前台蓝牙设置/自动连接/扫描/测试记录/云端页/首页构图/已可访问性保持不变（除本文件明确改动）。只读边界不变：仍只有白名单读请求与 `AT+BOND`。

## 3. 非目标 / 反目标

- 不研究/不接入官方 App 的中控或 OBD 蓝牙协议；不新增 OBD 硬件支持。
- 不新增网络请求、后台上传或云同步；原生引擎不访问网络。云端继续是可选的数据页。
- 不新增定位权限/GPS；第一版不做 GPS 校准（作为以后选项）。
- 不改 `lib/cloud` 的接口/数据获取/签到；不改变厂家 App 登录；不改既有持久化键的含义（新增键另起）。
- 不在后台扫描或主动连接新设备；后台采集只覆盖已保存的彦阳 BMS / 凌博控制器（`retrievePeripherals`）。**开始骑行前必须在前台把设备连上并打开过 App**（见 §6 的“armed”窗口）。
- 不承诺 iOS 后台绝对连续；不把缺口补零、不伪造速度/里程/电耗；有缺口/不完整的记录不进入电耗学习。
- 不做云记录合并/轨迹地图/速度曲线/导出分享；不引入第三辆车/多车轮周配置；不支持 Android。

## 4. 速度来源与后台实现：考虑过的方案

### 4.1 时速来源（选 A）

| 方案 | 内容 | 判断 |
|---|---|---|
| **A（用户选）** 现有凌博 RPM 换算 | `v = rpm × 滚动周长(mm) × 60 / 1e6`；轮周可预设/自定义 | 不加硬件、不改协议、离线；精度取决于滚动周长，需标“换算值” |
| B 官方车机/OBD 蓝牙 | 抓官方 App/中控或 I6328A OBD 的 BLE 协议直读速度 | 没有协议与硬件；不确定且可能越界控车通道；本轮不做，可另立调研 |
| C GPS | CoreLocation 速度/距离 | 不需轮胎参数，但要定位权限、耗电、隧道失效；本轮不做（可作未来校准） |

### 4.2 后台采集实现（用户选原生）

- 方案一（放弃）：Dart/`flutter_blue_plus` 加 `bluetooth-central` 直接后台轮询。改动最小，但后台时 Flutter 引擎/插件桥接/Dart 定时器的行为不确定；插件文档明确说“高级用法、可能需 fork”。
- 方案二（未选）：原生 Swift 重写整个 BLE 层（设置页/扫描/自动连接/测试日志都换成原生）。改动面最大，风险最高。
- **方案三（用户选，本设计采用）**：**原生 Swift 只做后台采集引擎，前台仍用现有 Dart 链路；骑行数学与协议解析仍只有 Dart 一份。**
  - 引擎只做三件事：按 Dart 给的请求帧连接/轮询两条已知设备、把**原始 tx/rx 帧**带时间戳写入本地日志、用最少的帧解析（控制器 RPM）判断“还在动/已停”以省电与停止。
  - Dart 回到前台后把原始日志交给现有纯协议解析器回放成样本，再喂给 Dart 的骑行状态机/记录/电耗学习。
  - 好处：不重写已稳定的 BLE 设置与前台功能；彦阳 B 代的复杂解码、积分、续航、记录逻辑只有 Dart 一份；Swift 只承担后台可靠性最关键的部分。
  - 代价：Swift 与 Dart 各有一个 BLE central（同一时间只允许一个持有链路）；进入/离开后台需要交接，交接本身有几秒断档；Swift 需要一套最小 CoreBluetooth 连接/轮询/日志/恢复代码。

## 5. 总体架构

### 5.1 组件

- **Dart 前台（不变）**：`EvBleController`（FBP）扫描/选择/认证/连接/轮询/自动连接/测试日志/实时读数；`RidePage` 首页。
- **Dart 新逻辑（单一真相）**（建议文件，plan 可微调）：
  - `lib/ride/ride_math.dart`：纯函数与状态机——车速公式、轮周预设、`RideAccumulator`（会话/里程/电量/配对/最高/缺口/结束判定）、记录模型。
  - `lib/ride/ride_capture_log.dart`：原生原始日志 → 样本（复用 `YanyangProtocol`/`LingboProtocol` 的解析与现有帧重组规则；纯逻辑）。
  - `lib/ride/ride_store.dart`（或 `ride_tracker.dart`，`ChangeNotifier`）：应用级骑行服务——加载/保存记录、活动骑行、轮周配置、`ConsumptionLearning`（从 `RidePage` 搬入）；接收前台读数与后台日志；更新首页速度与续航。
  - `lib/ride/ride_capture_bridge.dart`：`MethodChannel('evreadonly/ride_capture')` 的 Dart 包装（非 iOS/测试用空实现或可注入 fake）。
  - `lib/ui/ride_records_page.dart`：记录第三标签页；车速校准弹层/对话框。
- **原生（新）**：`ios/Runner/RideCaptureEngine.swift`（单例）：`CBCentralManager`（恢复标识）+ 连接/轮询/原始日志/最小 RPM 解析/armed 停止判定/状态与配置持久化；`AppDelegate` 在 `didFinishLaunchingWithOptions` 里**先于 Flutter**创建引擎（状态恢复要求），在 `didInitializeImplicitFlutterEngine` 里注册 `evreadonly/ride_capture` 通道。`Info.plist` 的 `UIBackgroundModes` 增加 `bluetooth-central`（保留 `fetch`）。
- **修改**：`home_page.dart`（第三标签 + 创建 `RideStore` + 生命周期交接协调）、`ride_page.dart`（时速读数、本地优先续航、把学习逻辑迁到 store）、`ev_ble_controller.dart`（释放/恢复链路钩子、在原生采集激活时跳过启动自动连接、后台仅在满足条件时交接而不是无条件断开）、`launch_diagnostics.dart`（`-evStartTab records|2`，供真机截图）、`consumption_learner.dart`（新增按完整本地骑行并入样本的纯函数；保留旧配对函数与旧键作历史种子）、`zeeho_cloud_controller.dart`（不再把云端电耗/里程喂给学习，见 §8.4）、README/DESIGN/版本号。

### 5.2 何时交接（生命周期）

**离开前台（进入 background/inactive）时**：
- 先持久化 `RideStore` 的活动骑行/会话状态（见 §7.5）。
- 若满足 **“armed 条件”**：`auto-connect 开` 且已保存控制器 id 且（**控制器当前在线** 或 **有活动骑行**）→ 进入**后台采集**：
  1. Dart 取消 FBP 扫描/通知订阅并断开 FBP 两条链路（不清除已保存设备、`bmsWanted/controllerWanted` 等意图，不重置消费学习；与“手动断开”不同）。
  2. Dart 调原生 `startCapture(config)`。`config` 全部由 Dart 生成并经通道传给原生（见 §5.3）。
  3. 原生连接已知彦阳/凌博（`retrievePeripherals`，**不扫描**）、认证、按固定节奏写 Dart 给的请求帧、把原始帧与事件写日志。不依赖 Dart/Flutter 运行。
- 不满足 armed 条件 → 保持现有行为：断开 BLE、停止采集与积分（不消费后台）。
- 后台采集期间，Dart **不**运行；原生按自身规则停止（见 §5.4）：无运动 10 分钟、控制器无帧 2 分钟（重连尝试后）、最长 3 小时、或收到停止。

**回到前台（resumed）时**：
  1. Dart 先调原生 `stopCapture()`（原生停止轮询/断开/关闭日志并把各自状态写入日志事件）；等待确认（带超时）。
  2. Dart 读取并**回放**这次采集的原始日志（§7.5），把后台时段并进会话状态机；期间可能把纯后台发生的一程落成记录（保存并更新学习）。
  3. 调现有的 `_onForeground` 恢复 FBP 连接（自动连接）；`RideStore` 继续处理前台读数。
  4. 交接造成的断档在时间线上自然表现为“无样本间隔”；回放/累加器按 §7.3 的阈值处理并在记录上标出覆盖情况。

**顺序保证同一时间只有一个 BLE 持有者**：FBP 断开完成（或超时）后才让原生连接；原生停止确认后 FBP 才自动重连。原生连接失败会重试，不会和 FBP 同时连接同一外设。

### 5.3 原生与 Dart 的接口（`evreadonly/ride_capture`）

Dart → native（方法）：
- `status()` → `{active, armed, bmsConnected, controllerConnected, logPath, logBytes, lastControllerFrameAt, lastError, restoreLaunched}`。
- `startCapture(config)`：`config` = 
  - `bmsId`, `controllerId`（FBP 保存的 iOS 外设 UUID 字符串）；
  - `controllerBond`（`AT+BOND=<6 位>\r\n` 的 UTF-8，**秘密**，只在内存与 Keychain 中，绝不写日志）；
  - `bmsFrames`：`{generation, basic, status}` 三个 FC03 请求帧的 base64（由 Dart `YanyangProtocol.buildReadRequest` 生成：0x003F×4、0x0001×79、0x0050×80）；`generation` 只写一次；
  - `controllerFrames`：`{coeff, realtime}`（`AA 55 02 20 21`、`AA 55 02 22 23`，Dart `LingboProtocol` 常量）；
  - `bmsBasicToStatusGapMs`、`bmsCycleGapMs`、`controllerPollMs`（默认 600/600/250）；
  - `armNoMotionStopMs`（默认 10 分钟）、`maxCaptureMs`（默认 3 小时）、`frameTimeoutMs`（默认 3000）。
  原生只**原样写**这些帧，不自行构造其它命令；写入前按通道做白名单校验（BMS 只能写 `bmsFrames` 里的帧、控制器只能写 `controllerFrames`，`AT+BOND=` 只允许 6 位数字 + CRLF）。任何其它写入/扫描/读取都拒绝。
- `stopCapture()` → `{ok, logPath, bytes}`；原生清 `armed` 标志，保留日志文件给 Dart 读取；断开外设。
- `clearLog(path)`：Dart 成功回放后删除/截断该日志（失败时可保留重试）。
- `isCaptureActive()`（启动期协调用；等价于 `status().active`）。

原生 → Dart：只有 `status()` 的同步查询 + 本地日志文件；不需要 EventChannel（回到前台是 Dart 主动停止/读取）。iOS 后台恢复场景下，原生独立运行，无需通知 Dart。

**配置持久化与恢复**：`startCapture` 把非秘密 config 写入应用 `UserDefaults`（`evride.capture.*`），把 `controllerBond` 写入**原生自己的 Keychain 项**（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，service/account 自定），把 `armed/captureActive` 标志写入 UserDefaults；`stopCapture`/自然停止时清 `captureActive` 与 Keychain 中的 bond。这样系统在后台重启进程时，`CBCentralManager`（`CBCentralManagerOptionRestoreIdentifierKey`，固定标识）通过 `willRestoreState` 恢复外设后，原生可自行继续轮询与追加日志，不依赖 Dart。**不**给 FBP 开 `restoreState`（避免两个 central 同时被恢复、争抢同一外设）。

**启动期协调**：App 被系统在后台拉起时，`AppDelegate` 先建好引擎；Dart `main` 之后也可能启动。`EvBleController.start()`/自动连接前先查 `isCaptureActive()`：若为真且 App 不在前台 → 不启动 FBP 自动连接/扫描（保持空闲）；App 变为 `resumed` 后按 §5.2 顺序交接。用户手动打开 App（正常前台启动）而旧 `captureActive` 仍为 true：先读/停原生，再按 §5.2 回放/重连。

### 5.4 原生引擎的行为规则

- `CBCentralManager`（恢复标识 `io.github.mswudy.evreadonly.ride-capture`，主队列或专用串行队列），`bluetooth-central` 后台模式。
- **连接**：`retrievePeripherals(withIdentifiers:)` 取已保存外设；不扫描。彦阳：发现 `FFE0`，`FFE1` 通知、`FFE2` 写（**带响应**）。凌博：`FFF0` 的 `FFF1` 通知、`FFF2` 写（**无响应**），`FFC0/FFC1` 写认证（带响应）；连接后先写 `controllerBond`（带响应）、等待约 120 ms、订阅 `FFF1`、写 `controllerFrames.coeff` 一次（间隔约 120 ms），再按 `controllerPollMs` 写 `controllerFrames.realtime`。彦阳：订阅 `FFE1` 后写 `bmsFrames.generation` 一次，然后循环：`basic` →（等 `bmsBasicToStatusGapMs`）→ `status` →（等 `bmsCycleGapMs`）→ 下一轮。
- **等待策略**：BMS 写带响应，最多等 3 s；超时则原连接重试一次，再失败记事件并继续下一轮（不要立刻把连接判死；真正的断开由 `didDisconnect` 事件决定）。控制器实时帧不强制等回复；超过 `frameTimeoutMs` 没有收到 0x22 帧记一次超时事件，连续 60 s 没有有效帧则按“无链路”处理。写失败/断连记事件后尝试重连（最多 3 次，退避 1/2/4 s；仍失败 → 停止，写 `stopped(no-link)`）。
- **最小 RPM 解析（只为省电/停止）**：在控制器通知字节里按 AA55 帧头/长度/状态位重组 0x22；payload[0..1]（小端有符号）取绝对值作为 RPM（与 Dart 同偏移）。**只用于**：判断是否“在动”（`|rpm| × 默认周长换算 > 1 km/h`，近似即可）、无运动计时、是否继续采集；**所有对外速度/里程仍由 Dart 回放原始帧后计算，Swift 解析结果不进入记录**。
- **BMS polling while armed**：armed 期间两条链路都轮询（需要能量样本）；原生不用 BMS 停/启逻辑；如果以后要省电再优化。
- **自然停止**：连续 `armNoMotionStopMs`（默认 10 分钟）无“在动”帧；或控制器连续 60 s 无有效帧（含重连 3 次仍失败）；或达到 `maxCaptureMs`（3 小时）；任一发生即断开、清 `captureActive`、写事件日志（保留日志文件）。若还在后台且 App 未回前台，Dart 不会运行；下一次前台/启动时回放会看到停止事件并按会话规则结束/丢弃无运动时段。
- **原始日志**（JSON Lines，append-only，带 `seq` 单调递增、`wallMs`、`monoMs`、`ch`(bms/controller/engine)、`dir`(tx/rx/evt)、`hex` 或 `event`）：在 Application Support 的 `ride_capture/` 下，每次采集一个文件 `capture-<captureId>.jsonl`；至少每收到一帧或每 250 ms `flush` 一次；大于 16 MB 时停止采集并写事件（不让磁盘失控）。**不写** `controllerBond`/密码/账号/位置；只有帧与状态事件。恢复后追加到同一路径。
- **状态**：`active/armed`、是否连接、最后控制器帧时间、最后错误；`status()` 返回。停止后保留 `lastCapture` 日志路径供 Dart 读取（Dart `clearLog` 后清空）。
- 前台/后台切换由系统生命周期与 Dart 调用共同驱动：Dart 在 `paused/hidden` 时调用 `startCapture`；原生在 `applicationWillEnterForeground` 是否自行停止？——**不自行停止**，由 Dart 在 `resumed` 调 `stopCapture`，避免与 Dart 回放/重连竞争；原生若发现 App 已 active 且仍 active，可在极短超时后自停并写事件（兜底）。恢复启动（后台）时若 App 实际是前台状态，原生立即按“停止并保留日志”处理。

### 5.5 前台 Dart 记录（与后台回放共用一套状态机）

- `RideStore` 监听 `EvBleController`：每个新的 `controllerReading`（时间 `updatedAt`、`rpm`）产生速度样本；每个新的 `bmsReading`（`packVoltageVolts`、`currentAmps`、`updatedAt`）产生能量样本。样本送入 `RideAccumulator`；同时更新首页的当前速度（仅当控制器在线）。
- 前台采样频率沿用现有轮询（控制器约 5 Hz，BMS 约 1–2 Hz）；后台原生默认控制器 250 ms、BMS 约 1.2–1.3 s 一对；累加器对两种频率都适用。
- 会话状态机与记录生成都放在纯 Dart 的 `RideAccumulator`，前台与后台回放走同一入口；因此切前后台不会改变规则。

## 6. 会话规则（纯 Dart；默认值可由 plan 微调但需测试）

- **速度**：`speedKmh = |rpm| × circumferenceMm × 60 / 1_000_000`。合法范围 0–160 km/h；超出视为无效样本（不触发开始/不参与最高/不积分）。
- **轮周**：设置项（记录页的“车速校准”）。预设（**后轮估算滚动周长**，来自公开 12 寸轮胎模型的名义值，默认载重/胎压）：`100/80-12 → 1420 mm`（**默认预设**，AE4 SE 常见后胎规格；实现前再向用户确认一次后轮胎壁字样）、`90/90-12 → 1426 mm`、`80/90-12 → 1371 mm`、`自定义`（允许 800–2200 mm）。取值与预设名存 `ev_ride_wheel_preset`/`ev_ride_wheel_circumference_mm`。界面/Spec 明确写着是“由后轮胎规格估算的滚动周长，载重/胎压/磨损会有约 ±2–3% 误差；可按实测或 GPS/云端总里程核对后修改”。不提供云端自动校准（非目标）。
- **开始骑行**：有控制器样本且 `speed ≥ 2 km/h` 连续 ≥1 秒（≥2 个样本）→ 开始一程；`startedAt` = 首次超阈样本时间。无活动骑行时，零速/极小抖动不生成记录。
- **在动**：间隔内平均速度 ≥ 1 km/h 记为行驶时间；<1 km/h 记为停车。停车不累计行驶时间，也不积分距离（但停车期间仍在会话里，能量可继续计入，见下）。
- **里程**：对相邻控制器样本做梯形/平均速度积分：`Δkm = dt × (v0+v1)/2 / 3600`，仅当 `0 < dt ≤ 5 s` 且两端有效（无效段跳过，不补零）。
- **电量**：对相邻 BMS 样本做梯形功率积分：`ΔWh = dt × (V0·I0 + V1·I1)/2 / 3600`，仅当 `0 < dt ≤ 10 s`、`ΔWh ≥ 0`（放电为正；负值不计，充电不冲减骑行电耗）；记录 `energyWh` 为该程积分。BMS 断档时这段不计（不估算）。
- **配对（用于电耗学习）**：只在**同一时间区间内控制器与 BMS 都有效**时同时累计“配对里程/配对电量”；任一缺失的那段两个配对累计都不加。记录同时保留各自覆盖的 `distanceKm`/`energyWh` 作为展示值；`pairedCoverage = pairedKm / distanceKm`（无里程时为 0）。
- **最高时速**：有效速度样本的 1 秒滑动平均的最大值（样本太少时取已覆盖窗口），四舍五入到整数（或 1 位小数，二选一在 plan 定；展示整数 km/h）；上限 160。
- **平均时速**：`distanceKm ÷ (movingSeconds/3600)`；只在里程>0 且行驶时间>0 时有值；展示整数（或 1 位小数）。**平均按行驶时间（不含停车）**，记录里另显示总时长与行驶时长。
- **结束骑行**：
  - 前台：连续 5 分钟没有在动样本（或控制器断连且重连失败/被停止）→ 结束；`endedAt` = 最后在动样本时间（+ 其后的短暂滑行窗口按样本）。 
  - 后台回放：同一规则按时间戳回放；原生停止事件/无样本间隔也触发同一结束逻辑。
  - 之后再有运动则开新的一程。
- **断档/缺口**：会话里记录所有 `> 5 s`（速度）或 `> 10 s`（能量）的无样本区间与切换交接区间；`gapCount`、`gapSeconds`、`hadBackground`（有后台回放样本）、`pairedCoverage` 决定质量标签。回放不跨缺口积分（按上面的 dt 阈值）。
- **完整性（能否学习）**：一程可进学习需同时满足：`distanceKm ≥ 0.2`（配对的 `pairedKm ≥ 0.2`）、`pairedCoverage ≥ 0.95`、`pairedWhPerKm ∈ [10, 250]`、`pairedWh > 0`、无单次 > 10 s 的配对断档（`maxPairGap ≤ 10 s`）。满足才并入学习（写入记录 `usedForLearning=true`）；否则记录照存、展示（电耗非空时用 `pairedWh/pairedKm` 显示并标注“不完整/未计入学习”，没有配对里程显示 `--`）。
- **只有控制器 / 只有 BMS**：只有控制器能开始并记录里程/平均/最高；`energyWh=null`、`whPerKm=null`，不可学习，质量标签“未接入保护板”。只有 BMS 无法开始骑行（没有速度）。
- **时钟**：使用 wall-clock 毫秒时间戳（要跨前后台/重启合并）；遇到 `dt < 0` 或超大跳变（> 10 s）按断档处理，不积分；不伪造单调时间。
- **精度声明**：速度是“RPM × 估算滚动周长”的换算值，不是原车表显；文档与校准页都要写明。

## 7. 数据、记录与学习

### 7.1 记录模型（Dart，可 JSON 序列化；字段名在 plan 定）

`RideRecord { id, startedAt, endedAt, movingSeconds, totalSeconds, distanceKm, avgSpeedKmh, maxSpeedKmh, energyWh?, whPerKm?, pairedKm, pairedWh, pairedCoverage, gapCount, gapSeconds, maxPairGapSeconds, hadBackground, usedForLearning, wheelCircumferenceMm, wheelPreset, speedSampleCount, bmsSampleCount, incompleteReasons[] }`。`id` 用开始时间+随机/序号；时间存 UTC epoch ms（显示按本地时间）。

### 7.2 持久化

- 记录：`SharedPreferences` 键 `ev_ride_records_v1`（JSON 数组，最新在前；上限例如 1000 条，超出丢最旧并提示）；活动会话：`ev_ride_active_v1`（accumulator 序列化 + 最后处理样本时间 + 最后 ingest 的原生日志 seq）；轮周：`ev_ride_wheel_*`。
- 现有 `range_learn_*` 键继续使用（见 7.4）。轮周/记录不依赖网络/账号；数据只在 App 沙盒（+ 原生 Application Support 日志），不上传。
- 活动会话落盘：前台每 ≤2 s 或每若干样本节流写一次；进入后台交接前强制写一次；每次回放完后台日志后写一次。崩溃最多丢最近 ~2 s 的前台样本（按缺口处理）。
- 记录删除：确认对话框后删除；若该记录曾被用于学习，**不**从累计里扣回（简单、诚实：写“删除记录不会回滚已学到的电耗”；plan 可决定是否重算——本设计选择不回滚）。

### 7.3 后台原始日志回放（Dart）

- `RideCaptureReplay`：读 JSONL → 按 `wallMs` 排序（原生日志本就有序；按 seq 校验）→ 每个通道按现有协议规则重组帧：控制器：AA55 帧（`LingboFrameAssembler`）取 0x22 reply；彦阳：FC03 帧（`YanyangFrameAssembler`）配对 `basic`/`status` 得 `YanyangBReading`（`decodeB`，`updatedAt` 用该组最后一帧的 `wallMs`）。把每帧的 tx 事件用于确定 pending 的 register/长度（与现有 `_bmsQuery` 的配对规则同构），rx 是通知块。重组不了的日志行忽略并计数。
- 回放得到的样本流（controller: rpm、ts；bms: V、I、ts）按时间顺序喂给**当前活动会话**的累加器（或空闲状态机→可能开始新会话）。回放前后用 `(logPath, lastSeq)` 与时间戳去重（记录已 ingest 的 seq；重复读取不重复计）。成功后 `clearLog` 并写 `ev_ride_active_v1`。
- 回放是纯函数 + 文件读取分离，可用单元测试用真实/合成原始日志验证（复用现有协议测试的帧构造器）。
- 如果日志里有原生“停止/断连”事件，只作为调试/质量标记，不改变按样本间隔的会话规则。

### 7.4 电耗学习与续航（关键改动）

- `ConsumptionLearning` 保留现有 `totalWh/totalKm` 与阈值（0.5 km 启用、默认 50 Wh/km、10–250 Wh/km 合理范围）；新增纯函数 `addLocalRideSample(learning, {pairedWh, pairedKm})` 或等价：合格的一程把 `pairedWh/pairedKm` **直接加到** `totalWh/totalKm`（不再需要日快照；日快照字段保留做兼容/迁移）。
- **停止云端配对**：`RidePage._observeLearning`（现在按 `measuredWhToday` 与 `cloud.rideSummary.todayMileageKm` 增量配对）**移除**；新样本只来自完整本地骑行（回放或前台结束的一程）。旧 `range_learn_total_*` 已学到的累计保留为种子；云端电耗/里程不再写入学习。这样同一程不会既算云端配对又算本地骑行。
- **续航来源优先级**（改 `RidePage` 现有顺序）：
  1. 本地/既有 `learnedWhPerKm`（`totalKm ≥ 0.5`）→ `remainingKwh / (learned/1000)`，提示“按实测电耗”（离线可用，不需要 `cloudRange`）；
  2. 否则若 `estimateRange`（云端本月/今日电耗）可用 → 现有云端提示“按本月/今日电耗”；
  3. 否则有 `remainingKwh` → 默认 50 Wh/km，提示“按默认电耗”；
  4. 否则“数据不足/加载中”。
  - 对应修改 `RidePage` 的 rangeHint 逻辑与测试（旧行为测试需更新并保留对云端路径/默认路径的覆盖）。
- 一程在结束时立即并入学习（记录落盘 + 学习写盘）。如果进入后台时该程未结束，回前台回放结束它后再并入。
- 没有完成任何合格骑行时，首页仍按旧种子/云端/默认显示；不显示“按实测电耗”除非 `learned != null`。

## 8. 界面（浅色/深色、1.3× 都要过）

### 8.1 首页主仪表（`ride_page.dart`）

- 在右侧数值区新增 **“时速”** 指标：标签「时速」，数值如 `24 km/h`（无有效控制器速度时 `--`）；建议放在状态行下、功率/预计续航一行之上，作为单独一行（右侧列高度仍小于 SOC 环 144，不新增卡高；实现后以 390×844 一屏/1.3× 测试校准）。不改变现有 功率/预计续航/来源/状态 行。
- 只有控制器在线且速度为有效换算值时才显示数字；纯云端或只有 BMS 时 `--`。速度不进入来源胶囊（来源仍是 BMS 实时/控制器实时/极核云端）；“时速换算”的说明放校准页与脚注（必要时脚注保持原文不改）。
- 预计续航提示与数值按 §7.4 的来源切换。加载骨架（已登录无数据等）保持现有规则；时速在骨架里也显示 `--`。

### 8.2 新的第三个底部标签“记录”（`home_page.dart` + `ride_records_page.dart`）

- 底部标签：**骑行 / 记录 / 设置**（“记录”放中间，图标用 `Icons.history_rounded`/`Icons.route_outlined`，选中态填充版）。`IndexedStack` 第三个孩子是 `RideRecordsPage`；首页/设置现有测试同步更新。`-evStartTab` 扩展：`records`/`2` → 第三标签（`initialHomeTabFromArguments` 返回值仍为 int；现有 0/1 不变）。
- 页面（`Scaffold` + `SafeArea(bottom:false)` + `ListView`，`AppScreenTitle('骑行记录', subtitle: '本机记录 · 不依赖云端')`）：
  - **进行中/最近**：有活动骑行时顶部卡显示“骑行中”+ 实时累计（里程、时长、平均、最高）；无活动时不留空卡（或显示最近一程摘要，plan 二选一；推荐有活动才显示进行中卡）。
  - **车速校准行**：如 `后轮滚动周长 1420 mm ›`（副标题 `按 100/80-12 后胎估算`）；点开 BottomSheet/对话框（见 8.3）。活动骑行时只展示不可改（提示“下次骑行为准”），也可改后从下一个样本起生效——本设计选择**活动骑行期间不能改**。
  - **记录列表**（最新在前，按开始时间倒序；同一天可加日期分组，plan 定；不强制）：每条记录卡片包含：时间范围（如 `今天 19:02–19:26`）、**里程**（大号）、**平均时速 / 最高时速 / 电耗**（四宫格/2×2）、次要：骑行时长、消耗电量 Wh、质量标签。电耗 `--` 时显示“未接入保护板/数据不足”。
  - 质量标签（胶囊/小字）：“含后台记录”（有原生后台样本）、“前台记录”（无后台）、“有缺口 · 不计入电耗学习”（`usedForLearning=false` 且已有配对数据/覆盖不足）、“未计入电耗学习”（其他原因，简洁为主，plan 定文案）。至少一个能区分“进入学习/未进入学习”的标签。
  - **空状态**：居中/卡片文案「还没有骑行记录」+「打开 App 并连接控制器后开始骑行，记录会自动保存在本机。」+ 校准行仍在。
  - **删除**：每条卡片右上/底部一个删除按钮（`Icons.delete_outline`，≥44pt），确认 `AlertDialog`：标题「删除这条骑行记录？」、正文「删除后无法恢复，已学到的电耗不会回滚。」、按钮「取消」/「删除」（错误色）。
  - **底部说明**（小字，原文案在 plan 定稿）：“车速由控制器转速与后轮滚动周长换算，载重/胎压会让实际周长有约 ±2–3% 的差异。骑行中锁屏或切到后台，会由系统后台采集继续记录；强制退出 App、重启手机或系统回收可能中断，记录会标明缺口，有缺口的数据不参与电耗学习。”
- **不修改**设置 Hub 的布局（不加行，避免破坏 0.9.0 的 390×844 一屏）。

### 8.3 车速校准 BottomSheet/对话框

- 标题「车速校准」；说明“时速由控制器转速 × 后轮滚动周长换算，是估算值，不是原车表显”。
- 预设单选/列表：`100/80-12（默认，约 1420 mm）`、`90/90-12（约 1426 mm）`、`80/90-12（约 1371 mm）`、`自定义…`；自定义显示数字输入框（单位 mm，范围 800–2200）；保存按钮「保存」/「取消」。保存写 `ev_ride_wheel_*`，立即影响首页时速与之后开始的骑行；活动骑行期间入口禁用（见 8.2）。
- 预设数值与误差说明（±2–3%、载重/胎压/磨损）必须显示；不写“精准/官方时速”。

### 8.4 可访问性 / 适配

- 所有新按钮≥44pt；时速/记录卡片用语义颜色；`Semantics` 标注（如时速 `时速 24 公里每小时`；记录卡合并关键数值）；明暗主题走 `buildAppTheme`；390×844 默认字号与 1.3× 均无溢出（记录页可纵向滚动；首页一屏测试保持）；深色/1.3× 由 widget 测试覆盖。

## 9. 测试策略与验收

### 9.1 自动化（Dart，可本地/CI 跑）

- 纯逻辑单测：RPM→时速公式与非法值；轮周预设；`RideAccumulator` 的开始/在动/停车/积分（速度梯形、电量梯形、配对覆盖）/最高 1s 平滑/平均/结束（5 分钟无在动、断连、时间戳倒流/跳变）/只有控制器/缺 BMS/充电负功率/跨天；合格样本判定（≥0.2 km、覆盖 ≥95%、10–250 Wh/km、maxPairGap ≤10 s）；`addLocalRideSample` 与学习阈值；旧总量种子保留；云端配对不再喂样本（`RidePage` 测试改）；续航优先级（本地实测 > 云端 > 默认 > 数据不足）与提示文字。
- 回放单测：合成/真机原始日志（控制器 0x22 帧、彦阳 basic+status 帧、tx/rx、事件）→ 样本/累加结果；乱序/截断/未知行/重复 ingest 去重/成功清日志；日志缺失时安全。
- `RideStore` 测试（注入 fake bridge/时钟/存储）：前台样本、进入后台时状态落盘与交接触发（armed 条件、无在线控制器不交接）、回前台 stop→ingest→reconnect 的顺序、恢复后在后台时段内开始/结束的骑行生成记录、删除、轮周修改、持久化/重启恢复。
- Widget：首页时速 `--`/数值、续航提示；记录页空状态/进行中/历史卡/质量标签/删除确认/校准弹层/预设与自定义/1.3×/深色；第三标签与 `-evStartTab records|2`；现有首页/设置/云端/记录之间导航。
- 既有测试不降级：BLE 设置、自动连接、云端页、Home 一屏、加载骨架、Hub 安全区等全绿；受生命周期/导航变化影响的断言更新并保留原行为覆盖。
- 静态：`flutter analyze` 干净；Swift 侧至少一个可在 CI（macOS runner）运行的自检/测试（见 9.2）；全量 `flutter test` 记录数量。

### 9.2 原生与真机（需要用户配合的验收）

- `Info.plist` 含 `bluetooth-central`（+既有 `fetch`）；`xcodebuild`/CI 构建成功（unsigned IPA）；安装 0.10.0+25。Swift 引擎的纯辅助（请求帧白名单校验、原始日志行编码/JSONL、最小 RPM 解析）有 Swift 测试（CI 的 macOS runner 上跑 `swift test`/`xcodebuild test` 的轻量方案，plan 定具体命令）；解析与记录的最终正确性由 Dart 回放测试保证。
- **真机锁屏实骑**（用户配合）：前台打开 App、确认控制器与 BMS 在线、首页显示时速；保持 App 打开后锁屏骑行 10–20 分钟，再解锁回到 App；核对：出现该次骑行记录、里程/平均/最高/电耗合理、记录有“含后台记录”且覆盖 ≥95%（或如实显示缺口）；拉取原生原始日志确认锁屏期间帧在持续到达（通过 `pymobiledevice3 apps pull` 或 QA 通道取日志，不泄露到外部）。
- **App 后台被系统回收后的恢复**（尽量验证）：实骑中模拟系统终止（或 QA 强杀）后重新打开：从已落盘日志/活动状态恢复行程到最后一个样本；缺口被标注；不生成虚假数据。iOS 用户上滑强杀/重启后不保证续采——文档与界面说明；若无法复现，如实记录为未验证。
- **交接**：锁屏→解锁→再锁屏多次，检查是否出现重复记录/重复计数、断档是否合理、FBP 是否在前台自动重连（连接状态与读数恢复）；无骑行时锁屏仍按旧行为断开（不启动原生）。
- **只读审计**：真机日志/抓包核对原生只发了 `bmsFrames`（0x003F/0x0001/0x0050）、`controllerFrames`（0x20 一次、0x22）、`AT+BOND` 一次；没有扫描、没有其它写入、没有网络；日志文件无 `AT+BOND`/密码串。
- **电池**：记录锁屏 10–20 分钟前后的电量下降，写进验证记录；说明后台采集的耗电代价。
- **缺省数据**：未连接控制器时首页时速 `--`、不产生记录；只有控制器（BMS 未连）时记录显示里程/均速/极速但电耗 `--` 且不进学习。
- 用真实骑行与云端当天的 `maxSpeed`/总里程做一次对照（若在线）写入验证记录；若偏差明显，调整默认预设/提示用户校准（不改公式）。

### 9.3 文档与交付

- README 使用说明（时速、记录页、校准、后台采集边界与耗电）、范围条目（把“只显示 RPM、不做时速换算”“锁屏即断开”两条改成新行为并说明只读仍不变）、QA 参数（`-evStartTab records|2`）；DESIGN 更新首页（时速）、新记录页、车速校准、后台策略；版本 `0.10.0+25`。
- 继续只推 main，不打 tag / 不发 Release（最新 Release 仍 v0.6.0）；CI 构建、iloader 安装、截图（记录页/校准/首页时速；真实骑行记录截图若能配合）、README/DESIGN/Studio 需求文档与评论。

## 10. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| iOS 限流/挂起/回收原生引擎 | 锁屏记录有缺口或中断 | 后台模式 + CoreBluetooth 状态恢复 + 持续落盘 + 原生 armed 停止规则；记录如实标缺口、不进学习；真机锁屏实骑作为验收门槛；接受“尽力而为”，强杀/重启/低电量不保证 |
| FBP 与原生同时持有外设 | 连接失败/互相挤掉 | 严格顺序交接（FBP 断开确认→原生连接；原生停止确认→FBP 重连）；启动期 `isCaptureActive()` 抑制 FBP 自动连接；原生不扫描 |
| 交接断档造成记录碎片 | 里程/电耗偏差 | 累加器按时间与 dt 阈值只积分有效区间；配对覆盖与缺口标注；小断档不断会话，大断档结束/不计学习；验证解锁/锁屏多次 |
| 轮周不准 | 时速/里程误差 2–3%+ | 预设默认 + 可改滚动周长；文档/校准页说明估算与误差；真机对照云端极速/里程；不宣称“官方/精准”；未来 GPS/云端校准另立 |
| 协议漂移（Swift 写入的帧与 Dart 不一致） | 设备不应答/写错 | Dart 生成全部帧作为 config，Swift 只原样写并校验白名单；无 Swift 自造命令；日志含 tx 帧，回放对账；设备验收 |
| 凭证泄露 | Keychain 密码进入日志/配置 | bond 只存 Keychain（AfterFirstUnlockThisDeviceOnly）和内存；原始日志只写帧（AT+BOND 帧也**不**写日志——tx 写 AT 时用占位/丢弃 hex）；`stopCapture` 清 Keychain；代码审查 |
| 电量消耗 | 骑行/停车时耗电 | 后台仅在 armed 条件满足时运行；无运动 10 分钟自停；控制器 250ms、BMS 约 1.2s 的保守间隔；记录真实电量下降；`maxCaptureMs` 3h 兜底 |
| 活动状态/日志重复或丢失 | 重复计程/漏计 | 活动状态节流落盘 + 日志 seq 去重 + 成功后清日志 + 回放幂等测试；进入后台前强制落盘；时间戳阈值 |
| 既有功能回归 | 自动连接/前台记录/续航行为变化 | 只在 armed 条件下的后台路径改行为；前台 FBP 与 UI 结构保持；现有测试更新+新增；CI/真机冒烟（首页/设置/云端/记录） |
| 无本机 Mac，Swift 迭代慢 | 交付周期 | Swift 限界（只做后台采集引擎与原始日志）；CI 构建 + 真机安装；先合入可在 CI 编译的骨架与 Dart 逻辑，再开后台能力（任务顺序见 plan）；每次 Swift 改动尽量小步 |
| 出厂轮胎规格不确定/用户车胎已换 | 默认周长偏差 | 默认 100/80-12 预设（约 1420 mm）+ 页面可改；实现前向用户确认后轮胎壁标注；真机对照校准 |

## 11. 明确留给实施计划的事项（builder 自行决定，不阻塞批准）

- 具体文件/类/方法签名与拆分；`RideStore` 与 `ConsumptionLearning` 的精确接口；`RideAccumulator` 的状态字段与序列化格式；JSON 字段名与版本号。
- 轮周预设的精确 mm 值、显示的小数位数/取整；记录列表是否按天分组；质量标签的精确文案与颜色。
- 默认轮询间隔（已给建议值）：`controllerPollMs=250`、`bmsBasicToStatusGapMs=600`、`bmsCycleGapMs=600`、无运动停止 10 分钟、最长 3 小时、重连 3 次 1/2/4 s——可在实测电池/连续性后微调并记录。
- Swift 测试的落地方式（SwiftPM/XCTest/CI 步骤）；日志 JSONL 的具体 schema 与轮转大小；Keychain service/account 命名。
- 版本号与提交切分；是否需要 `-evStartTab records` 之外的 QA 参数（如原生后台自检）。
- 后台采集的“armed”是否要求控制器在线即可（本设计：`autoConnect && controllerId != null && (controllerOnline || activeRide)`），以及无运动 10 分钟是否合适（按真机电池实测可调）。

## 12. 以后可单独做的事（不在本轮）

- 官方 App/车机或 I6328A OBD 蓝牙协议调研（直接读原车速度/扭矩）与多设备支持。
- GPS 速度/距离用于校准或兜底；云端总里程一键校准。
- 骑行轨迹/速度曲线/导出/云记录合并；多车/多轮周配置；锁屏通知实时速度；自动上传（默认不上传）。
