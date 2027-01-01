import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import 'calendar_page.dart';
import 'record_page.dart';

class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  late String _month;
  String _typeFilter = 'ALL';
  String? _categoryFilter;
  String? _accountFilter;
  final _search = TextEditingController();
  final Set<String> _dismissedIds = {};

  @override
  void initState() {
    super.initState();
    _month = currentMonth();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _hasAdvancedFilter => _categoryFilter != null || _accountFilter != null;

  Future<void> _openFilter(LedgerData data) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showModalBottomSheet<(String?, String?)>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        String? cat = _categoryFilter;
        String? acc = _accountFilter;
        return StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('筛选', style: Theme.of(ctx).textTheme.titleLarge),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setSheet(() {
                          cat = null;
                          acc = null;
                        }),
                        child: const Text('重置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('分类', style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: data.categoriesOf('EXPENSE', topOnly: true).map((c) {
                      return ChoiceChip(
                        label: Text(c.name),
                        selected: cat == c.id,
                        onSelected: (v) => setSheet(() => cat = v ? c.id : null),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Text('账户', style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: data.accounts.map((a) {
                      return ChoiceChip(
                        label: Text(a.name),
                        selected: acc == a.id,
                        onSelected: (v) => setSheet(() => acc = v ? a.id : null),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, (cat, acc)),
                      child: const Text('应用筛选'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (result == null) return;
    setState(() {
      _categoryFilter = result.$1;
      _accountFilter = result.$2;
    });
  }

  Future<void> _openTx(LedgerData data, TxRecord tx) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => RecordPage(initialTx: tx)),
    );
    if (!mounted || result == null) return;
    if (result == 'deleted') {
      _showUndoSnack(tx);
    } else if (result == 'saved') {
      showAppSnack(context, '已保存修改');
    }
  }

  void _showUndoSnack(TxRecord tx) {
    final label = tx.merchant.isNotEmpty ? tx.merchant : (tx.note.isNotEmpty ? tx.note : '这笔记录');
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已删除「$label」'),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            await ref.read(repositoryProvider).restoreTransaction(tx);
            if (!mounted) return;
            setState(() => _dismissedIds.remove(tx.id));
            showAppSnack(context, '已撤销删除');
          },
        ),
      ),
    );
  }

  Future<void> _swipeDelete(TxRecord tx) async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _dismissedIds.add(tx.id));
    try {
      await ref.read(repositoryProvider).softDeleteTransaction(tx.id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _dismissedIds.remove(tx.id));
      showAppSnack(context, e is StateError ? e.message : '删除失败：$e', error: true);
      return;
    }
    if (!mounted) return;
    _showUndoSnack(tx);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('加载失败：$e')),
          data: (data) {
            final summary = LocalStatsService.summary(
              month: _month,
              transactions: data.transactions,
              budgets: data.budgets,
              categories: data.categories,
              reimbursements: data.reimbursementEntries,
            );
            final query = _search.text.trim().toLowerCase();
            final filtered = data.transactions.where((tx) {
              if (_dismissedIds.contains(tx.id)) return false;
              if (!tx.occurredDate.startsWith('$_month-')) return false;
              if (_typeFilter != 'ALL' && tx.type != _typeFilter) return false;
              if (_categoryFilter != null) {
                final cat = data.categoryById(tx.categoryId);
                final topId = cat?.parentId ?? cat?.id;
                if (tx.categoryId != _categoryFilter && topId != _categoryFilter) return false;
              }
              if (_accountFilter != null && tx.accountId != _accountFilter && tx.toAccountId != _accountFilter) {
                return false;
              }
              if (query.isNotEmpty) {
                final catName = data.categoryById(tx.categoryId)?.name ?? '';
                final accName = data.accountById(tx.accountId)?.name ?? '';
                final hay = '${tx.note} ${tx.merchant} $catName $accName ${formatYuan(tx.amountCents)}'.toLowerCase();
                if (!hay.contains(query)) return false;
              }
              return true;
            }).toList();

            final groups = <String, List<TxRecord>>{};
            for (final tx in filtered) {
              groups.putIfAbsent(tx.occurredDate, () => []).add(tx);
            }
            final dates = groups.keys.toList()..sort((a, b) => b.compareTo(a));

            return ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
              children: [
                Row(
                  children: [
                    Expanded(child: Text('明细', style: theme.textTheme.headlineSmall)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        '${summary.transactionCount} 笔',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: AppColors.ink),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => CalendarPage(initialMonth: _month)),
                        );
                      },
                      child: Container(
                        width: 38,
                        height: 36,
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(Icons.calendar_month_rounded, size: 20, color: scheme.primary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const RecordPage()),
                        );
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.add_rounded, size: 18, color: scheme.onPrimary),
                            const SizedBox(width: 2),
                            Text('记一笔', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: scheme.onPrimary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    MonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m), compact: true),
                    const Spacer(),
                    if (_month != currentMonth())
                      TextButton(
                        onPressed: () => setState(() => _month = currentMonth()),
                        style: TextButton.styleFrom(minimumSize: const Size(0, 32)),
                        child: const Text('回到本月'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SoftCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                  radius: 22,
                  color: theme.brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.65) : null,
                  shadow: false,
                  child: Row(
                    children: [
                      Expanded(child: _MiniStat(label: '收入', value: summary.incomeCents, color: AppColors.green)),
                      Container(width: 1, height: 30, color: scheme.outlineVariant),
                      Expanded(child: _MiniStat(label: '支出', value: summary.expenseCents, color: scheme.onSurface)),
                      Container(width: 1, height: 30, color: scheme.outlineVariant),
                      Expanded(child: _MiniStat(label: '结余', value: summary.balanceCents, color: summary.balanceCents >= 0 ? scheme.primary : scheme.error)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: '搜索记录',
                    prefixIcon: const Icon(Icons.search_rounded, size: 21),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              _search.clear();
                            },
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _FilterChip(label: '全部', selected: _typeFilter == 'ALL', onTap: () => setState(() => _typeFilter = 'ALL')),
                      _FilterChip(label: '支出', selected: _typeFilter == 'EXPENSE', onTap: () => setState(() => _typeFilter = 'EXPENSE')),
                      _FilterChip(label: '收入', selected: _typeFilter == 'INCOME', onTap: () => setState(() => _typeFilter = 'INCOME')),
                      _FilterChip(label: '转账', selected: _typeFilter == 'TRANSFER', onTap: () => setState(() => _typeFilter = 'TRANSFER')),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          avatar: Icon(
                            Icons.tune_rounded,
                            size: 16,
                            color: _hasAdvancedFilter ? scheme.primary : scheme.onSurfaceVariant,
                          ),
                          label: Text(_hasAdvancedFilter ? '已筛选' : '筛选'),
                          onPressed: () => _openFilter(data),
                          visualDensity: VisualDensity.compact,
                          side: BorderSide(color: _hasAdvancedFilter ? scheme.primary : scheme.outlineVariant),
                        ),
                      ),
                      if (_hasAdvancedFilter)
                        ActionChip(
                          avatar: const Icon(Icons.close_rounded, size: 15),
                          label: const Text('清除筛选'),
                          onPressed: () => setState(() {
                            _categoryFilter = null;
                            _accountFilter = null;
                          }),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (filtered.isEmpty)
                  AppEmptyState(
                    icon: query.isNotEmpty || _typeFilter != 'ALL' || _hasAdvancedFilter
                        ? Icons.search_off_rounded
                        : Icons.receipt_long_rounded,
                    title: query.isNotEmpty || _typeFilter != 'ALL' || _hasAdvancedFilter ? '没有符合条件的记录' : '这个月还没有记录',
                    actionLabel: (query.isNotEmpty || _typeFilter != 'ALL' || _hasAdvancedFilter) ? '清除条件' : '记一笔',
                    onAction: () {
                      if (query.isNotEmpty || _typeFilter != 'ALL' || _hasAdvancedFilter) {
                        _search.clear();
                        setState(() {
                          _typeFilter = 'ALL';
                          _categoryFilter = null;
                          _accountFilter = null;
                        });
                      } else {
                        FocusManager.instance.primaryFocus?.unfocus();
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecordPage()));
                      }
                    },
                  )
                else
                  ...dates.map((date) {
                    final items = groups[date]!;
                    var dayExpense = 0;
                    var dayIncome = 0;
                    for (final tx in items) {
                      if (tx.type == 'EXPENSE') dayExpense += tx.amountCents;
                      if (tx.type == 'INCOME') dayIncome += tx.amountCents;
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                            child: Row(
                              children: [
                                Text(
                                  formatDateLabel(date),
                                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
                                ),
                                const Spacer(),
                                if (dayExpense > 0)
                                  Text('支出 ¥${formatYuan(dayExpense)}', style: theme.textTheme.bodySmall),
                                if (dayExpense > 0 && dayIncome > 0) Text('  ·  ', style: theme.textTheme.bodySmall),
                                if (dayIncome > 0)
                                  Text('收入 ¥${formatYuan(dayIncome)}', style: theme.textTheme.bodySmall?.copyWith(color: AppColors.success)),
                              ],
                            ),
                          ),
                          SoftCard(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            child: Column(
                              children: [
                                for (var i = 0; i < items.length; i++) ...[
                                  Dismissible(
                                    key: ValueKey('tx_${items[i].id}'),
                                    direction: DismissDirection.endToStart,
                                    background: Container(
                                      alignment: Alignment.centerRight,
                                      padding: const EdgeInsets.only(right: 18),
                                      decoration: BoxDecoration(
                                        color: AppColors.danger,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
                                          SizedBox(width: 4),
                                          Text('删除', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                                        ],
                                      ),
                                    ),
                                    onDismissed: (_) => _swipeDelete(items[i]),
                                    child: TransactionTile(
                                      data: data,
                                      tx: items[i],
                                      onTap: () => _openTx(data, items[i]),
                                    ),
                                  ),
                                  if (i != items.length - 1)
                                    Divider(indent: 54, color: scheme.outlineVariant.withValues(alpha: 0.55)),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 3),
        AmountText(
          value,
          color: color,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant),
      ),
    );
  }
}
