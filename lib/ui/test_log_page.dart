import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../diagnostics/test_log.dart';

/// "测试记录" — shows the local BLE test diary written by the app.
class TestLogPage extends StatefulWidget {
  const TestLogPage({super.key});

  @override
  State<TestLogPage> createState() => _TestLogPageState();
}

class _TestLogPageState extends State<TestLogPage> {
  static const int _visibleLines = 800;

  Future<void> _copyAll() async {
    final log = TestLog.instance;
    final text = log.allText.isEmpty ? '(测试记录为空)' : log.allText;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('测试记录已复制到剪贴板')));
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空测试记录？'),
        content: const Text('将删除本机上的全部测试记录，且无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await TestLog.instance.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('测试记录已清空')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('测试记录'),
        actions: [
          IconButton(
            tooltip: '复制全部',
            onPressed: _copyAll,
            icon: const Icon(Icons.copy_all_outlined),
          ),
          IconButton(
            tooltip: '清空记录',
            onPressed: _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: TestLog.instance,
          builder: (context, _) {
            final log = TestLog.instance;
            final lines = log.lines;
            final shown = lines.length > _visibleLines
                ? lines.sublist(lines.length - _visibleLines)
                : lines;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.fact_check_outlined,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'BLE 测试日记',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '自动记录扫描到的设备、选设备、连接/断开、失败原因、GATT 服务与读数采样；只保存在本机，不上传，不记录密码、验证码或账号 token。'
                          '测完把手机连回电脑即可导出分析。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '共 ${lines.length} 行'
                          '${log.hasFile ? ' · 文件 ${TestLog.fileName}（App 的“文件”里可见）' : ' · 仅内存（未连接原生通道）'}'
                          '${lines.length > shown.length ? ' · 仅显示最近 ${shown.length} 行，复制包含全部' : ''}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      '暂无记录。到「设置 → 蓝牙设备」扫描或连接设备后会开始写入。',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: SelectableText(
                      shown.join('\n'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        height: 1.4,
                        color: colors.onSurface,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
