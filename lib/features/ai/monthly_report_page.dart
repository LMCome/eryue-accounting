import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/markdown_lite.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../providers.dart';

class MonthlyReportPage extends ConsumerStatefulWidget {
  const MonthlyReportPage({super.key, required this.month});
  final String month;

  @override
  ConsumerState<MonthlyReportPage> createState() => _MonthlyReportPageState();
}

class _MonthlyReportPageState extends ConsumerState<MonthlyReportPage> {
  bool _loading = true;
  String? _error;
  String _content = '';
  String? _model;
  String? _generatedAt;
  bool _cached = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _load(regenerate: false));
  }

  Future<void> _load({required bool regenerate}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await ref.read(apiClientProvider).post('/ai/reports/monthly', data: {
        'month': widget.month,
        'regenerate': regenerate,
      });
      final map = Map<String, dynamic>.from(raw as Map);
      if (!mounted) return;
      setState(() {
        _content = map['contentMarkdown']?.toString() ?? '';
        _model = map['model']?.toString();
        _generatedAt = map['generatedAt']?.toString();
        _cached = map['cached'] == true;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.code == 'NO_DATA_FOR_MONTH' ? '这个月还没有账单' : e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '月报生成失败，请检查网络后重试';
        _loading = false;
      });
    }
  }

  Future<void> _regenerate() async {
    final ok = await confirmDialog(
      context,
      title: '重新生成月报？',
      message: '会再次调用 DeepSeek。',
      confirmText: '重新生成',
    );
    if (!ok) return;
    await _load(regenerate: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${formatMonthLabel(widget.month)} AI 月度总结'),
        actions: [
          if (!_loading && _content.isNotEmpty)
            IconButton(
              tooltip: '复制全文',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _content));
                if (context.mounted) showAppSnack(context, '已复制月报全文');
              },
              icon: const Icon(Icons.copy_rounded),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 10, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: theme.brightness == Brightness.light
                    ? [AppColors.lemon, const Color(0xFFFFE9A8)]
                    : [const Color(0xFF42381F), const Color(0xFF2C2618)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(26),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '月度复盘',
                        style: AppTheme.cjkTitleStyle(
                          fontSize: 24,
                          color: theme.brightness == Brightness.light ? AppColors.ink : Colors.white,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          formatMonthLabel(widget.month),
                          style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  ),
                ),
                const MascotImage(size: 82),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 70),
              child: Column(
                children: [
                  const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.6)),
                  const SizedBox(height: 16),
                  Text('正在生成月报…', style: theme.textTheme.titleMedium),
                ],
              ),
            )
          else if (_error != null)
            SoftCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  IconAvatar(
                    icon: _error!.contains('还没有账单') ? Icons.edit_note_rounded : Icons.cloud_off_rounded,
                    color: scheme.error,
                    size: 52,
                  ),
                  const SizedBox(height: 12),
                  Text('暂时无法生成', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(_error!, style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => _load(regenerate: false), child: const Text('重试')),
                ],
              ),
            )
          else ...[
            Row(
              children: [
                if (_model != null) TagPill(label: _model!, color: scheme.primary, dense: true),
                const SizedBox(width: 6),
                if (_cached) const TagPill(label: '已缓存', color: AppColors.success, dense: true),
                const Spacer(),
                if (_generatedAt != null)
                  Text('生成于 ${formatDateTimeLabel(_generatedAt!)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
              ],
            ),
            const SizedBox(height: 10),
            SoftCard(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: _content.isEmpty
                  ? Text('AI 没有返回报告内容，请尝试重新生成。', style: theme.textTheme.bodySmall)
                  : MarkdownLite(_content, baseStyle: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5, height: 1.65)),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _load(regenerate: false),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('刷新缓存'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _regenerate,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                    label: const Text('重新生成'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}
