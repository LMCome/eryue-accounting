import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import 'budget_suggest_page.dart';

class BudgetPage extends ConsumerStatefulWidget {
  const BudgetPage({super.key, this.initialMonth});
  final String? initialMonth;

  @override
  ConsumerState<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends ConsumerState<BudgetPage> {
  late String _month;

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth ?? currentMonth();
  }

  Future<void> _editBudget({
    BudgetRecord? existing,
    required bool totalScope,
    required List<CategoryRecord> categories,
    required List<BudgetRecord> monthBudgets,
  }) async {
    final amountCtrl = TextEditingController(
      text: existing == null ? '' : formatYuan(existing.amountCents, symbol: false),
    );
    var isTotal = existing?.scope == 'TOTAL' || (existing == null && totalScope);
    String? categoryId = existing?.categoryId;
    final expenseCategories = categories.where((c) => c.type == 'EXPENSE' && c.parentId == null).toList();
    if (!isTotal && categoryId == null && expenseCategories.isNotEmpty) {
      categoryId = expenseCategories.first.id;
    }
    final formKey = GlobalKey<FormState>();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(existing == null ? '添加预算' : '编辑预算', style: Theme.of(ctx).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(formatMonthLabel(_month), style: Theme.of(ctx).textTheme.bodySmall),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('总预算'),
                          selected: isTotal,
                          onSelected: existing != null
                              ? null
                              : (_) => setSheet(() => isTotal = true),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('分类预算'),
                          selected: !isTotal,
                          onSelected: existing != null
                              ? null
                              : (_) => setSheet(() {
                                    isTotal = false;
                                    categoryId ??= expenseCategories.isNotEmpty ? expenseCategories.first.id : null;
                                  }),
                        ),
                      ],
                    ),
                    if (!isTotal) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: categoryId,
                        decoration: const InputDecoration(labelText: '支出分类'),
                        items: expenseCategories.map((c) {
                          return DropdownMenuItem(value: c.id, child: Text(c.name));
                        }).toList(),
                        onChanged: existing != null ? null : (v) => setSheet(() => categoryId = v),
                        validator: (v) => v == null ? '请选择分类' : null,
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: amountCtrl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: const InputDecoration(
                        labelText: '预算金额',
                        prefixText: '¥ ',
                        hintText: '1500',
                      ),
                      validator: (v) {
                        final cents = parseYuanToCents(v ?? '');
                        if (cents == null) return '请输入大于 0 的金额（最多两位小数）';
                        return null;
                      },
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;
                          final cents = parseYuanToCents(amountCtrl.text)!;
                          final scope = isTotal ? 'TOTAL' : 'CATEGORY';
                          final catId = isTotal ? null : categoryId;
                          BudgetRecord? target = existing;
                          if (target == null) {
                            for (final b in monthBudgets) {
                              if (b.scope == scope && (b.categoryId ?? '') == (catId ?? '')) {
                                target = b;
                                break;
                              }
                            }
                          }
                          await ref.read(repositoryProvider).saveBudget(
                                id: target?.id,
                                month: _month,
                                scope: scope,
                                categoryId: catId,
                                amountCents: cents,
                              );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text('保存预算'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    amountCtrl.dispose();
    if (saved == true && mounted) showAppSnack(context, '预算已保存');
  }

  Future<void> _deleteBudget(BudgetRecord b, String label) async {
    final ok = await confirmDialog(
      context,
      title: '删除$label？',
      message: '已记录的账单不受影响。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteBudget(b.id);
    if (mounted) showAppSnack(context, '预算已删除');
  }

  Future<void> _copyLastMonth() async {
    final prev = shiftMonth(_month, -1);
    final count = await ref.read(repositoryProvider).copyBudgetsFromMonth(prev, _month);
    if (!mounted) return;
    showAppSnack(context, count == 0 ? '上月没有可复制的预算，或本月已全部存在' : '已从上月复制 $count 项预算');
  }

  Future<void> _carryOverLastMonth(LedgerData data) async {
    final prev = shiftMonth(_month, -1);
    final prevSnap = LocalStatsService.budgetSnapshot(
      month: prev,
      transactions: data.transactions,
      budgets: data.budgets,
      categories: data.categories,
      reimbursements: data.reimbursementEntries,
    );
    final prevTotal = prevSnap.total;
    if (prevTotal == null || prevTotal.amountCents <= 0) {
      showAppSnack(context, '${formatMonthLabel(prev)}没有设置总预算', error: true);
      return;
    }
    final leftover = prevTotal.amountCents - prevTotal.spentCents;
    if (leftover <= 0) {
      showAppSnack(context, '${formatMonthLabel(prev)}没有预算结余', error: true);
      return;
    }
    final totalRecord = data.budgets.where((b) => b.month == _month && b.scope == 'TOTAL').firstOrNull;
    final nextAmount = (totalRecord?.amountCents ?? 0) + leftover;
    final ok = await confirmDialog(
      context,
      title: totalRecord == null ? '用上月结余设置总预算？' : '结转上月结余？',
      message: totalRecord == null
          ? '${formatMonthLabel(prev)}结余 ¥${formatYuan(leftover)}，将作为${formatMonthLabel(_month)}总预算。'
          : '${formatMonthLabel(prev)}结余 ¥${formatYuan(leftover)}，并入后${formatMonthLabel(_month)}总预算为 ¥${formatYuan(nextAmount)}。',
      confirmText: '结转',
    );
    if (!ok || !mounted) return;
    await ref.read(repositoryProvider).saveBudget(
          id: totalRecord?.id,
          month: _month,
          scope: 'TOTAL',
          amountCents: nextAmount,
        );
    if (!mounted) return;
    showAppSnack(context, '已结转上月结余 ¥${formatYuan(leftover)}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('预算'),
        actions: [
          IconButton(
            tooltip: '智能预算建议',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => BudgetSuggestPage(initialMonth: _month)),
            ),
            icon: Icon(Icons.auto_awesome_rounded, color: scheme.primary),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: MonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m), compact: true),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final summary = LocalStatsService.summary(
            month: _month,
            transactions: data.transactions,
            budgets: data.budgets,
            categories: data.categories,
            reimbursements: data.reimbursementEntries,
          );
          final snap = LocalStatsService.budgetSnapshot(
            month: _month,
            transactions: data.transactions,
            budgets: data.budgets,
            categories: data.categories,
            reimbursements: data.reimbursementEntries,
          );
          final monthBudgets = data.budgets.where((b) => b.month == _month).toList();
          final totalRecord = monthBudgets.where((b) => b.scope == 'TOTAL').firstOrNull;
          final total = snap.total;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
            children: [
              if (total == null)
                _EmptyTotalCard(
                  month: _month,
                  onSet: () => _editBudget(
                    totalScope: true,
                    categories: data.categories,
                    monthBudgets: monthBudgets,
                  ),
                  onCopy: _copyLastMonth,
                )
              else
                _TotalHero(
                  month: _month,
                  total: total,
                  dailyAllowanceCents: summary.budget?.dailyAllowanceCents ?? 0,
                  onEdit: totalRecord == null
                      ? null
                      : () => _editBudget(
                            existing: totalRecord,
                            totalScope: true,
                            categories: data.categories,
                            monthBudgets: monthBudgets,
                          ),
                  onDelete: totalRecord == null ? null : () => _deleteBudget(totalRecord, '总预算'),
                ),
              const SizedBox(height: 20),
              SectionHeader(
                title: '分类预算',
                actionLabel: '添加',
                onAction: () => _editBudget(
                  totalScope: false,
                  categories: data.categories,
                  monthBudgets: monthBudgets,
                ),
              ),
              if (snap.categories.isEmpty)
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: AppEmptyState(
                    icon: Icons.category_outlined,
                    title: '还没有分类预算',
                    compact: true,
                    actionLabel: '添加分类预算',
                    onAction: () => _editBudget(
                      totalScope: false,
                      categories: data.categories,
                      monthBudgets: monthBudgets,
                    ),
                  ),
                )
              else
                ...snap.categories.map((bp) {
                  final record = monthBudgets.where((b) => b.id == bp.id).firstOrNull;
                  final cat = data.categoryById(bp.categoryId);
                  final color = hexColor(cat?.color);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                      child: Row(
                        children: [
                          CategoryAvatar(icon: cat?.icon, name: cat?.name ?? bp.categoryName, colorHex: cat?.color, size: 42),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        bp.categoryName ?? '未知分类',
                                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                      ),
                                    ),
                                    Text(
                                      '¥${formatYuan(bp.spentCents)} / ¥${formatYuan(bp.amountCents)}',
                                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                RoundedProgressBar(
                                  value: bp.progress.toDouble(),
                                  height: 7,
                                  color: bp.isOverBudget ? scheme.error : color,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  bp.isOverBudget
                                      ? '已超支 ¥${formatYuan(bp.spentCents - bp.amountCents)}'
                                      : '还剩 ¥${formatYuan(bp.remainingCents)} · 已用 ${formatPct(bp.progress, digits: 0)}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    color: bp.isOverBudget ? scheme.error : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: '更多',
                            onSelected: (v) {
                              if (record == null) return;
                              if (v == 'edit') {
                                _editBudget(
                                  existing: record,
                                  totalScope: false,
                                  categories: data.categories,
                                  monthBudgets: monthBudgets,
                                );
                              } else if (v == 'delete') {
                                _deleteBudget(record, '${bp.categoryName ?? ''}预算');
                              }
                            },
                            itemBuilder: (ctx) => const [
                              PopupMenuItem(value: 'edit', child: Text('编辑')),
                              PopupMenuItem(value: 'delete', child: Text('删除')),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant, size: 20),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copyLastMonth,
                      icon: const Icon(Icons.copy_all_rounded, size: 17),
                      label: const Text('复制上月预算'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _carryOverLastMonth(data),
                      icon: const Icon(Icons.savings_outlined, size: 17),
                      label: const Text('结转上月结余'),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _EmptyTotalCard extends StatelessWidget {
  const _EmptyTotalCard({required this.month, required this.onSet, required this.onCopy});
  final String month;
  final VoidCallback onSet;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final light = theme.brightness == Brightness.light;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: light ? [AppColors.lemon, const Color(0xFFFFE9A8)] : [const Color(0xFF42381F), const Color(0xFF2C2618)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Stack(
        children: [
          const Positioned(
            right: -8,
            bottom: -12,
            child: MascotImage(size: 128),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatMonthLabel(month)}总预算',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: light ? AppColors.ink : Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 19,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '还没设置',
                  style: AppTheme.numberStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: (light ? AppColors.ink : Colors.white).withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: onSet,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('设置总预算'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: onCopy,
                      style: TextButton.styleFrom(foregroundColor: light ? AppColors.ink : AppColors.lemon),
                      child: const Text('复制上月'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalHero extends StatelessWidget {
  const _TotalHero({
    required this.month,
    required this.total,
    required this.dailyAllowanceCents,
    required this.onEdit,
    required this.onDelete,
  });
  final String month;
  final BudgetProgress total;
  final int dailyAllowanceCents;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: total.isOverBudget
              ? (dark ? [const Color(0xFF6E2E2E), const Color(0xFF3F2020)] : [const Color(0xFFF97066), const Color(0xFFE04F44)])
              : (dark ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)] : [const Color(0xFF3568FF), const Color(0xFF5B86FF)]),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: (total.isOverBudget ? scheme.error : AppColors.blue).withValues(alpha: 0.26),
            blurRadius: 26,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    '${formatMonthLabel(month)}总预算',
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '编辑总预算',
                  onPressed: onEdit,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined, color: Colors.white.withValues(alpha: onEdit == null ? 0.3 : 0.9), size: 20),
                ),
                IconButton(
                  tooltip: '删除总预算',
                  onPressed: onDelete,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.delete_outline_rounded, color: Colors.white.withValues(alpha: onDelete == null ? 0.3 : 0.9), size: 20),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('¥', style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      formatYuan(total.amountCents),
                      style: AppTheme.numberStyle(fontSize: 42, fontWeight: FontWeight.w700, color: Colors.white, height: 1.04, letterSpacing: -1),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      formatPct(total.progress, digits: 0),
                      style: AppTheme.numberStyle(fontSize: 24, fontWeight: FontWeight.w700, color: AppColors.lemon),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: RoundedProgressBar(
                value: total.progress.toDouble(),
                height: 10,
                color: total.isOverBudget ? Colors.white : AppColors.lemon,
                backgroundColor: Colors.white.withValues(alpha: 0.22),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: _BudgetStat(
                      label: '已支出',
                      value: '¥${formatYuan(total.spentCents)}',
                      color: Colors.white,
                    ),
                  ),
                  Expanded(
                    child: _BudgetStat(
                      label: total.isOverBudget ? '已超支' : '剩余',
                      value: '¥${formatYuan(total.isOverBudget ? total.spentCents - total.amountCents : total.remainingCents)}',
                      color: total.isOverBudget ? const Color(0xFFFFE1DC) : const Color(0xFFB8F5D2),
                    ),
                  ),
                  Expanded(
                    child: _BudgetStat(
                      label: '已用比例',
                      value: formatPct(total.progress, digits: 1),
                      color: AppColors.lemon,
                    ),
                  ),
                ],
              ),
            ),
            if (!total.isOverBudget && dailyAllowanceCents > 0) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.calendar_today_rounded, size: 14, color: AppColors.lemon),
                    const SizedBox(width: 7),
                    Text(
                      '今日可用约 ¥${formatYuan(dailyAllowanceCents)}',
                      style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BudgetStat extends StatelessWidget {
  const _BudgetStat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(value, style: AppTheme.numberStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: color), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}
