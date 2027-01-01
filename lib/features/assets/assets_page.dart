import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/assets.dart';
import '../../providers.dart';
import 'asset_flow_page.dart';
import 'balance_adjustment_sheet.dart';

class AssetsPage extends ConsumerWidget {
  const AssetsPage({super.key, this.initialMonth});
  final String? initialMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final month = initialMonth ?? currentMonth();
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('资产趋势')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final overview = buildAssetOverview(
            accounts: data.accounts,
            transactions: data.transactions,
            endMonth: month,
            adjustments: data.balanceAdjustments,
            reimbursements: data.reimbursementEntries,
          );
          final adjustmentCount = data.balanceAdjustments.where((a) => a.deletedAt == null).length;
          final reimbursementCents = data.reimbursementEntries
              .where((e) => e.deletedAt == null)
              .fold<int>(0, (sum, e) => sum + e.amountCents);
          final trend = overview.trend;
          final previous = trend.length >= 2 ? trend[trend.length - 2].netWorthCents : null;
          final delta = previous == null ? null : overview.netWorthCents - previous;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
            children: [
              _NetWorthHero(
                overview: overview,
                deltaCents: delta,
              ),
              const SizedBox(height: 16),
              SoftCard(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
                radius: 24,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('近 ${trend.length} 个月净资产', style: theme.textTheme.titleMedium),
                        const Spacer(),
                        TagPill(label: '月末快照', color: AppColors.blue, dense: true),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 190,
                      child: _NetWorthChart(points: trend),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionHeader(title: '账户资产', actionLabel: '${overview.items.length} 个'),
              if (overview.items.isEmpty)
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: AppEmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    title: '还没有账户',
                    compact: true,
                  ),
                )
              else
                ...overview.items.map((item) {
                  final color = item.balanceCents < 0 ? scheme.error : (item.balanceCents > 0 ? AppColors.green : scheme.onSurfaceVariant);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SoftCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      radius: 18,
                      shadow: false,
                      child: Row(
                        children: [
                          IconAvatar(
                            icon: _accountIcon(item.account.type),
                            size: 40,
                            color: hexColor(item.account.color),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.account.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                                const SizedBox(height: 2),
                                Text(
                                  '${accountTypeLabel(item.account.type)}${item.account.isArchived ? ' · 已归档' : ''}',
                                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '¥${formatYuan(item.balanceCents)}',
                            style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color),
                          ),
                          if (!item.account.isArchived) ...[
                            const SizedBox(width: 2),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: '调整余额',
                              icon: Icon(Icons.tune_rounded, size: 19, color: scheme.primary),
                              onPressed: () => showBalanceAdjustmentSheet(
                                context,
                                ref,
                                account: item.account,
                                balanceCents: item.balanceCents,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SoftCard(
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  radius: 20,
                  shadow: false,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AssetFlowPage())),
                  child: Row(
                    children: [
                      const IconAvatar(icon: Icons.receipt_long_rounded, size: 40, color: AppColors.tangerine),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('资产流水', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                            const SizedBox(height: 2),
                            Text(
                              '调账 $adjustmentCount 条${reimbursementCents > 0 ? ' · 报销回收 ¥${formatYuan(reimbursementCents)}' : ''}',
                              style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  IconData _accountIcon(String type) {
    switch (type) {
      case 'CASH':
        return Icons.payments_outlined;
      case 'DEBIT_CARD':
        return Icons.credit_card_rounded;
      case 'CREDIT_CARD':
        return Icons.credit_score_rounded;
      case 'ALIPAY':
        return Icons.account_balance_wallet_outlined;
      case 'WECHAT':
        return Icons.chat_bubble_outline_rounded;
      case 'SAVINGS':
        return Icons.savings_outlined;
      case 'CASH_RESERVE':
        return Icons.shield_outlined;
      default:
        return Icons.account_balance_outlined;
    }
  }
}

class _NetWorthHero extends StatelessWidget {
  const _NetWorthHero({required this.overview, required this.deltaCents});
  final AssetOverview overview;
  final int? deltaCents;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final delta = deltaCents;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)] : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(color: AppColors.blue.withValues(alpha: 0.26), blurRadius: 26, offset: const Offset(0, 12)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                child: const Text('净资产', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
              ),
              const Spacer(),
              Icon(Icons.show_chart_rounded, size: 20, color: Colors.white.withValues(alpha: 0.85)),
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
                  formatYuan(overview.netWorthCents),
                  style: AppTheme.numberStyle(fontSize: 40, fontWeight: FontWeight.w700, color: Colors.white, height: 1.04, letterSpacing: -1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (delta != null) ...[
            const SizedBox(height: 6),
            Text(
              '较上月${delta > 0 ? '增加' : (delta < 0 ? '减少' : '持平')}${delta == 0 ? '' : ' ¥${formatYuan(delta.abs())}'}',
              style: TextStyle(
                color: delta >= 0 ? const Color(0xFFB8F5D2) : const Color(0xFFFFE1DC),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroStat(label: '总资产', value: '¥${formatYuan(overview.assetsCents)}', color: const Color(0xFFB8F5D2)),
              ),
              Expanded(
                child: _HeroStat(label: '总负债', value: '¥${formatYuan(overview.liabilitiesCents)}', color: const Color(0xFFFFE1DC)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value, required this.color});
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

class _NetWorthChart extends StatelessWidget {
  const _NetWorthChart({required this.points});
  final List<AssetTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (points.isEmpty) return const SizedBox.shrink();
    final values = points.map((p) => p.netWorthCents / 100).toList();
    var minV = values.reduce((a, b) => a < b ? a : b);
    var maxV = values.reduce((a, b) => a > b ? a : b);
    if (maxV == minV) {
      minV -= 100;
      maxV += 100;
    }
    final pad = (maxV - minV) * 0.18;
    final minY = minV - pad;
    final maxY = maxV + pad;
    final spots = <FlSpot>[];
    for (var i = 0; i < values.length; i++) {
      spots.add(FlSpot(i.toDouble(), values[i]));
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, right: 8),
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (points.length - 1).toDouble().clamp(1, 999),
          minY: minY,
          maxY: maxY,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: (maxY - minY) / 3,
            getDrawingHorizontalLine: (v) => FlLine(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.45), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final i = value.round();
                  if (i < 0 || i >= points.length || (value - i).abs() > 0.01) return const SizedBox.shrink();
                  final m = points[i].month.split('-');
                  final label = m.length == 2 ? '${int.parse(m[1])}月' : points[i].month;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (touched) => touched.map((t) {
                final p = points[t.x.round().clamp(0, points.length - 1)];
                return LineTooltipItem(
                  '${p.month}\n¥${formatYuan(p.netWorthCents)}',
                  TextStyle(color: theme.colorScheme.onPrimary, fontWeight: FontWeight.w700, fontSize: 11.5),
                );
              }).toList(),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.28,
              color: AppColors.blue,
              barWidth: 3.2,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                  radius: 3.6,
                  color: AppColors.blue,
                  strokeWidth: 2,
                  strokeColor: theme.colorScheme.surface,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  colors: [AppColors.blue.withValues(alpha: 0.24), AppColors.blue.withValues(alpha: 0.01)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
