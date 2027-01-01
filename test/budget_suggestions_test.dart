import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/budget_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';

CategoryRecord _cat(String id, String name, {String? parentId}) => CategoryRecord(
      id: id,
      name: name,
      type: 'EXPENSE',
      parentId: parentId,
      isSystem: false,
      sortOrder: 0,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

TxRecord _tx(String id, int cents, String? cat, String date) => TxRecord(
      id: id,
      type: 'EXPENSE',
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
      dirty: false,
    );

BudgetRecord _budget(String id, String month, String scope, String? categoryId, int cents) => BudgetRecord(
      id: id,
      month: month,
      scope: scope,
      categoryId: categoryId,
      amountCents: cents,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

void main() {
  test('roundBudgetCents rounds up to 10 yuan', () {
    expect(roundBudgetCents(0), 0);
    expect(roundBudgetCents(1), 1000);
    expect(roundBudgetCents(1000), 1000);
    expect(roundBudgetCents(1001), 2000);
    expect(roundBudgetCents(123456), 124000);
  });

  test('suggests total and category budgets from last 3 months average, rolling subcategories up', () {
    final categories = [
      _cat('food', '餐饮'),
      _cat('food_breakfast', '早餐', parentId: 'food'),
      _cat('shop', '购物'),
      _cat('transport', '交通'),
    ];
    final txs = [
      _tx('1', 30000, 'food_breakfast', '2026-09-10'),
      _tx('2', 15000, 'food', '2026-10-10'),
      _tx('3', 9000, 'food', '2026-11-10'),
      _tx('4', 60000, 'shop', '2026-11-11'),
      _tx('5', 3000, 'transport', '2026-11-12'),
      _tx('6', 99999, 'shop', '2026-12-01'), // 当月不计入均值
    ];
    final budgets = [
      _budget('b1', '2026-12', 'TOTAL', null, 50000),
      _budget('b2', '2026-12', 'CATEGORY', 'food', 20000),
    ];
    final list = buildBudgetSuggestions(
      month: '2026-12',
      transactions: txs,
      categories: categories,
      budgets: budgets,
    );
    expect(list.first.isTotal, isTrue);
    // 总支出 = 300+150+90+600+30 = 1170 元 / 3 = 390 元
    expect(list.first.avgCents, 39000);
    expect(list.first.suggestedCents, 39000);
    expect(list.first.currentBudgetCents, 50000);

    final food = list.firstWhere((s) => s.categoryId == 'food');
    // 餐饮含子分类 = 300+150+90 = 540 / 3 = 180
    expect(food.avgCents, 18000);
    expect(food.suggestedCents, 18000);
    expect(food.lastMonthCents, 9000);
    expect(food.currentBudgetCents, 20000);

    final shop = list.firstWhere((s) => s.categoryId == 'shop');
    expect(shop.avgCents, 20000);
    expect(shop.suggestedCents, 20000);
    expect(shop.lastMonthCents, 60000);
    expect(shop.currentBudgetCents, isNull);

    final transport = list.firstWhere((s) => s.categoryId == 'transport');
    expect(transport.avgCents, 1000);
    expect(transport.suggestedCents, 1000);

    // 按均值降序：总预算 → 购物 → 餐饮 → 交通
    expect(list.map((s) => s.categoryName).toList(), ['总预算', '购物', '餐饮', '交通']);
  });

  test('returns empty list without recent expenses', () {
    final list = buildBudgetSuggestions(
      month: '2026-12',
      transactions: [_tx('1', 1000, 'food', '2026-12-01')],
      categories: [_cat('food', '餐饮')],
      budgets: const [],
    );
    expect(list, isEmpty);
  });
}
