import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import '../ai/monthly_report_page.dart';
import '../budget/budget_page.dart';
import '../health/health_page.dart';
import '../receipt/receipt_page.dart';
import '../transactions/record_page.dart';

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  late String _month;
  String _catType = 'EXPENSE';
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _month = currentMonth();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('加载失败：$e')),
          data: (data) {
            final stats = LocalStatsService.monthly(
              month: _month,
              catType: _catType,
              transactions: data.transactions,
              categories: data.categories,
              budgets: data.budgets,
              accounts: data.accounts,
              reimbursements: data.reimbursementEntries,
              topLimit: 5,
            );
            final budgetSnap = LocalStatsService.budgetSnapshot(
              month: _month,
              transactions: data.transactions,
              budgets: data.budgets,
              categories: data.categories,
              reimbursements: data.reimbursementEntries,
            );
            final health = LocalStatsService.financialHealth(
              month: _month,
              transactions: data.transactions,
              accounts: data.accounts,
              budgets: data.budgets,
              adjustments: data.balanceAdjustments,
              reimbursements: data.reimbursementEntries,
            );
            final chartColor = _catType == 'EXPENSE' ? scheme.primary : AppColors.tangerine;
            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
              children: [
                Row(
                  children: [
                    Expanded(child: Text('统计', style: theme.textTheme.headlineSmall)),
                    IconButton.filledTonal(
                      tooltip: '消费小票',
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptPage(initialMonth: _month))),
                      icon: const Icon(Icons.receipt_long_rounded, size: 20),
                    ),
                    const SizedBox(width: 6),
                    MonthSwitcher(month: _month, onChanged: (m) => setState(() {
                      _month = m;
                      _expanded.clear();
                    }), compact: true),
                  ],
                ),
                const SizedBox(height: 12),
                _SummaryHero(stats: stats),
                const SizedBox(height: 14),
                _BudgetMiniCard(
                  snap: budgetSnap,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => BudgetPage(initialMonth: _month)),
                  ),
                ),
                const SizedBox(height: 14),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('分类构成', style: theme.textTheme.titleMedium)),
                          _Segmented(
                            options: const [('EXPENSE', '支出'), ('INCOME', '收入')],
                            selected: _catType,
                            onChanged: (v) => setState(() {
                              _catType = v;
                              _expanded.clear();
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (stats.categories.isEmpty)
                        AppEmptyState(
                          icon: Icons.pie_chart_outline_rounded,
                          title: '${formatMonthLabel(_month)}还没有${_catType == 'EXPENSE' ? '支出' : '收入'}记录',
                          compact: true,
                        )
                      else ...[
                        SizedBox(
                          height: 182,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              PieChart(
                                PieChartData(
                                  sectionsSpace: 3,
                                  centerSpaceRadius: 54,
                                  startDegreeOffset: -90,
                                  sections: _pieSections(stats.categories, chartColor),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _catType == 'EXPENSE' ? '总支出' : '总收入',
                                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                                  ),
                                  const SizedBox(height: 2),
                                  AmountText(
                                    _catType == 'EXPENSE' ? stats.expenseCents : stats.incomeCents,
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...stats.categories.map((c) {
                          final expanded = _expanded.contains(c.categoryId);
                          final color = hexColor(c.color);
                          return Column(
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: c.children.isEmpty
                                    ? null
                                    : () => setState(() {
                                          if (expanded) {
                                            _expanded.remove(c.categoryId);
                                          } else {
                                            _expanded.add(c.categoryId);
                                          }
                                        }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                                  child: Row(
                                    children: [
                                      CategoryAvatar(icon: c.icon, name: c.name, colorHex: c.color, size: 38),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                                                ),
                                                AmountText(c.amountCents, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${c.transactionCount} 笔 · ${formatPct(c.share, digits: 1)}',
                                                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                                                  ),
                                                ),
                                                Text(
                                                  c.changePct == null ? '' : formatChangePct(c.changePct),
                                                  style: theme.textTheme.bodySmall?.copyWith(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: c.changePct == null
                                                        ? scheme.onSurfaceVariant
                                                        : (c.changePct! > 0 ? AppColors.tangerine : AppColors.green),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            RoundedProgressBar(value: c.share.toDouble(), color: color, height: 6),
                                          ],
                                        ),
                                      ),
                                      if (c.children.isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(left: 4),
                                          child: Icon(
                                            expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                            size: 20,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              if (expanded)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                                  decoration: BoxDecoration(
                                    color: theme.brightness == Brightness.light
                                        ? AppColors.blueSoft.withValues(alpha: 0.5)
                                        : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    children: c.children.map((ch) {
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 5),
                                        child: Row(
                                          children: [
                                            Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                                            const SizedBox(width: 8),
                                            Expanded(child: Text('${ch.name} · ${ch.transactionCount} 笔', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                                            Text(formatPct(ch.share, digits: 1), style: theme.textTheme.bodySmall),
                                            const SizedBox(width: 10),
                                            AmountText(ch.amountCents, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                                          ],
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                            ],
                          );
                        }),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 16, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text('每日${_catType == 'EXPENSE' ? '支出' : '收入'}趋势', style: theme.textTheme.titleMedium)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(color: AppColors.lemon.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(999)),
                            child: Text(
                              formatMonthLabel(_month),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: AppColors.ink),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 176,
                        child: _DailyBarChart(
                          points: stats.dailyTrend,
                          type: _catType,
                          color: chartColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${_catType == 'EXPENSE' ? '大额支出' : '大额收入'} Top 5', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      if (stats.topTransactions.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(child: Text('暂无记录', style: theme.textTheme.bodySmall)),
                        )
                      else
                        ...stats.topTransactions.map((t) {
                          final cat = data.categoryById(t.categoryId);
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              final tx = data.transactions.where((e) => e.id == t.id).firstOrNull;
                              if (tx != null) {
                                Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => RecordPage(initialTx: tx)),
                                );
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  CategoryAvatar(icon: cat?.icon, name: cat?.name, colorHex: cat?.color, size: 36),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          cat?.name ?? '未分类',
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                        ),
                                        Text(
                                          '${formatDateLabel(t.occurredDate, withWeekday: false)} · ${t.accountName.isEmpty ? '账户' : t.accountName}${t.note.isNotEmpty ? ' · ${t.note}' : ''}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                                        ),
                                      ],
                                    ),
                                  ),
                                  AmountText(t.amountCents, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _EntryCard(
                        color: theme.brightness == Brightness.light ? AppColors.lemon : const Color(0xFF3B3320),
                        iconBg: AppColors.ink,
                        iconColor: AppColors.lemon,
                        icon: Icons.auto_awesome_rounded,
                        title: 'AI 月度总结',
                        trailing: '›',
                        darkContent: theme.brightness == Brightness.light,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => MonthlyReportPage(month: _month)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _EntryCard(
                        iconBg: AppColors.orangeSoft,
                        iconColor: AppColors.tangerine,
                        icon: Icons.favorite_rounded,
                        title: '财务健康',
                        trailing: health.hasData ? '${health.score}分' : '›',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => HealthPage(initialMonth: _month)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  List<PieChartSectionData> _pieSections(List<CategoryStat> cats, Color fallback) {
    final top = cats.take(6).toList();
    final rest = cats.skip(6).fold<int>(0, (sum, c) => sum + c.amountCents);
    final sections = top.map((c) {
      return PieChartSectionData(
        value: c.amountCents.toDouble(),
        color: hexColor(c.color, fallback: fallback),
        radius: 30,
        showTitle: false,
      );
    }).toList();
    if (rest > 0) {
      sections.add(PieChartSectionData(
        value: rest.toDouble(),
        color: Colors.grey.withValues(alpha: 0.45),
        radius: 26,
        showTitle: false,
      ));
    }
    return sections;
  }
}

class _SummaryHero extends StatelessWidget {
  const _SummaryHero({required this.stats});
  final MonthlyStats stats;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)]
              : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: dark ? 0.2 : 0.25),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -30,
            top: -36,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('本月支出', style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 13.5, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    if (stats.savingsRate != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(999)),
                        child: Text(
                          '结余率 ${formatPct(stats.savingsRate)}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: AppColors.ink),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('¥', style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        formatYuan(stats.expenseCents),
                        style: AppTheme.numberStyle(fontSize: 40, fontWeight: FontWeight.w700, color: Colors.white, height: 1.03, letterSpacing: -1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: _HeroPair(label: '收入', value: '¥${formatYuan(stats.incomeCents)}')),
                    Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.2)),
                    const SizedBox(width: 14),
                    Expanded(child: _HeroPair(label: '结余', value: '¥${formatYuan(stats.balanceCents)}')),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _DeltaPill(
                        label: '支出较上月',
                        text: formatChangePct(stats.expenseChangePct),
                        delta: stats.expenseDeltaCents,
                        goodWhenDown: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _DeltaPill(
                        label: '收入较上月',
                        text: formatChangePct(stats.incomeChangePct),
                        delta: stats.incomeDeltaCents,
                        goodWhenDown: false,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _DeltaPill(
                        label: '结余较上月',
                        text: stats.savingsRate == null || stats.savingsRateDelta == null
                            ? '—'
                            : formatYuan(stats.balanceChangeCents, showPlus: true),
                        delta: stats.balanceChangeCents,
                        goodWhenDown: false,
                      ),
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

class _HeroPair extends StatelessWidget {
  const _HeroPair({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(value, style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _DeltaPill extends StatelessWidget {
  const _DeltaPill({required this.label, required this.text, required this.delta, required this.goodWhenDown});
  final String label;
  final String text;
  final int delta;
  final bool goodWhenDown;

  @override
  Widget build(BuildContext context) {
    final flat = delta == 0 || text == '—';
    final good = flat ? null : (goodWhenDown ? delta < 0 : delta > 0);
    final valueColor = flat ? Colors.white : (good == true ? const Color(0xFFB8F5D2) : const Color(0xFFFFD3C2));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.75), fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: valueColor)),
        ],
      ),
    );
  }
}

class _BudgetMiniCard extends StatelessWidget {
  const _BudgetMiniCard({required this.snap, required this.onTap});
  final LocalBudgetSnapshot snap;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final total = snap.total;
    if (total == null) {
      return SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.all(16),
        radius: 24,
        shadow: false,
        color: light ? AppColors.lemon : const Color(0xFF3B3320),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(15)),
              child: const Icon(Icons.savings_rounded, color: AppColors.ink, size: 23),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '设置本月预算',
                style: theme.textTheme.titleMedium?.copyWith(color: light ? AppColors.ink : Colors.white, fontWeight: FontWeight.w900),
              ),
            ),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
              child: const Icon(Icons.add_rounded, color: Colors.white, size: 20),
            ),
          ],
        ),
      );
    }
    return SoftCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.savings_rounded, color: AppColors.gold, size: 21),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('本月预算', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 1),
                    Text(
                      '已用 ¥${formatYuan(total.spentCents)} / ¥${formatYuan(total.amountCents)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Text(
                formatPct(total.progress, digits: 0),
                style: AppTheme.numberStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: total.isOverBudget ? scheme.error : scheme.primary,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, size: 20),
            ],
          ),
          const SizedBox(height: 12),
          RoundedProgressBar(
            value: total.progress.toDouble(),
            height: 9,
            color: total.isOverBudget ? scheme.error : (total.progress > 0.85 ? AppColors.gold : scheme.primary),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                total.isOverBudget
                    ? '已超支 ${formatYuan(total.spentCents - total.amountCents, symbol: true)}'
                    : '还剩 ${formatYuan(total.remainingCents, symbol: true)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: total.isOverBudget ? scheme.error : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (snap.categories.isNotEmpty)
                Text('${snap.categories.length} 个分类预算', style: theme.textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.trailing,
    required this.onTap,
    this.color,
    this.darkContent = false,
  });
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String trailing;
  final VoidCallback onTap;
  final Color? color;
  final bool darkContent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      radius: 22,
      padding: const EdgeInsets.all(14),
      color: color,
      shadow: color == null,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w900,
                color: darkContent ? AppColors.ink : null,
              ),
            ),
          ),
          if (trailing == '›')
            Icon(Icons.chevron_right_rounded, size: 22, color: darkContent ? AppColors.ink : theme.colorScheme.primary)
          else
            Text(
              trailing,
              style: AppTheme.numberStyle(
                fontSize: trailing.length > 2 ? 15 : 20,
                fontWeight: FontWeight.w700,
                color: darkContent ? AppColors.ink : theme.colorScheme.primary,
              ),
            ),
        ],
      ),
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.selected, required this.onChanged});
  final List<(String, String)> options;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.65) : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((o) {
          final sel = o.$1 == selected;
          return InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () => onChanged(o.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: sel ? scheme.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Text(
                o.$2,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: sel ? FontWeight.w900 : FontWeight.w600,
                  color: sel ? Colors.white : scheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _DailyBarChart extends StatelessWidget {
  const _DailyBarChart({required this.points, required this.type, required this.color});
  final List<DailyPoint> points;
  final String type;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (points.isEmpty) return const SizedBox.shrink();
    final values = points.map((p) => (type == 'EXPENSE' ? p.expenseCents : p.incomeCents).toDouble() / 100.0).toList();
    final maxVal = values.fold<double>(0, math.max);
    final maxY = maxVal <= 0 ? 10.0 : maxVal * 1.18;
    final interval = _niceInterval(maxY);
    return BarChart(
      BarChartData(
        maxY: maxY,
        minY: 0,
        alignment: BarChartAlignment.spaceBetween,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: interval,
          getDrawingHorizontalLine: (v) => FlLine(color: scheme.outlineVariant.withValues(alpha: 0.55), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              interval: interval,
              getTitlesWidget: (value, meta) {
                if (value == 0) return const SizedBox.shrink();
                final text = value >= 10000 ? '${(value / 10000).toStringAsFixed(1)}万' : value.toStringAsFixed(0);
                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(text, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant), textAlign: TextAlign.right),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 22,
              getTitlesWidget: (value, meta) {
                final i = value.toInt();
                if (i < 0 || i >= points.length) return const SizedBox.shrink();
                final day = i + 1;
                if (day != 1 && day % 5 != 0 && day != points.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text('$day', style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (group) => scheme.brightness == Brightness.light ? AppColors.ink : const Color(0xFF343937),
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              final p = points[group.x];
              return BarTooltipItem(
                '${formatDateLabel(p.date, withWeekday: false)}\n¥${formatYuan((rod.toY * 100).round())}',
                const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
              );
            },
          ),
        ),
        barGroups: List.generate(points.length, (i) {
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: values[i],
                width: 7,
                color: values[i] > 0 ? color.withValues(alpha: 0.9) : color.withValues(alpha: 0.18),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
              ),
            ],
          );
        }),
      ),
    );
  }

  double _niceInterval(double maxY) {
    if (maxY <= 50) return 10;
    if (maxY <= 200) return 50;
    if (maxY <= 500) return 100;
    if (maxY <= 2000) return 500;
    if (maxY <= 5000) return 1000;
    if (maxY <= 20000) return 5000;
    return 10000;
  }
}
