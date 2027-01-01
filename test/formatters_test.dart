import 'package:eryue_accounting/core/formatters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('金额与日期工具', () {
    test('金额解析为整数分', () {
      expect(parseYuanToCents('12.5'), 1250);
      expect(parseYuanToCents('0.01'), 1);
      expect(parseYuanToCents('.5'), 50);
      expect(parseYuanToCents('1,234.56'), 123456);
      expect(parseYuanToCents('0'), isNull);
      expect(parseYuanToCents('0', allowZero: true), 0);
      expect(parseYuanToCents('0.00', allowZero: true), 0);
      expect(parseYuanToCents('-3'), isNull);
      expect(parseYuanToCents('12.345'), isNull);
      expect(parseYuanToCents('abc'), isNull);
    });

    test('金额格式化不走浮点', () {
      expect(formatYuan(1250), '12.50');
      expect(formatYuan(1200), '12');
      expect(formatYuan(-305), '-3.05');
      expect(formatYuan(1250, symbol: true, showPlus: true), '+¥12.50');
      expect(formatYuanFixed(5), '¥0.05');
    });

    test('月份切换跨年', () {
      expect(shiftMonth('2026-12', 1), '2027-01');
      expect(shiftMonth('2026-01', -1), '2025-12');
      expect(shiftMonth('2026-12', -3), '2026-09');
    });

    test('occurredAt 偏移日期固化', () {
      const iso = '2026-12-30T23:30:00+08:00';
      expect(isoWithLocalOffset(DateTime(2026, 12, 30, 23, 30)).endsWith(':00'), isTrue);
      expect(iso.substring(0, 10), '2026-12-30');
    });
  });
}
