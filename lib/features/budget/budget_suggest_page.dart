import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/budget_suggestions.dart';
import '../../providers.dart';

class BudgetSuggestPage extends ConsumerStatefulWidget {
  const BudgetSuggestPage({super.key, this.initialMonth});
  final String? initialMonth;

  @override
  ConsumerState<BudgetSuggestPage> createState() => _BudgetSuggestPageState();
}

class _PlanItem {
  _PlanItem({
    required this.scope,
    required this.categoryId,
    required this.categoryName,
    required this.avgCents,
    required this.lastMonthCents,
    required this.currentBudgetCents,
    required this.existingBudgetId,
    required this.amountCents,
  }) : ctrl = TextEditingController(text: formatYuan(amountCents, symbol: false));

  final String scope;
  final String? categoryId;
  final String categoryName;
  final int avgCents;
  final int lastMonthCents;
  final int? currentBudgetCents;
  final String? existingBudgetId;
  final TextEditingController ctrl;
  int amountCents;

  bool get isTotal => scope == 'TOTAL';
  String get key => isTotal ? 'TOTAL' : 'CATEGORY:${categoryId ?? ''}';

  Map<String, dynamic> toJson() => {
        'scope': scope,
        'categoryId': categoryId,
        'categoryName': categoryName,
        'avgCents': avgCents,
        'lastMonthCents': lastMonthCents,
        'currentBudgetCents': currentBudgetCents,
        'existingBudgetId': existingBudgetId,
        'amountCents': amountCents,
      };

  factory _PlanItem.fromJson(Map<String, dynamic> j) {
    final amount = (j['amountCents'] as num?)?.toInt() ?? 0;
    return _PlanItem(
      scope: (j['scope'] ?? 'CATEGORY').toString(),
      categoryId: j['categoryId']?.toString(),
      categoryName: (j['categoryName'] ?? '').toString(),
      avgCents: (j['avgCents'] as num?)?.toInt() ?? 0,
      lastMonthCents: (j['lastMonthCents'] as num?)?.toInt() ?? 0,
      currentBudgetCents: (j['currentBudgetCents'] as num?)?.toInt(),
      existingBudgetId: j['existingBudgetId']?.toString(),
      amountCents: amount,
    );
  }
}

class _BudgetSuggestPageState extends ConsumerState<BudgetSuggestPage> {
  late String _month;
  int _step = 1;
  String _style = 'BALANCED';
  final _incomeCtrl = TextEditingController();
  final List<_PlanItem> _items = [];
  Map<String, dynamic>? _preview;
  bool _busy = false;
  bool _incomeTouched = false;
  bool _incomePrefilled = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth ?? currentMonth();
    Future.microtask(_loadDraft);
  }

  @override
  void dispose() {
    _disposeItems();
    _incomeCtrl.dispose();
    super.dispose();
  }

  void _disposeItems() {
    for (final i in _items) {
      i.ctrl.dispose();
    }
    _items.clear();
  }

  bool get _loggedIn => ref.read(sessionProvider).loggedIn;

  String get _localDraftKey => 'eryue_budget_draft_v1_$_month';

  int? _parseYuan(String raw) {
    final text = raw.trim().replaceAll(',', '');
    if (text.isEmpty) return null;
    final v = double.tryParse(text);
    if (v == null || v < 0 || v.isNaN || v.isInfinite) return null;
    return (v * 100).round();
  }

  int _round10(int cents) => cents <= 0 ? 0 : ((cents + 999) ~/ 1000) * 1000;

  void _setItems(List<_PlanItem> next) {
    _disposeItems();
    _items.addAll(next);
    _preview = null;
  }

  Future<void> _loadDraft() async {
    Map<String, dynamic>? payload;
    if (_loggedIn) {
      try {
        final raw = await ref.read(apiClientProvider).get('/budgets/intelligent/draft', query: {'month': _month});
        final map = Map<String, dynamic>.from(raw as Map);
        if (map['payload'] is Map && (map['payload'] as Map).isNotEmpty) {
          payload = Map<String, dynamic>.from(map['payload'] as Map);
        }
      } catch (_) {
        // 服务端不可达时继续尝试本机草稿。
      }
    }
    if (payload == null) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localDraftKey);
      if (raw != null && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
        } catch (_) {}
      }
    }
    if (!mounted || payload == null) return;
    final items = ((payload['items'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => _PlanItem.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.categoryName.isNotEmpty && e.amountCents >= 0)
        .toList();
    final step = ((payload['step'] as num?)?.toInt() ?? 1).clamp(1, 2);
    final income = (payload['monthlyIncomeCents'] as num?)?.toInt();
    final style = (payload['style'] ?? 'BALANCED').toString();
    setState(() {
      _step = step;
      _style = ['CONSERVATIVE', 'BALANCED', 'AGGRESSIVE'].contains(style) ? style : 'BALANCED';
      if (income != null && income > 0) {
        _incomeCtrl.text = formatYuan(income, symbol: false);
        _incomeTouched = true;
      }
      _setItems(items);
      _error = null;
    });
  }

  Future<void> _saveDraft({int? step}) async {
    final payload = {
      'step': step ?? (_step >= 2 ? 2 : 1),
      'style': _style,
      'monthlyIncomeCents': _parseYuan(_incomeCtrl.text),
      'items': _items.map((e) => e.toJson()).toList(),
    };
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_localDraftKey, jsonEncode(payload));
    if (_loggedIn) {
      try {
        await ref.read(apiClientProvider).put('/budgets/intelligent/draft', data: {'month': _month, 'payload': payload});
      } catch (_) {
        // 草稿本机也有一份，网络失败不打断用户。
      }
    }
  }

  Future<void> _clearDraft() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_localDraftKey);
    if (_loggedIn) {
      try {
        await ref.read(apiClientProvider).delete('/budgets/intelligent/draft', query: {'month': _month});
      } catch (_) {}
    }
  }

  void _changeMonth(String m) {
    if (m == _month) return;
    setState(() {
      _month = m;
      _step = 1;
      _preview = null;
      _error = null;
      _incomeTouched = false;
      _incomePrefilled = false;
      _incomeCtrl.clear();
      _setItems(const []);
    });
    _loadDraft();
  }

  void _prefillIncomeOnce(LedgerData data) {
    if (_incomePrefilled || _incomeTouched || _incomeCtrl.text.trim().isNotEmpty) return;
    _incomePrefilled = true;
    var income = 0;
    for (final t in data.transactions) {
      if (t.type == 'INCOME' && t.occurredAt.startsWith(_month)) income += t.amountCents;
    }
    if (income > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_incomeTouched && _incomeCtrl.text.isEmpty) {
          setState(() => _incomeCtrl.text = formatYuan(income, symbol: false));
        }
      });
    }
  }

  List<_PlanItem> _localRecommend(LedgerData data, int? income) {
    final suggestions = buildBudgetSuggestions(
      month: _month,
      transactions: data.transactions,
      categories: data.categories,
      budgets: data.budgets,
    );
    final mult = _style == 'CONSERVATIVE'
        ? 0.9
        : _style == 'AGGRESSIVE'
            ? 1.1
            : 1.0;
    final items = suggestions
        .map((s) => _PlanItem(
              scope: s.isTotal ? 'TOTAL' : 'CATEGORY',
              categoryId: s.categoryId,
              categoryName: s.categoryName,
              avgCents: s.avgCents,
              lastMonthCents: s.lastMonthCents,
              currentBudgetCents: s.currentBudgetCents,
              existingBudgetId: null,
              amountCents: _round10((s.suggestedCents * mult).round()),
            ))
        .toList();
    if (income != null && income > 0) {
      final total = items.where((e) => e.isTotal).toList();
      if (total.isNotEmpty && total.first.amountCents > income) {
        total.first.amountCents = income;
        total.first.ctrl.text = formatYuan(income, symbol: false);
      }
      final cats = items.where((e) => !e.isTotal).toList();
      final sum = cats.fold<int>(0, (a, b) => a + b.amountCents);
      if (sum > income && sum > 0) {
        final factor = income / sum;
        for (final c in cats) {
          c.amountCents = ((c.amountCents * factor) ~/ 1000) * 1000;
          c.ctrl.text = formatYuan(c.amountCents, symbol: false);
        }
      }
    }
    final totalItem = items.where((e) => e.isTotal).toList();
    final catSum = items.where((e) => !e.isTotal).fold<int>(0, (a, b) => a + b.amountCents);
    if (totalItem.isNotEmpty && totalItem.first.amountCents < catSum) {
      totalItem.first.amountCents = catSum;
      totalItem.first.ctrl.text = formatYuan(catSum, symbol: false);
    }
    return items;
  }

  Future<void> _generate() async {
    if (_busy) return;
    final income = _parseYuan(_incomeCtrl.text);
    if (_incomeCtrl.text.trim().isNotEmpty && (income == null || income <= 0)) {
      setState(() => _error = '请输入有效的月收入，或留空不校验');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      List<_PlanItem> items = [];
      var usedServer = false;
      if (_loggedIn) {
        try {
          final raw = await ref.read(apiClientProvider).post('/budgets/intelligent/recommend', data: {
            'month': _month,
            'monthlyIncomeCents': income,
            'style': _style,
          });
          final map = Map<String, dynamic>.from(raw as Map);
          usedServer = true;
          items = ((map['items'] as List?) ?? const [])
              .whereType<Map>()
              .map((e) {
                final j = Map<String, dynamic>.from(e);
                final amount = (j['suggestedCents'] as num?)?.toInt() ?? 0;
                return _PlanItem(
                  scope: (j['scope'] ?? 'CATEGORY').toString(),
                  categoryId: j['categoryId']?.toString(),
                  categoryName: (j['categoryName'] ?? '').toString(),
                  avgCents: (j['avgCents'] as num?)?.toInt() ?? 0,
                  lastMonthCents: (j['lastMonthCents'] as num?)?.toInt() ?? 0,
                  currentBudgetCents: (j['currentBudgetCents'] as num?)?.toInt(),
                  existingBudgetId: j['existingBudgetId']?.toString(),
                  amountCents: amount,
                );
              })
              .where((e) => e.categoryName.isNotEmpty && e.amountCents > 0)
              .toList();
        } catch (_) {
          usedServer = false;
        }
      }
      if (!usedServer) {
        final data = ref.read(ledgerDataProvider).valueOrNull;
        if (data != null) items = _localRecommend(data, income);
      }
      if (!mounted) return;
      if (items.isEmpty) {
        setState(() {
          _busy = false;
          _error = '最近 3 个月还没有支出记录，先记几笔账再来';
        });
        return;
      }
      setState(() {
        _busy = false;
        _setItems(items);
        _preview = null;
        _step = 2;
      });
      await _saveDraft(step: 2);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _localPreview(int? income, List<_PlanItem> items) {
    final errors = <String>[];
    final total = items.where((e) => e.isTotal).fold<int>(0, (a, b) => a + b.amountCents);
    final catSum = items.where((e) => !e.isTotal).fold<int>(0, (a, b) => a + b.amountCents);
    if (income != null && income > 0) {
      if (catSum > income) errors.add('分类预算合计 ¥${formatYuan(catSum)} 超过月收入 ¥${formatYuan(income)}');
      if (total > income) errors.add('总预算 ¥${formatYuan(total)} 超过月收入 ¥${formatYuan(income)}');
    }
    final rows = items.map((e) {
      final prev = e.currentBudgetCents;
      return {
        'scope': e.scope,
        'categoryId': e.categoryId,
        'categoryName': e.categoryName,
        'amountCents': e.amountCents,
        'previousAmountCents': prev,
        'changeCents': prev == null ? null : e.amountCents - prev,
        'isNew': prev == null,
        'changed': prev != e.amountCents,
        'existingBudgetId': e.existingBudgetId,
      };
    }).toList();
    return {
      'month': _month,
      'monthlyIncomeCents': income,
      'items': rows,
      'totalBudgetCents': total,
      'categorySumCents': catSum,
      'remainingIncomeCents': income == null ? null : income - catSum,
      'withinIncome': errors.isEmpty,
      'valid': errors.isEmpty,
      'errors': errors,
      'summary': {
        'createCount': rows.where((r) => r['isNew'] == true).length,
        'updateCount': rows.where((r) => r['isNew'] != true && r['changed'] == true).length,
        'unchangedCount': rows.where((r) => r['changed'] != true).length,
        'totalCount': rows.length,
      },
    };
  }

  Future<void> _goPreview() async {
    if (_busy) return;
    final parsed = <_PlanItem>[];
    for (final item in _items) {
      final cents = _parseYuan(item.ctrl.text);
      if (cents == null || cents <= 0) {
        setState(() => _error = '「${item.categoryName}」请输入大于 0 的金额');
        return;
      }
      item.amountCents = cents;
      parsed.add(item);
    }
    if (parsed.isEmpty) return;
    final income = _parseYuan(_incomeCtrl.text);
    setState(() {
      _busy = true;
      _error = null;
    });
    Map<String, dynamic>? preview;
    if (_loggedIn) {
      try {
        final raw = await ref.read(apiClientProvider).post('/budgets/intelligent/preview', data: {
          'month': _month,
          'monthlyIncomeCents': income,
          'items': [
            for (final i in parsed)
              {
                'scope': i.scope,
                'categoryId': i.categoryId,
                'amountCents': i.amountCents,
              }
          ],
        });
        preview = Map<String, dynamic>.from(raw as Map);
      } catch (_) {
        preview = null;
      }
    }
    preview ??= _localPreview(income, parsed);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _preview = preview;
      _step = 3;
    });
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final preview = _preview;
    if (preview == null || preview['valid'] != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_loggedIn) {
        try {
          final items = _items
              .map((e) => {
                    'scope': e.scope,
                    'categoryId': e.categoryId,
                    'amountCents': _parseYuan(e.ctrl.text) ?? e.amountCents,
                  })
              .toList();
          final raw = await ref.read(apiClientProvider).post('/budgets/intelligent/confirm', data: {
            'month': _month,
            'monthlyIncomeCents': _parseYuan(_incomeCtrl.text),
            'items': items,
          });
          final map = Map<String, dynamic>.from(raw as Map);
          final applied = (map['appliedCount'] as num?)?.toInt() ?? 0;
          await _clearDraft();
          if (!mounted) return;
          ref.invalidate(ledgerDataProvider);
          await ref.read(syncProvider.notifier).syncNow(silent: true);
          if (!mounted) return;
          showAppSnack(context, applied > 0 ? '已应用 $applied 项预算，账本已同步' : '预算没有变化');
          Navigator.of(context).pop(true);
          return;
        } on ApiException catch (e) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _error = e.message;
          });
          showAppSnack(context, e.message, error: true);
          return;
        }
      }
      for (final e in _items) {
        await ref.read(repositoryProvider).saveBudget(
              id: e.existingBudgetId,
              month: _month,
              scope: e.scope,
              categoryId: e.isTotal ? null : e.categoryId,
              amountCents: _parseYuan(e.ctrl.text) ?? e.amountCents,
            );
      }
      await _clearDraft();
      if (!mounted) return;
      showAppSnack(context, '已应用 ${_items.length} 项预算');
      Navigator.of(context).pop(true);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  List<String> _liveErrors(int? income, {required int total, required int catSum}) {
    final errors = <String>[];
    if (income != null && income > 0) {
      if (catSum > income) errors.add('分类预算合计 ¥${formatYuan(catSum)} 超过月收入 ¥${formatYuan(income)}');
      if (total > income) errors.add('总预算 ¥${formatYuan(total)} 超过月收入 ¥${formatYuan(income)}');
    }
    return errors;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final async = ref.watch(ledgerDataProvider);
    final data = async.valueOrNull;
    if (data != null) _prefillIncomeOnce(data);
    return Scaffold(
      appBar: AppBar(
        title: const Text('智能预算'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: MonthSwitcher(month: _month, onChanged: _changeMonth, compact: true),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
        children: [
          _StepBar(step: _step),
          const SizedBox(height: 14),
          if (_step == 1) ..._buildStepOne(theme, data),
          if (_step == 2) ..._buildStepTwo(theme, data),
          if (_step == 3) ..._buildStepThree(theme, data),
        ],
      ),
    );
  }

  List<Widget> _buildStepOne(ThemeData theme, LedgerData? data) {
    final income = _parseYuan(_incomeCtrl.text);
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFFC94A), Color(0xFFFFE08A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(color: AppColors.gold.withValues(alpha: 0.25), blurRadius: 22, offset: const Offset(0, 10)),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.auto_awesome_rounded, size: 21, color: AppColors.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${formatMonthLabel(_month)} 预算规划', style: AppTheme.cjkTitleStyle(fontSize: 19, color: AppColors.ink, letterSpacing: 0.3)),
                  const SizedBox(height: 3),
                  Text('参考近 3 个月支出 · 分类合计不超过月收入', style: TextStyle(color: AppColors.ink.withValues(alpha: 0.72), fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('月收入（元）', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 8),
            TextField(
              controller: _incomeCtrl,
              onChanged: (_) {
                _incomeTouched = true;
                setState(() {});
              },
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(prefixText: '¥ ', hintText: '选填，填了会守住预算上限'),
            ),
            if (income != null && income > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('月收入 ¥${formatYuan(income)} · 总预算和分类预算合计都不会超过它', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      SoftCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('推荐风格', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _StyleChip(label: '保守', sub: '月均 ×90%', selected: _style == 'CONSERVATIVE', onTap: () => setState(() => _style = 'CONSERVATIVE')),
                _StyleChip(label: '均衡', sub: '月均 ×100%', selected: _style == 'BALANCED', onTap: () => setState(() => _style = 'BALANCED')),
                _StyleChip(label: '进取', sub: '月均 ×110%', selected: _style == 'AGGRESSIVE', onTap: () => setState(() => _style = 'AGGRESSIVE')),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (_error != null)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: theme.colorScheme.errorContainer.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12.5, fontWeight: FontWeight.w700))),
            ],
          ),
        ),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _busy ? null : _generate,
          icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(_busy ? '正在计算…' : '生成推荐预算'),
        ),
      ),
    ];
  }

  List<Widget> _buildStepTwo(ThemeData theme, LedgerData? data) {
    final income = _parseYuan(_incomeCtrl.text);
    final total = _items.where((e) => e.isTotal).fold<int>(0, (a, b) => a + b.amountCents);
    final catSum = _items.where((e) => !e.isTotal).fold<int>(0, (a, b) => a + b.amountCents);
    final errors = _liveErrors(income, total: total, catSum: catSum);
    return [
      _PlanSummaryCard(month: _month, total: total, catSum: catSum, income: income, errors: errors, totalBelowCategories: total > 0 && total < catSum),
      const SizedBox(height: 14),
      ..._items.map((item) {
        final cat = item.categoryId == null || data == null ? null : data.categoryById(item.categoryId!);
        final color = item.isTotal ? AppColors.blue : hexColor(cat?.color, fallback: AppColors.tangerine);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            radius: 20,
            child: Row(
              children: [
                item.isTotal
                    ? IconAvatar(icon: Icons.account_balance_wallet_rounded, size: 42, color: color)
                    : CategoryAvatar(icon: cat?.icon, name: item.categoryName, colorHex: cat?.color, size: 42),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.categoryName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                      const SizedBox(height: 3),
                      Text('月均 ¥${formatYuan(item.avgCents)} · 上月 ¥${formatYuan(item.lastMonthCents)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                      if (item.currentBudgetCents != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text('原预算 ¥${formatYuan(item.currentBudgetCents!)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 108,
                  child: TextField(
                    controller: item.ctrl,
                    onChanged: (v) => setState(() => item.amountCents = _parseYuan(v) ?? 0),
                    textAlign: TextAlign.end,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(prefixText: '¥', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () async {
                setState(() => _step = 1);
                await _saveDraft(step: 1);
              },
              child: const Text('上一步'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _busy || errors.isNotEmpty ? null : _goPreview,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.fact_check_outlined, size: 18),
              label: Text(_busy ? '正在核对…' : '下一步：预览'),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildStepThree(ThemeData theme, LedgerData? data) {
    final preview = _preview ?? const <String, dynamic>{};
    final rows = ((preview['items'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final summary = Map<String, dynamic>.from(preview['summary'] as Map? ?? const {});
    final valid = preview['valid'] == true;
    final errors = ((preview['errors'] as List?) ?? const []).map((e) => e.toString()).toList();
    final createCount = (summary['createCount'] as num?)?.toInt() ?? 0;
    final updateCount = (summary['updateCount'] as num?)?.toInt() ?? 0;
    final unchangedCount = (summary['unchangedCount'] as num?)?.toInt() ?? 0;
    final changedCount = createCount + updateCount;
    final income = (preview['monthlyIncomeCents'] as num?)?.toInt();
    final total = (preview['totalBudgetCents'] as num?)?.toInt() ?? 0;
    final catSum = (preview['categorySumCents'] as num?)?.toInt() ?? 0;
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF2E7CF6), Color(0xFF5AA2FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(color: AppColors.blue.withValues(alpha: 0.24), blurRadius: 22, offset: const Offset(0, 10)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formatMonthLabel(_month)} 预算确认', style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('¥${formatYuan(total)}', style: AppTheme.numberStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Colors.white, height: 1.05)),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('总预算', style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                const Spacer(),
                Text('分类合计 ¥${formatYuan(catSum)}', style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
            if (income != null && income > 0) ...[
              const SizedBox(height: 6),
              Text('月收入 ¥${formatYuan(income)} · 分类后还剩 ¥${formatYuan((preview['remainingIncomeCents'] as num?)?.toInt() ?? (income - catSum))}', style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11.5, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _CountPill(label: '新增 $createCount', color: Colors.white.withValues(alpha: 0.22)),
                _CountPill(label: '调整 $updateCount', color: Colors.white.withValues(alpha: 0.22)),
                _CountPill(label: '不变 $unchangedCount', color: Colors.white.withValues(alpha: 0.22)),
              ],
            ),
          ],
        ),
      ),
      if (!valid && errors.isNotEmpty) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: theme.colorScheme.errorContainer.withValues(alpha: 0.65), borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in errors)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded, size: 17, color: theme.colorScheme.error),
                      const SizedBox(width: 6),
                      Expanded(child: Text(e, style: TextStyle(color: theme.colorScheme.error, fontSize: 12.5, fontWeight: FontWeight.w700))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ] else if (preview['withinIncome'] == true && income != null && income > 0) ...[
        const SizedBox(height: 10),
        const Row(
          children: [
            Icon(Icons.verified_rounded, size: 16, color: AppColors.green),
            SizedBox(width: 5),
            Text('已检查：分类预算合计不超过月收入', style: TextStyle(color: AppColors.green, fontSize: 12, fontWeight: FontWeight.w700)),
          ],
        ),
      ],
      const SizedBox(height: 14),
      ...rows.map((r) {
        final isTotal = r['scope'] == 'TOTAL';
        final cat = r['categoryId'] == null || data == null ? null : data.categoryById(r['categoryId'].toString());
        final color = isTotal ? AppColors.blue : hexColor(cat?.color, fallback: AppColors.tangerine);
        final prev = (r['previousAmountCents'] as num?)?.toInt();
        final amount = (r['amountCents'] as num?)?.toInt() ?? 0;
        final changed = r['changed'] == true;
        final isNew = r['isNew'] == true;
        final change = (r['changeCents'] as num?)?.toInt();
        final tagLabel = isNew ? '新增' : (!changed ? '不变' : (change! > 0 ? '上调 ¥${formatYuan(change)}' : '下调 ¥${formatYuan(change.abs())}'));
        final tagColor = isNew ? AppColors.blue : (!changed ? AppColors.muted : (change! > 0 ? AppColors.tangerine : AppColors.green));
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            radius: 20,
            child: Row(
              children: [
                isTotal
                    ? IconAvatar(icon: Icons.account_balance_wallet_rounded, size: 42, color: color)
                    : CategoryAvatar(icon: cat?.icon, name: r['categoryName']?.toString() ?? '', colorHex: cat?.color, size: 42),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(r['categoryName']?.toString() ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                          TagPill(label: tagLabel, color: tagColor, dense: true),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        isNew || prev == null ? '新设置  ¥${formatYuan(amount)}' : '¥${formatYuan(prev)}  →  ¥${formatYuan(amount)}',
                        style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w700, color: changed ? color : AppColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(_error!, style: TextStyle(color: theme.colorScheme.error, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => setState(() { _step = 2; _error = null; }),
              child: const Text('返回调整'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              onPressed: _busy || !valid || changedCount == 0 ? null : _confirm,
              icon: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.done_all_rounded, size: 18),
              label: Text(_busy ? '正在应用…' : (changedCount == 0 ? '没有需要应用的改动' : '确认应用 $changedCount 项')),
            ),
          ),
        ],
      ),
      if (changedCount == 0 && valid)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Center(child: Text('当前预算已经和方案一致', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12))),
        ),
    ];
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const labels = ['收入策略', '调整金额', '预览确认'];
    return Row(
      children: [
        for (var i = 1; i <= 3; i++) ...[
          Expanded(
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i <= step ? AppColors.blue : scheme.outlineVariant.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                  child: i < step
                      ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                      : Text('$i', style: TextStyle(color: i <= step ? Colors.white : scheme.onSurfaceVariant, fontSize: 13, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 5),
                Text(labels[i - 1], style: TextStyle(fontSize: 11.5, fontWeight: i == step ? FontWeight.w800 : FontWeight.w600, color: i == step ? scheme.onSurface : scheme.onSurfaceVariant)),
              ],
            ),
          ),
          if (i < 3)
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(bottom: 18),
                height: 2,
                color: i < step ? AppColors.blue : scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
        ],
      ],
    );
  }
}

class _StyleChip extends StatelessWidget {
  const _StyleChip({required this.label, required this.sub, required this.selected, required this.onTap});
  final String label;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.blue.withValues(alpha: 0.1) : scheme.surfaceContainerHighest.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? AppColors.blue : scheme.outlineVariant.withValues(alpha: 0.6), width: selected ? 1.5 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: selected ? AppColors.blue : scheme.onSurface)),
            const SizedBox(height: 1),
            Text(sub, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
      child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
    );
  }
}

class _PlanSummaryCard extends StatelessWidget {
  const _PlanSummaryCard({required this.month, required this.total, required this.catSum, required this.income, required this.errors, required this.totalBelowCategories});
  final String month;
  final int total;
  final int catSum;
  final int? income;
  final List<String> errors;
  final bool totalBelowCategories;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inc = income ?? 0;
    final hasIncome = inc > 0;
    final over = hasIncome && catSum > inc;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('总预算', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('¥${formatYuan(total)}', style: AppTheme.numberStyle(fontSize: 23, fontWeight: FontWeight.w700, color: AppColors.blue)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('分类合计', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('¥${formatYuan(catSum)}', style: AppTheme.numberStyle(fontSize: 23, fontWeight: FontWeight.w700, color: over ? theme.colorScheme.error : AppColors.tangerine)),
                  ],
                ),
              ),
            ],
          ),
          if (hasIncome) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (catSum / inc).clamp(0.0, 1.0).toDouble(),
                minHeight: 7,
                backgroundColor: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                valueColor: AlwaysStoppedAnimation<Color>(over ? theme.colorScheme.error : AppColors.blue),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              over ? '分类合计超出月收入 ¥${formatYuan(catSum - inc)}' : '分类合计占月收入 ${(catSum / inc * 100).toStringAsFixed(0)}%，还剩 ¥${formatYuan(inc - catSum)}',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: over ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant),
            ),
          ],
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final e in errors)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, size: 16, color: theme.colorScheme.error),
                    const SizedBox(width: 6),
                    Expanded(child: Text(e, style: TextStyle(color: theme.colorScheme.error, fontSize: 12, fontWeight: FontWeight.w700))),
                  ],
                ),
              ),
          ],
          if (totalBelowCategories && errors.isEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 15, color: AppColors.tangerine),
                const SizedBox(width: 5),
                Expanded(child: Text('总预算低于分类预算合计，可以继续，但分类可能会先花超总预算', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, color: AppColors.tangerine, fontWeight: FontWeight.w700))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
