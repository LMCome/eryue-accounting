import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/assets.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';

AccountRecord _acc(String id, String name, int opening, {String type = 'CASH'}) => AccountRecord(
      id: id,
      name: name,
      type: type,
      openingBalanceCents: opening,
      currency: 'CNY',
      sortOrder: 0,
      isArchived: false,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

TxRecord _tx(String id, String type, int cents, String date, {String accountId = 'a1', String? toAccountId, int? amountOverride}) => TxRecord(
      id: id,
      type: type,
      amountCents: amountOverride ?? cents,
      accountId: accountId,
      toAccountId: toAccountId,
      tagIdsJson: '[]',
      occurredAt: '${date}T12:00:00+08:00',
      occurredDate: date,
      note: '',
      merchant: '',
      source: 'MANUAL',
      reimburseWanted: false,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

void main() {
  test('computes net worth trend by month-end and handles liabilities', () {
    final accounts = [
      _acc('a1', '现金', 100000),
      _acc('a2', '信用卡', 0, type: 'CREDIT_CARD'),
    ];
    final txs = [
      _tx('t1', 'EXPENSE', 30000, '2026-10-05'),
      _tx('t2', 'EXPENSE', 50000, '2026-11-10', accountId: 'a2'),
      _tx('t3', 'INCOME', 20000, '2026-12-02', accountId: 'a1'),
      _tx('t4', 'EXPENSE', 10000, '2026-12-05', accountId: 'a2'),
    ];
    final trend = buildAssetTrend(accounts: accounts, transactions: txs, endMonth: '2026-12', months: 3);
    expect(trend.map((p) => p.month).toList(), ['2026-10', '2026-11', '2026-12']);
    // 10月：现金 700，资产700，负债0
    expect(trend[0].netWorthCents, 70000);
    expect(trend[0].assetsCents, 70000);
    expect(trend[0].liabilitiesCents, 0);
    // 11月：信用卡支出500 -> 负债500，净资产200
    expect(trend[1].netWorthCents, 20000);
    expect(trend[1].assetsCents, 70000);
    expect(trend[1].liabilitiesCents, 50000);
    // 12月：收入200、信用卡再支出100 -> 现金900，负债600，净资产300
    expect(trend[2].netWorthCents, 30000);
    expect(trend[2].assetsCents, 90000);
    expect(trend[2].liabilitiesCents, 60000);
  });

  test('builds overview with account items sorted by absolute balance', () {
    final accounts = [
      _acc('a1', '现金', 10000),
      _acc('a2', '储蓄卡', 90000),
      _acc('a3', '信用卡', 0, type: 'CREDIT_CARD'),
    ];
    final txs = [
      _tx('t1', 'EXPENSE', 30000, '2026-12-05', accountId: 'a3'),
    ];
    final overview = buildAssetOverview(accounts: accounts, transactions: txs, endMonth: '2026-12', months: 2);
    expect(overview.assetsCents, 100000);
    expect(overview.liabilitiesCents, 30000);
    expect(overview.netWorthCents, 70000);
    expect(overview.items.length, 3);
    expect(overview.items.first.account.id, 'a2');
    expect(overview.items[1].account.id, 'a3');
    expect(overview.items[1].balanceCents, -30000);
    expect(overview.trend.length, 2);
  });

  test('clamps month count and handles empty accounts', () {
    final trend = buildAssetTrend(accounts: const [], transactions: const [], endMonth: '2026-12', months: 99);
    expect(trend.length, 24);
    expect(trend.every((p) => p.netWorthCents == 0), isTrue);
  });
}
