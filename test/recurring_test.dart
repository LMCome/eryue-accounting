import 'package:eryue_accounting/domain/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringRule _rule({
  String frequency = 'MONTHLY',
  int interval = 1,
  String startDate = '2026-01-31',
  String nextDate = '2026-01-31',
}) =>
    RecurringRule(
      id: 'r1',
      name: '房租',
      type: 'EXPENSE',
      amountCents: 150000,
      accountId: 'a1',
      categoryId: 'c1',
      frequency: frequency,
      interval: interval,
      startDate: startDate,
      nextDate: nextDate,
      createdAtMs: 1,
    );

void main() {
  test('monthly anchor day 31 clamps February and recovers March', () {
    expect(
      nextOccurrenceDate(anchorDate: '2026-01-31', currentDate: '2026-01-31', frequency: 'MONTHLY', interval: 1),
      '2026-02-28',
    );
    expect(
      nextOccurrenceDate(anchorDate: '2026-01-31', currentDate: '2026-02-28', frequency: 'MONTHLY', interval: 1),
      '2026-03-31',
    );
    expect(
      nextOccurrenceDate(anchorDate: '2026-01-31', currentDate: '2026-03-31', frequency: 'MONTHLY', interval: 3),
      '2026-06-30',
    );
  });

  test('weekly / daily / yearly leap day advancement', () {
    expect(
      nextOccurrenceDate(anchorDate: '2026-12-01', currentDate: '2026-12-01', frequency: 'WEEKLY', interval: 2),
      '2026-12-15',
    );
    expect(
      nextOccurrenceDate(anchorDate: '2026-12-01', currentDate: '2026-12-01', frequency: 'DAILY', interval: 3),
      '2026-12-04',
    );
    expect(
      nextOccurrenceDate(anchorDate: '2024-02-29', currentDate: '2024-02-29', frequency: 'YEARLY', interval: 1),
      '2025-02-28',
    );
    expect(
      nextOccurrenceDate(anchorDate: '2024-02-29', currentDate: '2027-02-28', frequency: 'YEARLY', interval: 1),
      '2028-02-29',
    );
  });

  test('buildDuePlan lists all due dates up to today and next date after today', () {
    final plan = buildDuePlan(_rule(), DateTime(2026, 3, 31, 23, 59));
    expect(plan.dates, ['2026-01-31', '2026-02-28', '2026-03-31']);
    expect(plan.nextDate, '2026-04-30');
    expect(plan.truncated, isFalse);
  });

  test('buildDuePlan truncates runaway rules', () {
    final plan = buildDuePlan(_rule(frequency: 'DAILY', startDate: '2026-01-01', nextDate: '2026-01-01'), DateTime(2026, 2, 1), maxOccurrences: 2);
    expect(plan.dates, ['2026-01-01', '2026-01-02']);
    expect(plan.nextDate, '2026-01-03');
    expect(plan.truncated, isTrue);
  });

  test('due plan stops before future start and labels intervals', () {
    final plan = buildDuePlan(
      _rule(startDate: '2027-01-01', nextDate: '2027-01-01'),
      DateTime(2026, 12, 31),
    );
    expect(plan.dates, isEmpty);
    expect(plan.nextDate, '2027-01-01');
    expect(frequencyLabel('MONTHLY', 1), '每月');
    expect(frequencyLabel('WEEKLY', 2), '每 2 周');
  });

  test('firstOccurrenceOnOrAfter skips missed dates and keeps anchor day', () {
    expect(
      firstOccurrenceOnOrAfter(
        anchorDate: '2026-01-31',
        frequency: 'MONTHLY',
        interval: 1,
        today: DateTime(2026, 3, 15),
      ),
      '2026-03-31',
    );
    expect(
      firstOccurrenceOnOrAfter(
        anchorDate: '2026-01-05',
        frequency: 'MONTHLY',
        interval: 1,
        today: DateTime(2026, 3, 15),
      ),
      '2026-04-05',
    );
    expect(
      firstOccurrenceOnOrAfter(
        anchorDate: '2027-01-01',
        frequency: 'YEARLY',
        interval: 1,
        today: DateTime(2026, 12, 31),
      ),
      '2027-01-01',
    );
  });
}
