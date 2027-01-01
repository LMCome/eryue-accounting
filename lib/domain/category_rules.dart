import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../data/database.dart';

const String _rulesKey = 'eryue_category_rules_v1';
const String _seededKey = 'eryue_category_rules_preset_seeded_v1';
const String _lastRetroKey = 'eryue_category_rules_last_retro_v1';
const Uuid _uuid = Uuid();

class RetroEntry {
  const RetroEntry({required this.txId, required this.beforeCategoryId, required this.afterCategoryId, this.keyword = ''});
  final String txId;
  final String? beforeCategoryId;
  final String afterCategoryId;
  final String keyword;

  Map<String, dynamic> toJson() => {'txId': txId, 'beforeCategoryId': beforeCategoryId, 'afterCategoryId': afterCategoryId, 'keyword': keyword};
  factory RetroEntry.fromJson(Map<String, dynamic> j) => RetroEntry(
        txId: (j['txId'] ?? '').toString(),
        beforeCategoryId: j['beforeCategoryId']?.toString(),
        afterCategoryId: (j['afterCategoryId'] ?? '').toString(),
        keyword: (j['keyword'] ?? '').toString(),
      );
}

class RetroBatch {
  const RetroBatch({required this.atMs, required this.entries});
  final int atMs;
  final List<RetroEntry> entries;

  Map<String, dynamic> toJson() => {'atMs': atMs, 'entries': entries.map((e) => e.toJson()).toList()};
  factory RetroBatch.fromJson(Map<String, dynamic> j) => RetroBatch(
        atMs: (j['atMs'] as num?)?.toInt() ?? 0,
        entries: ((j['entries'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => RetroEntry.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.txId.isNotEmpty)
            .toList(),
      );
}

/// 一条“关键字 → 分类”的自动归类规则。
class CategoryRule {
  const CategoryRule({
    required this.id,
    required this.keyword,
    required this.categoryId,
    required this.type,
    required this.createdAtMs,
  });

  final String id;
  final String keyword;
  final String categoryId;

  /// EXPENSE / INCOME / ANY
  final String type;
  final int createdAtMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'keyword': keyword,
        'categoryId': categoryId,
        'type': type,
        'createdAtMs': createdAtMs,
      };

  factory CategoryRule.fromJson(Map<String, dynamic> json) => CategoryRule(
        id: json['id']?.toString() ?? _uuid.v4(),
        keyword: json['keyword']?.toString() ?? '',
        categoryId: json['categoryId']?.toString() ?? '',
        type: json['type']?.toString() ?? 'ANY',
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      );
}

class RuleHit {
  const RuleHit({required this.tx, required this.rule, required this.categoryId});
  final TxRecord tx;
  final CategoryRule rule;
  final String categoryId;
}

/// 常见商家/场景的预设词库，按当前账本已有分类名落成规则。
const Map<String, List<String>> presetRuleKeywords = {
  '餐饮': ['美团', '饿了么', '外卖', '沙县', '麦当劳', '肯德基', '食堂', '餐厅', '饭店', '拉面', '麻辣烫'],
  '饮品': ['瑞幸', '星巴克', '奶茶', '蜜雪', '茶百道', '霸王茶姬', '咖啡'],
  '超市便利': ['超市', '便利店', '罗森', '全家', '7-11', '盒马', '山姆', '大润发', '永辉'],
  '交通': ['地铁', '公交', '滴滴', '打车', '高德打车', '12306', '铁路', '加油', '充电桩', '哈啰'],
  '购物': ['淘宝', '天猫', '京东', '拼多多', '抖音商城', '优衣库', '商城'],
  '娱乐': ['电影', '影城', '游戏', 'steam', 'ktv', '爱奇艺', '腾讯视频', '哔哩哔哩', 'bilibili'],
  '房租/居住': ['房租', '物业', '房东'],
  '水电': ['电费', '水费', '燃气', '国家电网'],
  '通讯': ['话费', '中国移动', '中国联通', '中国电信'],
  '医疗': ['医院', '药店', '药房', '诊所', '挂号'],
  '学习': ['学费', '书店', '课程', '当当'],
  '工资': ['工资', '薪资', '代发'],
  '生活费': ['生活费'],
};

class CategoryRuleEngine {
  static String _normalize(String text) => text.trim().toLowerCase();

  static List<CategoryRule> presetRules(List<CategoryRecord> categories) {
    final out = <CategoryRule>[];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in presetRuleKeywords.entries) {
      CategoryRecord? match;
      for (final c in categories) {
        if (c.deletedAt != null) continue;
        if (c.name != entry.key) continue;
        if (c.parentId == null) {
          match = c;
          break;
        }
        match ??= c;
      }
      if (match == null) continue;
      for (final keyword in entry.value) {
        out.add(CategoryRule(
          id: _uuid.v4(),
          keyword: keyword,
          categoryId: match.id,
          type: match.type,
          createdAtMs: now,
        ));
      }
    }
    return out;
  }

  /// 返回命中的最佳规则：关键字越长越优先，同长度时精确匹配类型优先。
  static CategoryRule? match({
    required List<CategoryRule> rules,
    required List<CategoryRecord> categories,
    required String txType,
    required String merchant,
    required String note,
  }) {
    final haystack = '${_normalize(merchant)} ${_normalize(note)}'.trim();
    if (haystack.isEmpty) return null;
    final validCategories = <String, CategoryRecord>{
      for (final c in categories)
        if (c.deletedAt == null) c.id: c,
    };
    CategoryRule? best;
    var bestLen = -1;
    var bestTypeScore = -1;
    for (final rule in rules) {
      if (rule.type != 'ANY' && rule.type != txType) continue;
      final category = validCategories[rule.categoryId];
      if (category == null || category.type != txType) continue;
      final kw = _normalize(rule.keyword);
      if (kw.isEmpty || !haystack.contains(kw)) continue;
      final typeScore = rule.type == txType ? 1 : 0;
      if (kw.length > bestLen || (kw.length == bestLen && typeScore > bestTypeScore)) {
        best = rule;
        bestLen = kw.length;
        bestTypeScore = typeScore;
      }
    }
    return best;
  }

  /// 历史回溯预览：每笔账单只取最佳规则，且只列出会改变分类的记录。
  static List<RuleHit> previewRetroactive({
    required List<CategoryRule> rules,
    required List<CategoryRecord> categories,
    required List<TxRecord> transactions,
  }) {
    final hits = <RuleHit>[];
    for (final tx in transactions) {
      if (tx.deletedAt != null) continue;
      if (tx.type != 'EXPENSE' && tx.type != 'INCOME') continue;
      final rule = match(
        rules: rules,
        categories: categories,
        txType: tx.type,
        merchant: tx.merchant,
        note: tx.note,
      );
      if (rule == null) continue;
      if (tx.categoryId == rule.categoryId) continue;
      hits.add(RuleHit(tx: tx, rule: rule, categoryId: rule.categoryId));
    }
    hits.sort((a, b) => b.tx.occurredDate.compareTo(a.tx.occurredDate));
    return hits;
  }

  static int countHits({
    required List<CategoryRule> rules,
    required List<CategoryRecord> categories,
    required List<TxRecord> transactions,
  }) {
    return previewRetroactive(
      rules: rules,
      categories: categories,
      transactions: transactions,
    ).length;
  }
}

class CategoryRulesStore {
  static Future<List<CategoryRule>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_rulesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => CategoryRule.fromJson(Map<String, dynamic>.from(e)))
          .where((r) => r.keyword.trim().isNotEmpty && r.categoryId.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<CategoryRule> rules) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _rulesKey,
      jsonEncode(rules.map((r) => r.toJson()).toList(growable: false)),
    );
  }

  /// 首次使用时自动写入预设规则；只执行一次，用户之后删除不会反复灌回。
  static Future<List<CategoryRule>> loadOrSeed(List<CategoryRecord> categories) async {
    final prefs = await SharedPreferences.getInstance();
    final seeded = prefs.getBool(_seededKey) ?? false;
    var rules = await load();
    if (!seeded && categories.isNotEmpty) {
      final presets = CategoryRuleEngine.presetRules(categories);
      if (presets.isNotEmpty) {
        final existing = <String>{for (final r in rules) '${r.keyword.toLowerCase()}|${r.categoryId}'};
        for (final p in presets) {
          if (existing.add('${p.keyword.toLowerCase()}|${p.categoryId}')) {
            rules.add(p);
          }
        }
        await save(rules);
      }
      await prefs.setBool(_seededKey, true);
    }
    return rules;
  }

  static Future<List<CategoryRule>> resetToPresets(List<CategoryRecord> categories) async {
    final presets = CategoryRuleEngine.presetRules(categories);
    await save(presets);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_seededKey, true);
    return presets;
  }

  static Future<RetroBatch?> loadLastRetro() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastRetroKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final batch = RetroBatch.fromJson(Map<String, dynamic>.from(decoded));
      return batch.entries.isEmpty ? null : batch;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveLastRetro(RetroBatch batch) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastRetroKey, jsonEncode(batch.toJson()));
  }

  static Future<void> clearLastRetro() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastRetroKey);
  }
}
