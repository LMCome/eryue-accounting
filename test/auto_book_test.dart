import 'dart:convert';

import 'package:drift/native.dart';
import 'package:eryue_accounting/core/auto_book.dart';
import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/data/repository.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2027-01-02T12:00:00+08:00';

AccountRecord _acc(String id, String name, {String type = 'CASH', bool archived = false}) => AccountRecord(
      id: id,
      name: name,
      type: type,
      openingBalanceCents: 0,
      currency: 'CNY',
      sortOrder: 0,
      isArchived: archived,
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

void main() {
  group('pickAutoBookAccount', () {
    test('prefers exact account name', () {
      final accounts = [
        _acc('a1', '建设银行', type: 'DEBIT_CARD'),
        _acc('a2', '零钱通', type: 'WECHAT'),
      ];
      expect(pickAutoBookAccount(accounts, '建设银行')?.id, 'a1');
      expect(pickAutoBookAccount(accounts, '零钱通')?.id, 'a2');
    });

    test('falls back to WECHAT account then first active account', () {
      final accounts = [
        _acc('a0', '零钱通', type: 'WECHAT', archived: true),
        _acc('a1', '建设银行', type: 'DEBIT_CARD'),
      ];
      expect(pickAutoBookAccount(accounts, '不存在')?.id, 'a1');
      final withWechat = [
        _acc('a1', '建设银行', type: 'DEBIT_CARD'),
        _acc('a2', '微信钱包', type: 'WECHAT'),
      ];
      expect(pickAutoBookAccount(withWechat, null)?.id, 'a2');
      expect(pickAutoBookAccount(withWechat, '未指定')?.id, 'a1');
      expect(pickAutoBookAccount([], '零钱通'), isNull);
    });
  });

  group('pickAutoBookCategory', () {
    test('prefers exact top-level expense category', () {
      final cats = [
        _cat('c1', '餐饮', 'EXPENSE'),
        _cat('c2', '其他支出', 'EXPENSE'),
        _cat('c3', '星巴克', 'EXPENSE', parentId: 'c1'),
        _cat('i1', '生活费', 'INCOME'),
      ];
      expect(pickAutoBookCategory(cats, '餐饮')?.id, 'c1');
      expect(pickAutoBookCategory(cats, '其他支出')?.id, 'c2');
    });

    test('prefers 资金往来 top-level expense category for personal transfers', () {
      final cats = [
        _cat('c1', '餐饮', 'EXPENSE'),
        _cat('c2', '其他支出', 'EXPENSE'),
        _cat('c3', '资金往来', 'EXPENSE'),
        _cat('i1', '资金往来', 'INCOME'),
      ];
      expect(pickAutoBookCategory(cats, '资金往来')?.id, 'c3');
    });

    test('falls back to 其他支出, then first expense, never income when expense exists', () {
      final cats = [
        _cat('i1', '生活费', 'INCOME'),
        _cat('c9', '住房', 'EXPENSE'),
      ];
      expect(pickAutoBookCategory(cats, '不存在的分类')?.id, 'c9');
      final withOther = [
        _cat('c1', '餐饮', 'EXPENSE'),
        _cat('c2', '其他支出', 'EXPENSE'),
      ];
      expect(pickAutoBookCategory(withOther, '宠物')?.id, 'c2');
      expect(pickAutoBookCategory([], '餐饮'), isNull);
    });
  });

  group('AutoBookDraft.fromMap', () {
    test('valid draft parses', () {
      final d = AutoBookDraft.fromMap({
        'id': 'd1',
        'txId': 't1',
        'amountCents': 1250,
        'merchant': '星巴克',
        'categoryName': '餐饮',
        'accountName': '零钱通',
        'note': '星巴克',
        'occurredAt': '2027-01-02T10:30:00+08:00',
        'raw': '微信支付 已支付¥12.50',
        'capturedAtMs': 123456789,
      });
      expect(d, isNotNull);
      expect(d!.amountCents, 1250);
      expect(d.merchant, '星巴克');
      expect(d.occurredAt, '2027-01-02T10:30:00+08:00');
    });

    test('invalid draft rejected', () {
      expect(AutoBookDraft.fromMap({'id': '', 'txId': 't1', 'amountCents': 10, 'occurredAt': _ts}), isNull);
      expect(AutoBookDraft.fromMap({'id': 'd1', 'txId': 't1', 'amountCents': 0, 'occurredAt': _ts}), isNull);
      expect(AutoBookDraft.fromMap({'id': 'd1', 'txId': 't1', 'amountCents': 10, 'occurredAt': ''}), isNull);
    });
  });

  group('drainAutoBookQueue', () {
    late AppDatabase db;
    late LedgerRepository repo;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      repo = LedgerRepository(db);
      await repo.saveAccount(id: 'acc1', name: '建设银行', type: 'DEBIT_CARD');
      await repo.saveAccount(id: 'acc2', name: '零钱通', type: 'WECHAT');
      await repo.saveAccount(id: 'acc3', name: '未指定', type: 'OTHER');
      await repo.saveCategory(id: 'cat_food', name: '餐饮', type: 'EXPENSE');
      await repo.saveCategory(id: 'cat_other', name: '其他支出', type: 'EXPENSE');
      await db.delete(db.outboxEntries).go();
    });

    tearDown(() async => db.close());

    Map<String, dynamic> draft({
      String id = 'd1',
      String txId = 't1',
      String category = '餐饮',
      String account = '零钱通',
      String merchant = '星巴克',
      String note = '星巴克',
    }) =>
        {
          'id': id,
          'txId': txId,
          'amountCents': 1250,
          'merchant': merchant,
          'categoryName': category,
          'accountName': account,
          'note': note,
          'occurredAt': '2027-01-02T10:30:00+08:00',
          'raw': '微信支付 已支付¥12.50 收款方：星巴克',
          'capturedAtMs': 1767321000000,
        };

    test('writes expense, outbox UPSERT and marks booked; re-drain is idempotent', () async {
      final booked = <String>[];
      final failed = <String>[];
      Future<AutoBookDrainResult> run() => drainAutoBookQueue(
            repo: repo,
            getPendingSaves: () async => [draft()],
            getPendingUndos: () async => const [],
            markBooked: (id) async => booked.add(id),
            markFailed: (id, error) async => failed.add(id),
            finishUndo: (_) async {},
          );

      final first = await run();
      expect(first.booked, 1);
      expect(first.changed, isTrue);
      expect(booked, ['d1']);
      expect(failed, isEmpty);

      final tx = await repo.transactionById('t1');
      expect(tx, isNotNull);
      expect(tx!.type, 'EXPENSE');
      expect(tx.amountCents, 1250);
      expect(tx.accountId, 'acc2');
      expect(tx.categoryId, 'cat_food');
      expect(tx.merchant, '星巴克');
      expect(tx.note, '星巴克');
      expect(tx.source, 'IMPORT');
      expect(tx.occurredAt, '2027-01-02T10:30:00+08:00');
      expect(tx.occurredDate, '2027-01-02');

      final outbox = await db.select(db.outboxEntries).get();
      expect(outbox.length, 1);
      expect(outbox.single.entityId, 't1');
      expect(outbox.single.op, 'UPSERT');
      final payload = jsonDecode(outbox.single.payloadJson!) as Map<String, dynamic>;
      expect(payload['amountCents'], 1250);
      expect(payload['accountId'], 'acc2');
      expect(payload['categoryId'], 'cat_food');
      expect(payload['type'], 'EXPENSE');

      final second = await run();
      expect(second.booked, 0);
      expect(second.changed, isFalse);
      expect(booked, ['d1', 'd1']);
      expect((await db.select(db.outboxEntries).get()).length, 1);
    });

    test('falls back to 其他支出 and supports undo with DELETE outbox', () async {
      final finished = <String>[];
      await drainAutoBookQueue(
        repo: repo,
        getPendingSaves: () async => [draft(category: '不存在的分类')],
        getPendingUndos: () async => const [],
        markBooked: (_) async {},
        markFailed: (id, error) async => fail('should not fail: $error'),
        finishUndo: (_) async {},
      );
      final saved = await repo.transactionById('t1');
      expect(saved!.categoryId, 'cat_other');

      var changed = false;
      final undoQueue = <Map<String, dynamic>>[
        {'id': 'd1', 'txId': 't1'},
      ];
      final result = await drainAutoBookQueue(
        repo: repo,
        getPendingSaves: () async => const [],
        getPendingUndos: () async => List<Map<String, dynamic>>.from(undoQueue),
        markBooked: (_) async {},
        markFailed: (_, _) async {},
        finishUndo: (id) async {
          finished.add(id);
          changed = true;
          undoQueue.removeWhere((e) => e['id'] == id);
        },
      );
      expect(result.undone, 1);
      expect(changed, isTrue);
      expect(finished, ['d1']);
      expect((await repo.transactionById('t1'))!.deletedAt, isNotNull);
      final outbox = await db.select(db.outboxEntries).get();
      expect(outbox.single.entityId, 't1');
      expect(outbox.single.op, 'DELETE');
    });

    test('updates existing transaction when cross-app merge enriches draft', () async {
      final first = await drainAutoBookQueue(
        repo: repo,
        getPendingSaves: () async => [
          draft(category: '其他支出', account: '未指定', merchant: '支付宝', note: '支付宝'),
        ],
        getPendingUndos: () async => const [],
        markBooked: (_) async {},
        markFailed: (_, _) async {},
        finishUndo: (_) async {},
      );
      expect(first.booked, 1);
      var tx = await repo.transactionById('t1');
      expect(tx!.merchant, '支付宝');
      expect(tx.categoryId, 'cat_other');
      expect(tx.accountId, 'acc3');

      final second = await drainAutoBookQueue(
        repo: repo,
        getPendingSaves: () async => [
          draft(category: '餐饮', account: '零钱通', merchant: '淘宝', note: '淘宝'),
        ],
        getPendingUndos: () async => const [],
        markBooked: (_) async {},
        markFailed: (_, _) async {},
        finishUndo: (_) async {},
      );
      expect(second.changed, isTrue);
      expect(second.booked, 1);
      tx = await repo.transactionById('t1');
      expect(tx!.merchant, '淘宝');
      expect(tx.note, '淘宝');
      expect(tx.categoryId, 'cat_food');
      expect(tx.accountId, 'acc2');
      expect(tx.occurredAt, '2027-01-02T10:30:00+08:00');

      final outbox = await db.select(db.outboxEntries).get();
      expect(outbox.length, 1);
      expect(outbox.single.entityId, 't1');
      expect(outbox.single.op, 'UPSERT');
      final payload = jsonDecode(outbox.single.payloadJson!) as Map<String, dynamic>;
      expect(payload['merchant'], '淘宝');
      expect(payload['categoryId'], 'cat_food');
    });

    test('undo arriving during save deletes just-written transaction', () async {
      final undoQueue = <Map<String, dynamic>>[];
      final result = await drainAutoBookQueue(
        repo: repo,
        getPendingSaves: () async => [draft()],
        getPendingUndos: () async => List<Map<String, dynamic>>.from(undoQueue),
        markBooked: (id) async => undoQueue.add({'id': id, 'txId': 't1'}),
        markFailed: (_, _) async {},
        finishUndo: (id) async => undoQueue.removeWhere((e) => e['id'] == id),
      );
      expect(result.booked, 1);
      expect(result.undone, 1);
      expect(undoQueue, isEmpty);
      expect((await repo.transactionById('t1'))!.deletedAt, isNotNull);
    });

    test('marks invalid draft or missing account/category as failed', () async {
      final failed = <String>[];
      final freshDb = AppDatabase(NativeDatabase.memory());
      addTearDown(freshDb.close);
      final freshRepo = LedgerRepository(freshDb);
      final result = await drainAutoBookQueue(
        repo: freshRepo,
        getPendingSaves: () async => [draft()],
        getPendingUndos: () async => const [],
        markBooked: (_) async {},
        markFailed: (id, error) async => failed.add('$id:$error'),
        finishUndo: (_) async {},
      );
      expect(result.failed, 1);
      expect(failed.single, startsWith('d1:缺少可用账户或支出分类'));

      final bad = await drainAutoBookQueue(
        repo: freshRepo,
        getPendingSaves: () async => [
          {'id': 'bad', 'txId': '', 'amountCents': 0, 'occurredAt': ''},
        ],
        getPendingUndos: () async => const [],
        markBooked: (_) async {},
        markFailed: (id, error) async => failed.add('$id:$error'),
        finishUndo: (_) async {},
      );
      expect(bad.failed, 1);
      expect(failed.last, startsWith('bad:草稿数据不完整'));
    });
  });
}
