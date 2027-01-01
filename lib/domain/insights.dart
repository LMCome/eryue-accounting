import '../core/formatters.dart';
import '../data/database.dart';

enum InsightKind { trendDown, trendUp, steady, weekday, largest }

class SpendingInsight {
  const SpendingInsight({required this.kind, required this.text});
  final InsightKind kind;
  final String text;
}

/// 本地确定性短洞察：不调用 AI、不依赖网络，打开首页即可看到。
List<SpendingInsight> buildMonthInsights({
  required String month,
  required List<TxRecord> transactions,
  required List<CategoryRecord> categories,
}) {
  final active = transactions.where((t) => t.deletedAt == null).toList();
  final current = active.where((t) => t.type == 'EXPENSE' && t.occurredDate.startsWith('$month-')).toList();
  if (current.isEmpty) return const [];
  final insights = <SpendingInsight>[];

  // 1) 与上月支出对比
  final prevMonth = shiftMonth(month, -1);
  var prevExpense = 0;
  for (final t in active) {
    if (t.type == 'EXPENSE' && t.occurredDate.startsWith('$prevMonth-')) {
      prevExpense += t.amountCents;
    }
  }
  var currentExpense = 0;
  for (final t in current) {
    currentExpense += t.amountCents;
  }
  if (prevExpense > 0) {
    if (currentExpense < prevExpense) {
      insights.add(SpendingInsight(
        kind: InsightKind.trendDown,
        text: '本月支出比上月少 ¥${formatYuan(prevExpense - currentExpense)}',
      ));
    } else if (currentExpense > prevExpense) {
      insights.add(SpendingInsight(
        kind: InsightKind.trendUp,
        text: '本月支出比上月多 ¥${formatYuan(currentExpense - prevExpense)}',
      ));
    } else {
      insights.add(const SpendingInsight(kind: InsightKind.steady, text: '本月支出与上月持平'));
    }
  }

  // 2) 星期分布
  final byWeekday = List<int>.filled(7, 0);
  for (final t in current) {
    final d = DateTime.tryParse(t.occurredDate);
    if (d == null) continue;
    byWeekday[d.weekday - 1] += t.amountCents;
  }
  var topWeekday = -1;
  var topAmount = 0;
  for (var i = 0; i < 7; i++) {
    if (byWeekday[i] > topAmount) {
      topAmount = byWeekday[i];
      topWeekday = i;
    }
  }
  if (topWeekday >= 0 && topAmount > 0) {
    insights.add(SpendingInsight(
      kind: InsightKind.weekday,
      text: '${weekdays[topWeekday]}花销最多，共 ¥${formatYuan(topAmount)}',
    ));
  }

  // 3) 最大单笔
  TxRecord? largest;
  for (final t in current) {
    if (largest == null || t.amountCents > largest.amountCents) largest = t;
  }
  if (largest != null) {
    String? categoryName;
    for (final c in categories) {
      if (c.id == largest.categoryId) {
        categoryName = c.name;
        break;
      }
    }
    final suffix = categoryName == null ? '' : ' · $categoryName';
    insights.add(SpendingInsight(
      kind: InsightKind.largest,
      text: '最大一笔 ¥${formatYuan(largest.amountCents)}$suffix',
    ));
  }

  return insights.take(3).toList();
}
