import 'dart:typed_data';

import 'package:eryue_accounting/domain/bill_import.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';

const _wechatSample = '''微信支付账单明细,,,,,,,,
微信昵称：[测试],,,,,,,,
起始时间：[2026-12-01 00:00:00] 终止时间：[2026-12-31 23:59:59],,,,,,,,
,,,,,,,,
交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号,商户单号,备注
2026-12-30 12:10:00,商户消费,瑞幸咖啡,拿铁,支出,¥18.00,零钱,支付成功,4200001,1001,"/",
2026-12-29 09:00:00,商户消费,盒马,水果,支出,¥45.50,零钱,支付成功,4200002,1002,"苹果, 香蕉",
2026-12-28 10:00:00,转账,张三,转账,收入,¥100.00,零钱,已存入零钱,4200003,1003,"/",
2026-12-27 10:00:00,商户消费,某店,商品,支出,¥20.00,零钱,已全额退款,4200004,1004,"/",
2026-12-26 10:00:00,零钱提现,提现,提现,不计收支,¥50.00,零钱,已到账,4200005,1005,"/",
2026-12-25 10:00:00,商户消费,失败店,商品,支出,¥10.00,零钱,支付失败,4200006,1006,"/",
2026-12-24 10:00:00,商户消费,重复店,商品,支出,¥10.00,零钱,支付成功,4200007,1007,"/",
2026-12-24 10:00:00,商户消费,重复店,商品,支出,¥10.00,零钱,支付成功,4200008,1008,"/",
''';

const _alipaySample = '''支付宝（中国）网络技术有限公司  电子客户回单
账务流水号,商户流水号,交易时间,交易分类,交易对方,对方账号,商品说明,收/支,金额,收/付款方式,交易状态,交易订单号,商家订单号,备注
1,2,2026-12-31 08:30:00,餐饮美食,沙县小吃,*,拌面,支出,12.00,余额宝,交易成功,20261231001,*,/
3,4,2026-12-30 20:00:00,日用百货,淘宝,*,退款,收入,9.90,余额宝,退款成功,20261230001,*,退款
5,6,2026-12-29 20:00:00,日用百货,某店,*,关闭单,支出,30.00,余额宝,交易关闭,20261229001,*,/
''';

void main() {
  test('parses WeChat CSV with quoted commas, refunds, duplicates and skipped statuses', () {
    final result = BillImportService.parseText(_wechatSample);
    expect(result.error, isNull);
    expect(result.source, BillSource.wechat);
    expect(result.rows.length, 4);
    expect(result.skippedRows, 4);
    expect(result.rows.where((r) => r.merchant == '重复店').length, 1);

    final lunch = result.rows.firstWhere((r) => r.merchant == '瑞幸咖啡');
    expect(lunch.type, 'EXPENSE');
    expect(lunch.amountCents, 1800);
    expect(lunch.occurredLocal, DateTime(2026, 12, 30, 12, 10));
    expect(lunch.occurredAt.startsWith('2026-12-30T12:10:00'), isTrue);
    expect(lunch.orderNo, '4200001');

    final market = result.rows.firstWhere((r) => r.merchant == '盒马');
    expect(market.amountCents, 4550);
    expect(market.note, '水果 · 苹果, 香蕉');

    final transfer = result.rows.firstWhere((r) => r.merchant == '张三');
    expect(transfer.type, 'INCOME');
    expect(transfer.amountCents, 10000);
  });

  test('decodes GBK Alipay CSV and parses refund income', () {
    final bytes = Uint8List.fromList(gbk.encode(_alipaySample));
    final result = BillImportService.parseBytes(bytes);
    expect(result.error, isNull);
    expect(result.source, BillSource.alipay);
    expect(result.rows.length, 2);
    expect(result.skippedRows, 1);
    final expense = result.rows.firstWhere((r) => r.type == 'EXPENSE');
    expect(expense.merchant, '沙县小吃');
    expect(expense.note, '拌面');
    expect(expense.amountCents, 1200);
    final refund = result.rows.firstWhere((r) => r.type == 'INCOME');
    expect(refund.merchant, '淘宝');
    expect(refund.amountCents, 990);
    expect(refund.note, '退款');
  });

  test('unknown file returns friendly error', () {
    final result = BillImportService.parseText('a,b,c\n1,2,3\n');
    expect(result.error, isNotNull);
    expect(result.rows, isEmpty);
  });

  test('amount parsing keeps cents precision', () {
    expect(parseBillAmountCents('¥1,234.50'), 123450);
    expect(parseBillAmountCents('12.3'), 1230);
    expect(parseBillAmountCents('0.01'), 1);
    expect(parseBillAmountCents('0'), isNull);
    expect(parseBillAmountCents('abc'), isNull);
  });
}
