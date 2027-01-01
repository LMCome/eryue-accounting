import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/insights.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';
const _month = '2026-12';

CategoryRecord _cat(String id, String name) => CategoryRecord(
      id: id,
      name: name,
      type: 'EXPENSE',
      isSystem: false,
      sortOrder: 0,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

TxRecord _tx(String id, String type, int cents, String? cat, String date, {String? deletedAt}) => TxRecord(
      id: id,
      type: type,
      amountCents: cents,
      accountId: 'a1',
      categoryId: cat,
      tagIdsJson: '[]',
      occurredAt: '${date}T12:00:00+08:00',
      occurredDate: date,
      note: '',
      merchant: '',
      source: 'MANUAL',
      reimburseWanted: false,
      createdAt: _ts,
      updatedAt: _ts,
      deletedAt: deletedAt,
      dirty: false,
    );

void main() {
  final categories = [_cat('c1', '餐饮'), _cat('c2', '购物')];

  test('builds comparison, weekday and largest insights deterministically', () {
    final txs = [
      _tx('t0', 'EXPENSE', 5000, 'c1', '2026-11-20'),
      _tx('t1', 'EXPENSE', 10000, 'c1', '2026-12-01'),
      _tx('t2', 'EXPENSE', 5000, 'c2', '2026-12-05'),
      _tx('t3', 'EXPENSE', 2000, 'c2', '2026-12-06'),
      _tx('t4', 'INCOME', 90000, 'c1', '2026-12-10'),
      _tx('t5', 'EXPENSE', 99999, 'c1', '2026-12-11', deletedAt: _ts),
    ];
    final insights = buildMonthInsights(month: _month, transactions: txs, categories: categories);
    expect(insights.length, 3);
    expect(insights[0].kind, InsightKind.trendUp);
    expect(insights[0].text, '本月支出比上月多 ¥120');
    expect(insights[1].kind, InsightKind.weekday);
    expect(insights[1].text, '周二花销最多，共 ¥100');
    expect(insights[2].kind, InsightKind.largest);
    expect(insights[2].text, '最大一笔 ¥100 · 餐饮');
  });

  test('returns empty list when month has no expense', () {
    final txs = [_tx('t1', 'INCOME', 10000, 'c1', '2026-12-01')];
    expect(buildMonthInsights(month: _month, transactions: txs, categories: categories), isEmpty);
  });

  test('handles lower spending and equal spending', () {
    final lower = buildMonthInsights(
      month: _month,
      transactions: [
        _tx('p', 'EXPENSE', 10000, 'c1', '2026-11-20'),
        _tx('c', 'EXPENSE', 4000, 'c2', '2026-12-05'),
      ],
      categories: categories,
    );
    expect(lower.first.kind, InsightKind.trendDown);
    expect(lower.first.text, '本月支出比上月少 ¥60');

    final equal = buildMonthInsights(
      month: _month,
      transactions: [
        _tx('p', 'EXPENSE', 10000, 'c1', '2026-11-20'),
        _tx('c', 'EXPENSE', 10000, 'c2', '2026-12-05'),
      ],
      categories: categories,
    );
    expect(equal.first.kind, InsightKind.steady);
    expect(equal.first.text, '本月支出与上月持平');
  });
}
