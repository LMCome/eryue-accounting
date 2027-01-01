import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'database.g.dart';

@DataClassName('AccountRecord')
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get color => text().nullable()();
  IntColumn get openingBalanceCents => integer().withDefault(const Constant(0))();
  TextColumn get currency => text().withDefault(const Constant('CNY'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('CategoryRecord')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get icon => text().nullable()();
  TextColumn get color => text().nullable()();
  BoolColumn get isSystem => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TagRecord')
class Tags extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get color => text().nullable()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TxRecord')
class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get type => text()();
  IntColumn get amountCents => integer()();
  TextColumn get accountId => text()();
  TextColumn get toAccountId => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get tagIdsJson => text().withDefault(const Constant('[]'))();
  TextColumn get occurredAt => text()();
  TextColumn get occurredDate => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get merchant => text().withDefault(const Constant(''))();
  TextColumn get source => text().withDefault(const Constant('MANUAL'))();
  BoolColumn get reimburseWanted => boolean().withDefault(const Constant(false))();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BalanceAdjustmentRecord')
class BalanceAdjustments extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  IntColumn get amountCents => integer()();
  IntColumn get beforeBalanceCents => integer().withDefault(const Constant(0))();
  IntColumn get afterBalanceCents => integer().withDefault(const Constant(0))();
  TextColumn get occurredAt => text()();
  TextColumn get occurredDate => text()();
  TextColumn get reason => text().withDefault(const Constant(''))();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ReimbursementEntryRecord')
class ReimbursementEntries extends Table {
  TextColumn get id => text()();
  TextColumn get transactionId => text()();
  TextColumn get accountId => text()();
  IntColumn get amountCents => integer()();
  TextColumn get occurredAt => text()();
  TextColumn get occurredDate => text()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('BudgetRecord')
class Budgets extends Table {
  TextColumn get id => text()();
  TextColumn get month => text()();
  TextColumn get scope => text()();
  TextColumn get categoryId => text().nullable()();
  IntColumn get amountCents => integer()();
  TextColumn get createdAt => text()();
  TextColumn get updatedAt => text()();
  TextColumn get deletedAt => text().nullable()();
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('OutboxEntry')
class OutboxEntries extends Table {
  TextColumn get mutationId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get op => text()();
  TextColumn get payloadJson => text().nullable()();
  TextColumn get clientUpdatedAt => text()();
  TextColumn get createdAt => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {mutationId};
}

@DataClassName('SyncStateRecord')
class SyncStates extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  IntColumn get lastPulledRevision => integer().withDefault(const Constant(0))();
  TextColumn get deviceId => text().nullable()();
  TextColumn get lastSyncedAt => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Tags,
    Transactions,
    Budgets,
    BalanceAdjustments,
    ReimbursementEntries,
    OutboxEntries,
    SyncStates,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(transactions, transactions.reimburseWanted);
            await m.createTable(balanceAdjustments);
            await m.createTable(reimbursementEntries);
          }
        },
      );

  Future<void> ensureSyncState(String deviceId) async {
    final existing = await (select(syncStates)..where((t) => t.id.equals(1))).getSingleOrNull();
    if (existing == null) {
      await into(syncStates).insert(
        SyncStatesCompanion.insert(id: const Value(1), deviceId: Value(deviceId)),
      );
    } else if (existing.deviceId == null || existing.deviceId!.isEmpty) {
      await (update(syncStates)..where((t) => t.id.equals(1))).write(
        SyncStatesCompanion(deviceId: Value(deviceId)),
      );
    }
  }

  Stream<int> watchPendingCount() {
    return (selectOnly(outboxEntries)..addColumns([outboxEntries.mutationId.count()]))
        .map((row) => row.read(outboxEntries.mutationId.count()) ?? 0)
        .watchSingle();
  }

  Future<int> pendingCount() async {
    final count = outboxEntries.mutationId.count();
    final query = selectOnly(outboxEntries)..addColumns([count]);
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  Future<bool> hasLocalBusinessData() async {
    final a = await (select(accounts)..limit(1)).get();
    if (a.isNotEmpty) return true;
    final t = await (select(transactions)..limit(1)).get();
    return t.isNotEmpty;
  }

  Future<void> clearBusinessData() async {
    await batch((b) {
      b.deleteAll(accounts);
      b.deleteAll(categories);
      b.deleteAll(tags);
      b.deleteAll(transactions);
      b.deleteAll(budgets);
      b.deleteAll(balanceAdjustments);
      b.deleteAll(reimbursementEntries);
      b.deleteAll(outboxEntries);
    });
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'eryue_accounting.db'));
    return NativeDatabase.createInBackground(file);
  });
}
