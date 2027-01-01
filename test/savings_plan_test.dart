import 'package:eryue_accounting/domain/savings_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('progress, remaining and completed state', () {
    const plan = SavingsPlan(id: 'p1', name: '旅行基金', targetCents: 100000, savedCents: 25000);
    expect(plan.progress, 0.25);
    expect(plan.remainingCents, 75000);
    expect(plan.isCompleted, isFalse);
    expect(plan.daysLeft(DateTime(2026, 12, 31)), isNull);

    const done = SavingsPlan(id: 'p2', name: '相机', targetCents: 100000, savedCents: 120000);
    expect(done.progress, 1.0);
    expect(done.remainingCents, 0);
    expect(done.isCompleted, isTrue);
  });

  test('daysLeft and json round-trip', () {
    const plan = SavingsPlan(
      id: 'p1',
      name: '旅行基金',
      targetCents: 100000,
      savedCents: 25000,
      deadline: '2027-01-10',
      createdAt: '2026-12-31',
    );
    expect(plan.daysLeft(DateTime(2026, 12, 31)), 10);
    expect(plan.daysLeft(DateTime(2027, 1, 11)), -1);
    final restored = SavingsPlan.fromJson(plan.toJson());
    expect(restored.id, plan.id);
    expect(restored.name, plan.name);
    expect(restored.targetCents, plan.targetCents);
    expect(restored.savedCents, plan.savedCents);
    expect(restored.deadline, plan.deadline);
    expect(restored.createdAt, plan.createdAt);

    final cleared = plan.copyWith(savedCents: 50000, clearDeadline: true);
    expect(cleared.savedCents, 50000);
    expect(cleared.deadline, isNull);
  });
}
