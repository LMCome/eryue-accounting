import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/ai_models.dart';
import '../../domain/finance_health.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import '../budget/budget_page.dart';
import '../savings/savings_plan_page.dart';
import '../stats/stats_page.dart';
import '../transactions/record_page.dart';
import 'health_v2_view.dart';

class HealthPage extends ConsumerStatefulWidget {
  const HealthPage({super.key, this.initialMonth});
  final String? initialMonth;

  @override
  ConsumerState<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends ConsumerState<HealthPage> {
  late String _month;

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth ?? currentMonth();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    final legacy = _buildLegacy(context, theme, scheme, async);
    final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
    if (!loggedIn) {
      return Scaffold(appBar: _appBar(), body: legacy);
    }
    final v2 = ref.watch(healthV2Provider(_month));
    return Scaffold(
      appBar: _appBar(),
      body: v2.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => legacy,
        data: (d) => HealthV2View(data: d, onAction: _openAction),
      ),
    );
  }

  PreferredSizeWidget _appBar() {
    return AppBar(
      title: const Text('财务健康'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: MonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m), compact: true),
        ),
      ],
    );
  }

  Future<void> _openAction(HealthV2Action action) async {
    final Widget page = switch (action.action) {
      'OPEN_BUDGET' => BudgetPage(initialMonth: _month),
      'OPEN_SAVINGS' => const SavingsPlanPage(),
      'OPEN_STATS' => const StatsPage(),
      _ => const RecordPage(),
    };
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    ref.invalidate(healthV2Provider(_month));
  }

  Widget _buildLegacy(BuildContext context, ThemeData theme, ColorScheme scheme, AsyncValue<LedgerData> async) {
    return async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final result = LocalStatsService.financialHealth(
            month: _month,
            transactions: data.transactions,
            accounts: data.accounts,
            budgets: data.budgets,
            adjustments: data.balanceAdjustments,
            reimbursements: data.reimbursementEntries,
          );
          final trend = LocalStatsService.healthTrend(
            endMonth: _month,
            months: 6,
            transactions: data.transactions,
            accounts: data.accounts,
            budgets: data.budgets,
            adjustments: data.balanceAdjustments,
            reimbursements: data.reimbursementEntries,
          );
          final ok = result.hasData;
          final gradeColor = _gradeColor(result.grade, scheme);
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
            children: [
              SoftCard(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                radius: 28,
                shadow: false,
                gradient: LinearGradient(
                  colors: theme.brightness == Brightness.light
                      ? [const Color(0xFFFFF0C2), const Color(0xFFFFE3CC)]
                      : [const Color(0xFF3B3320), const Color(0xFF33261D)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TagPill(label: 'FH-v1', color: AppColors.ink, dense: true),
                        const SizedBox(width: 6),
                        TagPill(label: formatMonthLabel(_month), color: AppColors.tangerine, dense: true),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: 150,
                      height: 150,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 150,
                            height: 150,
                            child: CircularProgressIndicator(
                              value: ok ? result.score! / 100.0 : 0,
                              strokeWidth: 14,
                              strokeCap: StrokeCap.round,
                              backgroundColor: Colors.white.withValues(alpha: theme.brightness == Brightness.light ? 0.75 : 0.15),
                              color: gradeColor,
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (ok) ...[
                                Text(
                                  '${result.score}',
                                  style: AppTheme.numberStyle(fontSize: 50, fontWeight: FontWeight.w700, color: gradeColor, height: 1),
                                ),
                                const SizedBox(height: 4),
                                Text('分 · ${result.gradeLabel}', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800)),
                              ] else ...[
                                Icon(Icons.hourglass_empty_rounded, size: 32, color: scheme.onSurfaceVariant),
                                const SizedBox(height: 6),
                                Text('数据不足', style: theme.textTheme.titleMedium),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: theme.brightness == Brightness.light ? 0.72 : 0.12),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_profileIcon(result.profile.key), size: 18, color: gradeColor),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${result.profile.label} · ${result.profile.summary}',
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: gradeColor),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const SectionHeader(title: '四维诊断'),
              ...result.dimensions.map((d) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _DimensionCard(dimension: d, gradeColor: gradeColor),
                  )),
              if (result.suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                const SectionHeader(title: '本月建议'),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    children: result.suggestions.asMap().entries.map((entry) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: entry.key.isEven ? AppColors.lemon : AppColors.blueSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${entry.key + 1}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  color: entry.key.isEven ? AppColors.ink : AppColors.blueDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(entry.value, style: theme.textTheme.bodyMedium)),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              const SectionHeader(title: '近 6 个月趋势'),
              SoftCard(
                padding: const EdgeInsets.fromLTRB(12, 18, 16, 12),
                child: SizedBox(
                  height: 190,
                  child: _HealthTrendChart(trend: trend),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => BudgetPage(initialMonth: _month)),
                      ),
                      icon: const Icon(Icons.savings_outlined, size: 18),
                      label: const Text('调整预算'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const RecordPage()),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('记一笔'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Center(
                child: Text(
                  'FH-v1 · ${formatMonthLabel(_month)}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          );
        },
    );
  }

  Color _gradeColor(String grade, ColorScheme scheme) {
    switch (grade) {
      case 'A':
        return AppColors.success;
      case 'B':
        return const Color(0xFF4E9C7E);
      case 'C':
        return AppColors.gold;
      case 'D':
        return AppColors.danger;
      default:
        return scheme.onSurfaceVariant;
    }
  }

  IconData _profileIcon(String key) {
    switch (key) {
      case 'SAVER':
        return Icons.savings_rounded;
      case 'PLANNER':
        return Icons.event_note_rounded;
      case 'STEADY':
        return Icons.shield_rounded;
      case 'PACER':
        return Icons.speed_rounded;
      default:
        return Icons.explore_rounded;
    }
  }
}

class _DimensionCard extends StatelessWidget {
  const _DimensionCard({required this.dimension, required this.gradeColor});
  final FhDimension dimension;
  final Color gradeColor;

  IconData _icon() {
    switch (dimension.key) {
      case 'SAVINGS_RATE':
        return Icons.savings_outlined;
      case 'BUDGET_CONTROL':
        return Icons.savings_rounded;
      case 'EMERGENCY_FUND':
        return Icons.shield_outlined;
      case 'SPENDING_PACE':
        return Icons.speed_rounded;
      default:
        return Icons.analytics_outlined;
    }
  }

  Color _dimColor() {
    switch (dimension.key) {
      case 'SAVINGS_RATE':
        return AppColors.blue;
      case 'BUDGET_CONTROL':
        return AppColors.gold;
      case 'EMERGENCY_FUND':
        return AppColors.green;
      case 'SPENDING_PACE':
        return AppColors.tangerine;
      default:
        return gradeColor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = dimension.available;
    final score = dimension.score;
    final color = available ? _dimColor() : scheme.onSurfaceVariant;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconAvatar(icon: _icon(), color: color, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(dimension.label, style: theme.textTheme.titleMedium),
                        const SizedBox(width: 6),
                        TagPill(label: '权重 ${dimension.weight}%', color: scheme.onSurfaceVariant, dense: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('目标 ${dimension.target}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    available ? score!.toStringAsFixed(1) : '—',
                    style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color, height: 1),
                  ),
                  Text(available ? '分' : '未计入', style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: RoundedProgressBar(
                  value: available ? score! / 100.0 : 0,
                  height: 7,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                dimension.displayValue,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(dimension.explanation, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
        ],
      ),
    );
  }
}

class _HealthTrendChart extends StatelessWidget {
  const _HealthTrendChart({required this.trend});
  final List<FhTrendItem> trend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spots = <FlSpot>[];
    for (var i = 0; i < trend.length; i++) {
      final score = trend[i].result.score;
      if (score != null) spots.add(FlSpot(i.toDouble(), score.toDouble()));
    }
    if (spots.isEmpty) {
      return Center(
        child: Text('记录更多月份后显示趋势', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
      );
    }
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 100,
        minX: 0,
        maxX: (trend.length - 1).toDouble(),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (v) => FlLine(color: scheme.outlineVariant.withValues(alpha: 0.55), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 25,
              getTitlesWidget: (v, meta) => Text(
                v.toInt().toString(),
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: 1,
              getTitlesWidget: (v, meta) {
                final i = v.round();
                if ((v - i).abs() > 0.05 || i < 0 || i >= trend.length) return const SizedBox.shrink();
                final m = trend[i].month.split('-')[1];
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('$m月', style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.25,
            color: scheme.primary,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                radius: 4,
                color: scheme.surface,
                strokeWidth: 2.4,
                strokeColor: scheme.primary,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [scheme.primary.withValues(alpha: 0.22), scheme.primary.withValues(alpha: 0.01)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
