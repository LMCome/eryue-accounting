import '../core/formatters.dart';
import '../data/database.dart';

class BudgetSuggestion {
  const BudgetSuggestion({
    required this.categoryId,
    required this.categoryName,
    required this.suggestedCents,
    required this.avgCents,
    required this.lastMonthCents,
    required this.currentBudgetCents,
    required this.isTotal,
  });

  /// null 表示总预算。
  final String? categoryId;
  final String categoryName;
  final int suggestedCents;
  final int avgCents;
  final int lastMonthCents;
  final int? currentBudgetCents;
  final bool isTotal;
}

/// 向上取整到 10 元，避免出现 1234.56 这种预算数字。
int roundBudgetCents(int cents) {
  if (cents <= 0) return 0;
  return ((cents + 999) ~/ 1000) * 1000;
}

/// 依据最近 [months] 个完整月份（不含当月）的支出均值，给出总预算和各分类预算建议。
List<BudgetSuggestion> buildBudgetSuggestions({
  required String month,
  required List<TxRecord> transactions,
  required List<CategoryRecord> categories,
  required List<BudgetRecord> budgets,
  int months = 3,
  int limit = 6,
}) {
  final count = months.clamp(1, 12);
  final sampleMonths = List.generate(count, (i) => shiftMonth(month, -(i + 1)));
  final sampleSet = sampleMonths.toSet();
  final lastMonth = sampleMonths.first;

  final catById = <String, CategoryRecord>{for (final c in categories) c.id: c};
  String topCategoryId(String? id) {
    if (id == null) return '';
    final c = catById[id];
    if (c == null) return '';
    final parent = c.parentId;
    if (parent != null && catById.containsKey(parent)) return parent;
    return c.id;
  }

  var totalSum = 0;
  var lastTotal = 0;
  final catMonthSums = <String, Map<String, int>>{};
  for (final tx in transactions) {
    if (tx.deletedAt != null || tx.type != 'EXPENSE') continue;
    final m = tx.occurredDate.length >= 7 ? tx.occurredDate.substring(0, 7) : '';
    if (!sampleSet.contains(m)) continue;
    totalSum += tx.amountCents;
    if (m == lastMonth) lastTotal += tx.amountCents;
    final top = topCategoryId(tx.categoryId);
    if (top.isEmpty) continue;
    final perMonth = catMonthSums.putIfAbsent(top, () => <String, int>{});
    perMonth[m] = (perMonth[m] ?? 0) + tx.amountCents;
  }
  final monthBudgets = budgets.where((b) => b.month == month).toList();
  int? currentFor(String scope, String? catId) {
    for (final b in monthBudgets) {
      if (b.scope == scope && (b.categoryId ?? '') == (catId ?? '')) return b.amountCents;
    }
    return null;
  }

  final result = <BudgetSuggestion>[];
  final totalAvg = (totalSum / count).round();
  if (totalSum > 0) {
    result.add(BudgetSuggestion(
      categoryId: null,
      categoryName: '总预算',
      suggestedCents: roundBudgetCents(totalAvg),
      avgCents: totalAvg,
      lastMonthCents: lastTotal,
      currentBudgetCents: currentFor('TOTAL', null),
      isTotal: true,
    ));
  }

  final catSuggestions = <BudgetSuggestion>[];
  catMonthSums.forEach((catId, perMonth) {
    final sum = perMonth.values.fold<int>(0, (a, b) => a + b);
    if (sum <= 0) return;
    final avg = (sum / count).round();
    final last = perMonth[lastMonth] ?? 0;
    catSuggestions.add(BudgetSuggestion(
      categoryId: catId,
      categoryName: catById[catId]?.name ?? '未知分类',
      suggestedCents: roundBudgetCents(avg),
      avgCents: avg,
      lastMonthCents: last,
      currentBudgetCents: currentFor('CATEGORY', catId),
      isTotal: false,
    ));
  });
  catSuggestions.sort((a, b) {
    final c = b.avgCents.compareTo(a.avgCents);
    return c != 0 ? c : a.categoryName.compareTo(b.categoryName);
  });
  result.addAll(catSuggestions.take(limit.clamp(1, 30)));
  return result;
}
