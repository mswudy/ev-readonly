import 'package:material_ui/material_ui.dart';

import '../cloud/zeeho_cloud_controller.dart';
import '../cloud/zeeho_models.dart';

class CloudPage extends StatefulWidget {
  const CloudPage({super.key, required this.cloud});

  final ZeehoCloudController cloud;

  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  final TextEditingController _appId = TextEditingController();
  final TextEditingController _appSecret = TextEditingController();
  final TextEditingController _basic = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _code = TextEditingController();
  bool _showCredentials = false;

  ZeehoCloudController get cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    cloud.start();
    if (cloud.phone != null) _phone.text = cloud.phone!;
  }

  @override
  void dispose() {
    _appId.dispose();
    _appSecret.dispose();
    _basic.dispose();
    _phone.dispose();
    _code.dispose();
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
      unawaitedRefresh();
    }
  }

  void unawaitedRefresh() {
    // Login succeeded; refresh and auto sign-in in the background.
    cloud.refreshAll().then((_) => cloud.tryAutoSignIn());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('极核云端'),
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
          if (cloud.isLoggedIn)
            IconButton(
              tooltip: '退出登录',
              onPressed: cloud.isBusy ? null : cloud.logout,
              icon: const Icon(Icons.logout),
            ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: cloud,
          builder: (context, _) {
            final children = <Widget>[];
            children.add(
              _InfoBanner(
                text:
                    '云数据来自极核官方接口：只在打开 App 或手动刷新时请求，'
                    '不控车、不标已读、不后台轮询。登录可能顶掉官方 App（单会话）。',
              ),
            );
            if (cloud.isBusy) {
              children.add(
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                ),
              );
            }
            if (cloud.error != null) {
              children.add(
                _MessageBanner(
                  text: cloud.error!,
                  color: colors.errorContainer,
                  textColor: colors.onErrorContainer,
                  icon: Icons.error_outline,
                ),
              );
            }
            if (cloud.notice != null) {
              children.add(
                _MessageBanner(
                  text: cloud.notice!,
                  color: colors.secondaryContainer,
                  textColor: colors.onSecondaryContainer,
                  icon: Icons.check_circle_outline,
                ),
              );
            }

            if (!cloud.isConfigured) {
              children.add(_buildSetupCard(context));
            } else if (!cloud.isLoggedIn) {
              children.add(_buildConfiguredSummary(context));
              children.add(_buildLoginCard(context));
            } else {
              children.addAll(_buildDashboard(context));
            }

            children.add(
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  '极核云端只做读取与每日签到；签到是唯一允许的账号写入动作。',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            );

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: children,
            );
          },
        ),
      ),
    );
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
    return Card(
      child: ExpansionTile(
        leading: Icon(Icons.verified_user_outlined, color: colors.primary),
        title: const Text('凭据已保存在本机钥匙串'),
        subtitle: const Text('appId / appSecret / Basic 均不显示'),
        initiallyExpanded: _showCredentials,
        onExpansionChanged: (value) => setState(() => _showCredentials = value),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '需要更换时重新填写并保存；清除会同时退出登录并删除令牌、手机号与设备选择。',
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
                child: const Text('清除凭据'),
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

  List<Widget> _buildDashboard(BuildContext context) {
    final children = <Widget>[];
    final profile = cloud.profile;
    if (profile?.nickname != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '已登录：${profile!.nickname}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      );
    }
    if (cloud.vehicles.length > 1) {
      children.add(_buildVehicleChooser(context));
    }
    children.add(_buildSnapshotCard(context));
    children.add(_buildSigninCard(context));
    children.add(_buildPointsMessagesCard(context));
    children.add(_buildRidesCard(context));
    return children;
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
    final homeError = cloud.sectionErrors['home'];
    final name =
        snap?.vehicleName ?? cloud.selectedVehicle?.vehicleName ?? '车辆快照';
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
            if (snap == null)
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
                    snap.soc == null ? '--' : '${_fmt(snap.soc!, 0)}%',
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
                    value: snap.rangeKm == null
                        ? '--'
                        : '${_fmt(snap.rangeKm!, 1)} km',
                  ),
                  _CloudMetric(
                    label: '总里程',
                    value: snap.mileageKm == null
                        ? '--'
                        : '${_fmt(snap.mileageKm!, 1)} km',
                  ),
                  _CloudMetric(
                    label: '充电',
                    value: snap.charging == null
                        ? '--'
                        : (snap.charging! ? '充电中' : '未充电'),
                  ),
                  _CloudMetric(label: '锁状态', value: _lockText(snap.lockState)),
                  _CloudMetric(
                    label: '位置',
                    value: (snap.latitude == null || snap.longitude == null)
                        ? '--'
                        : '${snap.latitude!.toStringAsFixed(5)}, ${snap.longitude!.toStringAsFixed(5)}',
                  ),
                  _CloudMetric(
                    label: '数据时间',
                    value: snap.updatedAt == null
                        ? '--'
                        : _fmtDateTime(snap.updatedAt!),
                  ),
                ],
              ),
              if (home != null && home.raw.isNotEmpty) ...[
                const Divider(height: 24),
                _MoreData(raw: home.raw),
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
                '消息读取失败：${cloud.sectionErrors['messages']}',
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
                  value: summary?.todayMileageKm == null
                      ? '--'
                      : '${_fmt(summary!.todayMileageKm!, 1)} km',
                ),
                _CloudMetric(
                  label: '今日时长',
                  value: _minutes(summary?.todayDurationMinutes),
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

/// Collapsible raw payload view. Sensitive keys (encryption material, Wi-Fi
/// password link, tokens, VIN) are filtered out; nulls are shown as `--`.
class _MoreData extends StatelessWidget {
  const _MoreData({required this.raw});

  final Map<String, dynamic> raw;

  static const Set<String> _blockedKeys = <String>{
    'encryptinfo',
    'wifiaddress',
    'vin',
    'vinno',
    'token',
    'accesstoken',
    'refreshtoken',
    'authorization',
    'cookie',
    'password',
    'secret',
  };

  bool _visible(String key) {
    final lower = key.toLowerCase();
    for (final blocked in _blockedKeys) {
      if (lower.contains(blocked)) return false;
    }
    if (lower.contains('encrypt')) return false;
    return true;
  }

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
    final entries = raw.entries.where((e) => _visible(e.key)).toList()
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

String _fmt(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  if (!text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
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
