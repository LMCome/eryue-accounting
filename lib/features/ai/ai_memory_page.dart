import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/ai_models.dart';
import '../../providers.dart';

class AiMemoryPage extends ConsumerStatefulWidget {
  const AiMemoryPage({super.key});

  @override
  ConsumerState<AiMemoryPage> createState() => _AiMemoryPageState();
}

class _AiMemoryPageState extends ConsumerState<AiMemoryPage> {
  String _filter = 'ALL';

  static const _kinds = ['PREFERENCE', 'HABIT', 'GOAL', 'FACT'];
  static const _kindLabels = {'PREFERENCE': '偏好', 'HABIT': '习惯', 'GOAL': '目标', 'FACT': '事实'};
  static const _kindColors = {
    'PREFERENCE': AppColors.tangerine,
    'HABIT': AppColors.blue,
    'GOAL': AppColors.green,
    'FACT': AppColors.gold,
  };
  static const _kindIcons = {
    'PREFERENCE': Icons.favorite_outline_rounded,
    'HABIT': Icons.repeat_rounded,
    'GOAL': Icons.flag_outlined,
    'FACT': Icons.auto_awesome_outlined,
  };

  Future<void> _openEditor({AiMemoryItem? existing}) async {
    final ctrl = TextEditingController(text: existing?.content ?? '');
    var kind = existing?.kind ?? 'FACT';
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? '添加记忆' : '修改记忆'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final k in _kinds)
                    ChoiceChip(
                      label: Text(_kindLabels[k]!),
                      selected: kind == k,
                      onSelected: (_) => setDialogState(() => kind = k),
                      showCheckmark: false,
                      avatar: Icon(_kindIcons[k], size: 16, color: kind == k ? Colors.white : _kindColors[k]),
                      selectedColor: _kindColors[k],
                      labelStyle: TextStyle(color: kind == k ? Colors.white : AppColors.inkSoft, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 100,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(hintText: '例如：每月生活费 2000 元，月中到账'),
              ),
              if (error != null) ...[
                const SizedBox(height: 4),
                Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isEmpty) {
                  setDialogState(() => error = '写点内容再保存');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final api = ref.read(apiClientProvider);
    try {
      if (existing == null) {
        await api.post('/ai/memories', data: {'content': ctrl.text.trim(), 'kind': kind});
      } else {
        await api.patch('/ai/memories/${existing.id}', data: {'content': ctrl.text.trim(), 'kind': kind});
      }
      ref.invalidate(aiMemoriesProvider);
      if (!mounted) return;
      showAppSnack(context, existing == null ? '已记住' : '已更新');
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    }
  }

  Future<void> _toggle(AiMemoryItem item, bool enabled) async {
    try {
      await ref.read(apiClientProvider).patch('/ai/memories/${item.id}', data: {'enabled': enabled});
      ref.invalidate(aiMemoriesProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    }
  }

  Future<void> _delete(AiMemoryItem item) async {
    final ok = await confirmDialog(
      context,
      title: '忘掉这条记忆？',
      message: item.content,
      confirmText: '忘掉',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(apiClientProvider).delete('/ai/memories/${item.id}');
      ref.invalidate(aiMemoriesProvider);
      if (!mounted) return;
      showAppSnack(context, '已忘掉');
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(aiMemoriesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 记忆'),
        actions: [
          IconButton(
            tooltip: '添加记忆',
            onPressed: () => _openEditor(),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _ErrorView(message: e is ApiException ? e.message : '记忆加载失败', onRetry: () => ref.invalidate(aiMemoriesProvider)),
        data: (items) {
          final active = items.where((e) => e.enabled).length;
          final visible = _filter == 'ALL' ? items : items.where((e) => e.kind == _filter).toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(aiMemoriesProvider),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: [
                _MemoryHero(total: items.length, active: active),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _FilterChip(label: '全部', count: items.length, selected: _filter == 'ALL', onTap: () => setState(() => _filter = 'ALL')),
                    for (final k in _kinds)
                      _FilterChip(
                        label: _kindLabels[k]!,
                        count: items.where((e) => e.kind == k).length,
                        selected: _filter == k,
                        onTap: () => setState(() => _filter = k),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                if (visible.isEmpty)
                  _EmptyMemories(onAdd: () => _openEditor())
                else
                  for (final item in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _MemoryCard(
                        item: item,
                        color: _kindColors[item.kind] ?? AppColors.gold,
                        icon: _kindIcons[item.kind] ?? Icons.auto_awesome_outlined,
                        label: _kindLabels[item.kind] ?? '事实',
                        onEdit: () => _openEditor(existing: item),
                        onDelete: () => _delete(item),
                        onToggle: (v) => _toggle(item, v),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MemoryHero extends StatelessWidget {
  const _MemoryHero({required this.total, required this.active});
  final int total;
  final int active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF2D5BFF), Color(0xFF5D8CFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.25), blurRadius: 22, offset: const Offset(0, 10))],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$active', style: AppTheme.numberStyle(fontSize: 44, color: Colors.white, height: 1)),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text('条正在生效', style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.92), fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('已保存 $total 条 · 最多 50 条', style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.78))),
              ],
            ),
          ),
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(22)),
            child: const Icon(Icons.psychology_alt_rounded, size: 36, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.count, required this.selected, required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.ink : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? AppColors.ink : AppColors.line),
        ),
        child: Text(
          '$label $count',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.inkSoft),
        ),
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.item,
    required this.color,
    required this.icon,
    required this.label,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
  });

  final AiMemoryItem item;
  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: item.enabled ? 1 : 0.58,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: color.withValues(alpha: 0.28)),
          boxShadow: [BoxShadow(color: const Color(0xFF20335F).withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 5))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 17, color: color),
                ),
                const SizedBox(width: 8),
                Text(label, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800, color: color)),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: AppColors.paper, borderRadius: BorderRadius.circular(999)),
                  child: Text(item.source == 'AUTO' ? '自动记住' : '手动添加', style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
                ),
                const Spacer(),
                Switch.adaptive(value: item.enabled, onChanged: onToggle, activeTrackColor: color),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
              child: Text(item.content, style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15.5, height: 1.45, fontWeight: FontWeight.w600)),
            ),
            Row(
              children: [
                const Spacer(),
                TextButton.icon(
                  onPressed: onEdit,
                  style: TextButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 8)),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('修改'),
                ),
                TextButton.icon(
                  onPressed: onDelete,
                  style: TextButton.styleFrom(foregroundColor: AppColors.danger, minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 8)),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('忘掉'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMemories extends StatelessWidget {
  const _EmptyMemories({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          const MascotImage(size: 92),
          const SizedBox(height: 10),
          Text('还没记住任何事', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded), label: const Text('添加第一条')),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('重新加载')),
        ],
      ),
    );
  }
}
