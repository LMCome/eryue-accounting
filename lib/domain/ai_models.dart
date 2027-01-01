class AiMemoryItem {
  const AiMemoryItem({
    required this.id,
    required this.content,
    required this.kind,
    required this.source,
    required this.enabled,
    required this.createdAt,
  });

  final String id;
  final String content;
  final String kind;
  final String source;
  final bool enabled;
  final String createdAt;

  factory AiMemoryItem.fromJson(Map<String, dynamic> json) => AiMemoryItem(
        id: json['id']?.toString() ?? '',
        content: json['content']?.toString() ?? '',
        kind: json['kind']?.toString() ?? 'FACT',
        source: json['source']?.toString() ?? 'USER',
        enabled: json['enabled'] == true,
        createdAt: json['createdAt']?.toString() ?? '',
      );

  String get kindLabel => switch (kind) {
        'PREFERENCE' => '偏好',
        'HABIT' => '习惯',
        'GOAL' => '目标',
        _ => '事实',
      };
}

class FollowupItem {
  const FollowupItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.priority,
    required this.action,
    required this.actionData,
    required this.status,
  });

  final String id;
  final String kind;
  final String title;
  final String body;
  final String priority;
  final String action;
  final Map<String, dynamic> actionData;
  final String status;

  bool get isHigh => priority == 'HIGH';

  factory FollowupItem.fromJson(Map<String, dynamic> json) => FollowupItem(
        id: json['id']?.toString() ?? '',
        kind: json['kind']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        body: json['body']?.toString() ?? '',
        priority: json['priority']?.toString() ?? 'NORMAL',
        action: json['action']?.toString() ?? '',
        actionData: Map<String, dynamic>.from(json['actionData'] as Map? ?? const {}),
        status: json['status']?.toString() ?? 'OPEN',
      );
}

class FollowupSummary {
  const FollowupSummary({required this.openCount, required this.highCount, this.top});

  final int openCount;
  final int highCount;
  final FollowupItem? top;

  factory FollowupSummary.fromJson(Map<String, dynamic> json) => FollowupSummary(
        openCount: (json['openCount'] as num?)?.toInt() ?? 0,
        highCount: (json['highCount'] as num?)?.toInt() ?? 0,
        top: json['top'] is Map ? FollowupItem.fromJson(Map<String, dynamic>.from(json['top'] as Map)) : null,
      );
}

class HealthV2Dimension {
  const HealthV2Dimension({
    required this.key,
    required this.label,
    required this.weight,
    required this.available,
    required this.score,
    required this.displayValue,
    required this.target,
    required this.explanation,
  });

  final String key;
  final String label;
  final int weight;
  final bool available;
  final double? score;
  final String displayValue;
  final String target;
  final String explanation;

  factory HealthV2Dimension.fromJson(Map<String, dynamic> json) => HealthV2Dimension(
        key: json['key']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        weight: (json['weight'] as num?)?.toInt() ?? 0,
        available: json['available'] == true,
        score: (json['score'] as num?)?.toDouble(),
        displayValue: json['displayValue']?.toString() ?? '—',
        target: json['target']?.toString() ?? '',
        explanation: json['explanation']?.toString() ?? '',
      );
}

class HealthV2Action {
  const HealthV2Action({
    required this.kind,
    required this.title,
    required this.detail,
    required this.action,
    required this.label,
    required this.priority,
  });

  final String kind;
  final String title;
  final String detail;
  final String action;
  final String label;
  final String priority;

  factory HealthV2Action.fromJson(Map<String, dynamic> json) => HealthV2Action(
        kind: json['kind']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        detail: json['detail']?.toString() ?? '',
        action: json['action']?.toString() ?? '',
        label: json['label']?.toString() ?? '去处理',
        priority: json['priority']?.toString() ?? 'NORMAL',
      );
}

class HealthV2TrendPoint {
  const HealthV2TrendPoint({required this.weekStart, required this.score, required this.grade});

  final String weekStart;
  final int? score;
  final String? grade;

  factory HealthV2TrendPoint.fromJson(Map<String, dynamic> json) => HealthV2TrendPoint(
        weekStart: json['weekStart']?.toString() ?? '',
        score: (json['score'] as num?)?.toInt(),
        grade: json['grade']?.toString(),
      );
}

class HealthV2Data {
  const HealthV2Data({
    required this.month,
    required this.status,
    required this.score,
    required this.grade,
    required this.gradeLabel,
    required this.warning,
    required this.formulaVersion,
    required this.dimensions,
    required this.unlockedDimensions,
    required this.totalDimensions,
    required this.unlockText,
    required this.actions,
    required this.trend,
    required this.weekStart,
    required this.weekEnd,
  });

  final String month;
  final String status;
  final int score;
  final String grade;
  final String gradeLabel;
  final bool warning;
  final String formulaVersion;
  final List<HealthV2Dimension> dimensions;
  final int unlockedDimensions;
  final int totalDimensions;
  final String unlockText;
  final List<HealthV2Action> actions;
  final List<HealthV2TrendPoint> trend;
  final String weekStart;
  final String weekEnd;

  bool get hasData => status == 'OK';
  List<HealthV2Dimension> get availableDimensions => dimensions.where((d) => d.available && d.score != null).toList();

  factory HealthV2Data.fromJson(Map<String, dynamic> json) => HealthV2Data(
        month: json['month']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        score: (json['score'] as num?)?.toInt() ?? 0,
        grade: json['grade']?.toString() ?? 'C',
        gradeLabel: json['gradeLabel']?.toString() ?? '',
        warning: json['warning'] == true,
        formulaVersion: json['formulaVersion']?.toString() ?? '',
        dimensions: ((json['dimensions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => HealthV2Dimension.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        unlockedDimensions: (json['unlockedDimensions'] as num?)?.toInt() ?? 0,
        totalDimensions: (json['totalDimensions'] as num?)?.toInt() ?? 5,
        unlockText: json['unlockText']?.toString() ?? '',
        actions: ((json['actions'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => HealthV2Action.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        trend: ((json['trend'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => HealthV2TrendPoint.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        weekStart: json['weekStart']?.toString() ?? '',
        weekEnd: json['weekEnd']?.toString() ?? '',
      );
}
