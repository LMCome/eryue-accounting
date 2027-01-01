import '../core/formatters.dart';
import '../data/database.dart';
import 'local_stats.dart';

class AssetTrendPoint {
  const AssetTrendPoint({
    required this.month,
    required this.netWorthCents,
    required this.assetsCents,
    required this.liabilitiesCents,
  });

  final String month;
  final int netWorthCents;
  final int assetsCents;
  final int liabilitiesCents;
}

class AccountAssetItem {
  const AccountAssetItem({required this.account, required this.balanceCents});
  final AccountRecord account;
  final int balanceCents;
}

class AssetOverview {
  const AssetOverview({
    required this.netWorthCents,
    required this.assetsCents,
    required this.liabilitiesCents,
    required this.items,
    required this.trend,
  });

  final int netWorthCents;
  final int assetsCents;
  final int liabilitiesCents;
  final List<AccountAssetItem> items;
  final List<AssetTrendPoint> trend;
}

/// 按月末日期计算净资产，默认最近 6 个月（含当月）。
List<AssetTrendPoint> buildAssetTrend({
  required List<AccountRecord> accounts,
  required List<TxRecord> transactions,
  required String endMonth,
  List<BalanceAdjustmentRecord> adjustments = const [],
  List<ReimbursementEntryRecord> reimbursements = const [],
  int months = 6,
}) {
  final count = months.clamp(1, 24);
  final points = <AssetTrendPoint>[];
  for (var i = count - 1; i >= 0; i--) {
    final month = shiftMonth(endMonth, -i);
    final asOf = monthLastDate(month);
    final balances = LocalStatsService.accountBalances(
      accounts,
      transactions,
      asOf: asOf,
      adjustments: adjustments,
      reimbursements: reimbursements,
    );
    var assets = 0;
    var liabilities = 0;
    for (final value in balances.values) {
      if (value >= 0) {
        assets += value;
      } else {
        liabilities += -value;
      }
    }
    points.add(AssetTrendPoint(
      month: month,
      netWorthCents: assets - liabilities,
      assetsCents: assets,
      liabilitiesCents: liabilities,
    ));
  }
  return points;
}

AssetOverview buildAssetOverview({
  required List<AccountRecord> accounts,
  required List<TxRecord> transactions,
  required String endMonth,
  List<BalanceAdjustmentRecord> adjustments = const [],
  List<ReimbursementEntryRecord> reimbursements = const [],
  int months = 6,
}) {
  final balances = LocalStatsService.accountBalances(
    accounts,
    transactions,
    adjustments: adjustments,
    reimbursements: reimbursements,
  );
  final activeAccounts = accounts.where((a) => a.deletedAt == null).toList();
  var assets = 0;
  var liabilities = 0;
  final items = <AccountAssetItem>[];
  for (final account in activeAccounts) {
    final balance = balances[account.id] ?? 0;
    if (balance >= 0) {
      assets += balance;
    } else {
      liabilities += -balance;
    }
    items.add(AccountAssetItem(account: account, balanceCents: balance));
  }
  items.sort((a, b) {
    final c = b.balanceCents.abs().compareTo(a.balanceCents.abs());
    return c != 0 ? c : a.account.name.compareTo(b.account.name);
  });
  return AssetOverview(
    netWorthCents: assets - liabilities,
    assetsCents: assets,
    liabilitiesCents: liabilities,
    items: items,
    trend: buildAssetTrend(
      accounts: accounts,
      transactions: transactions,
      endMonth: endMonth,
      adjustments: adjustments,
      reimbursements: reimbursements,
      months: months,
    ),
  );
}
