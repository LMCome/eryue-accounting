import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/recurring.dart';
import '../../providers.dart';

const _uuid = Uuid();

class RecurringPage extends ConsumerStatefulWidget {
  const RecurringPage({super.key});

  @override
  ConsumerState<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends ConsumerState<RecurringPage> {
  List<RecurringRule>? _rules;

  @override
  void initState() {
    super.initState();
    Future.microtask(_reload);
  }

  Future<void> _reload() async {
    final rules = await RecurringStore.load();
    if (!mounted) return;
    setState(() => _rules = rules);
  }

  Future<void> _runDue({bool notify = false}) async {
    try {
      final result = await RecurringService.processDue(repo: ref.read(repositoryProvider));
      if (!mounted) return;
      if (result.generated > 0) {
        ref.invalidate(ledgerDataProvider);
        if (notify) showAppSnack(context, '已自动生成 ${result.generated} 笔周期账单');
        final rules = await RecurringStore.load();
        if (mounted) setState(() => _rules = rules);
      } else if (notify && result.skippedRules > 0) {
        showAppSnack(context, '有 ${result.skippedRules} 条规则的账户或分类不可用', error: true);
      }
    } catch (_) {
      // 页面预览或本地数据库暂不可用时静默跳过，下次进入或恢复前台会重试。
    }
  }

  Future<void> _openEditor({
    required List<AccountRecord> accounts,
    required List<CategoryRecord> categories,
    RecurringRule? editing,
  }) async {
    final result = await showModalBottomSheet<_RecurringEditorResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RecurringEditorSheet(
        accounts: accounts,
        categories: categories,
        editing: editing,
      ),
    );
    if (result == null || !mounted) return;
    if (result.deleted) {
      final rules = await RecurringStore.remove(editing!.id);
      if (!mounted) return;
      setState(() => _rules = rules);
      return;
    }
    final rule = result.rule;
    if (rule == null) return;
    final rules = await RecurringStore.upsert(rule);
    if (!mounted) return;
    setState(() => _rules = rules);
    await _runDue(notify: true);
  }

  Future<void> _toggle(RecurringRule rule, bool value) async {
    var next = rule;
    if (value && rule.nextDate.compareTo(formatYmd(DateTime.now())) < 0) {
      final adjusted = firstOccurrenceOnOrAfter(
        anchorDate: rule.startDate,
        frequency: rule.frequency,
        interval: rule.interval,
        today: DateTime.now(),
      );
      next = rule.copyWith(nextDate: adjusted);
    }
    final rules = await RecurringStore.upsert(next.copyWith(enabled: value));
    if (!mounted) return;
    setState(() => _rules = rules);
    if (value) await _runDue(notify: true);
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(ledgerDataProvider);
    final data = asyncData.valueOrNull;
    final rules = _rules;
    final accounts = data?.accounts.where((a) => !a.isArchived).toList() ?? const <AccountRecord>[];
    final categories = data?.categories.where((c) => c.deletedAt == null).toList() ?? const <CategoryRecord>[];
    final enabledRules = (rules ?? const <RecurringRule>[]).where((r) => r.enabled).toList()
      ..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    final nextRule = enabledRules.isEmpty ? null : enabledRules.first;

    return Scaffold(
      appBar: AppBar(
        title: const Text('周期记账'),
        actions: [
          IconButton(
            tooltip: '新建周期账单',
            onPressed: rules == null || accounts.isEmpty
                ? null
                : () => _openEditor(accounts: accounts, categories: categories),
            icon: const Icon(Icons.add_rounded, size: 26),
          ),
        ],
      ),
      body: rules == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
              children: [
                _RecurringBanner(
                  total: rules.length,
                  enabled: enabledRules.length,
                  nextRule: nextRule,
                  onCreate: accounts.isEmpty
                      ? null
                      : () => _openEditor(accounts: accounts, categories: categories),
                ),
                const SizedBox(height: 20),
                SectionHeader(
                  title: '全部规则 ${rules.length} 条',
                  actionLabel: '新建',
                  onAction: accounts.isEmpty
                      ? null
                      : () => _openEditor(accounts: accounts, categories: categories),
                ),
                if (rules.isEmpty)
                  AppEmptyState(
                    icon: Icons.event_repeat_rounded,
                    title: '还没有周期账单',
                    actionLabel: '新建周期账单',
                    onAction: accounts.isEmpty
                        ? null
                        : () => _openEditor(accounts: accounts, categories: categories),
                    compact: true,
                  )
                else
                  SoftCard(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Column(
                      children: [
                        for (var i = 0; i < rules.length; i++) ...[
                          _RecurringTile(
                            rule: rules[i],
                            data: data,
                            onTap: () => _openEditor(accounts: accounts, categories: categories, editing: rules[i]),
                            onToggle: (v) => _toggle(rules[i], v),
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

class _RecurringBanner extends StatelessWidget {
  const _RecurringBanner({
    required this.total,
    required this.enabled,
    required this.nextRule,
    this.onCreate,
  });

  final int total;
  final int enabled;
  final RecurringRule? nextRule;
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)]
              : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: dark ? 0.2 : 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.lemon,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.event_repeat_rounded, color: AppColors.ink, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '周期账单',
                      style: AppTheme.cjkTitleStyle(fontSize: 22, color: Colors.white, letterSpacing: 0.6),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$enabled 条启用 · 共 $total 条',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, color: Colors.white.withValues(alpha: 0.9), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    nextRule == null
                        ? '暂无待到期的周期账单'
                        : '下次 ${formatDateLabel(nextRule!.nextDate)} · ${nextRule!.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
                if (nextRule != null)
                  Text(
                    '¥${formatYuan(nextRule!.amountCents)}',
                    style: AppTheme.numberStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.lemon),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onCreate,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 44),
                backgroundColor: AppColors.lemon,
                foregroundColor: AppColors.ink,
                textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('新建周期账单'),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecurringTile extends StatelessWidget {
  const _RecurringTile({
    required this.rule,
    required this.data,
    required this.onTap,
    required this.onToggle,
  });

  final RecurringRule rule;
  final LedgerData? data;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final category = data?.categoryById(rule.categoryId);
    final account = data?.accountById(rule.accountId);
    final typeColor = rule.type == 'EXPENSE'
        ? AppColors.blue
        : rule.type == 'INCOME'
            ? AppColors.green
            : AppColors.gold;
    final icon = rule.type == 'TRANSFER'
        ? Icons.swap_horiz_rounded
        : categoryIconData(category?.icon, category?.name);
    final color = rule.type == 'TRANSFER' ? AppColors.gold : hexColor(category?.color, fallback: typeColor);
    final typePrefix = rule.type == 'EXPENSE' ? '-' : (rule.type == 'INCOME' ? '+' : '');
    final amountColor = rule.type == 'INCOME' ? AppColors.green : scheme.onSurface;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Opacity(
        opacity: rule.enabled ? 1 : 0.55,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 2, 10),
          child: Row(
            children: [
              IconAvatar(icon: icon, color: color, size: 42),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${rule.scheduleLabel} · ${account?.name ?? '账户不可用'} · 下次 ${rule.nextDate}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '$typePrefix¥${formatYuan(rule.amountCents)}',
                    style: AppTheme.numberStyle(fontSize: 15, fontWeight: FontWeight.w700, color: amountColor),
                  ),
                  SizedBox(
                    height: 30,
                    child: Switch(
                      value: rule.enabled,
                      onChanged: onToggle,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecurringEditorResult {
  const _RecurringEditorResult({this.rule, this.deleted = false});
  final RecurringRule? rule;
  final bool deleted;
}

class _RecurringEditorSheet extends StatefulWidget {
  const _RecurringEditorSheet({required this.accounts, required this.categories, this.editing});
  final List<AccountRecord> accounts;
  final List<CategoryRecord> categories;
  final RecurringRule? editing;

  @override
  State<_RecurringEditorSheet> createState() => _RecurringEditorSheetState();
}

class _RecurringEditorSheetState extends State<_RecurringEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late String _type;
  String? _accountId;
  String? _toAccountId;
  String? _categoryId;
  late String _frequency;
  late int _interval;
  late DateTime _startDate;

  @override
  void initState() {
    super.initState();
    final editing = widget.editing;
    _name = TextEditingController(text: editing?.name ?? '');
    _amount = TextEditingController(text: editing == null ? '' : formatYuan(editing.amountCents, symbol: false));
    _note = TextEditingController(text: editing?.note ?? '');
    _type = editing?.type ?? 'EXPENSE';
    _accountId = editing?.accountId ?? (widget.accounts.isNotEmpty ? widget.accounts.first.id : null);
    _toAccountId = editing?.toAccountId ?? (widget.accounts.length > 1 ? widget.accounts[1].id : null);
    _categoryId = editing?.categoryId;
    _frequency = editing?.frequency ?? 'MONTHLY';
    _interval = editing?.interval ?? 1;
    final now = DateTime.now();
    _startDate = parseYmd(editing?.startDate) ?? DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  List<CategoryRecord> get _topCategories {
    final filtered = widget.categories.where((c) => c.type == _type && c.deletedAt == null).toList();
    final top = filtered.where((c) => c.parentId == null).toList();
    return top.isEmpty ? filtered : top;
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      locale: const Locale('zh', 'CN'),
      helpText: '选择开始日期',
    );
    if (picked != null) setState(() => _startDate = DateTime(picked.year, picked.month, picked.day));
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showAppSnack(context, '请输入名称，如 房租、视频会员', error: true);
      return;
    }
    final cents = parseYuanToCents(_amount.text);
    if (cents == null) {
      showAppSnack(context, '请输入大于 0 的金额（最多 2 位小数）', error: true);
      return;
    }
    final accountId = _accountId;
    if (accountId == null) {
      showAppSnack(context, '请选择账户', error: true);
      return;
    }
    String? toAccountId;
    String? categoryId;
    if (_type == 'TRANSFER') {
      toAccountId = _toAccountId;
      if (toAccountId == null) {
        showAppSnack(context, '请选择转入账户', error: true);
        return;
      }
      if (toAccountId == accountId) {
        showAppSnack(context, '转出和转入账户不能相同', error: true);
        return;
      }
    } else {
      categoryId = _categoryId;
      if (categoryId == null) {
        showAppSnack(context, '请选择分类', error: true);
        return;
      }
    }
    final today = DateTime.now();
    final startText = formatYmd(_startDate);
    final existing = widget.editing;
    String nextDate;
    if (existing == null) {
      nextDate = startText;
    } else {
      final scheduleChanged = existing.frequency != _frequency ||
          existing.interval != _interval ||
          existing.startDate != startText;
      if (!scheduleChanged) {
        nextDate = existing.nextDate;
      } else {
        nextDate = firstOccurrenceOnOrAfter(
          anchorDate: startText,
          frequency: _frequency,
          interval: _interval,
          today: today,
        );
      }
    }
    final rule = RecurringRule(
      id: existing?.id ?? _uuid.v4(),
      name: name,
      type: _type,
      amountCents: cents,
      accountId: accountId,
      toAccountId: toAccountId,
      categoryId: categoryId,
      note: _note.text.trim(),
      merchant: name,
      frequency: _frequency,
      interval: _interval,
      startDate: startText,
      nextDate: nextDate,
      enabled: existing?.enabled ?? true,
      lastGeneratedDate: existing?.lastGeneratedDate,
      createdAtMs: existing?.createdAtMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    Navigator.of(context).pop(_RecurringEditorResult(rule: rule));
  }

  Future<void> _delete() async {
    final editing = widget.editing;
    if (editing == null) return;
    final ok = await confirmDialog(
      context,
      title: '删除这条周期规则？',
      message: '已生成的历史账单不会被删除。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok || !mounted) return;
    Navigator.of(context).pop(const _RecurringEditorResult(deleted: true));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final categories = _topCategories;
    final unit = switch (_frequency) {
      'DAILY' => '天',
      'WEEKLY' => '周',
      'YEARLY' => '年',
      _ => '月',
    };
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 2, 20, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(widget.editing == null ? '新建周期账单' : '编辑周期账单', style: theme.textTheme.titleLarge),
                  ),
                  if (widget.editing != null)
                    IconButton(
                      tooltip: '删除规则',
                      onPressed: _delete,
                      icon: Icon(Icons.delete_outline_rounded, color: scheme.error),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                autofocus: widget.editing == null,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  hintText: '名称，如 房租、视频会员',
                  prefixIcon: Icon(Icons.edit_rounded, size: 20),
                  labelText: '名称',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in const [('EXPENSE', '支出'), ('INCOME', '收入'), ('TRANSFER', '转账')])
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: _type == item.$1,
                      onSelected: (_) => setState(() {
                        _type = item.$1;
                        if (_type == 'TRANSFER') {
                          _categoryId = null;
                        } else if (!_topCategories.any((c) => c.id == _categoryId)) {
                          _categoryId = null;
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: '0.00',
                  labelText: '金额',
                  prefixText: '¥ ',
                  prefixStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: scheme.onSurface),
                ),
              ),
              const SizedBox(height: 16),
              Text(_type == 'TRANSFER' ? '转出账户' : '账户', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: widget.accounts.map((a) {
                  final selected = _accountId == a.id;
                  return ChoiceChip(
                    avatar: Icon(accountIconData(a.type), size: 16, color: selected ? scheme.onPrimary : hexColor(a.color)),
                    label: Text(a.name),
                    selected: selected,
                    onSelected: (_) => setState(() => _accountId = a.id),
                  );
                }).toList(),
              ),
              if (_type == 'TRANSFER') ...[
                const SizedBox(height: 14),
                Text('转入账户', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.accounts.where((a) => a.id != _accountId).map((a) {
                    final selected = _toAccountId == a.id;
                    return ChoiceChip(
                      label: Text(a.name),
                      selected: selected,
                      onSelected: (_) => setState(() => _toAccountId = a.id),
                    );
                  }).toList(),
                ),
              ] else ...[
                const SizedBox(height: 14),
                Text('分类', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: categories.map((c) {
                    final selected = _categoryId == c.id;
                    final color = hexColor(c.color);
                    return ChoiceChip(
                      avatar: Icon(categoryIconData(c.icon, c.name), size: 16, color: selected ? scheme.onPrimary : color),
                      label: Text(c.name),
                      selected: selected,
                      onSelected: (_) => setState(() => _categoryId = c.id),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),
              Text('周期', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final f in recurringFrequencies)
                    ChoiceChip(
                      label: Text(frequencyLabel(f, 1)),
                      selected: _frequency == f,
                      onSelected: (_) => setState(() => _frequency = f),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.repeat_rounded, size: 19, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Text('每', style: theme.textTheme.bodyMedium),
                  IconButton(
                    tooltip: '减少间隔',
                    onPressed: _interval > 1 ? () => setState(() => _interval--) : null,
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  Text('$_interval', style: AppTheme.numberStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  IconButton(
                    tooltip: '增加间隔',
                    onPressed: _interval < 12 ? () => setState(() => _interval++) : null,
                    icon: const Icon(Icons.add_circle_outline_rounded),
                  ),
                  Text('$unit一次', style: theme.textTheme.bodyMedium),
                ],
              ),
              Row(
                children: [
                  Icon(Icons.event_rounded, size: 19, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(child: Text('开始日期', style: theme.textTheme.titleMedium)),
                  TextButton.icon(
                    onPressed: _pickStartDate,
                    icon: const Icon(Icons.calendar_month_rounded, size: 18),
                    label: Text('${formatYmd(_startDate)} ${weekdays[_startDate.weekday - 1]}'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _note,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  hintText: '备注（可选）',
                  prefixIcon: Icon(Icons.notes_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: _save, child: const Text('保存周期规则')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
