import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const EvReadonlyApp());
}

class EvReadonlyApp extends StatelessWidget {
  const EvReadonlyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EV Readonly',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('EV Readonly')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Icon(Icons.bluetooth, size: 64, color: colors.primary),
            const SizedBox(height: 16),
            Text(
              '项目骨架已就绪',
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              '开发中的纯 iPhone 只读采集 App',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            const _PlanCard(
              icon: Icons.bluetooth_searching,
              title: '骑行模式',
              body: '彦阳 BMS + 凌博控制器 · 前台只读蓝牙遥测',
            ),
            const _PlanCard(
              icon: Icons.cloud_outlined,
              title: '远程模式',
              body: '车不在身边时查看极核云快照',
            ),
            const _PlanCard(
              icon: Icons.event_available_outlined,
              title: '极核账号',
              body: '自动签到、签到状态、消息/积分与骑行记录',
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icon, color: colors.primary),
        title: Text(title),
        subtitle: Text(body),
      ),
    );
  }
}
