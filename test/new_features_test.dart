import 'package:eryue_accounting/domain/ai_models.dart';
import 'package:eryue_accounting/domain/category_rules.dart';
import 'package:eryue_accounting/domain/savings_plan.dart';
import 'package:eryue_accounting/features/ai/ai_memory_page.dart';
import 'package:eryue_accounting/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('HealthV2Data parses dimensions, actions and weekly trend', () {
    final data = HealthV2Data.fromJson({
      'month': '2026-12',
      'status': 'OK',
      'score': 78,
      'grade': 'B',
      'gradeLabel': '稳健',
      'warning': false,
      'formulaVersion': 'fhs-v2',
      'dimensions': [
        {'key': 'SAVINGS', 'label': '储蓄力', 'weight': 30, 'available': true, 'score': 92.0, 'displayValue': '27.6%', 'target': '≥ 30%', 'explanation': 'ok'},
        {'key': 'GOALS', 'label': '目标进度', 'weight': 15, 'available': false, 'score': null, 'displayValue': '未设目标', 'target': '新建目标', 'explanation': '暂无'},
      ],
      'unlockedDimensions': 1,
      'totalDimensions': 5,
      'unlockText': '已解锁 1/5 维',
      'actions': [
        {'kind': 'SET_BUDGET', 'title': '给本月预算设个上限', 'detail': 'd', 'action': 'OPEN_BUDGET', 'label': '去设预算', 'priority': 'HIGH'},
      ],
      'trend': [
        {'weekStart': '2026-12-21', 'score': null, 'grade': null, 'gradeLabel': null},
        {'weekStart': '2026-12-28', 'score': 78, 'grade': 'B', 'gradeLabel': '稳健'},
      ],
      'weekStart': '2026-12-28',
      'weekEnd': '2027-01-03',
    });
    expect(data.hasData, isTrue);
    expect(data.dimensions, hasLength(2));
    expect(data.availableDimensions.single.label, '储蓄力');
    expect(data.actions.single.label, '去设预算');
    expect(data.trend.last.score, 78);
    expect(data.trend.first.score, isNull);
  });

  test('FollowupSummary and AiMemoryItem parse server payloads', () {
    final summary = FollowupSummary.fromJson({
      'openCount': 2,
      'highCount': 1,
      'top': {
        'id': 'f1',
        'kind': 'BUDGET_GUARD',
        'title': '总预算已用 90%',
        'body': 'b',
        'priority': 'HIGH',
        'action': 'OPEN_BUDGET',
        'actionData': {'month': '2026-12'},
        'status': 'OPEN',
      },
    });
    expect(summary.openCount, 2);
    expect(summary.top!.isHigh, isTrue);
    expect(summary.top!.actionData['month'], '2026-12');
    final m = AiMemoryItem.fromJson({
      'id': 'm1',
      'content': '每月生活费 2000 元',
      'kind': 'HABIT',
      'source': 'AUTO',
      'enabled': true,
      'createdAt': '2026-12-31T10:00:00',
    });
    expect(m.kindLabel, '习惯');
    expect(m.source, 'AUTO');
  });

  testWidgets('AiMemoryPage filters memories by kind', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiMemoriesProvider.overrideWith((ref) async => const [
                AiMemoryItem(id: 'm1', content: '每月生活费 2000 元', kind: 'FACT', source: 'USER', enabled: true, createdAt: ''),
                AiMemoryItem(id: 'm2', content: '我习惯用支付宝', kind: 'HABIT', source: 'AUTO', enabled: true, createdAt: ''),
              ]),
        ],
        child: const MaterialApp(home: AiMemoryPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('每月生活费 2000 元'), findsOneWidget);
    expect(find.text('我习惯用支付宝'), findsOneWidget);
    await tester.tap(find.text('习惯 1'));
    await tester.pumpAndSettle();
    expect(find.text('每月生活费 2000 元'), findsNothing);
    expect(find.text('我习惯用支付宝'), findsOneWidget);
  });

  test('SavingsPlan cadence parses, computes next reminder and period amount', () {
    final plan = SavingsPlan.fromJson({
      'id': 'p1',
      'name': '旅行基金',
      'targetCents': 300000,
      'savedCents': 200000,
      'deadline': null,
      'createdAt': '',
      'cadence': 'WEEKLY',
      'periodAmountCents': 10000,
      'durationPeriods': 12,
      'remindWeekday': 5,
      'remindTime': '08:30',
    });
    expect(plan.hasCadence, isTrue);
    expect(plan.scheduleLabel, '每周五 · ¥100 × 12 期 · 08:30 提醒');
    expect(plan.suggestedPeriodCents, 10000);
    final thursday = DateTime(2026, 12, 31);
    expect(plan.nextRemind(thursday), DateTime(2027, 1, 1));
    final almostDone = plan.copyWith(savedCents: 295000);
    expect(almostDone.suggestedPeriodCents, 5000);
    final monthly = SavingsPlan.fromJson({
      'id': 'p2',
      'name': '每月基金',
      'targetCents': 600000,
      'savedCents': 0,
      'cadence': 'MONTHLY',
      'periodAmountCents': 50000,
      'remindDay': 25,
      'remindTime': '09:00',
    });
    expect(monthly.scheduleLabel, '每月25号 · ¥500 · 09:00 提醒');
    expect(monthly.nextRemind(DateTime(2026, 12, 10)), DateTime(2026, 12, 25));
    expect(monthly.nextRemind(DateTime(2026, 12, 26)), DateTime(2027, 1, 25));
    final legacy = SavingsPlan.fromJson({'id': 'old', 'name': '旧计划', 'targetCents': 10000, 'savedCents': 0});
    expect(legacy.cadence, 'NONE');
    expect(legacy.hasCadence, isFalse);
  });

  test('RetroBatch serializes for undo log', () {
    final batch = RetroBatch.fromJson({
      'atMs': 1767158400000,
      'entries': [
        {'txId': 't1', 'beforeCategoryId': 'c3', 'afterCategoryId': 'c2', 'keyword': '瑞幸'},
        {'txId': 't2', 'beforeCategoryId': null, 'afterCategoryId': 'c2', 'keyword': '瑞幸'},
      ],
    });
    expect(batch.entries.length, 2);
    expect(batch.entries.first.beforeCategoryId, 'c3');
    expect(batch.entries.last.beforeCategoryId, isNull);
    final round = RetroBatch.fromJson(batch.toJson());
    expect(round.entries.last.keyword, '瑞幸');
    expect(round.atMs, 1767158400000);
  });
}
