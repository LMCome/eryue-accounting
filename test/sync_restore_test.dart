import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:eryue_accounting/data/database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('显式 DoUpdate(toCompanion(false)) 能写回空的 deletedAt', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    const base = TxRecord(
      id: 't1',
      type: 'TRANSFER',
      amountCents: 6000,
      accountId: 'a1',
      toAccountId: 'a2',
      tagIdsJson: '[]',
      occurredAt: '2026-12-31T02:28:00.000Z',
      occurredDate: '2026-12-31',
      note: '',
      merchant: '',
      source: 'MANUAL',
      reimburseWanted: false,
      createdAt: '2026-12-31T02:28:00.000Z',
      updatedAt: '2026-12-31T02:28:00.000Z',
      deletedAt: '2026-12-31T02:30:00.000Z',
      dirty: true,
    );
    await db.into(db.transactions).insert(base);
    final restored = base.copyWith(deletedAt: const Value(null), updatedAt: '2026-12-31T02:30:38.000Z');
    await db.into(db.transactions).insert(restored, onConflict: DoUpdate((_) => restored.toCompanion(false)));
    final rows = await db.select(db.transactions).get();
    expect(rows.single.deletedAt, isNull);
    expect(rows.single.updatedAt, '2026-12-31T02:30:38.000Z');
  });
}
