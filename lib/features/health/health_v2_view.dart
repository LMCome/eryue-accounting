import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/ai_models.dart';

Color fhsGradeColor(String grade, ColorScheme scheme) {
  return switch (grade) {
    'A' => AppColors.green,
    'B' => const Color(0xFF2F86C9),
    'C' => AppColors.gold,
    'D' => AppColors.danger,
    _ => scheme.onSurfaceVariant,
  };
}

Color fhsDimColor(String key) {
  return switch (key) {
    'SAVINGS' => AppColors.blue,
    'BUDGET' => AppColors.gold,
    'EMERGENCY' => AppColors.green,
    'PACE' => AppColors.tangerine,
    'GOALS' => const Color(0xFF7C5CFF),
    _ => AppColors.blue,
  };
}

IconData fhsDimIcon(String key) {
  return switch (key) {
    'SAVINGS' => Icons.trending_up_rounded,
    'BUDGET' => Icons.account_balance_wallet_outlined,
    'EMERGENCY' => Icons.shield_outlined,
    'PACE' => Icons.speed_rounded,
    'GOALS' => Icons.flag_outlined,
    _ => Icons.analytics_outlined,
  };
}

class HealthV2View extends StatelessWidget {
  const HealthV2View({super.key, required this.data, required this.onAction});

  final HealthV2Data data;
  final ValueChanged<HealthV2Action> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final gradeColor = fhsGradeColor(data.grade, scheme);
    final light = theme.brightness == Brightness.light;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: light
                  ? [const Color(0xFFFFF0C2), const Color(0xFFFFE3CC)]
                  : [const Color(0xFF3B3320), const Color(0xFF33261D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const TagPill(label: 'FHS 2.0', color: AppColors.ink, dense: true),
                  const SizedBox(width: 6),
                  TagPill(label: _weekRange(data.weekStart, data.weekEnd), color: AppColors.tangerine, dense: true),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: 146,
                height: 146,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 146,
                      height: 146,
                      child: CircularProgressIndicator(
                        value: data.hasData ? data.score / 100.0 : 0,
                        strokeWidth: 14,
                        strokeCap: StrokeCap.round,
                        backgroundColor: Colors.white.withValues(alpha: light ? 0.75 : 0.15),
                        color: gradeColor,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (data.hasData) ...[
                          Text(
                            '${data.score}',
                            style: AppTheme.numberStyle(fontSize: 48, fontWeight: FontWeight.w700, color: gradeColor, height: 1),
                          ),
                          const SizedBox(height: 4),
                          Text('分 · ${data.gradeLabel}', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800)),
                        ] else ...[
                          Icon(Icons.hourglass_empty_rounded, size: 30, color: scheme.onSurfaceVariant),
                          const SizedBox(height: 6),
                          Text(data.gradeLabel.isEmpty ? '数据不足' : data.gradeLabel, style: theme.textTheme.titleMedium),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (data.warning)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(color: AppColors.gold.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(999)),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB26A00)),
                      SizedBox(width: 5),
                      Text('低于 70 分 · 本周变黄', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFB26A00))),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: light ? 0.72 : 0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(Icons.lock_open_rounded, size: 16, color: gradeColor),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(data.unlockText, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: gradeColor)),
                        ),
                        Text('${data.unlockedDimensions}/${data.totalDimensions}', style: AppTheme.numberStyle(fontSize: 15, color: gradeColor)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    RoundedProgressBar(
                      value: data.totalDimensions == 0 ? 0 : data.unlockedDimensions / data.totalDimensions,
                      height: 6,
                      color: gradeColor,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: '五维雷达'),
        SoftCard(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          child: _RadarSection(data: data),
        ),
        const SizedBox(height: 18),
        const SectionHeader(title: '维度拆解'),
        for (final d in data.dimensions)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _HealthV2DimensionCard(dimension: d),
          ),
        if (data.actions.isNotEmpty) ...[
          const SizedBox(height: 6),
          const SectionHeader(title: '本周行动清单'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: Column(
              children: [
                for (var i = 0; i < data.actions.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: data.actions[i].priority == 'HIGH' ? AppColors.orangeSoft : AppColors.blueSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: data.actions[i].priority == 'HIGH' ? AppColors.tangerine : AppColors.blueDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(data.actions[i].title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, fontSize: 14)),
                              const SizedBox(height: 2),
                              Text(data.actions[i].detail, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.3, height: 1.45)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        TextButton(
                          onPressed: () => onAction(data.actions[i]),
                          style: TextButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 8)),
                          child: Text(data.actions[i].label, style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        const SectionHeader(title: '近 5 周趋势'),
        SoftCard(
          padding: const EdgeInsets.fromLTRB(12, 18, 16, 12),
          child: SizedBox(height: 186, child: _WeeklyTrendChart(trend: data.trend)),
        ),
        const SizedBox(height: 16),
        Center(
          child: Text(
            'FHS 2.0 · ${data.month} · 周度快照',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  String _weekRange(String start, String end) {
    if (start.length < 10 || end.length < 10) return '本周';
    return '${start.substring(5).replaceAll('-', '/')}–${end.substring(5).replaceAll('-', '/')}';
  }
}

class _RadarSection extends StatelessWidget {
  const _RadarSection({required this.data});
  final HealthV2Data data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.availableDimensions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text('记录收支和预算后解锁雷达图', style: theme.textTheme.bodySmall)),
      );
    }
    final primary = fhsGradeColor(data.grade, theme.colorScheme);
    final entries = [
      for (final d in data.dimensions)
        RadarEntry(value: d.available && d.score != null ? d.score!.clamp(0.0, 100.0) : 0.0),
    ];
    return SizedBox(
      height: 258,
      child: RadarChart(
        RadarChartData(
          radarShape: RadarShape.polygon,
          radarBackgroundColor: Colors.transparent,
          radarBorderData: BorderSide(color: AppColors.line.withValues(alpha: 0.9), width: 1),
          gridBorderData: BorderSide(color: AppColors.line.withValues(alpha: 0.9), width: 1),
          tickBorderData: BorderSide(color: AppColors.line.withValues(alpha: 0.55), width: 1),
          tickCount: 4,
          ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 1),
          titleTextStyle: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.inkSoft),
          getTitle: (index, angle) {
            final d = data.dimensions[index];
            return RadarChartTitle(
              text: d.available ? d.label : '${d.label}·未解锁',
              angle: 0,
            );
          },
          dataSets: [
            RadarDataSet(
              dataEntries: entries,
              fillColor: primary.withValues(alpha: 0.24),
              borderColor: primary,
              borderWidth: 2.4,
              entryRadius: 3.6,
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthV2DimensionCard extends StatelessWidget {
  const _HealthV2DimensionCard({required this.dimension});
  final HealthV2Dimension dimension;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = dimension.available && dimension.score != null;
    final color = available ? fhsDimColor(dimension.key) : scheme.onSurfaceVariant;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconAvatar(icon: fhsDimIcon(dimension.key), color: color, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(dimension.label, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 15.5)),
                        const SizedBox(width: 6),
                        TagPill(label: '权重 ${dimension.weight}%', color: color, dense: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('目标 ${dimension.target}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    available ? dimension.score!.toStringAsFixed(0) : '—',
                    style: AppTheme.numberStyle(fontSize: 24, fontWeight: FontWeight.w700, color: color, height: 1),
                  ),
                  Text(available ? '分' : '未解锁', style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: RoundedProgressBar(
                  value: available ? dimension.score!.clamp(0.0, 100.0) / 100.0 : 0,
                  height: 7,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Text(dimension.displayValue, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color)),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            dimension.explanation,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.2, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _WeeklyTrendChart extends StatelessWidget {
  const _WeeklyTrendChart({required this.trend});
  final List<HealthV2TrendPoint> trend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spots = <FlSpot>[];
    for (var i = 0; i < trend.length; i++) {
      final score = trend[i].score;
      if (score != null) spots.add(FlSpot(i.toDouble(), score.toDouble()));
    }
    if (spots.isEmpty) {
      return Center(child: Text('还没有周度快照', style: theme.textTheme.bodySmall));
    }
    final color = fhsGradeColor(spots.last.y >= 85 ? 'A' : spots.last.y >= 70 ? 'B' : spots.last.y >= 55 ? 'C' : 'D', scheme);
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: 100,
        minX: 0,
        maxX: math.max(1, trend.length - 1).toDouble(),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (v) => FlLine(color: scheme.outlineVariant.withValues(alpha: 0.5), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: 70,
              color: AppColors.gold.withValues(alpha: 0.55),
              strokeWidth: 1.2,
              dashArray: [4, 4],
            ),
          ],
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 25,
              getTitlesWidget: (v, meta) => Text('${v.toInt()}', style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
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
                final w = trend[i].weekStart;
                final label = w.length >= 10 ? '${w.substring(5, 7)}/${w.substring(8, 10)}' : w;
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(label, style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant)),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: spots.length > 2,
            curveSmoothness: 0.25,
            color: color,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                radius: 4.2,
                color: scheme.surface,
                strokeWidth: 2.4,
                strokeColor: color,
              ),
            ),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                colors: [color.withValues(alpha: 0.2), color.withValues(alpha: 0.01)],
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
