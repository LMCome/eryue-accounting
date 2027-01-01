import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/formatters.dart';
import '../domain/local_stats.dart';
import 'database.dart';

typedef VoidCallback = void Function();

class LedgerRepository {
  LedgerRepository(this.db, {this.onLocalChanged});

  final AppDatabase db;
  VoidCallback? onLocalChanged;
  static const _uuid = Uuid();

  void _changed() => onLocalChanged?.call();

  // -------------------------------------------------------------------------
  // 读取流
  // -------------------------------------------------------------------------

  Stream<List<AccountRecord>> watchAccounts({bool includeArchived = true}) {
    final q = db.select(db.accounts)..where((t) => t.deletedAt.isNull());
    if (!includeArchived) {
      q.where((t) => t.isArchived.equals(false));
    }
    q.orderBy([
      (t) => OrderingTerm.asc(t.sortOrder),
      (t) => OrderingTerm.asc(t.createdAt),
    ]);
    return q.watch();
  }

  Stream<List<CategoryRecord>> watchCategories() {
    final q = db.select(db.categories)..where((t) => t.deletedAt.isNull());
    q.orderBy([
      (t) => OrderingTerm.asc(t.type),
      (t) => OrderingTerm.asc(t.sortOrder),
      (t) => OrderingTerm.asc(t.createdAt),
    ]);
    return q.watch();
  }

  Stream<List<TagRecord>> watchTags() {
    final q = db.select(db.tags)..where((t) => t.deletedAt.isNull());
    q.orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
    return q.watch();
  }

  Stream<List<TxRecord>> watchTransactions() {
    final q = db.select(db.transactions)..where((t) => t.deletedAt.isNull());
    q.orderBy([
      (t) => OrderingTerm.desc(t.occurredDate),
      (t) => OrderingTerm.desc(t.createdAt),
    ]);
    return q.watch();
  }

  Stream<List<BudgetRecord>> watchBudgets() {
    final q = db.select(db.budgets)..where((t) => t.deletedAt.isNull());
    q.orderBy([
      (t) => OrderingTerm.desc(t.month),
      (t) => OrderingTerm.asc(t.createdAt),
    ]);
    return q.watch();
  }

  Stream<List<BalanceAdjustmentRecord>> watchBalanceAdjustments() {
    final q = db.select(db.balanceAdjustments)..where((t) => t.deletedAt.isNull());
    q.orderBy([
      (t) => OrderingTerm.desc(t.occurredDate),
      (t) => OrderingTerm.desc(t.createdAt),
    ]);
    return q.watch();
  }

  Stream<List<ReimbursementEntryRecord>> watchReimbursementEntries() {
    final q = db.select(db.reimbursementEntries)..where((t) => t.deletedAt.isNull());
    q.orderBy([
      (t) => OrderingTerm.desc(t.occurredDate),
      (t) => OrderingTerm.desc(t.createdAt),
    ]);
    return q.watch();
  }

  Future<List<AccountRecord>> allAccounts() =>
      (db.select(db.accounts)..where((t) => t.deletedAt.isNull())).get();
  Future<List<CategoryRecord>> allCategories() =>
      (db.select(db.categories)..where((t) => t.deletedAt.isNull())).get();
  Future<List<TagRecord>> allTags() =>
      (db.select(db.tags)..where((t) => t.deletedAt.isNull())).get();
  Future<List<TxRecord>> allTransactions() =>
      (db.select(db.transactions)..where((t) => t.deletedAt.isNull())).get();

  Future<TxRecord?> transactionById(String id) =>
      (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<List<BalanceAdjustmentRecord>> allBalanceAdjustments() =>
      (db.select(db.balanceAdjustments)..where((t) => t.deletedAt.isNull())).get();

  Future<List<ReimbursementEntryRecord>> allReimbursementEntries() =>
      (db.select(db.reimbursementEntries)..where((t) => t.deletedAt.isNull())).get();

  // -------------------------------------------------------------------------
  // 业务写入（业务表 + outbox 同一事务）
  // -------------------------------------------------------------------------

  Future<TxRecord> saveTransaction({
    String? id,
    required String type,
    required int amountCents,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    List<String> tagIds = const [],
    required DateTime occurredLocal,
    String note = '',
    String merchant = '',
    String source = 'MANUAL',
    bool? reimburseWanted,
    String? createdAt,
    String? occurredAt,
    String? updatedAtOverride,
  }) async {
    final existing = id == null ? null : await transactionById(id);
    final now = updatedAtOverride ?? nowUtcIso();
    final txId = existing?.id ?? id ?? _uuid.v4();
    final occAt = occurredAt ?? isoWithLocalOffset(occurredLocal);
    final occDate = occurredDateFromOccurredAt(occAt, occurredLocal);
    final row = TxRecord(
      id: txId,
      type: type,
      amountCents: amountCents,
      accountId: accountId,
      toAccountId: type == 'TRANSFER' ? toAccountId : null,
      categoryId: type == 'TRANSFER' ? null : categoryId,
      tagIdsJson: encodeTagIds(tagIds),
      occurredAt: occAt,
      occurredDate: occDate,
      note: note,
      merchant: merchant,
      source: source,
      reimburseWanted: reimburseWanted ?? existing?.reimburseWanted ?? false,
      createdAt: existing?.createdAt ?? createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.transactions).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('TRANSACTION', txId, 'UPSERT', _transactionPayload(row), now);
    });
    _changed();
    return row;
  }

  String occurredDateFromOccurredAt(String occurredAt, DateTime fallbackLocal) {
    // occurredDate 取 occurredAt 自带偏移的日期部分（例如 2026-12-30T21:00:00+08:00 -> 2026-12-30）。
    final m = RegExp(r'^(\d{4}-\d{2}-\d{2})T').firstMatch(occurredAt);
    if (m != null) return m.group(1)!;
    return dateOfLocal(fallbackLocal);
  }

  Future<void> softDeleteTransaction(String id) async {
    final existing = await transactionById(id);
    if (existing == null) return;
    if (await hasActiveReimbursements(id)) {
      throw StateError('这笔账单有报销记录，请先删除报销记录');
    }
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('TRANSACTION', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<void> restoreTransaction(TxRecord old) async {
    final now = nowUtcIso();
    final restored = old.copyWith(deletedAt: const Value(null), updatedAt: now, dirty: true);
    await db.transaction(() async {
      await db.into(db.transactions).insert(restored, onConflict: DoUpdate((_) => restored.toCompanion(false)));
      await _enqueue('TRANSACTION', old.id, 'UPSERT', _transactionPayload(restored), now);
    });
    _changed();
  }

  Future<bool> hasActiveReimbursements(String transactionId) async {
    final row = await (db.select(db.reimbursementEntries)
          ..where((t) => t.transactionId.equals(transactionId) & t.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  Future<void> setReimburseWanted(String transactionId, bool wanted) async {
    final tx = await transactionById(transactionId);
    if (tx == null || tx.reimburseWanted == wanted) return;
    final now = nowUtcIso();
    final updated = tx.copyWith(reimburseWanted: wanted, updatedAt: now, dirty: true);
    await db.transaction(() async {
      await db.into(db.transactions).insert(updated, onConflict: DoUpdate((_) => updated.toCompanion(false)));
      await _enqueue('TRANSACTION', tx.id, 'UPSERT', _transactionPayload(updated), now);
    });
    _changed();
  }

  Future<BalanceAdjustmentRecord> saveBalanceAdjustment({
    String? id,
    required String accountId,
    required int amountCents,
    required int beforeBalanceCents,
    required int afterBalanceCents,
    required DateTime occurredLocal,
    String reason = '',
    String note = '',
  }) async {
    final existing = id == null
        ? null
        : await (db.select(db.balanceAdjustments)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final occurredAt = isoWithLocalOffset(occurredLocal);
    final row = BalanceAdjustmentRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      accountId: accountId,
      amountCents: amountCents,
      beforeBalanceCents: beforeBalanceCents,
      afterBalanceCents: afterBalanceCents,
      occurredAt: occurredAt,
      occurredDate: occurredDateFromOccurredAt(occurredAt, occurredLocal),
      reason: reason.trim(),
      note: note.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.balanceAdjustments).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('BALANCE_ADJUSTMENT', row.id, 'UPSERT', _balanceAdjustmentPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteBalanceAdjustment(String id) async {
    final existing = await (db.select(db.balanceAdjustments)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.balanceAdjustments)..where((t) => t.id.equals(id))).write(
        BalanceAdjustmentsCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('BALANCE_ADJUSTMENT', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<ReimbursementEntryRecord> saveReimbursementEntry({
    String? id,
    required String transactionId,
    required String accountId,
    required int amountCents,
    required DateTime occurredLocal,
    String note = '',
  }) async {
    final existing = id == null
        ? null
        : await (db.select(db.reimbursementEntries)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final occurredAt = isoWithLocalOffset(occurredLocal);
    final row = ReimbursementEntryRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      transactionId: transactionId,
      accountId: accountId,
      amountCents: amountCents,
      occurredAt: occurredAt,
      occurredDate: occurredDateFromOccurredAt(occurredAt, occurredLocal),
      note: note.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      final tx = await transactionById(transactionId);
      if (tx != null && !tx.reimburseWanted) {
        final updatedTx = tx.copyWith(reimburseWanted: true, updatedAt: now, dirty: true);
        await db.into(db.transactions).insert(updatedTx, onConflict: DoUpdate((_) => updatedTx.toCompanion(false)));
        await _enqueue('TRANSACTION', tx.id, 'UPSERT', _transactionPayload(updatedTx), now);
      }
      await db.into(db.reimbursementEntries).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('REIMBURSEMENT', row.id, 'UPSERT', _reimbursementPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteReimbursementEntry(String id) async {
    final existing = await (db.select(db.reimbursementEntries)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (existing == null) return;
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.reimbursementEntries)..where((t) => t.id.equals(id))).write(
        ReimbursementEntriesCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('REIMBURSEMENT', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<AccountRecord> saveAccount({
    String? id,
    required String name,
    required String type,
    int openingBalanceCents = 0,
    bool isArchived = false,
    String? icon,
    String? color,
    int? sortOrder,
    String? createdAt,
  }) async {
    final existing = id == null
        ? null
        : await (db.select(db.accounts)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final row = AccountRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      name: name.trim(),
      type: type,
      icon: icon ?? existing?.icon,
      color: color ?? existing?.color,
      openingBalanceCents: openingBalanceCents,
      currency: existing?.currency ?? 'CNY',
      sortOrder: sortOrder ?? existing?.sortOrder ?? 0,
      isArchived: isArchived,
      createdAt: existing?.createdAt ?? createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.accounts).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('ACCOUNT', row.id, 'UPSERT', _accountPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteAccount(String id) async {
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.accounts)..where((t) => t.id.equals(id))).write(
        AccountsCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('ACCOUNT', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<CategoryRecord> saveCategory({
    String? id,
    required String name,
    required String type,
    String? parentId,
    String? icon,
    String? color,
    int? sortOrder,
    bool isSystem = false,
    String? createdAt,
  }) async {
    final existing = id == null
        ? null
        : await (db.select(db.categories)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final row = CategoryRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      name: name.trim(),
      type: type,
      parentId: parentId,
      icon: icon,
      color: color ?? existing?.color,
      isSystem: existing?.isSystem ?? isSystem,
      sortOrder: sortOrder ?? existing?.sortOrder ?? 0,
      createdAt: existing?.createdAt ?? createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.categories).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('CATEGORY', row.id, 'UPSERT', _categoryPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteCategory(String id) async {
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.categories)..where((t) => t.id.equals(id))).write(
        CategoriesCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('CATEGORY', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<TagRecord> saveTag({String? id, required String name, String? color, String? createdAt}) async {
    final existing = id == null
        ? null
        : await (db.select(db.tags)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final row = TagRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      name: name.trim(),
      color: color ?? existing?.color,
      createdAt: existing?.createdAt ?? createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.tags).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('TAG', row.id, 'UPSERT', _tagPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteTag(String id) async {
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
        TagsCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('TAG', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<BudgetRecord> saveBudget({
    String? id,
    required String month,
    required String scope,
    String? categoryId,
    required int amountCents,
  }) async {
    final existing = id == null
        ? null
        : await (db.select(db.budgets)..where((t) => t.id.equals(id))).getSingleOrNull();
    final now = nowUtcIso();
    final row = BudgetRecord(
      id: existing?.id ?? id ?? _uuid.v4(),
      month: month,
      scope: scope,
      categoryId: scope == 'TOTAL' ? null : categoryId,
      amountCents: amountCents,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      deletedAt: null,
      dirty: true,
      lastSyncedAt: existing?.lastSyncedAt,
    );
    await db.transaction(() async {
      await db.into(db.budgets).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
      await _enqueue('BUDGET', row.id, 'UPSERT', _budgetPayload(row), now);
    });
    _changed();
    return row;
  }

  Future<void> deleteBudget(String id) async {
    final now = nowUtcIso();
    await db.transaction(() async {
      await (db.update(db.budgets)..where((t) => t.id.equals(id))).write(
        BudgetsCompanion(deletedAt: Value(now), updatedAt: Value(now), dirty: const Value(true)),
      );
      await _enqueue('BUDGET', id, 'DELETE', null, now);
    });
    _changed();
  }

  Future<int> copyBudgetsFromMonth(String fromMonth, String toMonth) async {
    final source = await (db.select(db.budgets)
          ..where((t) => t.month.equals(fromMonth) & t.deletedAt.isNull()))
        .get();
    final existing = await (db.select(db.budgets)
          ..where((t) => t.month.equals(toMonth) & t.deletedAt.isNull()))
        .get();
    final existingKey = existing.map((b) => '${b.scope}:${b.categoryId ?? ''}').toSet();
    var copied = 0;
    for (final b in source) {
      final key = '${b.scope}:${b.categoryId ?? ''}';
      if (existingKey.contains(key)) continue;
      await saveBudget(month: toMonth, scope: b.scope, categoryId: b.categoryId, amountCents: b.amountCents);
      copied++;
    }
    return copied;
  }

  Future<void> _enqueue(
    String entityType,
    String entityId,
    String op,
    Map<String, dynamic>? payload,
    String updatedAt,
  ) async {
    final now = nowUtcIso();
    await (db.delete(db.outboxEntries)..where((t) => t.entityId.equals(entityId))).go();
    await db.into(db.outboxEntries).insert(
          OutboxEntriesCompanion.insert(
            mutationId: _uuid.v4(),
            entityType: entityType,
            entityId: entityId,
            op: op,
            payloadJson: Value(payload == null ? null : jsonEncode(payload)),
            clientUpdatedAt: updatedAt,
            createdAt: now,
          ),
        );
  }

  // -------------------------------------------------------------------------
  // 同步 payload
  // -------------------------------------------------------------------------

  Map<String, dynamic> _accountPayload(AccountRecord a) => {
        'name': a.name,
        'type': a.type,
        'icon': a.icon,
        'color': a.color,
        'openingBalanceCents': a.openingBalanceCents,
        'currency': a.currency,
        'sortOrder': a.sortOrder,
        'isArchived': a.isArchived,
        'createdAt': a.createdAt,
        'updatedAt': a.updatedAt,
        'deletedAt': a.deletedAt,
      };

  Map<String, dynamic> _categoryPayload(CategoryRecord c) => {
        'name': c.name,
        'type': c.type,
        'parentId': c.parentId,
        'icon': c.icon,
        'color': c.color,
        'isSystem': c.isSystem,
        'sortOrder': c.sortOrder,
        'createdAt': c.createdAt,
        'updatedAt': c.updatedAt,
        'deletedAt': c.deletedAt,
      };

  Map<String, dynamic> _tagPayload(TagRecord t) => {
        'name': t.name,
        'color': t.color,
        'createdAt': t.createdAt,
        'updatedAt': t.updatedAt,
        'deletedAt': t.deletedAt,
      };

  Map<String, dynamic> _transactionPayload(TxRecord t) => {
        'type': t.type,
        'amountCents': t.amountCents,
        'accountId': t.accountId,
        'toAccountId': t.toAccountId,
        'categoryId': t.categoryId,
        'tagIds': decodeTagIds(t.tagIdsJson),
        'occurredAt': t.occurredAt,
        'note': t.note,
        'merchant': t.merchant,
        'source': t.source,
        'reimburseWanted': t.reimburseWanted,
        'createdAt': t.createdAt,
        'updatedAt': t.updatedAt,
        'deletedAt': t.deletedAt,
      };

  Map<String, dynamic> _balanceAdjustmentPayload(BalanceAdjustmentRecord a) => {
        'accountId': a.accountId,
        'amountCents': a.amountCents,
        'beforeBalanceCents': a.beforeBalanceCents,
        'afterBalanceCents': a.afterBalanceCents,
        'occurredAt': a.occurredAt,
        'reason': a.reason,
        'note': a.note,
        'createdAt': a.createdAt,
        'updatedAt': a.updatedAt,
        'deletedAt': a.deletedAt,
      };

  Map<String, dynamic> _reimbursementPayload(ReimbursementEntryRecord e) => {
        'transactionId': e.transactionId,
        'accountId': e.accountId,
        'amountCents': e.amountCents,
        'occurredAt': e.occurredAt,
        'note': e.note,
        'createdAt': e.createdAt,
        'updatedAt': e.updatedAt,
        'deletedAt': e.deletedAt,
      };

  Map<String, dynamic> _budgetPayload(BudgetRecord b) => {
        'month': b.month,
        'scope': b.scope,
        'categoryId': b.categoryId,
        'amountCents': b.amountCents,
        'createdAt': b.createdAt,
        'updatedAt': b.updatedAt,
        'deletedAt': b.deletedAt,
      };

  // -------------------------------------------------------------------------
  // 应用服务端权威记录 / snapshot / pull
  // -------------------------------------------------------------------------

  Future<bool> _hasPendingFor(String entityId) async {
    final query = db.select(db.outboxEntries)..where((t) => t.entityId.equals(entityId));
    query.limit(1);
    final row = await query.getSingleOrNull();
    return row != null;
  }

  Future<void> applySnapshot(Map<String, dynamic> snapshot, {String? deviceId}) async {
    final cursor = (snapshot['cursor'] as num?)?.toInt() ?? 0;
    await db.transaction(() async {
      await db.clearBusinessData();
      for (final raw in (snapshot['accounts'] as List? ?? const [])) {
        await _upsertServerAccount(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['categories'] as List? ?? const [])) {
        await _upsertServerCategory(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['tags'] as List? ?? const [])) {
        await _upsertServerTag(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['transactions'] as List? ?? const [])) {
        await _upsertServerTransaction(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['budgets'] as List? ?? const [])) {
        await _upsertServerBudget(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['balanceAdjustments'] as List? ?? const [])) {
        await _upsertServerBalanceAdjustment(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      for (final raw in (snapshot['reimbursementEntries'] as List? ?? const [])) {
        await _upsertServerReimbursementEntry(Map<String, dynamic>.from(raw as Map), clean: true);
      }
      await _setCursor(cursor);
    });
    _changed();
  }

  Future<void> applyServerRecord(String entityType, Map<String, dynamic> data, {bool clearDirty = true}) async {
    final entityId = data['id']?.toString();
    if (entityId == null) return;
    if (!clearDirty && await _hasPendingFor(entityId)) {
      // 本地还有更新未推送，不用旧服务端记录覆盖本地。
      return;
    }
    switch (entityType) {
      case 'ACCOUNT':
        await _upsertServerAccount(data, clean: true);
      case 'CATEGORY':
        await _upsertServerCategory(data, clean: true);
      case 'TAG':
        await _upsertServerTag(data, clean: true);
      case 'TRANSACTION':
        await _upsertServerTransaction(data, clean: true);
      case 'BUDGET':
        await _upsertServerBudget(data, clean: true);
      case 'BALANCE_ADJUSTMENT':
        await _upsertServerBalanceAdjustment(data, clean: true);
      case 'REIMBURSEMENT':
        await _upsertServerReimbursementEntry(data, clean: true);
    }
  }

  Future<void> applyPullItem(Map<String, dynamic> item) async {
    final entityType = item['entityType']?.toString();
    final entityId = item['entityId']?.toString();
    if (entityType == null || entityId == null) return;
    if (await _hasPendingFor(entityId)) return;
    final data = item['data'];
    if (data is Map) {
      await applyServerRecord(entityType, Map<String, dynamic>.from(data), clearDirty: true);
    }
  }

  Future<void> _upsertServerAccount(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.accounts)..where((t) => t.id.equals(id))).getSingleOrNull();
    final hasCore = d.containsKey('name') && d.containsKey('type');
    if (!hasCore) {
      if (existing != null) {
        await (db.update(db.accounts)..where((t) => t.id.equals(id))).write(
          AccountsCompanion(
            deletedAt: Value(d['deletedAt']?.toString()),
            updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
            dirty: const Value(false),
            lastSyncedAt: Value(nowUtcIso()),
          ),
        );
      }
      return;
    }
    final row = AccountRecord(
      id: id,
      name: d['name']?.toString() ?? existing?.name ?? '',
      type: d['type']?.toString() ?? existing?.type ?? 'OTHER',
      icon: d['icon']?.toString() ?? existing?.icon,
      color: d['color']?.toString() ?? existing?.color,
      openingBalanceCents: (d['openingBalanceCents'] as num?)?.toInt() ?? existing?.openingBalanceCents ?? 0,
      currency: d['currency']?.toString() ?? existing?.currency ?? 'CNY',
      sortOrder: (d['sortOrder'] as num?)?.toInt() ?? existing?.sortOrder ?? 0,
      isArchived: d['isArchived'] == true,
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.accounts).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerCategory(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.categories)..where((t) => t.id.equals(id))).getSingleOrNull();
    final hasCore = d.containsKey('name') && d.containsKey('type');
    if (!hasCore) {
      if (existing != null) {
        await (db.update(db.categories)..where((t) => t.id.equals(id))).write(
          CategoriesCompanion(
            deletedAt: Value(d['deletedAt']?.toString()),
            updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
            dirty: const Value(false),
            lastSyncedAt: Value(nowUtcIso()),
          ),
        );
      }
      return;
    }
    final row = CategoryRecord(
      id: id,
      name: d['name']?.toString() ?? existing?.name ?? '',
      type: d['type']?.toString() ?? existing?.type ?? 'EXPENSE',
      parentId: d['parentId']?.toString(),
      icon: d['icon']?.toString() ?? existing?.icon,
      color: d['color']?.toString() ?? existing?.color,
      isSystem: d['isSystem'] == true,
      sortOrder: (d['sortOrder'] as num?)?.toInt() ?? existing?.sortOrder ?? 0,
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.categories).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerTag(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.tags)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!d.containsKey('name') && existing != null) {
      await (db.update(db.tags)..where((t) => t.id.equals(id))).write(
        TagsCompanion(
          deletedAt: Value(d['deletedAt']?.toString()),
          updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
          dirty: const Value(false),
          lastSyncedAt: Value(nowUtcIso()),
        ),
      );
      return;
    }
    final row = TagRecord(
      id: id,
      name: d['name']?.toString() ?? existing?.name ?? '',
      color: d['color']?.toString() ?? existing?.color,
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.tags).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerTransaction(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!d.containsKey('type') || !d.containsKey('amountCents')) {
      if (existing != null) {
        await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
          TransactionsCompanion(
            deletedAt: Value(d['deletedAt']?.toString()),
            updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
            dirty: const Value(false),
            lastSyncedAt: Value(nowUtcIso()),
          ),
        );
      }
      return;
    }
    final tagIds = (d['tagIds'] as List? ?? const []).map((e) => e.toString()).toList();
    final occurredAt = d['occurredAt']?.toString() ?? existing?.occurredAt ?? nowUtcIso();
    final occurredDate = d['occurredDate']?.toString() ??
        existing?.occurredDate ??
        occurredDateFromOccurredAt(occurredAt, DateTime.now());
    final row = TxRecord(
      id: id,
      type: d['type']?.toString() ?? existing?.type ?? 'EXPENSE',
      amountCents: (d['amountCents'] as num?)?.toInt() ?? existing?.amountCents ?? 0,
      accountId: d['accountId']?.toString() ?? existing?.accountId ?? '',
      toAccountId: d['toAccountId']?.toString(),
      categoryId: d['categoryId']?.toString(),
      tagIdsJson: encodeTagIds(tagIds),
      occurredAt: occurredAt,
      occurredDate: occurredDate,
      note: d['note']?.toString() ?? '',
      merchant: d['merchant']?.toString() ?? '',
      source: d['source']?.toString() ?? 'MANUAL',
      reimburseWanted: d.containsKey('reimburseWanted') ? d['reimburseWanted'] == true : (existing?.reimburseWanted ?? false),
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.transactions).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerBudget(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.budgets)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!d.containsKey('amountCents') && existing != null) {
      await (db.update(db.budgets)..where((t) => t.id.equals(id))).write(
        BudgetsCompanion(
          deletedAt: Value(d['deletedAt']?.toString()),
          updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
          dirty: const Value(false),
          lastSyncedAt: Value(nowUtcIso()),
        ),
      );
      return;
    }
    final row = BudgetRecord(
      id: id,
      month: d['month']?.toString() ?? existing?.month ?? currentMonth(),
      scope: d['scope']?.toString() ?? existing?.scope ?? 'TOTAL',
      categoryId: d['categoryId']?.toString(),
      amountCents: (d['amountCents'] as num?)?.toInt() ?? existing?.amountCents ?? 0,
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.budgets).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerBalanceAdjustment(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.balanceAdjustments)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!d.containsKey('amountCents')) {
      if (existing != null) {
        await (db.update(db.balanceAdjustments)..where((t) => t.id.equals(id))).write(
          BalanceAdjustmentsCompanion(
            deletedAt: Value(d['deletedAt']?.toString()),
            updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
            dirty: const Value(false),
            lastSyncedAt: Value(nowUtcIso()),
          ),
        );
      }
      return;
    }
    final occurredAt = d['occurredAt']?.toString() ?? existing?.occurredAt ?? nowUtcIso();
    final row = BalanceAdjustmentRecord(
      id: id,
      accountId: d['accountId']?.toString() ?? existing?.accountId ?? '',
      amountCents: (d['amountCents'] as num?)?.toInt() ?? existing?.amountCents ?? 0,
      beforeBalanceCents: (d['beforeBalanceCents'] as num?)?.toInt() ?? existing?.beforeBalanceCents ?? 0,
      afterBalanceCents: (d['afterBalanceCents'] as num?)?.toInt() ?? existing?.afterBalanceCents ?? 0,
      occurredAt: occurredAt,
      occurredDate: d['occurredDate']?.toString() ?? existing?.occurredDate ?? occurredDateFromOccurredAt(occurredAt, DateTime.now()),
      reason: d['reason']?.toString() ?? '',
      note: d['note']?.toString() ?? '',
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.balanceAdjustments).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> _upsertServerReimbursementEntry(Map<String, dynamic> d, {required bool clean}) async {
    final id = d['id']?.toString();
    if (id == null) return;
    final existing = await (db.select(db.reimbursementEntries)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (!d.containsKey('amountCents')) {
      if (existing != null) {
        await (db.update(db.reimbursementEntries)..where((t) => t.id.equals(id))).write(
          ReimbursementEntriesCompanion(
            deletedAt: Value(d['deletedAt']?.toString()),
            updatedAt: Value(d['updatedAt']?.toString() ?? existing.updatedAt),
            dirty: const Value(false),
            lastSyncedAt: Value(nowUtcIso()),
          ),
        );
      }
      return;
    }
    final occurredAt = d['occurredAt']?.toString() ?? existing?.occurredAt ?? nowUtcIso();
    final row = ReimbursementEntryRecord(
      id: id,
      transactionId: d['transactionId']?.toString() ?? existing?.transactionId ?? '',
      accountId: d['accountId']?.toString() ?? existing?.accountId ?? '',
      amountCents: (d['amountCents'] as num?)?.toInt() ?? existing?.amountCents ?? 0,
      occurredAt: occurredAt,
      occurredDate: d['occurredDate']?.toString() ?? existing?.occurredDate ?? occurredDateFromOccurredAt(occurredAt, DateTime.now()),
      note: d['note']?.toString() ?? '',
      createdAt: d['createdAt']?.toString() ?? existing?.createdAt ?? nowUtcIso(),
      updatedAt: d['updatedAt']?.toString() ?? existing?.updatedAt ?? nowUtcIso(),
      deletedAt: d['deletedAt']?.toString(),
      dirty: clean ? false : (existing?.dirty ?? false),
      lastSyncedAt: clean ? nowUtcIso() : existing?.lastSyncedAt,
    );
    await db.into(db.reimbursementEntries).insert(row, onConflict: DoUpdate((_) => row.toCompanion(false)));
  }

  Future<void> markEntityClean(String entityType, String entityId) async {
    const now = _NowConst();
    final ts = now.value;
    switch (entityType) {
      case 'ACCOUNT':
        await (db.update(db.accounts)..where((t) => t.id.equals(entityId)))
            .write(AccountsCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'CATEGORY':
        await (db.update(db.categories)..where((t) => t.id.equals(entityId)))
            .write(CategoriesCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'TAG':
        await (db.update(db.tags)..where((t) => t.id.equals(entityId)))
            .write(TagsCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'TRANSACTION':
        await (db.update(db.transactions)..where((t) => t.id.equals(entityId)))
            .write(TransactionsCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'BUDGET':
        await (db.update(db.budgets)..where((t) => t.id.equals(entityId)))
            .write(BudgetsCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'BALANCE_ADJUSTMENT':
        await (db.update(db.balanceAdjustments)..where((t) => t.id.equals(entityId)))
            .write(BalanceAdjustmentsCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
      case 'REIMBURSEMENT':
        await (db.update(db.reimbursementEntries)..where((t) => t.id.equals(entityId)))
            .write(ReimbursementEntriesCompanion(dirty: const Value(false), lastSyncedAt: Value(ts)));
    }
  }

  Future<int> getCursor() async {
    final row = await (db.select(db.syncStates)..where((t) => t.id.equals(1))).getSingleOrNull();
    return row?.lastPulledRevision ?? 0;
  }

  Future<String?> getLastSyncedAt() async {
    final row = await (db.select(db.syncStates)..where((t) => t.id.equals(1))).getSingleOrNull();
    return row?.lastSyncedAt;
  }

  Future<void> _setCursor(int cursor) async {
    await (db.update(db.syncStates)..where((t) => t.id.equals(1))).write(
      SyncStatesCompanion(
        lastPulledRevision: Value(cursor),
        lastSyncedAt: Value(nowUtcIso()),
      ),
    );
  }

  Future<void> setCursor(int cursor) => _setCursor(cursor);
}

class _NowConst {
  const _NowConst();
  String get value => nowUtcIso();
}
