import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Read-only scope and privacy statement, moved unchanged out of the Settings
/// hub so the preamble is not repeated on the settings root.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('关于与只读声明')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.lg,
            AppSpace.xxl,
          ),
          children: [
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Text(
                        '只读与隐私',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    '只读采集：仅发送白名单读查询；凌博加密连接只写 FFC1 的 AT+BOND=<6 位数字> 认证。不控车、不改参数、不升级。\n'
                    '登录凭据与密码只保存在本机钥匙串；测试记录仅保存在本机，不记录密码、验证码或账号 token。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      height: 1.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
