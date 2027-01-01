import 'dart:math' as math;

import '../core/formatters.dart';
import '../data/database.dart';
import 'finance_health.dart';

class BudgetProgress {
  const BudgetProgress({
    required this.id,
    required this.scope,
    required this.categoryId,
    required this.categoryName,
    required this.amountCents,
    required this.spentCents,
    required this.remainingCents,
    required this.progress,
    required this.isOverBudget,
    this.dailyAllowanceCents = 0,
  });

  final String id;
  final String scope;
  final String? categoryId;
  final String? categoryName;
  final int amountCents;
  final int spentCents;
  final int remainingCents;
  final double progress;
  final bool isOverBudget;
  final int dailyAllowanceCents;
}

class LocalBudgetSnapshot {
  const LocalBudgetSnapshot({required this.month, this.total, required this.categories});
  final String month;
  final BudgetProgress? total;
  final List<BudgetProgress> categories;
}

class LocalMonthSummary {
  const LocalMonthSummary({
    required this.month,
    required this.incomeCents,
    required this.expenseCents,
    required this.balanceCents,
    required this.savingsRate,
    required this.transactionCount,
    this.reimbursementCents = 0,
    this.budget,
  });

  final String month;
  final int incomeCents;
  final int expenseCents;
  final int balanceCents;
  final double? savingsRate;
  final int transactionCount;
  final int reimbursementCents;
  final BudgetProgress? budget;

  int get netExpenseCents {
    final v = expenseCents - reimbursementCents;
    return v < 0 ? 0 : v;
  }
}

class CategoryChildStat {
  const CategoryChildStat({
    required this.categoryId,
    required this.name,
    required this.icon,
    required this.color,
    required this.amountCents,
    required this.transactionCount,
    required this.share,
    required this.previousAmountCents,
    required this.changePct,
  });

  final String categoryId;
  final String name;
  final String? icon;
  final String? color;
  final int amountCents;
  final int transactionCount;
  final double share;
  final int previousAmountCents;
  final double? changePct;
}

class CategoryStat {
  const CategoryStat({
    required this.categoryId,
    required this.name,
    required this.icon,
    required this.color,
    required this.amountCents,
    required this.transactionCount,
    required this.share,
    required this.previousAmountCents,
    required this.changePct,
    required this.children,
  });

  final String categoryId;
  final String name;
  final String? icon;
  final String? color;
  final int amountCents;
  final int transactionCount;
  final double share;
  final int previousAmountCents;
  final double? changePct;
  final List<CategoryChildStat> children;
}

class DailyPoint {
  const DailyPoint({required this.date, required this.incomeCents, required this.expenseCents});
  final String date;
  final int incomeCents;
  final int expenseCents;
}

class TopTransaction {
  const TopTransaction({
    required this.id,
    required this.type,
    required this.amountCents,
    required this.categoryId,
    required this.categoryName,
    required this.accountId,
    required this.accountName,
    required this.occurredAt,
    required this.occurredDate,
    required this.note,
    required this.merchant,
    required this.tagIds,
  });

  final String id;
  final String type;
  final int amountCents;
  final String? categoryId;
  final String categoryName;
  final String accountId;
  final String accountName;
  final String occurredAt;
  final String occurredDate;
  final String note;
  final String? merchant;
  final List<String> tagIds;
}

class MonthlyStats {
  const MonthlyStats({
    required this.month,
    required this.incomeCents,
    required this.expenseCents,
    required this.balanceCents,
    required this.savingsRate,
    required this.transactionCount,
    required this.previousMonth,
    required this.incomeDeltaCents,
    required this.expenseDeltaCents,
    required this.incomeChangePct,
    required this.expenseChangePct,
    required this.balanceChangeCents,
    required this.savingsRateDelta,
    required this.categories,
    required this.dailyTrend,
    required this.topTransactions,
    required this.summary,
    this.reimbursementCents = 0,
  });

  final String month;
  final int incomeCents;
  final int expenseCents;
  final int balanceCents;
  final double? savingsRate;
  final int transactionCount;
  final int reimbursementCents;
  final String previousMonth;
  final int incomeDeltaCents;
  final int expenseDeltaCents;
  final double? incomeChangePct;
  final double? expenseChangePct;
  final int balanceChangeCents;
  final double? savingsRateDelta;
  final List<CategoryStat> categories;
  final List<DailyPoint> dailyTrend;
  final List<TopTransaction> topTransactions;
  final LocalMonthSummary summary;
}

class FhTrendItem {
  const FhTrendItem({required this.month, required this.result});
  final String month;
  final FinancialHealthResult result;
}

class LocalStatsService {
  static double _round4(double v) => (v * 10000).round() / 10000;

  static double? _pctChange(int current, int previous) {
    if (previous == 0) return null;
    return _round4((current - previous) / previous);
  }

  static bool _inMonth(TxRecord tx, String month) => tx.occurredDate.startsWith('$month-');

  static List<TxRecord> activeTransactions(List<TxRecord> all) =>
      all.where((t) => t.deletedAt == null).toList();

  static Map<String, int> accountBalances(
    List<AccountRecord> accounts,
    List<TxRecord> allTransactions, {
    String? asOf,
    List<BalanceAdjustmentRecord> adjustments = const [],
    List<ReimbursementEntryRecord> reimbursements = const [],
  }) {
    final activeAccounts = accounts.where((a) => a.deletedAt == null);
    final balances = <String, int>{for (final a in activeAccounts) a.id: a.openingBalanceCents};
    for (final tx in allTransactions) {
      if (tx.deletedAt != null) continue;
      if (asOf != null && tx.occurredDate.compareTo(asOf) > 0) continue;
      if (tx.type == 'EXPENSE') {
        if (balances.containsKey(tx.accountId)) {
          balances[tx.accountId] = balances[tx.accountId]! - tx.amountCents;
        }
      } else if (tx.type == 'INCOME') {
        if (balances.containsKey(tx.accountId)) {
          balances[tx.accountId] = balances[tx.accountId]! + tx.amountCents;
        }
      } else if (tx.type == 'TRANSFER') {
        if (balances.containsKey(tx.accountId)) {
          balances[tx.accountId] = balances[tx.accountId]! - tx.amountCents;
        }
        final to = tx.toAccountId;
        if (to != null && balances.containsKey(to)) {
          balances[to] = balances[to]! + tx.amountCents;
        }
      }
    }
    for (final adj in adjustments) {
      if (adj.deletedAt != null) continue;
      if (asOf != null && adj.occurredDate.compareTo(asOf) > 0) continue;
      if (balances.containsKey(adj.accountId)) {
        balances[adj.accountId] = balances[adj.accountId]! + adj.amountCents;
      }
    }
    for (final e in reimbursements) {
      if (e.deletedAt != null) continue;
      if (asOf != null && e.occurredDate.compareTo(asOf) > 0) continue;
      if (balances.containsKey(e.accountId)) {
        balances[e.accountId] = balances[e.accountId]! + e.amountCents;
      }
    }
    return balances;
  }

  static ({int income, int expense, int txCount, int expenseCount, int incomeCount, int reimburse}) _totals(
    List<TxRecord> active,
    String month, {
    List<ReimbursementEntryRecord> reimbursements = const [],
  }) {
    var income = 0;
    var expense = 0;
    var reimburse = 0;
    var txCount = 0;
    var expenseCount = 0;
    var incomeCount = 0;
    for (final tx in active) {
      if (!_inMonth(tx, month)) continue;
      txCount++;
      if (tx.type == 'INCOME') {
        income += tx.amountCents;
        incomeCount++;
      } else if (tx.type == 'EXPENSE') {
        expense += tx.amountCents;
        expenseCount++;
      }
    }
    for (final e in reimbursements) {
      if (e.deletedAt != null || !e.occurredDate.startsWith('$month-')) continue;
      reimburse += e.amountCents;
    }
    return (income: income, expense: expense, txCount: txCount, expenseCount: expenseCount, incomeCount: incomeCount, reimburse: reimburse);
  }

  static LocalBudgetSnapshot budgetSnapshot({
    required String month,
    required List<TxRecord> transactions,
    required List<BudgetRecord> budgets,
    required List<CategoryRecord> categories,
    List<ReimbursementEntryRecord> reimbursements = const [],
    DateTime? now,
  }) {
    final active = activeTransactions(transactions);
    final activeCats = categories.where((c) => c.deletedAt == null).toList();
    final catMap = {for (final c in activeCats) c.id: c};
    final monthBudgets = budgets.where((b) => b.deletedAt == null && b.month == month).toList();
    final reimbByTx = <String, int>{};
    for (final e in reimbursements) {
      if (e.deletedAt != null) continue;
      reimbByTx[e.transactionId] = (reimbByTx[e.transactionId] ?? 0) + e.amountCents;
    }
    int netOf(TxRecord tx) {
      final back = reimbByTx[tx.id] ?? 0;
      final net = tx.amountCents - back;
      return net < 0 ? 0 : net;
    }

    BudgetProgress build(BudgetRecord b) {
      int spent;
      String? catName;
      if (b.scope == 'TOTAL') {
        spent = 0;
        for (final tx in active) {
          if (tx.type != 'EXPENSE' || !_inMonth(tx, month)) continue;
          spent += netOf(tx);
        }
      } else {
        final childIds = activeCats.where((c) => c.parentId == b.categoryId).map((c) => c.id).toSet();
        spent = 0;
        for (final tx in active) {
          if (tx.type != 'EXPENSE' || !_inMonth(tx, month)) continue;
          if (tx.categoryId == b.categoryId || childIds.contains(tx.categoryId)) {
            spent += netOf(tx);
          }
        }
        catName = catMap[b.categoryId]?.name;
      }
      return BudgetProgress(
        id: b.id,
        scope: b.scope,
        categoryId: b.categoryId,
        categoryName: catName,
        amountCents: b.amountCents,
        spentCents: spent,
        remainingCents: math.max(0, b.amountCents - spent),
        progress: b.amountCents > 0 ? _round4(spent / b.amountCents) : 0,
        isOverBudget: spent > b.amountCents,
      );
    }

    BudgetProgress? total;
    final catItems = <BudgetProgress>[];
    for (final b in monthBudgets) {
      final item = build(b);
      if (b.scope == 'TOTAL') {
        total ??= item;
      } else {
        catItems.add(item);
      }
    }
    catItems.sort((a, b) {
      final c = b.spentCents.compareTo(a.spentCents);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return LocalBudgetSnapshot(month: month, total: total, categories: catItems);
  }

  static int _dailyAllowance(int totalBudget, int expense, String month, DateTime now) {
    final start = monthStart(month);
    final next = monthEndExclusive(month);
    final today = DateTime(now.year, now.month, now.day);
    final todayMonth = formatMonth(today);
    if (month == todayMonth && !today.isBefore(start) && today.isBefore(next)) {
      final daysLeft = math.max(1, next.difference(today).inDays);
      return ((math.max(0, totalBudget - expense)) / daysLeft).round();
    }
    if (month.compareTo(todayMonth) > 0) {
      final daysInMonth = next.difference(start).inDays;
      return (totalBudget / math.max(1, daysInMonth)).round();
    }
    return 0;
  }

  static LocalMonthSummary summary({
    required String month,
    required List<TxRecord> transactions,
    required List<BudgetRecord> budgets,
    required List<CategoryRecord> categories,
    List<ReimbursementEntryRecord> reimbursements = const [],
    DateTime? now,
  }) {
    final active = activeTransactions(transactions);
    final totals = _totals(active, month, reimbursements: reimbursements);
    final netIncome = totals.income + totals.reimburse;
    final savingsRate = totals.income <= 0 ? null : _round4((netIncome - totals.expense) / totals.income);
    final snap = budgetSnapshot(
      month: month,
      transactions: transactions,
      budgets: budgets,
      categories: categories,
      reimbursements: reimbursements,
      now: now,
    );
    BudgetProgress? budget = snap.total;
    if (budget != null) {
      final allowance = _dailyAllowance(budget.amountCents, budget.spentCents, month, now ?? DateTime.now());
      budget = BudgetProgress(
        id: budget.id,
        scope: budget.scope,
        categoryId: null,
        categoryName: null,
        amountCents: budget.amountCents,
        spentCents: budget.spentCents,
        remainingCents: budget.remainingCents,
        progress: budget.progress,
        isOverBudget: budget.isOverBudget,
        dailyAllowanceCents: allowance,
      );
      return LocalMonthSummary(
        month: month,
        incomeCents: totals.income,
        expenseCents: totals.expense,
        balanceCents: netIncome - totals.expense,
        savingsRate: savingsRate,
        transactionCount: totals.txCount,
        reimbursementCents: totals.reimburse,
        budget: budget,
      );
    }
    return LocalMonthSummary(
      month: month,
      incomeCents: totals.income,
      expenseCents: totals.expense,
      balanceCents: netIncome - totals.expense,
      savingsRate: savingsRate,
      transactionCount: totals.txCount,
      reimbursementCents: totals.reimburse,
      budget: null,
    );
  }

  static int dailyAllowanceFor(LocalMonthSummary summary, DateTime now) {
    final b = summary.budget;
    if (b == null) return 0;
    return b.dailyAllowanceCents;
  }

  static FinancialHealthResult financialHealth({
    required String month,
    required List<TxRecord> transactions,
    required List<AccountRecord> accounts,
    required List<BudgetRecord> budgets,
    List<BalanceAdjustmentRecord> adjustments = const [],
    List<ReimbursementEntryRecord> reimbursements = const [],
    DateTime? now,
  }) {
    final active = activeTransactions(transactions);
    final totals = _totals(active, month, reimbursements: reimbursements);
    final snap = budgetSnapshot(
      month: month,
      transactions: transactions,
      budgets: budgets,
      categories: const [],
      reimbursements: reimbursements,
      now: now,
    );
    final budgetCents = snap.total?.amountCents;
    final prior = <String, int>{};
    for (var i = 3; i >= 1; i--) {
      final m = shiftMonth(month, -i);
      final t = _totals(active, m, reimbursements: reimbursements);
      if (t.expenseCount > 0) prior[m] = t.expense;
    }
    final monthEnd = monthLastDate(month);
    final balances = accountBalances(accounts, transactions, asOf: monthEnd, adjustments: adjustments, reimbursements: reimbursements);
    final liquid = accounts
        .where((a) => a.deletedAt == null && liquidAccountTypes.contains(a.type))
        .fold<int>(0, (sum, a) => sum + (balances[a.id] ?? 0));
    return FinancialHealthCalculator.compute(
      month: month,
      incomeCents: totals.income + totals.reimburse,
      expenseCents: totals.expense,
      budgetCents: budgetCents,
      liquidAssetsCents: liquid,
      priorExpenses: prior,
    );
  }

  static List<FhTrendItem> healthTrend({
    required String endMonth,
    required int months,
    required List<TxRecord> transactions,
    required List<AccountRecord> accounts,
    required List<BudgetRecord> budgets,
    List<BalanceAdjustmentRecord> adjustments = const [],
    List<ReimbursementEntryRecord> reimbursements = const [],
  }) {
    final out = <FhTrendItem>[];
    for (var i = months - 1; i >= 0; i--) {
      final m = shiftMonth(endMonth, -i);
      out.add(FhTrendItem(
        month: m,
        result: financialHealth(month: m, transactions: transactions, accounts: accounts, budgets: budgets, adjustments: adjustments, reimbursements: reimbursements),
      ));
    }
    return out;
  }

  static List<CategoryStat> _categoryBreakdown({
    required List<TxRecord> active,
    required List<CategoryRecord> categories,
    required String month,
    required String txType,
    required int totalAmount,
  }) {
    final prevMonth = shiftMonth(month, -1);
    final catMap = {for (final c in categories) c.id: c};

    Map<String, _CatBucket> group(String m) {
      final buckets = <String, _CatBucket>{};
      for (final tx in active) {
        if (tx.type != txType || !_inMonth(tx, m) || tx.categoryId == null) continue;
        final catId = tx.categoryId!;
        final cat = catMap[catId];
        if (cat == null) continue;
        final topId = cat.parentId ?? cat.id;
        final bucket = buckets.putIfAbsent(topId, () => _CatBucket());
        bucket.amount += tx.amountCents;
        bucket.count++;
        if (topId != catId) {
          final child = bucket.children.putIfAbsent(catId, () => _ChildBucket());
          child.amount += tx.amountCents;
          child.count++;
        }
      }
      return buckets;
    }

    final cur = group(month);
    final prev = group(prevMonth);
    final items = <CategoryStat>[];
    for (final entry in cur.entries) {
      final topId = entry.key;
      final bucket = entry.value;
      if (bucket.amount <= 0) continue;
      final top = catMap[topId];
      if (top == null) continue;
      final prevBucket = prev[topId];
      final children = <CategoryChildStat>[];
      for (final ce in bucket.children.entries) {
        final cb = ce.value;
        if (cb.amount <= 0) continue;
        final childCat = catMap[ce.key];
        final prevChild = prevBucket?.children[ce.key];
        children.add(CategoryChildStat(
          categoryId: ce.key,
          name: childCat?.name ?? '未知分类',
          icon: childCat?.icon,
          color: childCat?.color,
          amountCents: cb.amount,
          transactionCount: cb.count,
          share: totalAmount > 0 ? _round4(cb.amount / totalAmount) : 0,
          previousAmountCents: prevChild?.amount ?? 0,
          changePct: _pctChange(cb.amount, prevChild?.amount ?? 0),
        ));
      }
      children.sort((a, b) {
        final c = b.amountCents.compareTo(a.amountCents);
        return c != 0 ? c : a.categoryId.compareTo(b.categoryId);
      });
      items.add(CategoryStat(
        categoryId: topId,
        name: top.name,
        icon: top.icon,
        color: top.color,
        amountCents: bucket.amount,
        transactionCount: bucket.count,
        share: totalAmount > 0 ? _round4(bucket.amount / totalAmount) : 0,
        previousAmountCents: prevBucket?.amount ?? 0,
        changePct: _pctChange(bucket.amount, prevBucket?.amount ?? 0),
        children: children,
      ));
    }
    items.sort((a, b) {
      final c = b.amountCents.compareTo(a.amountCents);
      return c != 0 ? c : a.categoryId.compareTo(b.categoryId);
    });
    return items;
  }

  static MonthlyStats monthly({
    required String month,
    required String catType,
    required List<TxRecord> transactions,
    required List<CategoryRecord> categories,
    required List<BudgetRecord> budgets,
    required List<AccountRecord> accounts,
    List<ReimbursementEntryRecord> reimbursements = const [],
    int topLimit = 5,
    DateTime? now,
  }) {
    final active = activeTransactions(transactions);
    final base = summary(
      month: month,
      transactions: transactions,
      budgets: budgets,
      categories: categories,
      reimbursements: reimbursements,
      now: now,
    );
    final cur = _totals(active, month, reimbursements: reimbursements);
    final prevMonth = shiftMonth(month, -1);
    final prev = _totals(active, prevMonth, reimbursements: reimbursements);
    final curNetIncome = cur.income + cur.reimburse;
    final prevNetIncome = prev.income + prev.reimburse;
    final prevSavings = prev.income <= 0 ? null : _round4((prevNetIncome - prev.expense) / prev.income);
    final totalAmount = catType == 'EXPENSE' ? cur.expense : cur.income;

    final trendMap = <String, List<int>>{};
    for (final tx in active) {
      if (!_inMonth(tx, month)) continue;
      if (tx.type != 'INCOME' && tx.type != 'EXPENSE') continue;
      final pair = trendMap.putIfAbsent(tx.occurredDate, () => [0, 0]);
      if (tx.type == 'INCOME') {
        pair[0] += tx.amountCents;
      } else {
        pair[1] += tx.amountCents;
      }
    }
    final daily = <DailyPoint>[];
    final start = monthStart(month);
    final end = monthEndExclusive(month);
    for (var d = start; d.isBefore(end); d = d.add(const Duration(days: 1))) {
      final ds = dateOfLocal(d);
      final pair = trendMap[ds] ?? const [0, 0];
      daily.add(DailyPoint(date: ds, incomeCents: pair[0], expenseCents: pair[1]));
    }

    final accMap = {for (final a in accounts) a.id: a};
    final topTxs = active
        .where((t) => t.type == catType && _inMonth(t, month))
        .toList()
      ..sort((a, b) {
        final c = b.amountCents.compareTo(a.amountCents);
        if (c != 0) return c;
        final d = b.occurredDate.compareTo(a.occurredDate);
        if (d != 0) return d;
        return b.createdAt.compareTo(a.createdAt);
      });
    final top = topTxs.take(topLimit).map((tx) {
      final cat = tx.categoryId == null ? null : categories.where((c) => c.id == tx.categoryId).firstOrNull;
      return TopTransaction(
        id: tx.id,
        type: tx.type,
        amountCents: tx.amountCents,
        categoryId: tx.categoryId,
        categoryName: cat?.name ?? '',
        accountId: tx.accountId,
        accountName: accMap[tx.accountId]?.name ?? '',
        occurredAt: tx.occurredAt,
        occurredDate: tx.occurredDate,
        note: tx.note,
        merchant: tx.merchant.isEmpty ? null : tx.merchant,
        tagIds: decodeTagIds(tx.tagIdsJson),
      );
    }).toList();

    return MonthlyStats(
      month: month,
      incomeCents: base.incomeCents,
      expenseCents: base.expenseCents,
      balanceCents: base.balanceCents,
      savingsRate: base.savingsRate,
      transactionCount: base.transactionCount,
      reimbursementCents: base.reimbursementCents,
      previousMonth: prevMonth,
      incomeDeltaCents: cur.income - prev.income,
      expenseDeltaCents: cur.expense - prev.expense,
      incomeChangePct: _pctChange(cur.income, prev.income),
      expenseChangePct: _pctChange(cur.expense, prev.expense),
      balanceChangeCents: (curNetIncome - cur.expense) - (prevNetIncome - prev.expense),
      savingsRateDelta: (base.savingsRate == null || prevSavings == null)
          ? null
          : _round4(base.savingsRate! - prevSavings),
      categories: _categoryBreakdown(
        active: active,
        categories: categories,
        month: month,
        txType: catType,
        totalAmount: totalAmount,
      ),
      dailyTrend: daily,
      topTransactions: top,
      summary: base,
    );
  }
}

class _CatBucket {
  int amount = 0;
  int count = 0;
  final Map<String, _ChildBucket> children = {};
}

class _ChildBucket {
  int amount = 0;
  int count = 0;
}

List<String> decodeTagIds(String json) {
  final raw = json.trim();
  if (raw.isEmpty || raw == '[]') return const [];
  final out = <String>[];
  final inner = raw.startsWith('[') && raw.endsWith(']') ? raw.substring(1, raw.length - 1) : raw;
  for (final part in inner.split(',')) {
    final s = part.trim().replaceAll('"', '');
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}

String encodeTagIds(List<String> ids) => '[${ids.map((e) => '"$e"').join(',')}]';
