import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/domain/merchant_suggestions.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';

TxRecord _tx(String id, String merchant, {String? deletedAt}) => TxRecord(
      id: id,
      type: 'EXPENSE',
      amountCents: 1000,
      accountId: 'a1',
      tagIdsJson: '[]',
      occurredAt: '2026-12-01T12:00:00+08:00',
      occurredDate: '2026-12-01',
      note: '',
      merchant: merchant,
      source: 'MANUAL',
      reimburseWanted: false,
      createdAt: _ts,
      updatedAt: _ts,
      deletedAt: deletedAt,
      dirty: false,
    );

void main() {
  test('suggests frequent merchants and filters by query', () {
    final txs = [
      _tx('1', '瑞幸咖啡'),
      _tx('2', '瑞幸咖啡'),
      _tx('3', '星巴克'),
      _tx('4', '全家便利店'),
      _tx('5', '  瑞幸咖啡  '),
      _tx('6', '已删除的店', deletedAt: _ts),
      _tx('7', ''),
    ];
    final all = suggestMerchants(transactions: txs, query: '');
    expect(all, ['瑞幸咖啡', '全家便利店', '星巴克']);

    final coffee = suggestMerchants(transactions: txs, query: '咖啡');
    expect(coffee, ['瑞幸咖啡']);

    final limitOne = suggestMerchants(transactions: txs, query: '', limit: 1);
    expect(limitOne, ['瑞幸咖啡']);

    expect(suggestMerchants(transactions: const [], query: ''), isEmpty);
  });
}
