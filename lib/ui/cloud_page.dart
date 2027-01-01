import 'package:material_ui/material_ui.dart';

import '../cloud/cloud_raw_fields.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../cloud/zeeho_models.dart';
import 'app_theme.dart';
import 'launch_diagnostics.dart';

/// Policy statements of the cloud page. They are kept verbatim and shown in
/// full: in the logged-out flow at the top / bottom, and in the logged-in
/// 更多 segment at the bottom.
const String _cloudInfoText =
    '云数据来自极核官方接口：仅在 App 前台刷新（打开 / 回到前台 / 手动 / 已设的自动间隔），'
    '不控车、不标已读、不后台轮询。登录可能顶掉官方 App（单会话）。';
const String _cloudPolicyText = '极核云端只做读取与每日签到；签到是唯一允许的账号写入动作。';

/// Segments of the logged-in cloud page. Only one segment is visible at a
/// time; each owns its own ListView and scroll controller.
enum _CloudTab { overview, battery, rides, messages, more }

extension on _CloudTab {
  String get label => switch (this) {
    _CloudTab.overview => '概览',
    _CloudTab.battery => '电池',
    _CloudTab.rides => '骑行',
    _CloudTab.messages => '消息积分',
    _CloudTab.more => '更多',
  };
}

class CloudPage extends StatefulWidget {
  const CloudPage({super.key, required this.cloud, this.initialTab});

  final ZeehoCloudController cloud;

  /// Optional QA / deep-link initial segment: `overview`, `battery`, `rides`,
  /// `messages` or `more` (case-insensitive). Null means "read
  /// `-evCloudTab` from the launch arguments, else overview". An unknown
  /// value falls back to overview. The segment is only visible while logged
  /// in; logged-out launches keep the normal credential / login flow.
  final String? initialTab;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  final TextEditingController _appId = TextEditingController();
  final TextEditingController _appSecret = TextEditingController();
  final TextEditingController _basic = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _code = TextEditingController();

  /// One controller per segment. Each visible ListView owns its ScrollPosition
  /// (the ListView is keyed by segment) and its offset is remembered in
  /// [_tabOffsets], so switching segments keeps each one's scroll position.
  final Map<_CloudTab, ScrollController> _tabControllers =
      <_CloudTab, ScrollController>{
        for (final tab in _CloudTab.values) tab: ScrollController(),
      };

  /// Last scroll offset of each segment, restored after switching back.
  ///
  /// The ListViews deliberately carry no PageStorageKey: a PageStorageKey on
  /// the list shares its storage slot with every scrollable / ExpansionTile
  /// below it (SelectableText's internal EditableText stores its offset under
  /// the same identifier), and the mixed bool / double states collide with a
  /// type cast error. Keeping the offsets ourselves has the same behaviour
  /// (each segment remembers where it was) without that shared bucket.
  final Map<_CloudTab, double> _tabOffsets = <_CloudTab, double>{
    for (final tab in _CloudTab.values) tab: 0,
  };
  _CloudTab _tab = _CloudTab.overview;
  bool _showCredentials = false;

  ZeehoCloudController get cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    for (final entry in _tabControllers.entries) {
      entry.value.addListener(() => _rememberTabOffset(entry.key));
    }
    cloud.start();
    // An explicit initial tab is applied synchronously so the very first frame
    // already shows it; the diagnostics channel is only consulted for the
    // launch-argument paths (and for the QA scroll offset below).
    final explicit = widget.initialTab;
    if (explicit != null) {
      _tab = _cloudTabFromName(explicit) ?? _CloudTab.overview;
    }
    _applyDiagnosticArguments();
    if (cloud.phone != null) _phone.text = cloud.phone!;
  }

  void _rememberTabOffset(_CloudTab tab) {
    final controller = _tabControllers[tab]!;
    if (controller.hasClients) _tabOffsets[tab] = controller.offset;
  }

  /// Switches the visible segment without any network request. The offset of
  /// the segment being left is remembered; the target's offset is restored on
  /// the next frame once its fresh ListView is attached (clamped to the new
  /// content length so a shorter list can never jump out of range).
  void _selectTab(_CloudTab tab) {
    if (tab == _tab) return;
    _rememberTabOffset(_tab);
    setState(() => _tab = tab);
    final target = _tabOffsets[tab] ?? 0;
    if (target <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _tabControllers[tab]!;
      if (!controller.hasClients) return;
      final maxExtent = controller.position.maxScrollExtent;
      controller.jumpTo(target > maxExtent ? maxExtent : target);
    });
  }

  _CloudTab? _cloudTabFromName(String? name) {
    final normalized = name?.trim().toLowerCase();
    if (normalized == null) return null;
    for (final tab in _CloudTab.values) {
      if (tab.name == normalized) return tab;
    }
    return null;
  }

  /// QA-only launch arguments:
  ///  * `-evCloudTab <name>` picks the first segment (the explicit
  ///    [CloudPage.initialTab] wins when given);
  ///  * `-evCloudScroll <px>` lands part-way down the initially shown segment
  ///    so on-device checks can inspect cards below the fold without touch.
  /// No arguments (plain launches, tests) leave the page on overview at the
  /// top; a missing native channel is silently ignored.
  Future<void> _applyDiagnosticArguments() async {
    List<String>? args;
    try {
      args = await diagnosticsChannel.invokeListMethod<String>(
        'launchArguments',
      );
    } catch (_) {
      args = null;
    }
    if (!mounted) return;

    var initialTab = _tab;
    if (widget.initialTab == null) {
      final requested = args == null
          ? null
          : _cloudTabFromName(cloudTabFromArguments(args));
      initialTab = requested ?? _CloudTab.overview;
      if (initialTab != _tab) setState(() => _tab = initialTab);
    }

    final offset = args == null ? 0 : cloudScrollOffsetFromArguments(args);
    if (offset <= 0) return;
    // Data and the first frame arrive asynchronously; wait (bounded to 10 s)
    // until the target list is long enough to reach the offset, then jump
    // once. The logged-out flow has no segments: its login list is the list
    // on screen, so the offset applies to that list instead.
    for (var i = 0; i < 40 && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      final controller =
          _tabControllers[cloud.isLoggedIn ? initialTab : _CloudTab.overview]!;
      if (!controller.hasClients) continue;
      final maxExtent = controller.position.maxScrollExtent;
      if (maxExtent >= offset || i == 39) {
        controller.jumpTo(offset > maxExtent ? maxExtent : offset.toDouble());
        return;
      }
    }
  }

  @override
  void dispose() {
    _appId.dispose();
    _appSecret.dispose();
    _basic.dispose();
    _phone.dispose();
    _code.dispose();
    for (final controller in _tabControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _saveCredentials() async {
    final ok = await cloud.saveAppCredentials(
      appId: _appId.text,
      appSecret: _appSecret.text,
      basic: _basic.text,
    );
    if (ok && mounted) {
      _appSecret.clear();
      _basic.clear();
      setState(() => _showCredentials = false);
    }
  }

  Future<void> _sendCode() async {
    await cloud.sendSmsCode(_phone.text);
  }

  Future<void> _login() async {
    final ok = await cloud.loginWithSms(phone: _phone.text, code: _code.text);
    if (ok && mounted) {
      _code.clear();
      // A fresh login always starts from the overview segment.
      setState(() => _tab = _CloudTab.overview);
      unawaitedRefresh();
    }
  }

  void unawaitedRefresh() {
    // Login succeeded; refresh and auto sign-in in the background.
    cloud.refreshAll().then((_) => cloud.tryAutoSignIn());
  }

  @override
  Widget build(BuildContext context) {
    // Listen above the Scaffold too: the refresh action and the segment /
    // login split both depend on cloud state, so the AppBar must rebuild
    // together with the body when the session changes.
    return AnimatedBuilder(
      animation: cloud,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('极核云端'),
          // Logout moved into 更多 (with a confirmation dialog) so it cannot
          // be triggered by a single stray tap on the AppBar.
          actions: [
            if (cloud.isLoggedIn)
              IconButton(
                tooltip: '刷新云数据',
                onPressed: cloud.isBusy ? null : () => cloud.refreshAll(),
                icon: cloud.isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
          ],
        ),
        // Logged in: a fixed global area (error / notice / progress) and the
        // segment bar above one ListView per segment. Logged out: the
        // unchanged linear credential / login flow, no segments.
        body: SafeArea(
          child: cloud.isLoggedIn
              ? _buildSignedIn(context)
              : _buildLinear(context),
        ),
      ),
    );
  }

  /// Unconfigured / configured-but-logged-out: the original linear order
  /// (info banner → progress → error / notice → setup or summary + login card
  /// → footer). No segment bar exists in these states.
  Widget _buildLinear(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final children = <Widget>[
      const _InfoBanner(text: _cloudInfoText),
      if (cloud.isBusy)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(),
        ),
      if (cloud.error != null)
        _MessageBanner(
          text: cloud.error!,
          color: colors.errorContainer,
          textColor: colors.onErrorContainer,
          icon: Icons.error_outline,
        ),
      if (cloud.notice != null)
        _MessageBanner(
          text: cloud.notice!,
          color: colors.secondaryContainer,
          textColor: colors.onSecondaryContainer,
          icon: Icons.check_circle_outline,
        ),
      if (!cloud.isConfigured)
        _buildSetupCard(context)
      else ...[
        _buildConfiguredSummary(context),
        _buildLoginCard(context),
      ],
      _buildPolicyFooter(context),
    ];

    return ListView(
      controller: _tabControllers[_CloudTab.overview],
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: children,
    );
  }

  /// Logged in: global feedback stays above the segment bar, so an error or a
  /// refresh in progress never disappears when the user changes segment.
  Widget _buildSignedIn(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (cloud.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _MessageBanner(
              text: cloud.error!,
              color: colors.errorContainer,
              textColor: colors.onErrorContainer,
              icon: Icons.error_outline,
            ),
          ),
        if (cloud.notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _MessageBanner(
              text: cloud.notice!,
              color: colors.secondaryContainer,
              textColor: colors.onSecondaryContainer,
              icon: Icons.check_circle_outline,
            ),
          ),
        if (cloud.isBusy)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: _CloudSegmentBar(selected: _tab, onChanged: _selectTab),
        ),
        Expanded(child: _buildTabBody(context)),
      ],
    );
  }

  Widget _buildTabBody(BuildContext context) {
    final children = switch (_tab) {
      _CloudTab.overview => _buildOverviewTab(context),
      _CloudTab.battery => <Widget>[
        _buildBatteryCard(context),
        _buildTireCard(context),
      ],
      _CloudTab.rides => <Widget>[_buildRidesCard(context)],
      _CloudTab.messages => <Widget>[
        _buildSigninCard(context),
        _buildPointsMessagesCard(context),
      ],
      _CloudTab.more => _buildMoreTab(context),
    };
    return ListView(
      // One element / ScrollPosition per segment. Without the key the list
      // element is reused across segments and its position carries the old
      // segment's pixel offset into the new one (ScrollableState re-attaches
      // the same position when only the controller changes).
      key: ValueKey<_CloudTab>(_tab),
      controller: _tabControllers[_tab],
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: children,
    );
  }

  Widget _buildPolicyFooter(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Text(
        _cloudPolicyText,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('退出登录？'),
          content: const Text('本机将清除登录令牌、手机号与车辆选择；App 凭据与云端偏好保留。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: colors.error),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('退出登录'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await cloud.logout();
    if (mounted) {
      // Next login starts on overview again: no stale "更多" selection.
      setState(() => _tab = _CloudTab.overview);
    }
  }

  // ---------------------------------------------------------------------------
  // Credential setup and login
  // ---------------------------------------------------------------------------

  Widget _buildSetupCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.key_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('连接极核账号', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '短信登录需要官方 App 3.0.6 的签名凭据（appId、appSecret、登录用 Basic）。'
              '本项目不内置任何密钥；请从你自己的官方 App 中取得后填入，'
              '只保存在本机钥匙串，不写入日志或代码。',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _appId,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'appId',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _appSecret,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'appSecret',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _basic,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Basic（可带或不带 Basic 前缀）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: cloud.isBusy ? null : _saveCredentials,
                icon: const Icon(Icons.lock_outline),
                label: const Text('保存到本机钥匙串'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '提示：短信发送和登录接口只对官方 App 3.0.6 的凭据开放；'
              '若返回 permit error，通常是凭据不匹配或版本已变更。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfiguredSummary(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final builtIn = cloud.usingBuiltInAppCredentials;
    return Card(
      child: ExpansionTile(
        leading: Icon(Icons.verified_user_outlined, color: colors.primary),
        title: Text(builtIn ? '内置 App 级凭据已启用' : '凭据已保存在本机钥匙串'),
        subtitle: Text(
          builtIn
              ? '发布构建注入，可直接短信登录；也可展开填入自己的凭据'
              : 'appId / appSecret / Basic 均不显示',
        ),
        initiallyExpanded: _showCredentials,
        onExpansionChanged: (value) => setState(() => _showCredentials = value),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '需要更换时重新填写并保存；清除会退出登录并删除令牌、手机号与设备选择'
                  '${builtIn ? '，随后继续使用内置 App 级凭据。' : '。'}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _appId,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '新的 appId',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _appSecret,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: '新的 appSecret',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _basic,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: '新的 Basic',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: cloud.isBusy ? null : _saveCredentials,
                  child: const Text('保存新凭据'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: cloud.isBusy ? null : cloud.forgetAppCredentials,
                child: Text(builtIn ? '退出并重置' : '清除凭据'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLoginCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('手机号 + 短信验证码登录', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              '同一账号同一时间只允许一个会话：登录后官方 App 可能被顶下线，反之亦然。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              maxLength: 11,
              decoration: const InputDecoration(
                labelText: '手机号',
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: '短信验证码',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: OutlinedButton(
                    onPressed: cloud.isBusy ? null : _sendCode,
                    child: Text(cloud.smsSent ? '重新发送' : '发送验证码'),
                  ),
                ),
              ],
            ),
            if (cloud.smsNotice != null) ...[
              const SizedBox(height: 6),
              Text(
                cloud.smsNotice!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: cloud.isBusy ? null : _login,
                icon: const Icon(Icons.login),
                label: const Text('登录并刷新云数据'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Dashboard
  // ---------------------------------------------------------------------------

  /// 概览: vehicle chooser (only when the account has more than one vehicle)
  /// and the cloud snapshot. The raw "更多数据" viewer moved to 更多.
  List<Widget> _buildOverviewTab(BuildContext context) {
    return <Widget>[
      if (cloud.vehicles.length > 1) _buildVehicleChooser(context),
      _buildSnapshotCard(context),
    ];
  }

  /// 更多: account, credentials / credential replacement, the raw payload
  /// viewer, logout, and the full policy statements (info banner + footer).
  List<Widget> _buildMoreTab(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = cloud.profile;
    return <Widget>[
      if (profile?.nickname != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '已登录：${profile!.nickname}',
            style: theme.textTheme.titleSmall,
          ),
        ),
      _buildConfiguredSummary(context),
      _buildMoreDataCard(context),
      const SizedBox(height: AppSpace.sm),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: cloud.isBusy ? null : _confirmLogout,
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.error,
            side: BorderSide(color: colors.error.withValues(alpha: 0.35)),
          ),
          icon: const Icon(Icons.logout_rounded, size: 20),
          label: const Text('退出登录'),
        ),
      ),
      const SizedBox(height: AppSpace.xl),
      const _InfoBanner(text: _cloudInfoText),
      _buildPolicyFooter(context),
    ];
  }

  /// The raw viewer keeps its [mergedVisibleCloudRaw] filtering; it only moves
  /// host from the snapshot card to a card of its own in 更多.
  Widget _buildMoreDataCard(BuildContext context) {
    final moreData = mergedVisibleCloudRaw(
      home: cloud.home?.raw,
      widgets: cloud.widgets?.raw,
      batteryInfo: cloud.batteryInfo?.raw,
      tirePressure: cloud.tirePressure?.raw,
    );
    if (moreData.isEmpty) return const SizedBox.shrink();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: _MoreData(raw: moreData),
    );
  }

  Widget _buildVehicleChooser(BuildContext context) {
    final vehicles = cloud.vehicles;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: DropdownButton<String>(
          isExpanded: true,
          value: cloud.selectedVin,
          hint: const Text('选择车辆'),
          items: [
            for (final v in vehicles)
              if (v.vinNo != null)
                DropdownMenuItem<String>(
                  value: v.vinNo,
                  child: Text(
                    v.vehicleName ?? '未命名车辆',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: cloud.isBusy
              ? null
              : (vin) {
                  for (final v in vehicles) {
                    if (v.vinNo == vin) {
                      cloud.selectVehicle(v);
                      break;
                    }
                  }
                },
        ),
      ),
    );
  }

  Widget _buildSnapshotCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final home = cloud.home;
    final snap = home?.snapshot;
    final widgets = cloud.widgets;
    final battery = cloud.batteryInfo;
    final homeError = cloud.sectionErrors['home'];
    final name =
        snap?.vehicleName ??
        widgets?.vehicleName ??
        cloud.selectedVehicle?.vehicleName ??
        '车辆快照';
    // Prefer the live battery/widget telemetry so the snapshot card and the
    // battery card agree, falling back to the home snapshot last.
    // `batteryLevel` is never treated as SOC.
    final soc = battery?.socPercent ?? widgets?.socPercent ?? snap?.soc;
    final rangeKm = battery?.rangeKm ?? widgets?.rangeKm ?? snap?.rangeKm;
    final charging = battery?.charging ?? snap?.charging;
    final chargeLabel = _chargeLabel(battery?.chargeStateText, charging);
    final voltage = widgets?.voltageVolts ?? battery?.voltageVolts;
    final address = widgets?.address?.trim();
    final hasAddress = address != null && address.isNotEmpty;
    final latitude = snap?.latitude ?? widgets?.latitude;
    final longitude = snap?.longitude ?? widgets?.longitude;
    final coordinates = (latitude == null || longitude == null)
        ? null
        : '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
    final dataTime = snap?.updatedAt ?? widgets?.locationTime;
    final lockState = snap?.lockState ?? widgets?.headLockState;
    final hasData = snap != null || widgets != null || battery != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.electric_scooter, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(name, style: theme.textTheme.titleMedium)),
                if (snap?.online != null)
                  _StatusChip(
                    label: snap!.online! ? '在线' : '离线',
                    color: snap.online!
                        ? colors.primaryContainer
                        : colors.surfaceContainerHighest,
                    textColor: snap.online!
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (!hasData)
              Text(
                homeError ?? '暂无快照；点击右上角刷新。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    soc == null ? '--' : '${_fmt(soc, 0)}%',
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '剩余电量',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 20,
                runSpacing: 12,
                children: [
                  _CloudMetric(
                    label: '续航',
                    value: rangeKm == null ? '--' : '${_fmt(rangeKm, 1)} km',
                  ),
                  _CloudMetric(
                    label: '总里程',
                    value: snap?.mileageKm == null
                        ? '--'
                        : '${_fmt(snap!.mileageKm!, 1)} km',
                  ),
                  _CloudMetric(label: '充电', value: chargeLabel),
                  _CloudMetric(
                    label: '电压',
                    value: voltage == null ? '--' : '${_fmt(voltage, 1)} V',
                  ),
                  _CloudMetric(label: '锁状态', value: _lockText(lockState)),
                  if (hasAddress) _CloudMetric(label: '地址', value: address),
                  if (coordinates != null)
                    _CloudMetric(
                      label: hasAddress ? '坐标' : '位置',
                      value: coordinates,
                    ),
                  _CloudMetric(
                    label: '数据时间',
                    value: dataTime == null ? '--' : _fmtDateTime(dataTime),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Battery / charging telemetry from `batteryInfo/{vin}`, with the widget
  /// summary (`vehicle/widgets/{vin}`) as a fallback for voltage and SOC.
  Widget _buildBatteryCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final battery = cloud.batteryInfo;
    final widgets = cloud.widgets;
    final batteryError = cloud.sectionErrors['battery'];
    final widgetsError = cloud.sectionErrors['widgets'];
    final hasData = battery != null || widgets != null;
    final soc = battery?.socPercent ?? widgets?.socPercent;
    final rangeKm = battery?.rangeKm ?? widgets?.rangeKm;
    final voltage = battery?.voltageVolts ?? widgets?.voltageVolts;
    final errorStyle = theme.textTheme.bodySmall?.copyWith(color: colors.error);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.battery_charging_full, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('电池与充电', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!hasData)
              Text(
                batteryError ?? widgetsError ?? '暂无电池数据；点击右上角刷新。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else ...[
              Wrap(
                spacing: 20,
                runSpacing: 12,
                children: [
                  _CloudMetric(
                    label: '充电状态',
                    value: _chargeLabel(
                      battery?.chargeStateText,
                      battery?.charging,
                    ),
                  ),
                  _CloudMetric(
                    label: 'BMS 电量',
                    value: soc == null ? '--' : '${_fmt(soc, 0)}%',
                  ),
                  _CloudMetric(
                    label: '电压',
                    value: voltage == null ? '--' : '${_fmt(voltage, 1)} V',
                  ),
                  _CloudMetric(
                    label: '电流',
                    value: _withUnit(battery?.currentAmps, 'A', 1),
                  ),
                  _CloudMetric(
                    label: '电池温度',
                    value: _withUnit(battery?.batteryTempC, '°C', 1),
                  ),
                  _CloudMetric(
                    label: '续航',
                    value: rangeKm == null ? '--' : '${_fmt(rangeKm, 1)} km',
                  ),
                  _CloudMetric(
                    label: '今日用电',
                    value: _withUnit(battery?.powerUseToday, 'kWh', 2),
                  ),
                  _CloudMetric(
                    label: '本月用电',
                    value: _withUnit(battery?.powerUseMonth, 'kWh', 2),
                  ),
                  _CloudMetric(
                    label: '本月充电量',
                    value: _withUnit(battery?.powerChargeMonth, 'kWh', 2),
                  ),
                  _CloudMetric(
                    label: '充电次数',
                    value: battery?.chargeCount == null
                        ? '--'
                        : '${battery!.chargeCount} 次',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '电量取 BMS SOC（bmssoc / soc）。接口里的 batteryLevel 是电池健康/在位标志，不作为电量显示。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (widgetsError != null) ...[
                const SizedBox(height: 6),
                Text('车辆组件数据读取失败：$widgetsError', style: errorStyle),
              ],
              if (batteryError != null) ...[
                const SizedBox(height: 6),
                Text('电池数据读取失败：$batteryError', style: errorStyle),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Optional cloud TPMS data (`app/vehicle/tire/monitoring`). Unbound
  /// sensors (warningType != 0 or no value) are shown as "未绑定".
  Widget _buildTireCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tire = cloud.tirePressure;
    final error = cloud.sectionErrors['tires'];
    final front = tire?.front;
    final rear = tire?.rear;
    final hasData = front != null || rear != null;
    String pressureText(ZeehoTireReading? reading) {
      final value = reading?.pressureBar;
      return value == null ? '未绑定' : '${_fmt(value, 2)} bar';
    }

    String tempText(ZeehoTireReading? reading) {
      final value = reading?.tempC;
      return value == null ? '--' : '${_fmt(value, 1)} °C';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.tire_repair, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('胎压（云端）', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!hasData)
              Text(
                error ?? '暂无胎压数据；可能是车辆未绑定胎压传感器。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else ...[
              Wrap(
                spacing: 20,
                runSpacing: 12,
                children: [
                  _CloudMetric(label: '前轮胎压', value: pressureText(front)),
                  _CloudMetric(label: '前轮温度', value: tempText(front)),
                  _CloudMetric(label: '后轮胎压', value: pressureText(rear)),
                  _CloudMetric(label: '后轮温度', value: tempText(rear)),
                ],
              ),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(
                  '胎压读取失败：$error',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSigninCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = cloud.signinStatus;
    final signinError = cloud.sectionErrors['signin'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.event_available, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('每日签到', style: theme.textTheme.titleMedium),
                ),
                _StatusChip(
                  label: status?.signedToday == null
                      ? '状态未知'
                      : (status!.signedToday! ? '今日已签到' : '今日未签到'),
                  color: status?.signedToday == true
                      ? colors.primaryContainer
                      : colors.surfaceContainerHighest,
                  textColor: status?.signedToday == true
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '连续签到：${status?.consecutiveDays == null ? '--' : '${status!.consecutiveDays} 天'}',
              style: theme.textTheme.titleSmall,
            ),
            if (signinError != null) ...[
              const SizedBox(height: 4),
              Text(
                '签到状态读取失败：$signinError',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (cloud.signinMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                cloud.signinMessage!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: cloud.isSigninBusy ? null : cloud.manualSignIn,
                icon: cloud.isSigninBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(cloud.isSigninBusy ? '正在签到…' : '立即签到'),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '打开 App 会自动尝试签到（仅当前会话逻辑，不做后台定时）；'
              '失败可手动重试。SMART 不可用时会自动尝试 H5 签到并从签到页 JS 获取 H5 凭据。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPointsMessagesCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final messages = cloud.messages?.items ?? const <ZeehoMessage>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.stars_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('积分与消息', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                _CloudMetric(
                  label: '可用积分',
                  value: cloud.totalPoints == null
                      ? '--'
                      : '${cloud.totalPoints}',
                ),
                _CloudMetric(
                  label: '未读消息',
                  value: cloud.unreadCount == null
                      ? '--'
                      : '${cloud.unreadCount}',
                ),
              ],
            ),
            if (cloud.sectionErrors['messages'] != null) ...[
              const SizedBox(height: 6),
              Text(
                '未读消息读取失败：${cloud.sectionErrors['messages']}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (cloud.sectionErrors['messageList'] != null) ...[
              const SizedBox(height: 6),
              Text(
                '消息列表读取失败：${cloud.sectionErrors['messageList']}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (cloud.sectionErrors['points'] != null) ...[
              const SizedBox(height: 6),
              Text(
                '积分读取失败：${cloud.sectionErrors['points']}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (messages.isNotEmpty) ...[
              const SizedBox(height: 4),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  '最近消息（只读，不标记已读）',
                  style: theme.textTheme.titleSmall,
                ),
                children: [
                  for (final m in messages.take(10))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (m.isRead == false)
                                Container(
                                  width: 6,
                                  height: 6,
                                  margin: const EdgeInsets.only(right: 6),
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  m.title ?? '（无标题）',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (m.createdAt != null)
                                Text(
                                  _fmtDate(m.createdAt!),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if (m.content != null &&
                              m.content!.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              m.content!.trim(),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRidesCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final summary = cloud.rideSummary;
    final month = cloud.monthRide;
    final days = month?.days ?? const <ZeehoRideDay>[];
    final rideError = cloud.sectionErrors['rides'];
    // Prefer today's own row from this month's daily records (the reference
    // client does the same); fall back to the home summary only for the field
    // that is missing. Never borrow the last ride's duration for "today".
    final now = DateTime.now();
    ZeehoRideDay? todayRecord;
    for (final day in days) {
      final parsed = day.day;
      final isToday = parsed != null
          ? parsed.year == now.year &&
                parsed.month == now.month &&
                parsed.day == now.day
          : _isSameRideDate(day.date, now);
      if (isToday) {
        todayRecord = day;
        break;
      }
    }
    final todayMileageKm = todayRecord?.mileageKm ?? summary?.todayMileageKm;
    final todayDurationMinutes =
        todayRecord?.durationMinutes ?? summary?.todayDurationMinutes;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.route_outlined, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('骑行统计', style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (rideError != null)
              Text(
                '骑行数据读取失败：$rideError',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                _CloudMetric(
                  label: '今日里程',
                  value: todayMileageKm == null
                      ? '--'
                      : '${_fmt(todayMileageKm, 1)} km',
                ),
                _CloudMetric(
                  label: '今日时长',
                  value: _minutes(todayDurationMinutes),
                ),
                _CloudMetric(
                  label: '最近一次里程',
                  value: summary?.lastRideMileageKm == null
                      ? '--'
                      : '${_fmt(summary!.lastRideMileageKm!, 1)} km',
                ),
                _CloudMetric(
                  label: '最近一次时长',
                  value: _minutes(summary?.lastRideDurationMinutes),
                ),
                _CloudMetric(
                  label: '本月里程',
                  value: month?.totalMileageKm == null
                      ? '--'
                      : '${_fmt(month!.totalMileageKm!, 1)} km',
                ),
                _CloudMetric(
                  label: '本月时长',
                  value: _minutes(month?.totalDurationMinutes),
                ),
              ],
            ),
            if (days.isNotEmpty) ...[
              const SizedBox(height: 4),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('本月每日记录', style: theme.textTheme.titleSmall),
                children: [
                  for (final d in days)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 92,
                            child: Text(
                              d.date ?? _fmtDate(d.day),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${d.mileageKm == null ? '--' : '${_fmt(d.mileageKm!, 1)} km'}'
                              ' · ${_minutes(d.durationMinutes)}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          if (d.maxSpeedKmh != null)
                            Text(
                              '最高 ${_fmt(d.maxSpeedKmh!, 0)} km/h',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Small presentational helpers
// -----------------------------------------------------------------------------

/// Five equal-width segments in a grouped-track control. The selected segment
/// sits on a raised card-coloured pill with primary-coloured text. Labels
/// never wrap: a too-long label (large text sizes) scales down to fit.
class _CloudSegmentBar extends StatelessWidget {
  const _CloudSegmentBar({required this.selected, required this.onChanged});

  final _CloudTab selected;
  final ValueChanged<_CloudTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final tab in _CloudTab.values)
            Expanded(
              child: _CloudSegment(
                label: tab.label,
                selected: tab == selected,
                onTap: () => onChanged(tab),
              ),
            ),
        ],
      ),
    );
  }
}

class _CloudSegment extends StatelessWidget {
  const _CloudSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      onTap: selected ? null : onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: selected ? null : onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? colors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.30 : 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.textTheme.labelLarge?.copyWith(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.cloud_outlined, size: 20, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

class _MessageBanner extends StatelessWidget {
  const _MessageBanner({
    required this.text,
    required this.color,
    required this.textColor,
    required this.icon,
  });

  final String text;
  final Color color;
  final Color textColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: textColor),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.color,
    required this.textColor,
  });

  final String label;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: textColor, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _CloudMetric extends StatelessWidget {
  const _CloudMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 90),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsible raw payload view. Callers pass [mergedVisibleCloudRaw], which
/// has already filtered sensitive keys (encryption material, Wi-Fi password
/// link, tokens, VIN); nulls are shown as `--`.
class _MoreData extends StatelessWidget {
  const _MoreData({required this.raw});

  final Map<String, dynamic> raw;

  String _display(Object? value) {
    if (value == null) return '--';
    if (value is Map || value is List) {
      try {
        final text = _encodeValue(value);
        return text.length > 300 ? '${text.substring(0, 300)}…' : text;
      } catch (_) {
        return '（无法显示）';
      }
    }
    final text = value.toString();
    return text.isEmpty ? '""' : text;
  }

  static String _encodeValue(Object? value) {
    // Tiny JSON-like encoder without extra imports in the widget layer.
    if (value == null) return 'null';
    if (value is num || value is bool) return '$value';
    if (value is String) return '"$value"';
    if (value is List) {
      return '[${value.map(_encodeValue).join(', ')}]';
    }
    if (value is Map) {
      final parts = <String>[];
      value.forEach((k, v) => parts.add('"$k": ${_encodeValue(v)}'));
      return '{${parts.join(', ')}}';
    }
    return '"$value"';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = raw.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    if (entries.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        '更多数据（${entries.length} 项，已过滤敏感字段）',
        style: theme.textTheme.titleSmall,
      ),
      children: [
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 130,
                  child: SelectableText(
                    entry.key,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SelectableText(
                    _display(entry.value),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

bool _isSameRideDate(String? raw, DateTime date) {
  if (raw == null) return false;
  final numbers = RegExp(r'\d+')
      .allMatches(raw)
      .map((match) => int.tryParse(match.group(0)!))
      .whereType<int>()
      .toList();
  if (numbers.length < 3) return false;
  return numbers[0] == date.year &&
      numbers[1] == date.month &&
      numbers[2] == date.day;
}

String _fmt(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  if (!text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

String _withUnit(double? value, String unit, int digits) {
  if (value == null) return '--';
  return '${_fmt(value, digits)} $unit';
}

String _chargeLabel(String? stateText, bool? charging) {
  final text = stateText?.trim();
  if (text != null && text.isNotEmpty) return text;
  if (charging == null) return '--';
  return charging ? '充电中' : '未充电';
}

String _minutes(double? minutes) {
  if (minutes == null) return '--';
  final total = minutes.round();
  if (total < 60) return '$total 分钟';
  final h = total ~/ 60;
  final m = total % 60;
  return m == 0 ? '$h 小时' : '$h 小时 $m 分钟';
}

String _fmtDate(DateTime? date) {
  if (date == null) return '--';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

String _fmtDateTime(DateTime date) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

String _lockText(Object? lockState) {
  if (lockState == null) return '--';
  final text = lockState.toString().trim();
  if (text.isEmpty) return '--';
  // The home-page payload does not document lock-state semantics consistently,
  // so only the common 0/1 convention is translated; anything else is shown raw.
  if (text == '1') return '已锁';
  if (text == '0') return '未锁';
  return text;
}
