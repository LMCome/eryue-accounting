import 'package:eryue_accounting/domain/finance_health.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FH-v1 财务健康', () {
    test('黄金示例：3000/2200/2500/6000/1800 → 75/B/SAVER', () {
      final result = FinancialHealthCalculator.compute(
        month: '2027-01',
        incomeCents: 300000,
        expenseCents: 220000,
        budgetCents: 250000,
        liquidAssetsCents: 600000,
        priorExpenses: {
          '2026-10': 150000,
          '2026-11': 180000,
          '2026-12': 210000,
        },
      );
      expect(result.status, 'OK');
      expect(result.score, 75);
      expect(result.grade, 'B');
      expect(result.gradeLabel, '良好');
      expect(result.profile.key, 'SAVER');
      final scores = {for (final d in result.dimensions) d.key: d.score};
      expect(scores['SAVINGS_RATE'], 88.9);
      expect(scores['BUDGET_CONTROL'], 88.0);
      expect(scores['EMERGENCY_FUND'], 55.6);
      expect(scores['SPENDING_PACE'], 55.6);
      expect(result.formulaVersion, 'fh-v1');
    });

    test('可计算维度不足 2 个时不出总分', () {
      final result = FinancialHealthCalculator.compute(
        month: '2027-01',
        incomeCents: 0,
        expenseCents: 0,
        budgetCents: null,
        liquidAssetsCents: 0,
        priorExpenses: {},
      );
      expect(result.status, 'INSUFFICIENT_DATA');
      expect(result.score, isNull);
      expect(result.grade, 'INSUFFICIENT_DATA');
      expect(result.profile.key, 'UNKNOWN');
      expect(result.missingDimensions.length, 4);
      expect(result.suggestions, isNotEmpty);
    });

    test('预算控制与消费节奏边界', () {
      final result = FinancialHealthCalculator.compute(
        month: '2027-01',
        incomeCents: 100000,
        expenseCents: 130000,
        budgetCents: 100000,
        liquidAssetsCents: 0,
        priorExpenses: {'2026-12': 50000},
      );
      final dims = {for (final d in result.dimensions) d.key: d};
      expect(dims['BUDGET_CONTROL']!.score, 0.0);
      expect(dims['SPENDING_PACE']!.score, 0.0);
      expect(dims['SAVINGS_RATE']!.score, 0.0);
      expect(dims['EMERGENCY_FUND']!.score, 0.0);
      expect(result.grade, 'D');
    });

    test('预算 80% 处为满分，100% 处为 70 分', () {
      final at80 = FinancialHealthCalculator.compute(
        month: '2027-01',
        incomeCents: 100000,
        expenseCents: 80000,
        budgetCents: 100000,
        liquidAssetsCents: 0,
        priorExpenses: {},
      );
      expect(at80.dimensions[1].score, 100.0);
      final at100 = FinancialHealthCalculator.compute(
        month: '2027-01',
        incomeCents: 100000,
        expenseCents: 100000,
        budgetCents: 100000,
        liquidAssetsCents: 0,
        priorExpenses: {},
      );
      expect(at100.dimensions[1].score, 70.0);
    });
  });
}
