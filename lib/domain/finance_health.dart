import 'dart:math' as math;

/// FH-v1 四维财务健康评分（与后端 services/finance_health.py 完全同口径）。
class FhDimension {
  const FhDimension({
    required this.key,
    required this.label,
    required this.available,
    required this.weight,
    required this.score,
    required this.rawValue,
    required this.displayValue,
    required this.target,
    required this.explanation,
  });

  final String key;
  final String label;
  final bool available;
  final int weight;
  final double? score;
  final double? rawValue;
  final String displayValue;
  final String target;
  final String explanation;
}

class FhProfile {
  const FhProfile({required this.key, required this.label, required this.summary});
  final String key;
  final String label;
  final String summary;
}

class FinancialHealthResult {
  const FinancialHealthResult({
    required this.month,
    required this.status,
    required this.score,
    required this.grade,
    required this.gradeLabel,
    required this.formulaVersion,
    required this.profile,
    required this.dimensions,
    required this.suggestions,
    required this.missingDimensions,
  });

  final String month;
  final String status; // OK / INSUFFICIENT_DATA
  final int? score;
  final String grade;
  final String gradeLabel;
  final String formulaVersion;
  final FhProfile profile;
  final List<FhDimension> dimensions;
  final List<String> suggestions;
  final List<String> missingDimensions;

  bool get hasData => status == 'OK';
}

class FinancialHealthCalculator {
  static const formulaVersion = 'fh-v1';
  static const dimensionOrder = [
    'SAVINGS_RATE',
    'BUDGET_CONTROL',
    'EMERGENCY_FUND',
    'SPENDING_PACE',
  ];
  static const dimensionLabels = {
    'SAVINGS_RATE': '储蓄力',
    'BUDGET_CONTROL': '预算控制',
    'EMERGENCY_FUND': '安全垫',
    'SPENDING_PACE': '消费节奏',
  };
  static const dimensionWeights = {
    'SAVINGS_RATE': 35,
    'BUDGET_CONTROL': 25,
    'EMERGENCY_FUND': 20,
    'SPENDING_PACE': 20,
  };
  static const missingShortLabels = {
    'SAVINGS_RATE': '收入',
    'BUDGET_CONTROL': '预算',
    'EMERGENCY_FUND': '安全垫',
    'SPENDING_PACE': '消费节奏',
  };
  static const profileLabels = {
    'SAVER': '攒钱派',
    'PLANNER': '计划派',
    'STEADY': '稳健派',
    'PACER': '节奏派',
    'UNKNOWN': '探索中',
  };
  static const profileSummaries = {
    'SAVER': '每月都能留下结余，继续保持。',
    'PLANNER': '预算执行得不错，继续保持计划消费。',
    'STEADY': '流动资金比较充足，抗风险能力不错。',
    'PACER': '本月消费节奏控制得不错。',
    'UNKNOWN': '再记几笔，就能看出你的财务画像。',
  };

  static double clamp(double v, double lo, double hi) => math.max(lo, math.min(hi, v));
  static double round1(double v) => (v * 10).round() / 10;
  static double round4(double v) => (v * 10000).round() / 10000;
  static int halfUpInt(double v) => v.round();

  /// Python round() 使用银行家舍入，这里用于复制后端解释文案中的平均支出取整。
  static int pyRound(num value) {
    final x = value.toDouble();
    final floor = x.floor();
    final diff = x - floor;
    if ((diff - 0.5).abs() < 1e-9) {
      return floor.isEven ? floor : floor + 1;
    }
    return x.round();
  }

  static String fmtYuan(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    final whole = abs ~/ 100;
    final frac = abs % 100;
    if (frac == 0) return '$sign$whole';
    return '$sign$whole.${frac.toString().padLeft(2, '0')}'.replaceFirst(RegExp(r'0+$'), '');
  }

  static String fmtPct(double ratio) => '${(ratio * 100).toStringAsFixed(1)}%';
  static String fmtPctShort(double ratio) => '${(ratio * 100).toStringAsFixed(1)}%'.replaceAll('.0%', '%');

  static (String, String) gradeFor(int score) {
    if (score >= 85) return ('A', '稳健');
    if (score >= 70) return ('B', '良好');
    if (score >= 55) return ('C', '需关注');
    return ('D', '待改善');
  }

  static FhDimension _dim(
    String key, {
    required double? score,
    required double? raw,
    required String display,
    required String target,
    required String explanation,
  }) {
    return FhDimension(
      key: key,
      label: dimensionLabels[key]!,
      available: score != null,
      weight: dimensionWeights[key]!,
      score: score == null ? null : round1(score),
      rawValue: raw,
      displayValue: display,
      target: target,
      explanation: explanation,
    );
  }

  static FinancialHealthResult compute({
    required String month,
    required int incomeCents,
    required int expenseCents,
    required int? budgetCents,
    required int liquidAssetsCents,
    required Map<String, int> priorExpenses,
  }) {
    final dims = <String, FhDimension>{};

    // 1) 储蓄力（35）
    if (incomeCents > 0) {
      final rate = (incomeCents - expenseCents) / incomeCents;
      final score = clamp(rate / 0.30, 0.0, 1.0) * 100.0;
      final saved = incomeCents - expenseCents;
      final explanation = saved >= 0
          ? '本月收入 ${fmtYuan(incomeCents)} 元，支出 ${fmtYuan(expenseCents)} 元，存下 ${fmtYuan(saved)} 元。'
          : '本月收入 ${fmtYuan(incomeCents)} 元，支出 ${fmtYuan(expenseCents)} 元，超支 ${fmtYuan(-saved)} 元。';
      dims['SAVINGS_RATE'] = _dim(
        'SAVINGS_RATE',
        score: score,
        raw: round4(rate),
        display: fmtPct(rate),
        target: '≥ 30%',
        explanation: explanation,
      );
    } else {
      dims['SAVINGS_RATE'] = _dim(
        'SAVINGS_RATE',
        score: null,
        raw: null,
        display: '无收入记录',
        target: '≥ 30%',
        explanation: '本月还没有收入记录，无法计算储蓄力。',
      );
    }

    // 2) 预算控制（25）
    if (budgetCents != null && budgetCents > 0) {
      final usage = expenseCents / budgetCents;
      double score;
      if (usage <= 0.80) {
        score = 100.0;
      } else if (usage <= 1.0) {
        score = 100.0 - (usage - 0.80) / 0.20 * 30.0;
      } else if (usage <= 1.2) {
        score = 70.0 - (usage - 1.0) / 0.20 * 50.0;
      } else {
        score = 0.0;
      }
      final over = math.max(0, expenseCents - budgetCents);
      final explanation = over > 0
          ? '总预算 ${fmtYuan(budgetCents)} 元，已用 ${fmtYuan(expenseCents)} 元，超支 ${fmtYuan(over)} 元。'
          : '总预算 ${fmtYuan(budgetCents)} 元，已用 ${fmtYuan(expenseCents)} 元。';
      dims['BUDGET_CONTROL'] = _dim(
        'BUDGET_CONTROL',
        score: score,
        raw: round4(usage),
        display: fmtPctShort(usage),
        target: '≤ 80% 最理想',
        explanation: explanation,
      );
    } else {
      dims['BUDGET_CONTROL'] = _dim(
        'BUDGET_CONTROL',
        score: null,
        raw: null,
        display: '未设置预算',
        target: '≤ 80% 最理想',
        explanation: '还没有设置本月总预算。',
      );
    }

    // 3) 安全垫（20）与 4) 消费节奏（20）
    final dataMonths = priorExpenses.keys.toList()..sort();
    double? avg3;
    if (dataMonths.isNotEmpty) {
      avg3 = dataMonths.map((m) => priorExpenses[m]!).reduce((a, b) => a + b) / dataMonths.length;
    }

    if (avg3 != null && avg3 > 0) {
      final liquid = math.max(0, liquidAssetsCents);
      final months = liquid / avg3;
      final score = clamp(months / 6.0, 0.0, 1.0) * 100.0;
      dims['EMERGENCY_FUND'] = _dim(
        'EMERGENCY_FUND',
        score: score,
        raw: round4(months),
        display: '${months.toStringAsFixed(1)} 个月',
        target: '6 个月',
        explanation:
            '流动资金 ${fmtYuan(liquid)} 元，近 3 个月月均支出 ${fmtYuan(pyRound(avg3))} 元。',
      );

      final paceRatio = expenseCents / avg3;
      double paceScore;
      if (paceRatio <= 1.0) {
        paceScore = 100.0;
      } else if (paceRatio < 1.5) {
        paceScore = (1.5 - paceRatio) / 0.5 * 100.0;
      } else {
        paceScore = 0.0;
      }
      dims['SPENDING_PACE'] = _dim(
        'SPENDING_PACE',
        score: paceScore,
        raw: round4(paceRatio),
        display: '${paceRatio.toStringAsFixed(2)} 倍',
        target: '≤ 1.0 倍近 3 月均值',
        explanation:
            '本月支出 ${fmtYuan(expenseCents)} 元，是近 3 个月月均 ${fmtYuan(pyRound(avg3))} 元的 ${paceRatio.toStringAsFixed(2)} 倍。',
      );
    } else {
      dims['EMERGENCY_FUND'] = _dim(
        'EMERGENCY_FUND',
        score: null,
        raw: null,
        display: '缺少历史支出',
        target: '6 个月',
        explanation: '近 3 个月还没有支出记录。',
      );
      dims['SPENDING_PACE'] = _dim(
        'SPENDING_PACE',
        score: null,
        raw: null,
        display: '缺少历史支出',
        target: '≤ 1.0 倍近 3 月均值',
        explanation: '近 3 个月还没有支出记录。',
      );
    }

    final available = dimensionOrder.where((k) => dims[k]!.score != null).toList();
    final missing = dimensionOrder.where((k) => dims[k]!.score == null).toList();
    final dimensionList = dimensionOrder.map((k) => dims[k]!).toList();

    if (available.length < 2) {
      final missingLabels = missing.map((k) => missingShortLabels[k]!).join('」「');
      final suggestion = missingLabels.isNotEmpty
          ? '还差「$missingLabels」数据，补齐后就能算出完整分数。'
          : '当前可计算维度不足 2 个，先补上收入和预算记录，下月再看趋势。';
      return FinancialHealthResult(
        month: month,
        status: 'INSUFFICIENT_DATA',
        score: null,
        grade: 'INSUFFICIENT_DATA',
        gradeLabel: '数据不足',
        formulaVersion: formulaVersion,
        profile: FhProfile(
          key: 'UNKNOWN',
          label: profileLabels['UNKNOWN']!,
          summary: profileSummaries['UNKNOWN']!,
        ),
        dimensions: dimensionList,
        suggestions: [suggestion],
        missingDimensions: missing,
      );
    }

    final totalWeight = available.fold<int>(0, (sum, k) => sum + dimensionWeights[k]!);
    final weighted = available.fold<double>(
          0.0,
          (sum, k) => sum + dims[k]!.score! * dimensionWeights[k]!,
        ) /
        totalWeight;
    final score = halfUpInt(weighted);
    final (grade, gradeLabel) = gradeFor(score);

    // 画像：最高分维度，并列时按维度顺序优先。
    var bestKey = available.first;
    for (final k in available.skip(1)) {
      final better = dims[k]!.score! > dims[bestKey]!.score!;
      if (better) bestKey = k;
    }
    final profileKey = const {
      'SAVINGS_RATE': 'SAVER',
      'BUDGET_CONTROL': 'PLANNER',
      'EMERGENCY_FUND': 'STEADY',
      'SPENDING_PACE': 'PACER',
    }[bestKey]!;

    final suggestions = <String>[];
    final savings = dims['SAVINGS_RATE']!;
    if (savings.score != null && savings.score! < 60) {
      suggestions.add(
        '本月结余率 ${fmtPct(savings.rawValue!)}，可先把收入的 10%–20% 单独存起来，再安排非必要开销。',
      );
    }
    final budget = dims['BUDGET_CONTROL']!;
    if (budget.score != null && budgetCents != null && expenseCents > budgetCents) {
      suggestions.add(
        '本月已超出预算 ${fmtYuan(expenseCents - budgetCents)} 元，接下来优先压缩可延后的消费，并检查预算是否需要调整。',
      );
    }
    final emergency = dims['EMERGENCY_FUND']!;
    if (emergency.score != null && avg3 != null && emergency.rawValue! < 3) {
      final target3 = pyRound(avg3 * 3);
      suggestions.add(
        '流动资金已覆盖 ${emergency.rawValue!.toStringAsFixed(1)} 个月支出，建议先补到 3 个月支出（约 ${fmtYuan(target3)} 元）。',
      );
    }
    final pace = dims['SPENDING_PACE']!;
    if (pace.score != null && avg3 != null && pace.rawValue! > 1.2) {
      suggestions.add(
        '本月支出是近 3 个月均值的 ${pace.rawValue!.toStringAsFixed(2)} 倍，看看哪几笔大额支出可以缓一缓。',
      );
    }
    if (suggestions.length < 3 &&
        budget.score != null &&
        budgetCents != null &&
        budgetCents > 0 &&
        expenseCents / budgetCents > 0.8 &&
        expenseCents / budgetCents <= 1.0) {
      final used = fmtPct(expenseCents / budgetCents);
      final remain = fmtYuan(math.max(0, budgetCents - expenseCents));
      suggestions.add('本月预算已使用 $used，剩余 $remain 元，建议优先安排必要开销。');
    }
    if (suggestions.isEmpty) {
      suggestions.add('本月收支与预算节奏较稳，继续保持当前储蓄与消费安排。');
    }

    return FinancialHealthResult(
      month: month,
      status: 'OK',
      score: score,
      grade: grade,
      gradeLabel: gradeLabel,
      formulaVersion: formulaVersion,
      profile: FhProfile(
        key: profileKey,
        label: profileLabels[profileKey]!,
        summary: profileSummaries[profileKey]!,
      ),
      dimensions: dimensionList,
      suggestions: suggestions.take(3).toList(),
      missingDimensions: missing,
    );
  }
}
