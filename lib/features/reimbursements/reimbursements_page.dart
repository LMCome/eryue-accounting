import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/reimbursements.dart';
import '../../providers.dart';
import '../transactions/record_page.dart';

class ReimbursementsPage extends ConsumerStatefulWidget {
  const ReimbursementsPage({super.key});

  @override
  ConsumerState<ReimbursementsPage> createState() => _ReimbursementsPageState();
}

class _ReimbursementsPageState extends ConsumerState<ReimbursementsPage> {
  String _filter = 'active';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('报销管理')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final entries = activeReimbursementEntries(data.reimbursementEntries);
          final totals = reimbursementTotalsByTransaction(entries);
          final items = <({TxRecord tx, ReimbursementSummary summary})>[];
          for (final tx in data.transactions) {
            if (tx.deletedAt != null || tx.type != 'EXPENSE') continue;
            final s = reimbursementSummaryFor(tx, entries, totalsByTx: totals);
            if (!s.isTracked) continue;
            items.add((tx: tx, summary: s));
          }
          items.sort((a, b) {
            final c = b.tx.occurredDate.compareTo(a.tx.occurredDate);
            return c != 0 ? c : b.tx.createdAt.compareTo(a.tx.createdAt);
          });
          final pendingCents = items.fold<int>(0, (sum, it) => sum + it.summary.remainingCents);
          final receivedCents = items.fold<int>(0, (sum, it) => sum + it.summary.receivedCents);
          final trackedCount = items.length;
          final fullCount = items.where((it) => it.summary.code == 'full' || it.summary.code == 'over').length;
          final filtered = switch (_filter) {
            'pending' => items.where((it) => it.summary.code == 'pending' || it.summary.code == 'partial').toList(),
            'done' => items.where((it) => it.summary.code == 'full' || it.summary.code == 'over').toList(),
            _ => items,
          };
          final catMap = {for (final c in data.categories) c.id: c};
          final accMap = {for (final a in data.accounts) a.id: a};
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
            children: [
              _ReimburseHero(
                pendingCents: pendingCents,
                receivedCents: receivedCents,
                trackedCount: trackedCount,
                fullCount: fullCount,
              ),
              const SizedBox(height: 14),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterChip(label: '全部 $trackedCount', selected: _filter == 'all', onTap: () => setState(() => _filter = 'all')),
                    const SizedBox(width: 8),
                    _FilterChip(label: '待报销 ${items.where((it) => it.summary.code == 'pending' || it.summary.code == 'partial').length}', selected: _filter == 'active', onTap: () => setState(() => _filter = 'active')),
                    const SizedBox(width: 8),
                    _FilterChip(label: '已完成 $fullCount', selected: _filter == 'done', onTap: () => setState(() => _filter = 'done')),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 36),
                  child: AppEmptyState(
                    icon: Icons.assignment_return_outlined,
                    title: _filter == 'done' ? '还没有已完成的报销' : '没有待报销的账单',
                    subtitle: '打开任意一笔支出账单，在详情下方开启「报销」',
                  ),
                )
              else
                ...filtered.map((it) {
                  final tx = it.tx;
                  final cat = catMap[tx.categoryId];
                  final title = tx.merchant.isNotEmpty ? tx.merchant : (cat?.name ?? (tx.note.isNotEmpty ? tx.note : '支出'));
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _ReimburseCard(
                      tx: tx,
                      summary: it.summary,
                      title: title,
                      categoryLabel: cat?.name ?? '其他',
                      accountName: accMap[tx.accountId]?.name ?? '已删除账户',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordPage(initialTx: tx))),
                    ),
                  );
                }),
              const SizedBox(height: 6),
              Center(
                child: Text('到账记录与支出账单关联，可随时在账单详情里删除或继续登记', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      labelStyle: TextStyle(fontWeight: selected ? FontWeight.w900 : FontWeight.w700, color: selected ? Colors.white : scheme.onSurfaceVariant),
      selectedColor: scheme.primary,
      backgroundColor: scheme.surface,
      side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant.withValues(alpha: 0.6)),
    );
  }
}

class _ReimburseHero extends StatelessWidget {
  const _ReimburseHero({required this.pendingCents, required this.receivedCents, required this.trackedCount, required this.fullCount});
  final int pendingCents;
  final int receivedCents;
  final int trackedCount;
  final int fullCount;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF177A4F), const Color(0xFF0E4F35)] : [const Color(0xFF1FA463), const Color(0xFF3CC184)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.green.withValues(alpha: 0.24), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(999)),
                child: const Text('待报销', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
              ),
              const Spacer(),
              const Icon(Icons.receipt_long_rounded, color: Colors.white70, size: 20),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('¥', style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  formatYuan(pendingCents),
                  style: AppTheme.numberStyle(fontSize: 38, fontWeight: FontWeight.w700, color: Colors.white, height: 1.04, letterSpacing: -1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _HeroStat(label: '已报销到账', value: '¥${formatYuan(receivedCents)}')),
              Expanded(child: _HeroStat(label: '跟进中 / 已完成', value: '$trackedCount 笔 · 完成 $fullCount 笔')),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(value, style: AppTheme.numberStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _ReimburseCard extends StatelessWidget {
  const _ReimburseCard({
    required this.tx,
    required this.summary,
    required this.title,
    required this.categoryLabel,
    required this.accountName,
    required this.onTap,
  });

  final TxRecord tx;
  final ReimbursementSummary summary;
  final String title;
  final String categoryLabel;
  final String accountName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (summary.code) {
      'full' => AppColors.green,
      'partial' => AppColors.blue,
      'over' => AppColors.tangerine,
      _ => AppColors.gold,
    };
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconAvatar(icon: Icons.assignment_return_outlined, size: 40, color: AppColors.green),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                        const SizedBox(width: 6),
                        TagPill(label: summary.label, color: color, dense: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tx.occurredDate} · $categoryLabel · $accountName',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '¥${formatYuan(tx.amountCents)}',
                style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: summary.progress,
              minHeight: 6,
              backgroundColor: color.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('已到账 ¥${formatYuan(summary.receivedCents)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
              const Spacer(),
              Text(
                summary.remainingCents > 0 ? '还差 ¥${formatYuan(summary.remainingCents)}' : (summary.code == 'over' ? '超额 ¥${formatYuan(summary.receivedCents - summary.expenseCents)}' : '已全部报销'),
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
