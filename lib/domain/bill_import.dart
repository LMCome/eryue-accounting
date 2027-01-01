import 'dart:convert';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';

import '../core/formatters.dart';
import '../data/database.dart';

enum BillSource { wechat, alipay, unknown }

extension BillSourceLabel on BillSource {
  String get label => switch (this) {
        BillSource.wechat => '微信支付',
        BillSource.alipay => '支付宝',
        BillSource.unknown => '账单',
      };
}

class ParsedBillRow {
  const ParsedBillRow({
    required this.occurredAt,
    required this.occurredLocal,
    required this.type,
    required this.amountCents,
    required this.merchant,
    required this.note,
    required this.status,
    required this.paymentMethod,
    required this.orderNo,
  });

  final String occurredAt;
  final DateTime occurredLocal;
  final String type;
  final int amountCents;
  final String merchant;
  final String note;
  final String status;
  final String paymentMethod;
  final String orderNo;

  String get signature => billSignature(type: type, amountCents: amountCents, occurredAt: occurredAt, merchant: merchant);
}

class BillParseResult {
  const BillParseResult({
    required this.source,
    required this.rows,
    required this.skippedRows,
    this.error,
  });

  final BillSource source;
  final List<ParsedBillRow> rows;
  final int skippedRows;
  final String? error;
}

String billSignature({
  required String type,
  required int amountCents,
  required String occurredAt,
  required String merchant,
}) {
  final dt = localTimeOfOccurred(occurredAt);
  final minute = '${dt.year}-${dt.month}-${dt.day} ${dt.hour}:${dt.minute}';
  return '$type|$amountCents|$minute|${merchant.trim().toLowerCase()}';
}

String txRecordSignature(TxRecord tx) {
  return billSignature(
    type: tx.type,
    amountCents: tx.amountCents,
    occurredAt: tx.occurredAt,
    merchant: tx.merchant,
  );
}

int? parseBillAmountCents(String raw) {
  var s = raw.replaceAll(RegExp(r'[^0-9.]'), '');
  if (s.isEmpty) return null;
  final parts = s.split('.');
  if (parts.length > 2) return null;
  final whole = parts[0].isEmpty ? 0 : int.tryParse(parts[0]);
  if (whole == null) return null;
  final fracText = parts.length > 1 ? parts[1] : '';
  var frac = 0;
  if (fracText.isNotEmpty) {
    final padded = fracText.padRight(2, '0');
    frac = int.tryParse(padded.substring(0, 2)) ?? 0;
  }
  final cents = whole * 100 + frac;
  if (cents <= 0 || cents > kMaxAmountCents) return null;
  return cents;
}

DateTime? parseBillDateTime(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return null;
  s = s
      .replaceAll('年', '-')
      .replaceAll('月', '-')
      .replaceAll('日', ' ')
      .replaceAll('/', '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final parsed = DateTime.tryParse(s);
  if (parsed != null) return parsed.isUtc ? parsed.toLocal() : parsed;
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})(?: (\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?').firstMatch(s);
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.tryParse(m.group(4) ?? '') ?? 0,
    int.tryParse(m.group(5) ?? '') ?? 0,
    int.tryParse(m.group(6) ?? '') ?? 0,
  );
}

List<List<String>> parseCsv(String input) {
  final text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
      } else {
        field.write(ch);
      }
    } else {
      if (ch == '"' && field.isEmpty) {
        inQuotes = true;
      } else if (ch == ',') {
        row.add(field.toString());
        field.clear();
      } else if (ch == '\n') {
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      } else {
        field.write(ch);
      }
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

String _normalizeHeaderCell(String raw) {
  return raw
      .replaceAll('\uFEFF', '')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll(' ', '')
      .replaceAll('\t', '')
      .trim();
}

class BillImportService {
  static String decodeBytes(Uint8List bytes) {
    var data = bytes;
    if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      data = data.sublist(3);
    }
    try {
      return utf8.decode(data, allowMalformed: false);
    } on FormatException {
      // 支付宝导出常见 GBK 编码。
    }
    try {
      return gbk.decode(data);
    } catch (_) {
      return utf8.decode(data, allowMalformed: true);
    }
  }

  static BillParseResult parseBytes(Uint8List bytes) => parseText(decodeBytes(bytes));

  static BillParseResult parseText(String text) {
    final cleanText = text.replaceAll('\uFEFF', '');
    final table = parseCsv(cleanText);
    var headerIndex = -1;
    for (var i = 0; i < table.length && i < 80; i++) {
      final cells = table[i].map(_normalizeHeaderCell).toList();
      final hasTime = cells.any((c) => c.contains('交易时间') || c.contains('交易创建时间') || c.contains('付款时间'));
      final hasDirection = cells.any((c) => c.contains('收/支') || c == '收支' || c.contains('收支'));
      final hasAmount = cells.any((c) => c.contains('金额'));
      if (hasTime && hasDirection && hasAmount) {
        headerIndex = i;
        break;
      }
    }
    if (headerIndex < 0) {
      return const BillParseResult(
        source: BillSource.unknown,
        rows: [],
        skippedRows: 0,
        error: '没有识别到微信或支付宝账单表头，请导出原始 CSV 账单',
      );
    }
    final headers = table[headerIndex].map(_normalizeHeaderCell).toList();
    int col(List<String> keys) {
      for (final key in keys) {
        final idx = headers.indexWhere((h) => h == key || h.contains(key));
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final timeIdx = col(['交易时间', '付款时间', '交易创建时间', '创建时间']);
    final directionIdx = col(['收/支', '收支']);
    final amountIdx = col(['金额(元)', '金额']);
    if (timeIdx < 0 || directionIdx < 0 || amountIdx < 0) {
      return const BillParseResult(
        source: BillSource.unknown,
        rows: [],
        skippedRows: 0,
        error: '账单缺少交易时间、收/支或金额列',
      );
    }
    final merchantIdx = col(['交易对方']);
    final productIdx = col(['商品说明', '商品名称', '商品']);
    final paymentIdx = col(['收/付款方式', '支付方式']);
    final statusIdx = col(['当前状态', '交易状态', '资金状态']);
    final orderIdx = col(['交易单号', '交易订单号', '交易号']);
    final remarkIdx = col(['备注']);

    BillSource source;
    if (cleanText.contains('微信支付') || headers.any((h) => h == '当前状态') && headers.any((h) => h == '支付方式')) {
      source = BillSource.wechat;
    } else if (cleanText.contains('支付宝') || headers.any((h) => h.contains('收/付款方式') || h == '交易状态')) {
      source = BillSource.alipay;
    } else {
      source = BillSource.unknown;
    }

    String cell(List<String> row, int idx) {
      if (idx < 0 || idx >= row.length) return '';
      return row[idx].replaceAll('\uFEFF', '').trim();
    }

    final rows = <ParsedBillRow>[];
    final seenSignatures = <String>{};
    var skipped = 0;
    final badStatuses = ['交易关闭', '已关闭', '失败', '已取消', '取消', '已撤销', '未支付', '未付款', '待付款', '等待付款'];
    for (var i = headerIndex + 1; i < table.length; i++) {
      final raw = table[i];
      if (raw.every((c) => c.trim().isEmpty)) continue;
      final dirRaw = cell(raw, directionIdx);
      if (dirRaw.isEmpty || dirRaw.contains('不计收支') || dirRaw == '不计') {
        skipped++;
        continue;
      }
      final isIncome = dirRaw.contains('收入');
      final isExpense = dirRaw.contains('支出');
      if (!isIncome && !isExpense) {
        skipped++;
        continue;
      }
      final type = isIncome ? 'INCOME' : 'EXPENSE';
      final status = cell(raw, statusIdx);
      if (badStatuses.any(status.contains)) {
        skipped++;
        continue;
      }
      if (isExpense && status.contains('全额退款')) {
        skipped++;
        continue;
      }
      final dt = parseBillDateTime(cell(raw, timeIdx));
      final cents = parseBillAmountCents(cell(raw, amountIdx));
      if (dt == null || cents == null) {
        skipped++;
        continue;
      }
      final product = cell(raw, productIdx);
      final remarkRaw = cell(raw, remarkIdx);
      final remark = (remarkRaw == '/' || remarkRaw == '-' || remarkRaw == '无') ? '' : remarkRaw;
      var merchant = cell(raw, merchantIdx);
      if (merchant.isEmpty) merchant = product;
      if (merchant.isEmpty) merchant = '账单导入';
      if (merchant.length > 100) merchant = merchant.substring(0, 100);
      var note = product;
      if (remark.isNotEmpty && remark != product) {
        note = note.isEmpty ? remark : '$note · $remark';
      }
      if (note == '/' || note == '-') note = '';
      if (note.length > 500) note = note.substring(0, 500);
      final occurredAt = isoWithLocalOffset(dt);
      final parsed = ParsedBillRow(
        occurredAt: occurredAt,
        occurredLocal: dt,
        type: type,
        amountCents: cents,
        merchant: merchant,
        note: note,
        status: status,
        paymentMethod: cell(raw, paymentIdx),
        orderNo: cell(raw, orderIdx),
      );
      if (!seenSignatures.add(parsed.signature)) {
        skipped++;
        continue;
      }
      rows.add(parsed);
    }
    rows.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    return BillParseResult(source: source, rows: rows, skippedRows: skipped);
  }
}

/// 给导入账单挑默认分类：优先命中自动分类规则，否则落到“其他/其他收入”。
String? defaultImportCategoryId({
  required String type,
  required List<CategoryRecord> categories,
}) {
  final valid = categories.where((c) => c.deletedAt == null && c.type == type).toList();
  if (valid.isEmpty) return null;
  final preferred = type == 'INCOME' ? '其他收入' : '其他';
  for (final c in valid) {
    if (c.name == preferred && c.parentId == null) return c.id;
  }
  for (final c in valid) {
    if (c.parentId == null) return c.id;
  }
  return valid.first.id;
}

String defaultImportAccountId({
  required BillSource source,
  required List<AccountRecord> accounts,
}) {
  final usable = accounts.where((a) => a.deletedAt == null && !a.isArchived).toList();
  if (usable.isEmpty) return '';
  final wantedType = switch (source) {
    BillSource.wechat => 'WECHAT',
    BillSource.alipay => 'ALIPAY',
    BillSource.unknown => null,
  };
  if (wantedType != null) {
    for (final a in usable) {
      if (a.type == wantedType) return a.id;
    }
  }
  return usable.first.id;
}
