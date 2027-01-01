import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/category_rules.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';

CategoryRecord _cat(String id, String name, String type, {String? parentId}) => CategoryRecord(
      id: id,
      name: name,
      type: type,
      parentId: parentId,
      isSystem: false,
      sortOrder: 0,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

CategoryRule _rule(String id, String keyword, String categoryId, String type) => CategoryRule(
      id: id,
      keyword: keyword,
      categoryId: categoryId,
      type: type,
      createdAtMs: 1,
    );

TxRecord _tx(String id, String type, int cents, String? cat, String merchant, String note, String date, {String? deletedAt}) => TxRecord(
      id: id,
      type: type,
      amountCents: cents,
      accountId: 'a1',
      categoryId: cat,
      tagIdsJson: '[]',
      occurredAt: '${date}T12:00:00+08:00',
      occurredDate: date,
      note: note,
      merchant: merchant,
      source: 'MANUAL',
      reimburseWanted: false,
      createdAt: _ts,
      updatedAt: _ts,
      deletedAt: deletedAt,
      dirty: false,
    );

void main() {
  final categories = [
    _cat('c1', '餐饮', 'EXPENSE'),
    _cat('c2', '饮品', 'EXPENSE'),
    _cat('c3', '其他', 'EXPENSE'),
    _cat('c4', '工资', 'INCOME'),
    _cat('c5', '餐饮', 'INCOME'),
  ];

  test('longer keyword wins and category type must match', () {
    final rules = [
      _rule('r1', '咖啡', 'c1', 'EXPENSE'),
      _rule('r2', '瑞幸咖啡', 'c2', 'EXPENSE'),
    ];
    final hit = CategoryRuleEngine.match(
      rules: rules,
      categories: categories,
      txType: 'EXPENSE',
      merchant: '瑞幸咖啡(杭州店)',
      note: '',
    );
    expect(hit?.categoryId, 'c2');

    final noHit = CategoryRuleEngine.match(
      rules: rules,
      categories: categories,
      txType: 'INCOME',
      merchant: '瑞幸咖啡',
      note: '',
    );
    expect(noHit, isNull);
  });

  test('same keyword prefers exact tx type over ANY', () {
    final rules = [
      _rule('any', '超市', 'c3', 'ANY'),
      _rule('exp', '超市', 'c1', 'EXPENSE'),
    ];
    final hit = CategoryRuleEngine.match(
      rules: rules,
      categories: categories,
      txType: 'EXPENSE',
      merchant: '盒马超市',
      note: '',
    );
    expect(hit?.id, 'exp');
  });

  test('preset rules only use existing category names', () {
    final presets = CategoryRuleEngine.presetRules(categories);
    expect(presets.any((r) => r.keyword == '瑞幸' && r.categoryId == 'c2'), isTrue);
    expect(presets.any((r) => r.keyword == '房租'), isFalse);
    expect(presets.any((r) => r.keyword == '工资' && r.categoryId == 'c4'), isTrue);
    expect(presets.any((r) => r.categoryId == 'c5'), isFalse);
  });

  test('retroactive preview only lists changed active expense/income rows', () {
    final rules = [
      _rule('r1', '瑞幸', 'c2', 'EXPENSE'),
      _rule('r2', '盒马', 'c1', 'EXPENSE'),
    ];
    final txs = [
      _tx('t1', 'EXPENSE', 1800, 'c3', '瑞幸咖啡', '', '2026-12-30'),
      _tx('t2', 'EXPENSE', 2000, 'c2', '瑞幸咖啡', '', '2026-12-29'),
      _tx('t3', 'EXPENSE', 5000, 'c3', '盒马', '', '2026-12-28'),
      _tx('t4', 'TRANSFER', 5000, null, '瑞幸', '', '2026-12-27'),
      _tx('t5', 'EXPENSE', 5000, 'c3', '瑞幸', '', '2026-12-26', deletedAt: _ts),
    ];
    final hits = CategoryRuleEngine.previewRetroactive(
      rules: rules,
      categories: categories,
      transactions: txs,
    );
    expect(hits.map((h) => h.tx.id).toList(), ['t1', 't3']);
    expect(hits.first.categoryId, 'c2');
    expect(hits.last.categoryId, 'c1');
  });
}
