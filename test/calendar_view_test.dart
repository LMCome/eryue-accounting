import 'package:eryue_accounting/data/database.dart';
import 'package:eryue_accounting/core/formatters.dart';
import 'package:eryue_accounting/domain/calendar_view.dart';
import 'package:flutter_test/flutter_test.dart';

const _ts = '2026-12-31T12:00:00+08:00';

TxRecord _tx(String id, String type, int cents, String date, {String? deletedAt}) => TxRecord(
      id: id,
      type: type,
      amountCents: cents,
      accountId: 'a1',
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
  test('aggregates expense and income per day and ignores deleted/transfer/other month', () {
    final txs = [
      _tx('t1', 'EXPENSE', 2550, '2026-12-01'),
      _tx('t2', 'EXPENSE', 1000, '2026-12-01'),
      _tx('t3', 'INCOME', 50000, '2026-12-01'),
      _tx('t4', 'TRANSFER', 99900, '2026-12-02'),
      _tx('t5', 'EXPENSE', 8888, '2026-12-02', deletedAt: _ts),
      _tx('t6', 'EXPENSE', 7777, '2026-11-30'),
    ];
    final summary = buildCalendarMonth(month: '2026-12', transactions: txs);
    expect(summary.daysInMonth, 31);
    expect(summary.firstWeekday, 2); // 2026-12-01 是周二
    expect(summary.totalExpenseCents, 3550);
    expect(summary.totalIncomeCents, 50000);
    final day1 = summary.days['2026-12-01']!;
    expect(day1.expenseCents, 3550);
    expect(day1.expenseCount, 2);
    expect(day1.incomeCents, 50000);
    expect(day1.incomeCount, 1);
    expect(day1.hasActivity, isTrue);
    expect(summary.days['2026-12-02'], isNull);
  });

  test('compactYuan formats calendar labels', () {
    expect(compactYuan(0), '0');
    expect(compactYuan(500), '5');
    expect(compactYuan(12300), '123');
    expect(compactYuan(12500), '125');
    expect(compactYuan(123456), '1.2k');
    expect(compactYuan(100000), '1.0k');
    expect(compactYuan(999900), '10.0k');
    expect(compactYuan(1000000), '1.0万');
    expect(compactYuan(12300000), '12万');
  });

  test('calendar helpers', () {
    expect(calendarTitle(2026, 12), '2026年12月');
    expect(isSameMonth('2026-12', DateTime(2026, 12, 31)), isTrue);
    expect(isSameMonth('2026-11', DateTime(2026, 12, 1)), isFalse);
    expect(monthLastDate('2026-02'), '2026-02-28');
    expect(monthLastDate('2024-02'), '2024-02-29');
  });
}
