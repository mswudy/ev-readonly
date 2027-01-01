# 信息架构与日常操作流优化 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-subagent-driven-development or superpowers-executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把设置改成一屏 Hub 并把极核云端详情改成 5 个分段标签，让日常动作（签到、积分、骑行、蓝牙管理、云端偏好）更短、更清楚，同时保留全部功能与只读边界。

**Architecture:** 设置 tab 保留 `AppSettingsPage` 作为 Hub（连接 / 云端偏好 / 诊断与关于三组），蓝牙配置迁到独立 `BluetoothSettingsPage`，只读声明迁到 `AboutPage`；已登录的 `CloudPage` 在 AppBar 下方用自定义分段控件显示 `概览 / 电池 / 骑行 / 消息积分 / 更多`，每段一个 `ListView`；未配置/未登录沿用原线性流程。首页空状态换紧凑两行引导。新增只读 QA 启动参数用于真机截图。

**Tech Stack:** Flutter 3.50.x / Dart 3.14（本机无 Xcode，IPA 由 GitHub Actions 构建，iloader 装到 iPhone）、`material_ui` 组件 + 现有 `buildAppTheme`/`AppCard`/`AppScreenTitle`/`SectionHeader`/`AppSpace`、`cupertino_ui` 的 `CupertinoSwitch`、SharedPreferences（仅现有键）、`flutter_test`。

**Spec:** `docs/superpowers/specs/2027-01-01-information-architecture-daily-flow-design.md`（已获用户批准；本计划以其为约束）。

## Global Constraints

- 不改 `lib/cloud/**`、`lib/ble/**`、`lib/protocol/**`、`lib/diagnostics/**` 的接口与行为；不改持久化键/格式；不新增依赖。
- 既有只读/隐私/后台限制/单会话文案逐字保留并放在 §6.1 规定的新位置（见 Spec）。
- 既有行为覆盖不得下降：受导航影响的测试断言更新后，必须仍断言原行为；另加新测试（Hub 摘要、分段隔离、原文案保留、全局提示、QA 参数）。
- Hub 在 390×844、1.0× 字号下无需滚动显示 6 个入口/开关；1.3× 字号只要求不横向溢出，可滚动。
- 视觉遵循 `DESIGN.md`：AppScreenTitle / SectionHeader / AppCard / AppSpace、44pt 触控、`buildAppTheme` 明暗主题。
- 仅推 `main`，不打 tag / 不发 Release（用户已批准的 Spec 约束；CI 由 main push 触发）；版本在 Task 5 升到 `0.9.0+24`。
- 计划中的命令在 `ev-readonly/` 下执行，PATH 前置 `C:\dev\flutter\bin;C:\dev\git\cmd`（发布用再加 `C:\dev\gh\bin`）；测试命令统一 `flutter test`，静态检查 `flutter analyze`。

## Review Focus

1. **设备名缺失/变化**：Hub 的蓝牙摘要与蓝牙页设备行必须随实际保存的名字变化；两者都无时显示占位（Hub「未选择设备」、设备行「未选择」），不得出现写死的 YY-AE4S-DFE4 / LBMC-87078F / “候选”。
2. **云端三态**：未配置、未登录时不得出现分段标签；登录后各段只显示自己的卡片；退出登录（更多 → 确认）后回到登录卡且无残留分段状态。
3. **全局反馈 vs 分项错误**：`cloud.error`/`cloud.notice`/刷新进度在分段控件上方，切换标签仍可见；`sectionErrors`（home/widgets/battery 等）只在所属卡片/分段出现，不串段。
4. **原文案逐字保留**：Hub 偏好下方 iOS 限制脚注、已登录“更多”底部的云端信息横幅与每日签到页脚、未登录页脚、凭据更换说明、关于页只读声明，全部仍在且文字未改。
5. **大字号与长内容**：1.3× 字号下 Hub 行/设备列表/五段标签/信息横幅无溢出（分段标签可缩放不换行）；长地址、长设备名、长说明在窄屏不溢出且可读。
6. **QA 参数边界**：`-evSettingsPage` / `-evCloudTab` 缺值、非法、别名（`1` 之类）回退默认，不崩溃；`-evCloudScroll` 解析保留。

---

### Task 1: Settings hub + 蓝牙设备页 + 关于页 + 共享设置组件

**Files:**
- Create: `lib/ui/settings_widgets.dart`（`SettingsRoundIcon`, `SettingsSwitchRow`, `SettingsNavRow`, `SettingsDeviceRow`）
- Create: `lib/ui/bluetooth_settings_page.dart`（`BluetoothSettingsPage({required EvBleController ble})`）
- Create: `lib/ui/about_page.dart`（`AboutPage()`）
- Modify: `lib/ui/app_settings_page.dart`（`AppSettingsPage` → 一屏 Hub；保留 `_openCloud`/`_openTestLog`/`'测试记录'`/`TestLogPage` 接线）
- Test: `test/widget_test.dart`, `test/home_tab_test.dart`, `test/ui_resilience_test.dart`

**Interfaces:**
- Consumes: `EvBleController`（`autoConnect`, `setAutoConnect`, `bmsName`, `controllerName`, `bmsPhase`, `controllerPhase`, `isScanning`, `scanResults`, `setupError`, `scanError`, `bmsError`, `controllerError`, `bmsWanted`, `controllerWanted`, `bmsId`, `controllerId`, `hasControllerPassword`, `startScan`, `stopScan`, `connectSelected`, `disconnect`, `selectBms`, `selectController`, `setControllerPassword`, `LinkPhase`）、`ZeehoCloudController`（`isLoggedIn`, `isConfigured`, `profile?.nickname`, `autoSignin`, `setAutoSignin`, `autoRefreshMinutes`, `autoRefreshLabel`, `setAutoRefreshMinutes`, `autoRefreshOptions`）、`TestLog.instance.count`、`shortDeviceId`（ble_widgets）。
- Produces: `BluetoothSettingsPage({required this.ble})`、`AboutPage()`、共享组件：
  - `SettingsRoundIcon({required IconData icon})`
  - `SettingsSwitchRow({required IconData icon, required String title, required String subtitle, required bool value, required ValueChanged<bool> onChanged})`（含 `MergeSemantics`）
  - `SettingsNavRow({required IconData icon, required String title, String? subtitle, required VoidCallback onTap})`（min height 64，`Semantics(button:true)`）
  - `SettingsDeviceRow({required IconData icon, required String role, required String? name, required String detail, required LinkPhase phase})`
- `AppSettingsPage({required ble, required cloud})` 签名不变。

- [ ] **Step 1: 先改测试（RED）**
  - `test/widget_test.dart`：设置 tab 首屏（1.0×）直接断言 Hub 六个入口/开关：`蓝牙设备`、`极核云端账号`、`自动签到`、`自动刷新云端数据`、`每 5 分钟`、`测试记录`、`关于与只读声明`（不再 `dragUntilVisible`），且 `扫描附近蓝牙` 不在 Hub 首屏。点 `蓝牙设备` 后断言 `扫描附近蓝牙`、`连接已选设备`、`自动连接已选设备`、`未选择` ×2、`凌博连接密码（6 位数字）`；返回后点 `极核云端账号` → `连接极核账号`、`极核云端`。
  - `test/home_tab_test.dart`：`-evStartTab cloud` 后改为断言 Hub（`蓝牙设备`、`极核云端账号`，无 `扫描附近蓝牙`/`车况`）；默认仍骑行（`车况`、`开始使用`）。
  - `test/ui_resilience_test.dart`：1.3× 字号下设置 tab 为 Hub 不溢出（可滚动）；点 `蓝牙设备` 后扫描/连接按钮上下排列；动态设备名测试改为进入 `蓝牙设备` 页后断言 `MY-BMS-X`/`MY-CTRL-Y`、`彦阳 BMS · FFE0/FFE1/FFE2`、`凌博控制器 · FFF0/FFC0`、无 `候选`。
  - 新增 Hub 摘要断言（可放 widget_test 或新 `test/ui/settings_hub_test.dart`）：预置 `ble_auto_connect=false` + 设备名/登录态（secure storage mock + MockClient 500）后 Hub 显示设备名摘要与 `已登录 · 昵称`；无设备时显示 `未选择设备`；切换 auto refresh 后显示新的 label；`TestLog.instance` 行数出现在 `测试记录` 副标题。
  - 文案保留：Hub 偏好卡下方断言 iOS 限制脚注原文 `iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。`；点 `关于与只读声明` 后断言只读声明原文片段（`只读采集：仅发送白名单读查询`、`登录凭据与密码只保存在本机钥匙串`）仍存在。
  - 运行命令：`flutter test test/widget_test.dart test/home_tab_test.dart test/ui_resilience_test.dart`；期望：失败（Hub 文案/导航尚不存在）。
- [ ] **Step 2: 实现共享组件与三个页面（GREEN）**
  - 新建 `settings_widgets.dart`（从现有 `app_settings_page.dart` 抽取 `_RoundIcon`/`_SwitchRow`/`_DeviceRow` 并改为公开 `Settings*`；新增 `SettingsNavRow`）。
  - 新建 `bluetooth_settings_page.dart`：`Scaffold(appBar: AppBar(title: Text('蓝牙设备')), body: SafeArea(AnimatedBuilder(ble) → ListView(padding 16, children: [AppCard(当前蓝牙卡内容)])))`；原样迁入自动连接开关、设备行、错误、密码输入与帮助文案、操作区（linked→断开+提示；未连接→扫描/连接，大字号 `MediaQuery.textScalerOf(context).scale(16) > 18.5` 时改为纵列）、setupError/scanError、扫描提示与结果、找不到凌博提示；`_passwordController` 与 `_connect` 移入该页。
  - 新建 `about_page.dart`：AppBar `关于与只读声明` + `ListView` 中的“只读与隐私” AppCard（现有文字原文）。
  - 重写 `app_settings_page.dart` 为 Hub：
    - `AppScreenTitle('设置', '设备、云端与诊断')`
    - Section `连接`：AppCard{ SettingsNavRow(蓝牙设备, `_deviceSummary`, push BluetoothSettingsPage), divider, SettingsNavRow(极核云端账号, `_cloudSummary`, push CloudPage) }
    - Section `极核云端偏好`：AppCard{ SettingsSwitchRow(自动签到, 原说明), divider, 自动刷新弹窗行（整行触发 PopupMenuButton；右侧 `autoRefreshLabel` + `expand_more`；保留说明原文“仅 App 在前台时按间隔刷新；打开或回到前台也会刷新一次”） } + (card below? Padding) 原文脚注 `iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。`
    - Section `诊断与关于`：AppCard{ SettingsNavRow(测试记录, 副标题带行数, push TestLogPage), divider, SettingsNavRow(关于与只读声明, '只读范围、隐私与本机存储', push AboutPage) }
    - 摘要：`_deviceSummary` = `[bmsName, controllerName]非空.join(' · ')`，空 → `未选择设备`；`_cloudSummary` = 登录→`已登录${nickname!=null ? ' · $nickname' : ''}`，否则 configured→`未登录 · 点击登录` / `未配置 · 点击登录`。
    - AnimatedBuilder 监听 `[ble, cloud, TestLog.instance]`；保留 `_openCloud`/`_openTestLog`；AppCard padding 用 AppSpace（行 padding 约 14/16）。
  - 更新 `ui_resilience_test` 等测试中的导航（若在 Step 1 已写好则此处不动）。
  - 运行：`flutter test test/widget_test.dart test/home_tab_test.dart test/ui_resilience_test.dart test/test_log_test.dart`；期望 PASS。
- [ ] **Step 3: 全量验证并提交**
  - `flutter analyze`（No issues found）→ `flutter test`（全绿）。
  - `git add lib/ui/settings_widgets.dart lib/ui/bluetooth_settings_page.dart lib/ui/about_page.dart lib/ui/app_settings_page.dart test/...`；`git commit -m "feat(ui): settings hub with dedicated bluetooth and about pages"`。

---

### Task 2: CloudPage 五段式标签 + 更多/退出登录 + 全局反馈

**Files:**
- Modify: `lib/ui/cloud_page.dart`
- Test: `test/cloud/cloud_page_test.dart`（更新并新增），可选新增 `test/ui/cloud_tabs_test.dart`

**Interfaces:**
- Consumes: `CloudPage({required cloud})` 现有构造；`_buildVehicleChooser/_buildSnapshotCard/_buildBatteryCard/_buildTireCard/_buildSigninCard/_buildPointsMessagesCard/_buildRidesCard/_buildConfiguredSummary/_buildLoginCard/_buildSetupCard/_MoreData/mergedVisibleCloudRaw`（沿用）；`cloud.error`, `cloud.notice`, `cloud.isBusy`, `cloud.sectionErrors`, `cloud.logout()`, `cloud.refreshAll()`。
- Produces: `enum _CloudTab { overview, battery, rides, messages, more }`；`_tab` state 默认 `overview`；分段控件标签 `概览/电池/骑行/消息积分/更多`；每段独立 `ListView`（PageStorageKey：`cloud-tab-${_tab.name}`），各段滚动控制器映射（或保留单控制器按初始段使用）；`cloudScrollOffsetFromArguments` 行为保留并作用于初始段。
- 更多数据：把 `_buildSnapshotCard` 中 `moreData` 计算与 `_MoreData` 移到 `更多` 段（保留 `mergedVisibleCloudRaw(...)` 过滤）；快照卡其余不变。

- [ ] **Step 1: 测试先行（RED）**
  - `test/cloud/cloud_page_test.dart` 改造/新增：
    - 已登录默认 `概览`：快照相关文本可见（如 `测试地址`、在线/SOC 等现有断言）；`电池与充电`、`每日签到`、`骑行统计`、`退出登录` 不在概览（分别属于其他段）；`更多数据` 不在概览。
    - 点 `电池` → `电池与充电`、`胎压（云端）` 与电池数值出现；点 `消息积分` → `每日签到`、`积分与消息`；点 `骑行` → `骑行统计`；点 `更多` → `更多数据（`（展开前/后）、`退出登录`、原信息横幅全文、原签到页脚全文、凭据说明原文（“内置 App 级凭据已启用”或“凭据已保存在本机钥匙串”/“保存新凭据”视 mock 而定）。
    - 未登录（登录卡）与未配置（凭据 setup）状态下 `概览`/`电池` 等分段不可见（`find.text('概览')` 等 findsNothing），凭据/登录卡仍在。
    - 错误反馈：mock gateway 返回错误 → `cloud.error` 文案在 `概览` 可见，切到 `骑行` 仍可见（全局区域）。
    - 退出登录：点 `更多`→`退出登录` → 对话框标题 `退出登录？` → 取消保持登录、分段仍在；确认后回到登录卡（`概览` 分段消失）。可在同一测试顺序执行或拆成两个（注意 addTearDown dispose）。
  - 运行 `flutter test test/cloud/cloud_page_test.dart`；期望新断言失败。
- [ ] **Step 2: 实现（GREEN）**
  - `_CloudTab` enum + `_CloudSegmentBar`（私有 widget 或方法）：高≥44、等宽 5 段、容器 `surfaceContainerHighest`、选中卡片色+主色文字、`FittedBox(scaleDown)` 标签、`Semantics(button:true, selected:…)`。
  - build 重构：
    - 未配置/未登录：保持现有 children 列表顺序（banner → setup / configured summary + login card → footer），**不渲染分段控件**。
    - 已登录：`Column(children:[ if (cloud.error != null) _MessageBanner(...), if (cloud.notice != null) _MessageBanner(...), if (cloud.isBusy) LinearProgressIndicator(), _CloudSegmentBar(...), Expanded(child: _tabBody(context)) ])`；`_tabBody` 返回 `ListView(key: PageStorageKey('cloud-tab-${_tab.name}'), controller: _tabControllers[_tab], padding: (16,12,16,32), children: ...)`。
    - AppBar actions：保留刷新（`cloud.isLoggedIn` 时）；移除登出 icon。
    - 概览：车辆选择器（>1）、`_buildSnapshotCard`（去掉 `_MoreData`）；电池：battery + tire；骑行：rides；消息积分：signin + points/messages；更多：已登录昵称行（有昵称时）、`_buildConfiguredSummary(context)`、`_buildMoreDataCard(context)`（AppCard 包裹 `_MoreData(raw: moreData)`；`moreData = mergedVisibleCloudRaw(...)` 从旧快照卡代码迁来）、退出登录按钮 + 确认对话框、信息横幅原文与签到页脚原文（AppCard/脚注）。
    - 退出登录确认：`showDialog<bool>`（title `退出登录？`，content `本机将清除登录令牌、手机号与车辆选择；App 凭据与云端偏好保留。`，actions `取消` / `退出登录`）；确认 → `await cloud.logout()`。
    - QA scroll：把旧 `_scrollController` 替换为每段控制器映射；`_applyDiagnosticCloudScroll` 用当前/初始段（默认 `overview`）的控制器并保留等待 hasClients 逻辑；`cloudScrollOffsetFromArguments` 仍在 `cloud_page.dart` 被引用。
  - `flutter analyze`、`flutter test test/cloud/cloud_page_test.dart` → PASS。
- [ ] **Step 3: 全量 + 提交**
  - `flutter test`（全绿）→ `git add lib/ui/cloud_page.dart test/cloud/cloud_page_test.dart` → `git commit -m "feat(ui): split cloud details into overview/battery/rides/messages/more segments"`。

---

### Task 3: 首页首次引导精简

**Files:**
- Modify: `lib/ui/ride_page.dart`（`_buildGetStartedCard` 内容；如无引用则删除 `_OnboardingStep`）
- Test: `test/widget_test.dart`（或新增 `test/ui/onboarding_test.dart`）

**Interfaces:**
- Consumes: `RidePage.showDashboard` 判定（不改）；`onOpenSettings` 回调（不改）。
- Produces: 紧凑空状态：`开始使用` + 一行说明 + 两行（`蓝牙设备`、`极核云端账号` 各带一行说明与图标）+ `前往设置` FilledButton；`widget_test` 现有 `开始使用`、`前往设置` 锚点保留。

- [ ] **Step 1: 测试先行（RED）**
  - 在 `widget_test.dart`（或新测试）断言空状态包含 `开始使用`、`前往设置`、`蓝牙设备`、`极核云端账号`、`选择彦阳保护板与凌博控制器，保存 6 位密码`、`手机号登录，自动签到并查看云端数据`；不再出现旧步骤标题 `连接并自动重连蓝牙` / `登录极核云端` / `一屏看全`（若旧文案存在）。点击 `前往设置` 后进入设置 Hub（`蓝牙设备`/`极核云端账号` 可见）。
  - 运行该测试 → 期望 FAIL。
- [ ] **Step 2: 实现（GREEN）**
  - 替换 `_buildGetStartedCard`：用 `AppCard(padding 18)`；标题 `开始使用`（titleLarge）；说明 `两步完成设置；之后打开 App 会自动连接设备并刷新云端数据。`；两行自建 `_SetupHintRow`（图标圆底/图标 + 粗标题 + 一行说明，样式与 SettingsNavRow 接近但不可点也可点，点击同 `onOpenSettings`）；按钮 `前往设置`。删除未使用的 `_OnboardingStep`（若无其他引用）。
  - 运行 `flutter test test/widget_test.dart` → PASS；`flutter test` 全绿。
- [ ] **Step 3: 提交**：`git add lib/ui/ride_page.dart test/...` → `git commit -m "feat(ui): compact first-run setup card on the ride dashboard"`。

---

### Task 4: QA 启动参数（深链与云端初始段）

**Files:**
- Modify: `lib/ui/launch_diagnostics.dart`（新增纯函数解析：`settingsSubpageFromArguments(List<String>)` → `'bluetooth'|'cloud'|'testlog'|'about'|null`；`cloudTabFromArguments(List<String>)` → `'overview'|'battery'|'rides'|'messages'|'more'|null`，按现有 `-evStartTab` 的 `-x value` / `-x=value` / 别名规则与未知值回退 null）。
- Modify: `lib/ui/home_page.dart`（启动时若解析到 settings 子页：在应用启动并切到设置 tab 后，`WidgetsBinding.instance.addPostFrameCallback` 用 `Navigator.of(context).push(MaterialPageRoute(builder: (_) => …))`；`cloud` → `CloudPage(cloud: _cloud)`，`bluetooth` → `BluetoothSettingsPage(ble: ble)`，`testlog` → `TestLogPage()`，`about` → `AboutPage()`；只触发一次，无 channel/异常静默）。
- Modify: `lib/ui/cloud_page.dart`（构造可选 `initialTab` 或读取 args 后设置 `_tab`；`-evCloudTab` 仅登录态生效，默认 overview）。
- Test: `test/home_tab_test.dart`（parser 用例 + 一个 widget 用例启动切到设置/打开子页）、`test/cloud/cloud_page_test.dart`（初始段可选）。

**Interfaces:**
- Consumes: 现有 `diagnosticsChannel.invokeListMethod<String>('launchArguments')`、`initialHomeTabFromArguments`、`cloudScrollOffsetFromArguments` 模式。
- Produces: `String? settingsSubpageFromArguments(List<String> arguments)`、`String? cloudTabFromArguments(List<String> arguments)`、`CloudPage({required cloud, String? initialTab})`（或等价）、HomePage 启动深链。

- [ ] **Step 1: 测试先行（RED）**：在 `test/home_tab_test.dart` 增加 parser 测试（`-evSettingsPage bluetooth`、`=about`、非法/缺值→null；`-evCloudTab battery`、`-evCloudTab=messages`、非法→null）；在 `cloud_page_test` 加 `initialTab: 'battery'` 时直接显示电池卡。运行 → FAIL。
- [ ] **Step 2: 实现（GREEN）**
  - `launch_diagnostics.dart` 纯函数解析（复用现有取值辅助；大小写不敏感或按现有风格；值白名单）。
  - `HomePage` 在 `initState` 调用一次性 `_applyDiagnosticStartTab()` 后，再异步读 args 并 push 对应子页（仅当诊断启动参数存在；需要 `mounted` 检查与 `Navigator` 可用后的 post-frame）。
  - `CloudPage` 增加 `initialTab` 并用 `cloudTabFromArguments` 在 `initState` 选初始段（已登录才生效；未登录忽略）。
  - 运行 parser/widget 测试 → PASS；`flutter test` 全绿。
- [ ] **Step 3: 提交**：`git add lib/ui/launch_diagnostics.dart lib/ui/home_page.dart lib/ui/cloud_page.dart test/...` → `git commit -m "chore(qa): diagnostic deep links for settings subpages and cloud tab"`。

---

### Task 5: 文档、版本与收尾验证

**Files:**
- Modify: `README.md`（使用说明：设置 Hub 与子页；云端 5 段；空状态两行；QA 参数；状态清单追加本版；测试数量）
- Modify: `DESIGN.md`（设置页/云端/空状态结构更新）
- Modify: `pubspec.yaml`（`version: 0.9.0+24`）
- Test: 全量 `flutter test`、`flutter analyze`；真机截图与 CI（人工/命令，不作为代码断言）

- [ ] **Step 1: 更新文档与版本**：按最终实现写 README 使用说明/QA 参数/状态条目与 DESIGN.md 的 §4/§5；`pubspec.yaml` 升 `0.9.0+24`；README 顶部加 v0.9.0 摘要。
- [ ] **Step 2: 收尾验证**
  - `flutter analyze` → `No issues found!`；`flutter test` → `All tests passed!` 记录准确数量（预期 316 + 新增）。
  - `git add -A`（只应包含 README/DESIGN/pubspec.lock 等本计划文件）；`git commit -m "docs: record settings hub, cloud segments and onboarding refresh (0.9.0)"`。
  - 推送 main → `gh run watch <id> --exit-status` 成功 → 下载 `ios-ipa-v0.9.0` → `inspect_ipa.py` 校验 VERSION `0.9.0 24` 与 `check_ipa_builtin.py` 四项 True → iloader 导入安装 → `pymobiledevice3 apps list` 确认版本 → 用 QA 参数启动并截图核对：Hub、蓝牙页、关于页、云端五段、加载/空状态、精简首页引导（浅色）；截图用完删除，不写入仓库/不外发。
  - 更新 README 状态条目与 Studio 需求文档/评论（验证结果与未验证项）；最终回答说明设计、提交、验证证据与缺口。

## Self-Review（计划作者自查）

- **Spec coverage**：设置 Hub（§6.1）、蓝牙页（§6.2）、关于页（§6.3）、云端分段与退出/全局反馈/信息文案（§6.4）、首页引导（§6.5）、QA 参数（§6.6）、测试（§9）、验收（§10）、风险（§11）均有任务；未纳入的 A/C 明确不做。
- **Step scan**：测试步骤均先写/改并运行到失败；实现步骤后有指定测试命令与期望；提交步骤以文件清单与提交信息结尾，无“TBD”。
- **Type consistency**：`BluetoothSettingsPage({required ble})`、`AboutPage()`、`SettingsNavRow/SwitchRow/RoundIcon/DeviceRow`、`settingsSubpageFromArguments`、`cloudTabFromArguments`、`CloudPage(initialTab)` 在 Task 1/2/4 间名称一致。
- **Review Focus**：设备名缺失/改名→Task 1 测试；三态与退出→Task 2 测试；全局反馈→Task 2 测试；原原文案→Task 1/2 文案测试 + Task 5 文档；大字号→Task 1/2 的 1.3× 测试；QA 边界→Task 4 parser 测试。
- **Proportion**：计划按“可独立验证的交付物”切 5 个任务，代码体量与 spec 相称；没有把完整 Dart 实现抄进计划（留给实施者按 Shared 接口编写）。
