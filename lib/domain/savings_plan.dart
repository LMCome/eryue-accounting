import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class SavingsPlan {
  const SavingsPlan({
    required this.id,
    required this.name,
    required this.targetCents,
    required this.savedCents,
    this.deadline,
    this.createdAt = '',
    this.cadence = 'NONE',
    this.periodAmountCents,
    this.durationPeriods,
    this.remindWeekday,
    this.remindDay,
    this.remindTime,
  });

  final String id;
  final String name;
  final int targetCents;
  final int savedCents;

  /// 目标截止日期，格式 YYYY-MM-DD；为空表示不设期限。
  final String? deadline;
  final String createdAt;

  /// 定期攒钱：NONE / WEEKLY / MONTHLY。
  final String cadence;
  final int? periodAmountCents;
  final int? durationPeriods;
  final int? remindWeekday; // 1=周一 … 7=周日
  final int? remindDay; // 1–28
  final String? remindTime; // HH:MM

  double get progress {
    if (targetCents <= 0) return 0;
    final value = savedCents / targetCents;
    return value.clamp(0.0, 1.0).toDouble();
  }

  int get remainingCents => targetCents - savedCents > 0 ? targetCents - savedCents : 0;

  bool get isCompleted => targetCents > 0 && savedCents >= targetCents;

  bool get hasCadence => (cadence == 'WEEKLY' || cadence == 'MONTHLY') && (periodAmountCents ?? 0) > 0;

  static const _weekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  String get cadenceUnitLabel {
    if (cadence == 'WEEKLY') return '每周${_weekdayNames[((remindWeekday ?? 1) - 1).clamp(0, 6)].substring(1)}';
    if (cadence == 'MONTHLY') return '每月${remindDay ?? 1}号';
    return '不定期';
  }

  String get scheduleLabel {
    if (!hasCadence) return '';
    final cents = periodAmountCents ?? 0;
    final amount = (cents / 100).toStringAsFixed(cents % 100 == 0 ? 0 : 2);
    var text = '$cadenceUnitLabel · ¥$amount';
    if ((durationPeriods ?? 0) > 0) text += ' × $durationPeriods 期';
    if ((remindTime ?? '').isNotEmpty) text += ' · ${remindTime ?? ''} 提醒';
    return text;
  }

  int get suggestedPeriodCents {
    final period = periodAmountCents ?? 0;
    if (period <= 0) return 0;
    if (remainingCents <= 0) return period;
    return period < remainingCents ? period : remainingCents;
  }

  /// 下一次提醒日期（仅按日期粒度；今天正好是提醒日时返回今天）。
  DateTime? nextRemind(DateTime today) {
    if (!hasCadence) return null;
    final base = DateTime(today.year, today.month, today.day);
    if (cadence == 'WEEKLY') {
      final target = ((remindWeekday ?? 1) - 1).clamp(0, 6) + 1;
      var diff = (target - base.weekday) % 7;
      if (diff < 0) diff += 7;
      return base.add(Duration(days: diff));
    }
    final day = (remindDay ?? 1).clamp(1, 28);
    if (base.day == day) return base;
    if (base.day < day) return DateTime(base.year, base.month, day);
    final nextMonth = DateTime(base.year, base.month + 1, 1);
    return DateTime(nextMonth.year, nextMonth.month, day);
  }

  /// 距离截止日期的天数；没有截止日期返回 null。
  int? daysLeft(DateTime today) {
    final d = deadline;
    if (d == null || d.isEmpty) return null;
    final parsed = DateTime.tryParse('${d}T00:00:00');
    if (parsed == null) return null;
    final start = DateTime(today.year, today.month, today.day);
    return parsed.difference(start).inDays;
  }

  SavingsPlan copyWith({
    String? name,
    int? targetCents,
    int? savedCents,
    String? deadline,
    bool clearDeadline = false,
    String? cadence,
    int? periodAmountCents,
    int? durationPeriods,
    int? remindWeekday,
    int? remindDay,
    String? remindTime,
    bool clearSchedule = false,
  }) {
    return SavingsPlan(
      id: id,
      name: name ?? this.name,
      targetCents: targetCents ?? this.targetCents,
      savedCents: savedCents ?? this.savedCents,
      deadline: clearDeadline ? null : (deadline ?? this.deadline),
      createdAt: createdAt,
      cadence: clearSchedule ? 'NONE' : (cadence ?? this.cadence),
      periodAmountCents: clearSchedule ? null : (periodAmountCents ?? this.periodAmountCents),
      durationPeriods: clearSchedule ? null : (durationPeriods ?? this.durationPeriods),
      remindWeekday: clearSchedule ? null : (remindWeekday ?? this.remindWeekday),
      remindDay: clearSchedule ? null : (remindDay ?? this.remindDay),
      remindTime: clearSchedule ? null : (remindTime ?? this.remindTime),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'targetCents': targetCents,
        'savedCents': savedCents,
        if (deadline != null) 'deadline': deadline,
        'createdAt': createdAt,
        'cadence': cadence,
        if (periodAmountCents != null) 'periodAmountCents': periodAmountCents,
        if (durationPeriods != null) 'durationPeriods': durationPeriods,
        if (remindWeekday != null) 'remindWeekday': remindWeekday,
        if (remindDay != null) 'remindDay': remindDay,
        if (remindTime != null) 'remindTime': remindTime,
      };

  factory SavingsPlan.fromJson(Map<String, dynamic> json) {
    return SavingsPlan(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      targetCents: (json['targetCents'] as num?)?.toInt() ?? 0,
      savedCents: (json['savedCents'] as num?)?.toInt() ?? 0,
      deadline: json['deadline']?.toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
      cadence: (json['cadence'] ?? 'NONE').toString(),
      periodAmountCents: (json['periodAmountCents'] as num?)?.toInt(),
      durationPeriods: (json['durationPeriods'] as num?)?.toInt(),
      remindWeekday: (json['remindWeekday'] as num?)?.toInt(),
      remindDay: (json['remindDay'] as num?)?.toInt(),
      remindTime: json['remindTime']?.toString(),
    );
  }
}

class SavingsPlanStore {
  static const _key = 'eryue_savings_plans_v1';

  static Future<List<SavingsPlan>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<Map>().map((e) => SavingsPlan.fromJson(e.cast<String, dynamic>())).where((p) => p.id.isNotEmpty && p.name.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(List<SavingsPlan> plans) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(plans.map((p) => p.toJson()).toList()));
  }
}
