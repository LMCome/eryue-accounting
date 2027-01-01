import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

const int kMaxAmountCents = 99999999999;

/// 分 → 元字符串（显示层唯一转换入口，禁止 double 参与金额计算）。
String formatYuan(int cents, {bool symbol = false, bool showPlus = false}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = abs ~/ 100;
  final frac = abs % 100;
  final body = frac == 0
      ? '$whole'
      : '$whole.${frac.toString().padLeft(2, '0')}';
  final sign = negative ? '-' : (showPlus && cents > 0 ? '+' : '');
  return '$sign${symbol ? '¥' : ''}$body';
}

String formatYuanFixed(int cents, {bool symbol = true}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = abs ~/ 100;
  final frac = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}${symbol ? '¥' : ''}$whole.$frac';
}

/// 解析用户输入的金额（最多 2 位小数）为整数分；非法返回 null。
int? parseYuanToCents(String raw, {bool allowZero = false}) {
  var text = raw.trim().replaceAll(',', '').replaceAll('¥', '').replaceAll(' ', '');
  if (text.isEmpty) return null;
  if (text.startsWith('+')) text = text.substring(1);
  if (text.startsWith('-')) return null;
  if (!RegExp(r'^\d+(\.\d{0,2})?$|^\.\d{1,2}$').hasMatch(text)) return null;
  if (text.startsWith('.')) text = '0$text';
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  final parts = text.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return null;
  final fracText = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  final frac = int.tryParse(fracText) ?? 0;
  final cents = whole * 100 + frac;
  if ((!allowZero && cents <= 0) || cents < 0 || cents > kMaxAmountCents) return null;
  return cents;
}

String formatPct(double? ratio, {int digits = 1}) {
  if (ratio == null) return '—';
  return '${(ratio * 100).toStringAsFixed(digits)}%';
}

String formatChangePct(double? pct) {
  if (pct == null) return '—';
  final sign = pct > 0 ? '+' : '';
  return '$sign${(pct * 100).toStringAsFixed(1)}%';
}

String formatMonth(DateTime dt) => DateFormat('yyyy-MM').format(dt);
String currentMonth() => formatMonth(DateTime.now());
String currentDate() => DateFormat('yyyy-MM-dd').format(DateTime.now());

String formatMonthLabel(String month) {
  final parts = month.split('-');
  if (parts.length != 2) return month;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null) return month;
  final now = DateTime.now();
  if (y == now.year) return '$m月';
  return '$y年$m月';
}

String shiftMonth(String month, int delta) {
  final parts = month.split('-');
  final y = int.parse(parts[0]);
  final m = int.parse(parts[1]);
  final total = y * 12 + (m - 1) + delta;
  final ny = total ~/ 12;
  final nm = total % 12 + 1;
  return '${ny.toString().padLeft(4, '0')}-${nm.toString().padLeft(2, '0')}';
}

DateTime monthStart(String month) {
  final parts = month.split('-');
  return DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
}

DateTime monthEndExclusive(String month) {
  final start = monthStart(month);
  return DateTime(start.year, start.month + 1, 1);
}

String monthLastDate(String month) {
  final end = monthEndExclusive(month).subtract(const Duration(days: 1));
  return DateFormat('yyyy-MM-dd').format(end);
}

List<String> weekdays = const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String formatDateLabel(String dateStr, {bool withWeekday = true}) {
  final d = DateTime.tryParse(dateStr);
  if (d == null) return dateStr;
  final base = '${d.month}月${d.day}日';
  if (!withWeekday) return base;
  return '$base ${weekdays[d.weekday - 1]}';
}

String formatTimeLabel(String isoOrHms) {
  final d = DateTime.tryParse(isoOrHms)?.toLocal();
  if (d != null) {
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
  return isoOrHms;
}

String formatDateTimeLabel(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return iso;
  return '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// 带本地时区偏移的 ISO 8601，如 2026-12-30T21:00:00+08:00（服务端据此固化 occurredDate）。
String isoWithLocalOffset(DateTime local) {
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final abs = offset.abs();
  final oh = abs.inHours.toString().padLeft(2, '0');
  final om = (abs.inMinutes % 60).toString().padLeft(2, '0');
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}'
      'T${two(local.hour)}:${two(local.minute)}:${two(local.second)}$sign$oh:$om';
}

String utcIso(DateTime dt) => dt.toUtc().toIso8601String();

String dateOfLocal(DateTime local) => DateFormat('yyyy-MM-dd').format(local);

String nowUtcIso() => DateTime.now().toUtc().toIso8601String();

/// 取 occurredAt 携带偏移下的本地时间；无偏移时按 UTC 转本地。
DateTime localTimeOfOccurred(String occurredAt) {
  final parsed = DateTime.tryParse(occurredAt);
  if (parsed == null) return DateTime.now();
  if (parsed.isUtc) return parsed.toLocal();
  return parsed;
}

Color hexColor(String? hex, {Color fallback = const Color(0xFF3568FF)}) {
  if (hex == null) return fallback;
  var s = hex.replaceAll('#', '').trim();
  if (s.length == 6) s = 'FF$s';
  final v = int.tryParse(s, radix: 16);
  return v == null ? fallback : Color(v);
}

IconData categoryIconData(String? iconKey, [String? name]) {
  const map = <String, IconData>{
    'restaurant': Icons.restaurant_rounded,
    'local_cafe': Icons.local_cafe_rounded,
    'local_grocery_store': Icons.local_grocery_store_rounded,
    'directions_bus': Icons.directions_bus_rounded,
    'shopping_bag': Icons.shopping_bag_rounded,
    'sports_esports': Icons.sports_esports_rounded,
    'home': Icons.home_rounded,
    'bolt': Icons.bolt_rounded,
    'phone_android': Icons.phone_android_rounded,
    'medical_services': Icons.medical_services_rounded,
    'school': Icons.school_rounded,
    'card_giftcard': Icons.card_giftcard_rounded,
    'more_horiz': Icons.more_horiz_rounded,
    'account_balance_wallet': Icons.account_balance_wallet_rounded,
    'work': Icons.work_rounded,
    'handyman': Icons.handyman_rounded,
    'trending_up': Icons.trending_up_rounded,
    'payments': Icons.payments_rounded,
    'chat': Icons.chat_bubble_rounded,
    'credit_card': Icons.credit_card_rounded,
  };
  if (iconKey != null && map.containsKey(iconKey)) return map[iconKey]!;
  if (name != null && map.containsKey(name)) return map[name]!;
  final n = name ?? '';
  if (n.contains('餐')) return Icons.restaurant_rounded;
  if (n.contains('饮') || n.contains('咖啡')) return Icons.local_cafe_rounded;
  if (n.contains('超市') || n.contains('便利')) return Icons.local_grocery_store_rounded;
  if (n.contains('交通') || n.contains('车')) return Icons.directions_bus_rounded;
  if (n.contains('购')) return Icons.shopping_bag_rounded;
  if (n.contains('娱')) return Icons.sports_esports_rounded;
  if (n.contains('房') || n.contains('居')) return Icons.home_rounded;
  if (n.contains('水') || n.contains('电')) return Icons.bolt_rounded;
  if (n.contains('通讯') || n.contains('话费')) return Icons.phone_android_rounded;
  if (n.contains('医疗') || n.contains('药')) return Icons.medical_services_rounded;
  if (n.contains('学')) return Icons.school_rounded;
  if (n.contains('人情') || n.contains('礼')) return Icons.card_giftcard_rounded;
  if (n.contains('工资') || n.contains('兼职') || n.contains('奖')) return Icons.work_rounded;
  if (n.contains('生活费')) return Icons.account_balance_wallet_rounded;
  if (n.contains('理财')) return Icons.trending_up_rounded;
  return Icons.receipt_long_rounded;
}

IconData accountIconData(String type) {
  switch (type) {
    case 'CASH':
      return Icons.payments_rounded;
    case 'ALIPAY':
      return Icons.account_balance_wallet_rounded;
    case 'WECHAT':
      return Icons.chat_bubble_rounded;
    case 'DEBIT_CARD':
      return Icons.credit_card_rounded;
    case 'CREDIT_CARD':
      return Icons.credit_score_rounded;
    case 'SAVINGS':
      return Icons.savings_rounded;
    case 'INVESTMENT':
      return Icons.trending_up_rounded;
    default:
      return Icons.wallet_rounded;
  }
}

String accountTypeLabel(String type) {
  const labels = {
    'CASH': '现金',
    'DEBIT_CARD': '储蓄卡',
    'CREDIT_CARD': '信用卡',
    'ALIPAY': '支付宝',
    'WECHAT': '微信',
    'SAVINGS': '备用金',
    'INVESTMENT': '投资',
    'OTHER': '其他',
  };
  return labels[type] ?? type;
}

const expenseAccountTypes = ['CASH', 'DEBIT_CARD', 'CREDIT_CARD', 'ALIPAY', 'WECHAT', 'SAVINGS', 'INVESTMENT', 'OTHER'];
const liquidAccountTypes = {'CASH', 'DEBIT_CARD', 'SAVINGS', 'ALIPAY', 'WECHAT'};
