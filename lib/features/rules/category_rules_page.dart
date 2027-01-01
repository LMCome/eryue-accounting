import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/category_rules.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';

const _uuid = Uuid();

class CategoryRulesPage extends ConsumerStatefulWidget {
  const CategoryRulesPage({super.key});

  @override
  ConsumerState<CategoryRulesPage> createState() => _CategoryRulesPageState();
}

class _CategoryRulesPageState extends ConsumerState<CategoryRulesPage> {
  List<CategoryRule>? _rules;
  RetroBatch? _lastRetro;
  bool _loadingStarted = false;
  bool _applying = false;
  bool _undoing = false;

  void _ensureLoaded(List<CategoryRecord> categories) {
    if (_loadingStarted || categories.isEmpty) return;
    _loadingStarted = true;
    Future.microtask(() async {
      final rules = await CategoryRulesStore.loadOrSeed(categories);
      final lastRetro = await CategoryRulesStore.loadLastRetro();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _lastRetro = lastRetro;
      });
    });
  }

  Future<void> _openEditor({
    required List<CategoryRecord> categories,
    CategoryRule? editing,
  }) async {
    final result = await showModalBottomSheet<CategoryRule>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RuleEditorSheet(categories: categories, editing: editing),
    );
    if (result == null || !mounted) return;
    final current = List<CategoryRule>.from(_rules ?? const []);
    final idx = current.indexWhere((r) => r.id == result.id);
    if (idx >= 0) {
      current[idx] = result;
    } else {
      current.add(result);
    }
    await CategoryRulesStore.save(current);
    if (!mounted) return;
    setState(() => _rules = current);
  }

  Future<void> _deleteRule(CategoryRule rule) async {
    final current = List<CategoryRule>.from(_rules ?? const [])..removeWhere((r) => r.id == rule.id);
    await CategoryRulesStore.save(current);
    if (!mounted) return;
    setState(() => _rules = current);
  }

  Future<void> _resetPresets(List<CategoryRecord> categories) async {
    final ok = await confirmDialog(
      context,
      title: '恢复预设规则？',
      message: '会替换当前全部规则为常用商家预设。',
      confirmText: '恢复预设',
    );
    if (!ok || !mounted) return;
    final rules = await CategoryRulesStore.resetToPresets(categories);
    if (!mounted) return;
    setState(() => _rules = rules);
    showAppSnack(context, '已恢复 ${rules.length} 条预设规则');
  }

  Future<void> _applyRetroactive(List<RuleHit> hits) async {
    if (hits.isEmpty || _applying) return;
    final ok = await confirmDialog(
      context,
      title: '应用到历史账单？',
      message: '将按规则更新 ${hits.length} 笔账单的分类，原金额、账户和时间保持不变。',
      confirmText: '更新 ${hits.length} 笔',
    );
    if (!ok || !mounted) return;
    setState(() => _applying = true);
    final repo = ref.read(repositoryProvider);
    var done = 0;
    final entries = <RetroEntry>[];
    try {
      for (final hit in hits) {
        final tx = hit.tx;
        await repo.saveTransaction(
          id: tx.id,
          type: tx.type,
          amountCents: tx.amountCents,
          accountId: tx.accountId,
          toAccountId: tx.toAccountId,
          categoryId: hit.categoryId,
          tagIds: decodeTagIds(tx.tagIdsJson),
          occurredLocal: localTimeOfOccurred(tx.occurredAt),
          occurredAt: tx.occurredAt,
          note: tx.note,
          merchant: tx.merchant,
          source: tx.source,
          createdAt: tx.createdAt,
        );
        entries.add(RetroEntry(txId: tx.id, beforeCategoryId: tx.categoryId, afterCategoryId: hit.categoryId, keyword: hit.rule.keyword));
        done++;
      }
      final batch = RetroBatch(atMs: DateTime.now().millisecondsSinceEpoch, entries: entries);
      await CategoryRulesStore.saveLastRetro(batch);
      if (!mounted) return;
      setState(() {
        _applying = false;
        _lastRetro = batch;
      });
      showAppSnack(context, '已更新 $done 笔账单分类，可撤销');
    } catch (e) {
      if (!mounted) return;
      setState(() => _applying = false);
      showAppSnack(context, '更新到第 ${done + 1} 笔时失败：$e', error: true);
    }
  }

  Future<void> _undoLastRetro(List<CategoryRecord> categories, List<TxRecord> transactions) async {
    final batch = _lastRetro;
    if (batch == null || batch.entries.isEmpty || _undoing) return;
    final ok = await confirmDialog(
      context,
      title: '撤销上次回溯？',
      message: '会把上次批量修改的 ${batch.entries.length} 笔账单恢复成原来的分类，规则本身保留。',
      confirmText: '恢复原分类',
    );
    if (!ok || !mounted) return;
    setState(() => _undoing = true);
    final repo = ref.read(repositoryProvider);
    final byId = {for (final tx in transactions) tx.id: tx};
    final validCategoryIds = {for (final c in categories) if (c.deletedAt == null) c.id};
    var restored = 0;
    var skipped = 0;
    try {
      for (final entry in batch.entries) {
        final tx = byId[entry.txId];
        if (tx == null || tx.deletedAt != null) {
          skipped++;
          continue;
        }
        final before = entry.beforeCategoryId;
        if (before != null && before.isNotEmpty && !validCategoryIds.contains(before)) {
          skipped++;
          continue;
        }
        if (tx.categoryId == before) continue;
        await repo.saveTransaction(
          id: tx.id,
          type: tx.type,
          amountCents: tx.amountCents,
          accountId: tx.accountId,
          toAccountId: tx.toAccountId,
          categoryId: before == null || before.isEmpty ? null : before,
          tagIds: decodeTagIds(tx.tagIdsJson),
          occurredLocal: localTimeOfOccurred(tx.occurredAt),
          occurredAt: tx.occurredAt,
          note: tx.note,
          merchant: tx.merchant,
          source: tx.source,
          createdAt: tx.createdAt,
        );
        restored++;
      }
      await CategoryRulesStore.clearLastRetro();
      if (!mounted) return;
      setState(() {
        _undoing = false;
        _lastRetro = null;
      });
      showAppSnack(context, skipped > 0 ? '已恢复 $restored 笔，$skipped 笔已不存在或被改动跳过' : '已恢复 $restored 笔账单的原分类');
    } catch (e) {
      if (!mounted) return;
      setState(() => _undoing = false);
      showAppSnack(context, '撤销失败：$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(ledgerDataProvider);
    final data = asyncData.valueOrNull;
    if (data != null) _ensureLoaded(data.categories);
    final rules = _rules;
    final categories = data?.categories ?? const <CategoryRecord>[];
    final hits = data == null || rules == null
        ? const <RuleHit>[]
        : CategoryRuleEngine.previewRetroactive(
            rules: rules,
            categories: categories,
            transactions: data.transactions,
          );
    final categoryById = {for (final c in categories) c.id: c};
    final perRuleHits = <String, int>{};
    for (final hit in hits) {
      perRuleHits[hit.rule.id] = (perRuleHits[hit.rule.id] ?? 0) + 1;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('自动分类规则'),
        actions: [
          IconButton(
            tooltip: '恢复预设',
            onPressed: categories.isEmpty ? null : () => _resetPresets(categories),
            icon: const Icon(Icons.restore_rounded),
          ),
        ],
      ),
      body: rules == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
              children: [
                _RetroCard(
                  count: hits.length,
                  busy: _applying,
                  previewHits: hits.take(4).toList(),
                  categoryName: {for (final c in categories) c.id: c.name},
                  undoCount: _lastRetro?.entries.length ?? 0,
                  undoing: _undoing,
                  onUndo: _lastRetro == null ? null : () => _undoLastRetro(categories, data?.transactions ?? const []),
                  onApply: hits.isEmpty ? null : () => _applyRetroactive(hits),
                ),
                const SizedBox(height: 20),
                SectionHeader(
                  title: '规则 ${rules.length} 条',
                  actionLabel: '新建',
                  onAction: categories.isEmpty ? null : () => _openEditor(categories: categories),
                ),
                if (rules.isEmpty)
                  AppEmptyState(
                    icon: Icons.auto_fix_high_rounded,
                    title: '还没有规则',
                    actionLabel: '新建规则',
                    onAction: () => _openEditor(categories: categories),
                    compact: true,
                  )
                else
                  SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < rules.length; i++) ...[
                          _RuleTile(
                            rule: rules[i],
                            category: categoryById[rules[i].categoryId],
                            hitCount: perRuleHits[rules[i].id] ?? 0,
                            onTap: () => _openEditor(categories: categories, editing: rules[i]),
                            onDelete: () => _deleteRule(rules[i]),
                          ),
                          if (i != rules.length - 1)
                            Divider(
                              indent: 62,
                              height: 1,
                              color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
                            ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _RetroCard extends StatelessWidget {
  const _RetroCard({
    required this.count,
    required this.busy,
    required this.previewHits,
    required this.categoryName,
    required this.undoCount,
    required this.undoing,
    this.onApply,
    this.onUndo,
  });
  final int count;
  final bool busy;
  final List<RuleHit> previewHits;
  final Map<String, String> categoryName;
  final int undoCount;
  final bool undoing;
  final VoidCallback? onApply;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : AppColors.ink;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF3B3320), const Color(0xFF2A2540)] : [AppColors.lemon, const Color(0xFFFFC84D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          if (!dark)
            BoxShadow(
              color: const Color(0xFFF0A21C).withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: dark ? Colors.white.withValues(alpha: 0.12) : AppColors.ink,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: const Icon(Icons.history_rounded, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '历史账单回溯',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: ink.withValues(alpha: 0.68),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      count > 0 ? '$count 笔可归类' : '已全部归类',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                        color: ink,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: busy ? null : onApply,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  backgroundColor: dark ? AppColors.lemon : AppColors.ink,
                  foregroundColor: dark ? AppColors.ink : Colors.white,
                ),
                child: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('一键应用'),
              ),
            ],
          ),
          if (previewHits.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(
                color: (dark ? Colors.white : Colors.white).withValues(alpha: dark ? 0.08 : 0.48),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  for (final hit in previewHits)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${hit.tx.occurredDate.length >= 10 ? hit.tx.occurredDate.substring(5) : hit.tx.occurredDate}  ${hit.tx.merchant.isNotEmpty ? hit.tx.merchant : (hit.tx.note.isNotEmpty ? hit.tx.note : '未填写商户')}  ¥${formatYuan(hit.tx.amountCents)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${categoryName[hit.tx.categoryId] ?? '未分类'} → ${categoryName[hit.categoryId] ?? '未知'}',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: ink.withValues(alpha: 0.75)),
                          ),
                        ],
                      ),
                    ),
                  if (count > previewHits.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('还有 ${count - previewHits.length} 笔…', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: ink.withValues(alpha: 0.62))),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (undoCount > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                TextButton.icon(
                  onPressed: undoing ? null : onUndo,
                  style: TextButton.styleFrom(foregroundColor: ink, padding: const EdgeInsets.symmetric(horizontal: 6), visualDensity: VisualDensity.compact),
                  icon: undoing
                      ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: ink))
                      : const Icon(Icons.undo_rounded, size: 16),
                  label: Text('撤销上次回溯（$undoCount 笔）', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  const _RuleTile({
    required this.rule,
    required this.category,
    required this.hitCount,
    required this.onTap,
    required this.onDelete,
  });

  final CategoryRule rule;
  final CategoryRecord? category;
  final int hitCount;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = hexColor(category?.color);
    final typeLabel = switch (rule.type) {
      'EXPENSE' => '支出',
      'INCOME' => '收入',
      _ => '通用',
    };
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 9, 2, 9),
        child: Row(
          children: [
            IconAvatar(
              icon: categoryIconData(category?.icon, category?.name),
              color: color,
              size: 42,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rule.keyword,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '→ ${category?.name ?? '分类已删除'} · $typeLabel${hitCount > 0 ? ' · 命中 $hitCount 笔' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '删除',
              onPressed: onDelete,
              icon: Icon(Icons.close_rounded, size: 19, color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleEditorSheet extends StatefulWidget {
  const _RuleEditorSheet({required this.categories, this.editing});
  final List<CategoryRecord> categories;
  final CategoryRule? editing;

  @override
  State<_RuleEditorSheet> createState() => _RuleEditorSheetState();
}

class _RuleEditorSheetState extends State<_RuleEditorSheet> {
  late final TextEditingController _keyword;
  late String _type;
  String? _categoryId;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _keyword = TextEditingController(text: editing?.keyword ?? '');
    _type = editing?.type ?? 'EXPENSE';
    _categoryId = editing?.categoryId;
    final cat = _topCategories.where((c) => c.id == _categoryId).toList();
    if (_categoryId != null && cat.isEmpty) _categoryId = null;
  }

  List<CategoryRecord> get _topCategories {
    final all = widget.categories.where((c) => c.deletedAt == null);
    final filtered = _type == 'ANY' ? all.toList() : all.where((c) => c.type == _type).toList();
    final top = filtered.where((c) => c.parentId == null).toList();
    return top.isEmpty ? filtered : top;
  }

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  void _save() {
    final keyword = _keyword.text.trim();
    if (keyword.isEmpty) {
      showAppSnack(context, '请输入关键字', error: true);
      return;
    }
    final category = _topCategories.where((c) => c.id == _categoryId).firstOrNull;
    if (category == null) {
      showAppSnack(context, '请选择要归入的分类', error: true);
      return;
    }
    final existing = widget.editing;
    final rule = CategoryRule(
      id: existing?.id ?? _uuid.v4(),
      keyword: keyword,
      categoryId: category.id,
      type: _type,
      createdAtMs: existing?.createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    Navigator.of(context).pop(rule);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final categories = _topCategories;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 2, 20, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.editing == null ? '新建规则' : '编辑规则', style: theme.textTheme.titleLarge),
              const SizedBox(height: 14),
              TextField(
                controller: _keyword,
                autofocus: widget.editing == null,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  hintText: '商家或备注关键字，如 瑞幸、房租',
                  prefixIcon: Icon(Icons.key_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final item in const [
                    ('EXPENSE', '支出'),
                    ('INCOME', '收入'),
                    ('ANY', '通用'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(item.$2),
                        selected: _type == item.$1,
                        onSelected: (_) => setState(() {
                          _type = item.$1;
                          final allowed = _topCategories.any((c) => c.id == _categoryId);
                          if (!allowed) _categoryId = null;
                        }),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text('归入分类', style: theme.textTheme.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: categories.map((c) {
                  final selected = _categoryId == c.id;
                  final color = hexColor(c.color);
                  return ChoiceChip(
                    avatar: Icon(categoryIconData(c.icon, c.name), size: 16, color: selected ? scheme.onPrimary : color),
                    label: Text('${c.name}${_type == 'ANY' ? (c.type == 'INCOME' ? ' · 收' : ' · 支') : ''}'),
                    selected: selected,
                    onSelected: (_) => setState(() => _categoryId = c.id),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: _save, child: const Text('保存规则')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
