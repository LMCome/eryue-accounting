import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/formatters.dart';
import '../data/repository.dart';

const String _recurringKey = 'eryue_recurring_rules_v1';
const Uuid _uuid = Uuid();

const List<String> recurringFrequencies = ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'];

String frequencyLabel(String frequency, int interval) {
  final unit = switch (frequency) {
    'DAILY' => '天',
    'WEEKLY' => '周',
    'MONTHLY' => '月',
    'YEARLY' => '年',
    _ => '月',
  };
  return interval <= 1 ? '每$unit' : '每 $interval $unit';
}

String formatYmd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? parseYmd(String? raw) {
  if (raw == null) return null;
  final parts = raw.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  final dt = DateTime(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// 以 anchorDate 的“日/月”为锚点推算下一次发生日期。
/// 例如每月 31 号：1/31 → 2/28 → 3/31，不会因 2 月而永久漂移成 28 号。
String nextOccurrenceDate({
  required String anchorDate,
  required String currentDate,
  required String frequency,
  required int interval,
}) {
  final anchor = parseYmd(anchorDate);
  final current = parseYmd(currentDate);
  if (anchor == null || current == null) return currentDate;
  final step = interval < 1 ? 1 : interval;
  switch (frequency) {
    case 'DAILY':
      return formatYmd(current.add(Duration(days: step)));
    case 'WEEKLY':
      return formatYmd(current.add(Duration(days: 7 * step)));
    case 'YEARLY':
      final year = current.year + step;
      final day = anchor.day > daysInMonth(year, anchor.month) ? daysInMonth(year, anchor.month) : anchor.day;
      return formatYmd(DateTime(year, anchor.month, day));
    case 'MONTHLY':
    default:
      final total = current.year * 12 + (current.month - 1) + step;
      final year = total ~/ 12;
      final month = total % 12 + 1;
      final day = anchor.day > daysInMonth(year, month) ? daysInMonth(year, month) : anchor.day;
      return formatYmd(DateTime(year, month, day));
  }
}

/// 从锚点日开始，找到不早于 [today] 的第一次发生日期（用于恢复暂停/修改周期后跳过过期日期）。
String firstOccurrenceOnOrAfter({
  required String anchorDate,
  required String frequency,
  required int interval,
  required DateTime today,
}) {
  final anchor = parseYmd(anchorDate);
  if (anchor == null) return anchorDate;
  final todayDate = DateTime(today.year, today.month, today.day);
  var cursor = anchor;
  var guard = 0;
  while (cursor.isBefore(todayDate) && guard < 10000) {
    guard++;
    final next = parseYmd(nextOccurrenceDate(
      anchorDate: anchorDate,
      currentDate: formatYmd(cursor),
      frequency: frequency,
      interval: interval,
    ));
    if (next == null || !next.isAfter(cursor)) break;
    cursor = next;
  }
  return formatYmd(cursor);
}

class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.name,
    required this.type,
    required this.amountCents,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    this.note = '',
    this.merchant = '',
    this.frequency = 'MONTHLY',
    this.interval = 1,
    required this.startDate,
    required this.nextDate,
    this.enabled = true,
    this.lastGeneratedDate,
    required this.createdAtMs,
  });

  final String id;
  final String name;
  final String type; // EXPENSE / INCOME / TRANSFER
  final int amountCents;
  final String accountId;
  final String? toAccountId;
  final String? categoryId;
  final String note;
  final String merchant;
  final String frequency;
  final int interval;
  final String startDate;
  final String nextDate;
  final bool enabled;
  final String? lastGeneratedDate;
  final int createdAtMs;

  String get scheduleLabel => frequencyLabel(frequency, interval);

  RecurringRule copyWith({
    String? name,
    String? type,
    int? amountCents,
    String? accountId,
    String? toAccountId,
    bool clearToAccount = false,
    String? categoryId,
    bool clearCategory = false,
    String? note,
    String? merchant,
    String? frequency,
    int? interval,
    String? startDate,
    String? nextDate,
    bool? enabled,
    String? lastGeneratedDate,
  }) {
    return RecurringRule(
      id: id,
      name: name ?? this.name,
      type: type ?? this.type,
      amountCents: amountCents ?? this.amountCents,
      accountId: accountId ?? this.accountId,
      toAccountId: clearToAccount ? null : (toAccountId ?? this.toAccountId),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      note: note ?? this.note,
      merchant: merchant ?? this.merchant,
      frequency: frequency ?? this.frequency,
      interval: interval ?? this.interval,
      startDate: startDate ?? this.startDate,
      nextDate: nextDate ?? this.nextDate,
      enabled: enabled ?? this.enabled,
      lastGeneratedDate: lastGeneratedDate ?? this.lastGeneratedDate,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'amountCents': amountCents,
        'accountId': accountId,
        'toAccountId': toAccountId,
        'categoryId': categoryId,
        'note': note,
        'merchant': merchant,
        'frequency': frequency,
        'interval': interval,
        'startDate': startDate,
        'nextDate': nextDate,
        'enabled': enabled,
        'lastGeneratedDate': lastGeneratedDate,
        'createdAtMs': createdAtMs,
      };

  factory RecurringRule.fromJson(Map<String, dynamic> json) => RecurringRule(
        id: json['id']?.toString() ?? _uuid.v4(),
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString() ?? 'EXPENSE',
        amountCents: (json['amountCents'] as num?)?.toInt() ?? 0,
        accountId: json['accountId']?.toString() ?? '',
        toAccountId: json['toAccountId']?.toString(),
        categoryId: json['categoryId']?.toString(),
        note: json['note']?.toString() ?? '',
        merchant: json['merchant']?.toString() ?? '',
        frequency: json['frequency']?.toString() ?? 'MONTHLY',
        interval: ((json['interval'] as num?)?.toInt() ?? 1).clamp(1, 99),
        startDate: json['startDate']?.toString() ?? '',
        nextDate: json['nextDate']?.toString() ?? '',
        enabled: json['enabled'] != false,
        lastGeneratedDate: json['lastGeneratedDate']?.toString(),
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}

class DuePlan {
  const DuePlan({required this.dates, required this.nextDate, required this.truncated});
  final List<String> dates;
  final String nextDate;
  final bool truncated;
}

/// 计算今天（含）之前所有到期日期，单次最多生成 [maxOccurrences] 条避免异常规则刷屏。
DuePlan buildDuePlan(RecurringRule rule, DateTime today, {int maxOccurrences = 24}) {
  final todayDate = DateTime(today.year, today.month, today.day);
  final dates = <String>[];
  final initialCursor = parseYmd(rule.nextDate) ?? parseYmd(rule.startDate);
  final initialAnchor = parseYmd(rule.startDate) ?? initialCursor;
  if (initialCursor == null || initialAnchor == null) {
    return DuePlan(dates: dates, nextDate: rule.nextDate, truncated: false);
  }
  var cursor = initialCursor;
  final interval = rule.interval < 1 ? 1 : rule.interval;
  var guard = 0;
  while (!cursor.isAfter(todayDate) && guard < 10000) {
    guard++;
    if (dates.length >= maxOccurrences) {
      return DuePlan(dates: dates, nextDate: formatYmd(cursor), truncated: true);
    }
    final cursorText = formatYmd(cursor);
    dates.add(cursorText);
    final nextText = nextOccurrenceDate(
      anchorDate: formatYmd(initialAnchor),
      currentDate: cursorText,
      frequency: rule.frequency,
      interval: interval,
    );
    final next = parseYmd(nextText);
    if (next == null || !next.isAfter(cursor)) break;
    cursor = next;
  }
  return DuePlan(dates: dates, nextDate: formatYmd(cursor), truncated: false);
}

class RecurringStore {
  static Future<List<RecurringRule>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_recurringKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => RecurringRule.fromJson(Map<String, dynamic>.from(e)))
          .where((r) => r.id.isNotEmpty && r.name.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<RecurringRule> rules) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _recurringKey,
      jsonEncode(rules.map((r) => r.toJson()).toList(growable: false)),
    );
  }

  static Future<List<RecurringRule>> upsert(RecurringRule rule) async {
    final rules = await load();
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx >= 0) {
      rules[idx] = rule;
    } else {
      rules.add(rule);
    }
    await save(rules);
    return rules;
  }

  static Future<List<RecurringRule>> remove(String id) async {
    final rules = await load();
    rules.removeWhere((r) => r.id == id);
    await save(rules);
    return rules;
  }
}

class RecurringRunResult {
  const RecurringRunResult({required this.generated, required this.skippedRules, this.error});
  final int generated;
  final int skippedRules;
  final String? error;
}

class RecurringService {
  /// 生成今天及之前到期的周期账单；使用按“规则 + 日期”确定的 UUID 做幂等，
  /// 即使中途崩溃或重复触发也不会生成重复账单。
  static Future<RecurringRunResult> processDue({
    required LedgerRepository repo,
    DateTime? now,
  }) async {
    var generated = 0;
    var skipped = 0;
    var changedRules = false;
    final updated = <RecurringRule>[];
    try {
      final rules = await RecurringStore.load();
      if (rules.isEmpty) return const RecurringRunResult(generated: 0, skippedRules: 0);
      final today = now ?? DateTime.now();
      final accounts = await repo.allAccounts();
      final categories = await repo.allCategories();
      final accountById = {for (final a in accounts) a.id: a};
      final categoryById = {for (final c in categories) c.id: c};
      for (final rule in rules) {
        if (!rule.enabled || rule.amountCents <= 0) {
          updated.add(rule);
          continue;
        }
        final account = accountById[rule.accountId];
        final toAccount = rule.toAccountId == null ? null : accountById[rule.toAccountId];
        final category = rule.categoryId == null ? null : categoryById[rule.categoryId];
        var valid = account != null && !account.isArchived;
        if (valid && rule.type == 'TRANSFER') {
          valid = toAccount != null && !toAccount.isArchived && toAccount.id != account.id;
        } else if (valid) {
          valid = category != null && category.type == rule.type;
        }
        if (!valid) {
          skipped++;
          updated.add(rule);
          continue;
        }
        final plan = buildDuePlan(rule, today);
        if (plan.dates.isEmpty) {
          updated.add(rule);
          continue;
        }
        for (final date in plan.dates) {
          final day = parseYmd(date)!;
          final occurrence = DateTime(day.year, day.month, day.day, 9, 0);
          final txId = _uuid.v5(Namespace.url.value, 'eryue-recurring:${rule.id}:$date');
          final existing = await repo.transactionById(txId);
          if (existing != null) continue;
          final occurredIso = isoWithLocalOffset(occurrence);
          await repo.saveTransaction(
            id: txId,
            type: rule.type,
            amountCents: rule.amountCents,
            accountId: rule.accountId,
            toAccountId: rule.type == 'TRANSFER' ? rule.toAccountId : null,
            categoryId: rule.type == 'TRANSFER' ? null : rule.categoryId,
            occurredLocal: occurrence,
            occurredAt: occurredIso,
            note: rule.note,
            merchant: rule.merchant.isEmpty ? rule.name : rule.merchant,
            source: 'MANUAL',
            createdAt: occurredIso,
          );
          generated++;
        }
        if (plan.nextDate.isNotEmpty && plan.nextDate != rule.nextDate) {
          updated.add(rule.copyWith(nextDate: plan.nextDate, lastGeneratedDate: plan.dates.last));
          changedRules = true;
        } else {
          updated.add(rule);
        }
      }
      if (changedRules) await RecurringStore.save(updated);
      return RecurringRunResult(generated: generated, skippedRules: skipped);
    } catch (e) {
      // 尚未保存规则进度；已生成的记录由确定性 UUID 保证重试时不会重复。
      return RecurringRunResult(generated: generated, skippedRules: skipped, error: e.toString());
    }
  }
}
