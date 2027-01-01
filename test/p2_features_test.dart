import 'dart:convert';

import 'package:drift/native.dart';
import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/data/repository.dart';
import 'package:eryue_accounting/domain/assets.dart';
import 'package:eryue_accounting/domain/local_stats.dart';
import 'package:eryue_accounting/domain/reimbursements.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2027-01-01T12:00:00+08:00';

AccountRecord _acc(String id, int opening, {String type = 'CASH'}) => AccountRecord(
      id: id,
      name: id,
      type: type,
      openingBalanceCents: opening,
      currency: 'CNY',
      sortOrder: 0,
      isArchived: false,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

CategoryRecord _cat(String id, String name, String type, {String? parentId}) => CategoryRecord(
      id: id,
      name: name,
      type: type,
      parentId: parentId,
      icon: 'restaurant',
      color: '#FF8A3D',
      isSystem: false,
      sortOrder: 0,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

TxRecord _tx(String id, String type, int cents, String cat, String acc, String date, {bool reimb = false}) => TxRecord(
      id: id,
      type: type,
      amountCents: cents,
      accountId: acc,
      categoryId: type == 'TRANSFER' ? null : cat,
      tagIdsJson: '[]',
      occurredAt: '${date}T12:00:00+08:00',
      occurredDate: date,
      note: '',
      merchant: '商家$id',
      source: 'MANUAL',
      reimburseWanted: reimb,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

BudgetRecord _budget(String id, String scope, String? cat, int cents) => BudgetRecord(
      id: id,
      month: '2027-01',
      scope: scope,
      categoryId: cat,
      amountCents: cents,
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

BalanceAdjustmentRecord _adj(String id, String acc, int amount, String date) => BalanceAdjustmentRecord(
      id: id,
      accountId: acc,
      amountCents: amount,
      beforeBalanceCents: 0,
      afterBalanceCents: amount,
      occurredAt: '${date}T10:00:00+08:00',
      occurredDate: date,
      reason: '对账补齐',
      note: '',
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

ReimbursementEntryRecord _reimb(String id, String tx, String acc, int cents, String date) => ReimbursementEntryRecord(
      id: id,
      transactionId: tx,
      accountId: acc,
      amountCents: cents,
      occurredAt: '${date}T11:00:00+08:00',
      occurredDate: date,
      note: '',
      createdAt: _ts,
      updatedAt: _ts,
      dirty: false,
    );

void main() {
  final accounts = [_acc('a1', 10000), _acc('a2', 0)];
  final cats = [_cat('c1', '餐饮', 'EXPENSE'), _cat('c2', '学习', 'EXPENSE'), _cat('c9', '生活费', 'INCOME')];

  test('balance adjustments and reimbursement entries affect balances and asOf snapshots', () {
    final txs = [
      _tx('t1', 'EXPENSE', 2000, 'c1', 'a1', '2027-01-05'),
      _tx('t2', 'INCOME', 5000, 'c9', 'a1', '2027-01-10'),
    ];
    final adjustments = [_adj('adj1', 'a1', 500, '2027-01-15'), _adj('adj2', 'a1', -300, '2027-02-02')];
    final reimbs = [_reimb('re1', 't1', 'a2', 1200, '2027-01-20'), _reimb('re2', 't1', 'a2', 300, '2027-02-05')];

    final all = LocalStatsService.accountBalances(accounts, txs, adjustments: adjustments, reimbursements: reimbs);
    expect(all['a1'], 10000 - 2000 + 5000 + 500 - 300);
    expect(all['a2'], 1500);

    final jan = LocalStatsService.accountBalances(
      accounts,
      txs,
      asOf: '2027-01-31',
      adjustments: adjustments,
      reimbursements: reimbs,
    );
    expect(jan['a1'], 10000 - 2000 + 5000 + 500);
    expect(jan['a2'], 1200);
  });

  test('budget and summary subtract reimbursements without changing gross expense', () {
    final txs = [
      _tx('t1', 'EXPENSE', 12000, 'c1', 'a1', '2027-01-05', reimb: true),
      _tx('t2', 'INCOME', 50000, 'c9', 'a1', '2027-01-10'),
      _tx('t3', 'EXPENSE', 3000, 'c2', 'a1', '2027-01-06'),
    ];
    final reimbs = [
      _reimb('re1', 't1', 'a2', 5000, '2027-01-12'),
      _reimb('re2', 't1', 'a2', 2000, '2027-01-18'),
    ];
    final budgets = [_budget('b1', 'TOTAL', null, 15000), _budget('b2', 'CATEGORY', 'c1', 8000)];

    final summary = LocalStatsService.summary(
      month: '2027-01',
      transactions: txs,
      budgets: budgets,
      categories: cats,
      reimbursements: reimbs,
      now: DateTime(2027, 1, 20),
    );
    expect(summary.expenseCents, 15000);
    expect(summary.reimbursementCents, 7000);
    expect(summary.netExpenseCents, 8000);
    expect(summary.balanceCents, 50000 + 7000 - 15000);
    expect(summary.budget!.spentCents, 8000); // 15000 - 7000
    expect(summary.budget!.remainingCents, 7000);

    final snap = LocalStatsService.budgetSnapshot(
      month: '2027-01',
      transactions: txs,
      budgets: budgets,
      categories: cats,
      reimbursements: reimbs,
    );
    expect(snap.categories.single.spentCents, 5000); // 餐饮 12000 - 7000 = 5000
    expect(snap.categories.single.isOverBudget, false);

    // 超额报销时预算花费不会变成负数
    final over = [_reimb('re3', 't1', 'a2', 14000, '2027-01-20')];
    final overSnap = LocalStatsService.budgetSnapshot(
      month: '2027-01',
      transactions: txs,
      budgets: budgets,
      categories: cats,
      reimbursements: over,
    );
    expect(overSnap.total!.spentCents, 3000);
    expect(overSnap.categories.single.spentCents, 0);

    final monthly = LocalStatsService.monthly(
      month: '2027-01',
      catType: 'EXPENSE',
      transactions: txs,
      categories: cats,
      budgets: budgets,
      accounts: accounts,
      reimbursements: reimbs,
      now: DateTime(2027, 1, 20),
    );
    expect(monthly.reimbursementCents, 7000);
    expect(monthly.balanceCents, summary.balanceCents);
    expect(monthly.categories.first.amountCents, 12000);
  });

  test('reimbursement summary derives pending/partial/full/over status', () {
    final tx = _tx('t1', 'EXPENSE', 10000, 'c1', 'a1', '2027-01-05', reimb: true);
    expect(reimbursementSummaryFor(tx, const []).code, 'pending');
    expect(reimbursementSummaryFor(tx, [_reimb('e1', 't1', 'a2', 4000, '2027-01-06')]).code, 'partial');
    final full = reimbursementSummaryFor(tx, [_reimb('e1', 't1', 'a2', 10000, '2027-01-06')]);
    expect(full.code, 'full');
    expect(full.remainingCents, 0);
    expect(full.progress, 1.0);
    final over = reimbursementSummaryFor(tx, [_reimb('e1', 't1', 'a2', 12000, '2027-01-06')]);
    expect(over.code, 'over');
    expect(over.remainingCents, 0);
    final untracked = _tx('t2', 'EXPENSE', 10000, 'c1', 'a1', '2027-01-05');
    expect(reimbursementSummaryFor(untracked, const []).code, 'none');
  });

  test('asset overview includes adjustments and reimbursements', () {
    final txs = [_tx('t1', 'EXPENSE', 20000, 'c1', 'a1', '2027-01-05')];
    final overview = buildAssetOverview(
      accounts: accounts,
      transactions: txs,
      endMonth: '2027-01',
      adjustments: [_adj('adj1', 'a1', 5000, '2027-01-10')],
      reimbursements: [_reimb('re1', 't1', 'a2', 8000, '2027-01-12')],
    );
    // a1: 10000 - 20000 + 5000 = -5000; a2: 8000 => net 3000, assets 8000, liabilities 5000
    expect(overview.netWorthCents, 3000);
    expect(overview.assetsCents, 8000);
    expect(overview.liabilitiesCents, 5000);
  });

  test('repository writes adjustment and reimbursement outbox payloads and syncs', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = LedgerRepository(db);
    await repo.saveAccount(id: 'a1', name: '现金', type: 'CASH', openingBalanceCents: 10000);
    await repo.saveAccount(id: 'a2', name: '支付宝', type: 'ALIPAY');
    await db.delete(db.outboxEntries).go();

    final tx = await repo.saveTransaction(
      id: 't1',
      type: 'EXPENSE',
      amountCents: 12000,
      accountId: 'a1',
      categoryId: 'c1',
      occurredLocal: DateTime(2027, 1, 5, 12),
    );
    expect(tx.reimburseWanted, false);
    await repo.setReimburseWanted('t1', true);
    expect((await repo.transactionById('t1'))!.reimburseWanted, true);

    final adj = await repo.saveBalanceAdjustment(
      accountId: 'a1',
      amountCents: -2500,
      beforeBalanceCents: 10000,
      afterBalanceCents: 7500,
      occurredLocal: DateTime(2027, 1, 1, 9),
      reason: '对账补齐',
      note: '校准',
    );
    final entry = await repo.saveReimbursementEntry(
      transactionId: 't1',
      accountId: 'a2',
      amountCents: 5000,
      occurredLocal: DateTime(2027, 1, 6, 10),
      note: '第一批',
    );

    final outbox = await db.select(db.outboxEntries).get();
    LazyMap payloadOf(String entityId) {
      final row = outbox.firstWhere((e) => e.entityId == entityId);
      return LazyMap(jsonDecode(row.payloadJson!) as Map<String, dynamic>);
    }

    expect(outbox.any((e) => e.entityType == 'TRANSACTION' && e.entityId == 't1' && (e.payloadJson!.contains('"reimburseWanted":true'))), true);
    expect(outbox.any((e) => e.entityType == 'BALANCE_ADJUSTMENT' && e.entityId == adj.id), true);
    expect(payloadOf(adj.id)['amountCents'], -2500);
    expect(payloadOf(adj.id)['beforeBalanceCents'], 10000);
    expect(payloadOf(adj.id)['afterBalanceCents'], 7500);
    expect(outbox.any((e) => e.entityType == 'REIMBURSEMENT' && e.entityId == entry.id), true);
    expect(payloadOf(entry.id)['transactionId'], 't1');
    expect(payloadOf(entry.id)['accountId'], 'a2');

    // 有报销到账时不能直接删除原账单
    await expectLater(repo.softDeleteTransaction('t1'), throwsStateError);
    await repo.deleteReimbursementEntry(entry.id);
    await repo.softDeleteTransaction('t1');
    expect((await repo.transactionById('t1'))!.deletedAt, isNotNull);

    // 删除调账记录
    await repo.deleteBalanceAdjustment(adj.id);
    expect(await repo.allBalanceAdjustments(), isEmpty);
    final deleteRows = await db.select(db.outboxEntries).get();
    expect(deleteRows.any((e) => e.entityType == 'BALANCE_ADJUSTMENT' && e.op == 'DELETE' && e.entityId == adj.id), true);
  });

  test('applySnapshot restores adjustments and reimbursement entries', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = LedgerRepository(db);
    await repo.applySnapshot({
      'cursor': 12,
      'accounts': [
        {
          'id': 'a1',
          'name': '现金',
          'type': 'CASH',
          'openingBalanceCents': 0,
          'currency': 'CNY',
          'sortOrder': 0,
          'isArchived': false,
          'createdAt': _ts,
          'updatedAt': _ts,
        }
      ],
      'categories': const [],
      'tags': const [],
      'transactions': [
        {
          'id': 't1',
          'type': 'EXPENSE',
          'amountCents': 12000,
          'accountId': 'a1',
          'categoryId': null,
          'tagIds': const [],
          'occurredAt': '2027-01-05T12:00:00+08:00',
          'occurredDate': '2027-01-05',
          'note': '',
          'merchant': '',
          'source': 'MANUAL',
          'reimburseWanted': true,
          'createdAt': _ts,
          'updatedAt': _ts,
        }
      ],
      'budgets': const [],
      'balanceAdjustments': [
        {
          'id': 'adj1',
          'accountId': 'a1',
          'amountCents': 3000,
          'beforeBalanceCents': 1000,
          'afterBalanceCents': 4000,
          'occurredAt': '2027-01-02T09:00:00+08:00',
          'occurredDate': '2027-01-02',
          'reason': '对账补齐',
          'note': '',
          'createdAt': _ts,
          'updatedAt': _ts,
        }
      ],
      'reimbursementEntries': [
        {
          'id': 're1',
          'transactionId': 't1',
          'accountId': 'a1',
          'amountCents': 5000,
          'occurredAt': '2027-01-06T10:00:00+08:00',
          'occurredDate': '2027-01-06',
          'note': '',
          'createdAt': _ts,
          'updatedAt': _ts,
        }
      ],
    });
    expect((await repo.allBalanceAdjustments()).single.amountCents, 3000);
    expect((await repo.allReimbursementEntries()).single.transactionId, 't1');
    expect((await repo.transactionById('t1'))!.reimburseWanted, true);
  });
}

class LazyMap {
  LazyMap(this.map);
  final Map<String, dynamic> map;
  dynamic operator [](String key) => map[key];
}
