import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../providers.dart';
import '../transactions/record_page.dart';

class AssetFlowPage extends ConsumerWidget {
  const AssetFlowPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('资产流水')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final adjustments = data.balanceAdjustments.where((a) => a.deletedAt == null).toList()
            ..sort((a, b) {
              final c = b.occurredDate.compareTo(a.occurredDate);
              return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
            });
          final entries = data.reimbursementEntries.where((e) => e.deletedAt == null).toList()
            ..sort((a, b) {
              final c = b.occurredDate.compareTo(a.occurredDate);
              return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
            });
          final adjNet = adjustments.fold<int>(0, (sum, a) => sum + a.amountCents);
          final reimbTotal = entries.fold<int>(0, (sum, e) => sum + e.amountCents);
          final accMap = {for (final a in data.accounts) a.id: a};
          final catMap = {for (final c in data.categories) c.id: c};
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
            children: [
              _FlowHero(adjNetCents: adjNet, reimbCents: reimbTotal, adjCount: adjustments.length, reimbCount: entries.length),
              const SizedBox(height: 18),
              SectionHeader(title: '余额调整', actionLabel: '${adjustments.length} 条'),
              if (adjustments.isEmpty)
                const SoftCard(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: AppEmptyState(icon: Icons.tune_rounded, title: '还没有调账记录', subtitle: '在资产趋势页点账户右侧的调节图标', compact: true),
                )
              else
                ...adjustments.map((a) => _AdjustmentCard(
                      adjustment: a,
                      accountName: accMap[a.accountId]?.name ?? '已删除账户',
                      onDelete: () => _deleteAdjustment(context, ref, a),
                    )),
              const SizedBox(height: 10),
              SectionHeader(title: '报销入账', actionLabel: '${entries.length} 条'),
              if (entries.isEmpty)
                const SoftCard(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: AppEmptyState(icon: Icons.assignment_return_outlined, title: '还没有报销到账', subtitle: '在支出账单详情里标记报销并登记到账', compact: true),
                )
              else
                ...entries.map((e) {
                  final tx = data.transactions.where((t) => t.id == e.transactionId).firstOrNull;
                  return _ReimbursementFlowCard(
                    entry: e,
                    accountName: accMap[e.accountId]?.name ?? '已删除账户',
                    merchant: (tx?.merchant.isNotEmpty ?? false) ? tx!.merchant : (tx == null ? '原账单已删除' : (catMap[tx.categoryId]?.name ?? tx.note)),
                    onTap: tx == null
                        ? null
                        : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordPage(initialTx: tx))),
                  );
                }),
              const SizedBox(height: 8),
              Center(
                child: Text('调账与报销入账只影响账户余额，不计入日常收支笔数', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, color: scheme.onSurfaceVariant)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _deleteAdjustment(BuildContext context, WidgetRef ref, BalanceAdjustmentRecord a) async {
    final ok = await confirmDialog(
      context,
      title: '删除这条调账记录？',
      message: '删除后账户余额会回退 ¥${formatYuan(a.amountCents.abs())}，原账单不受影响。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteBalanceAdjustment(a.id);
    if (!context.mounted) return;
    showAppSnack(context, '已删除调账记录，余额已回退');
  }
}

class _FlowHero extends StatelessWidget {
  const _FlowHero({required this.adjNetCents, required this.reimbCents, required this.adjCount, required this.reimbCount});
  final int adjNetCents;
  final int reimbCents;
  final int adjCount;
  final int reimbCount;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)] : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.24), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                child: const Text('资产流水', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
              ),
              const Spacer(),
              const Icon(Icons.receipt_long_rounded, color: Colors.white70, size: 20),
            ],
          ),
          const SizedBox(height: 10),
          Text('累计调账净额', style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(
            '${adjNetCents >= 0 ? '+' : '-'}¥${formatYuan(adjNetCents.abs())}',
            style: AppTheme.numberStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _HeroStat(label: '调账记录', value: '$adjCount 条')),
              Expanded(child: _HeroStat(label: '报销回收', value: '¥${formatYuan(reimbCents)}· $reimbCount 笔')),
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
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(value, style: AppTheme.numberStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _AdjustmentCard extends StatelessWidget {
  const _AdjustmentCard({required this.adjustment, required this.accountName, required this.onDelete});
  final BalanceAdjustmentRecord adjustment;
  final String accountName;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final up = adjustment.amountCents > 0;
    final color = up ? AppColors.green : AppColors.tangerine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        radius: 20,
        shadow: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconAvatar(icon: up ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 40, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(accountName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5))),
                      const SizedBox(width: 6),
                      TagPill(label: adjustment.reason.isEmpty ? '余额调整' : adjustment.reason, color: AppColors.blue, dense: true),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${adjustment.occurredDate} · ¥${formatYuan(adjustment.beforeBalanceCents)} → ¥${formatYuan(adjustment.afterBalanceCents)}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                  ),
                  if (adjustment.note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(adjustment.note, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${up ? '+' : '-'}¥${formatYuan(adjustment.amountCents.abs())}',
                  style: AppTheme.numberStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: color),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, size: 19, color: scheme.onSurfaceVariant),
                  tooltip: '删除调账',
                  onPressed: onDelete,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReimbursementFlowCard extends StatelessWidget {
  const _ReimbursementFlowCard({required this.entry, required this.accountName, required this.merchant, this.onTap});
  final ReimbursementEntryRecord entry;
  final String accountName;
  final String merchant;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        radius: 20,
        shadow: false,
        child: Row(
          children: [
            const IconAvatar(icon: Icons.assignment_return_outlined, size: 40, color: AppColors.green),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(merchant, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5))),
                      const SizedBox(width: 6),
                      const TagPill(label: '报销入账', color: AppColors.green, dense: true),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${entry.occurredDate} · 入账到 $accountName${entry.note.isEmpty ? '' : ' · ${entry.note}'}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '+¥${formatYuan(entry.amountCents)}',
              style: AppTheme.numberStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.green),
            ),
          ],
        ),
      ),
    );
  }
}
