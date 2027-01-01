import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/calendar_view.dart';
import '../../providers.dart';
import 'record_page.dart';

class CalendarPage extends ConsumerStatefulWidget {
  const CalendarPage({super.key, this.initialMonth, this.today});
  final String? initialMonth;
  final DateTime? today;

  @override
  ConsumerState<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends ConsumerState<CalendarPage> {
  late String _month;
  String? _selectedDate;

  DateTime get _today {
    final now = widget.today ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth ?? formatMonth(_today);
    _defaultSelect();
  }

  void _defaultSelect() {
    final today = _today;
    if (formatMonth(today) == _month) {
      _selectedDate = dateOfLocal(today);
    } else {
      _selectedDate = null;
    }
  }

  void _changeMonth(String month) {
    setState(() {
      _month = month;
      _defaultSelect();
    });
  }

  Future<void> _openTx(TxRecord tx) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => RecordPage(initialTx: tx)),
    );
    if (!mounted || result == null) return;
    if (result == 'deleted') {
      showAppSnack(context, '已删除这笔记录');
    } else if (result == 'saved') {
      showAppSnack(context, '已保存修改');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('账单日历'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: MonthSwitcher(month: _month, onChanged: _changeMonth, compact: true),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final summary = buildCalendarMonth(month: _month, transactions: data.transactions);
          final selected = _selectedDate;
          final selectedTx = selected == null
              ? const <TxRecord>[]
              : data.transactions
                  .where((t) => t.deletedAt == null && t.occurredDate == selected)
                  .toList()
                ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
            children: [
              _MonthOverview(summary: summary),
              const SizedBox(height: 14),
              _CalendarGrid(
                summary: summary,
                today: _today,
                selectedDate: selected,
                onSelect: (date) => setState(() => _selectedDate = date),
              ),
              const SizedBox(height: 16),
              if (selected != null)
                _DaySection(
                  date: selected,
                  transactions: selectedTx,
                  data: data,
                  onOpen: _openTx,
                )
              else
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: Text('点选日历中的日期查看当天明细', style: theme.textTheme.bodySmall),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MonthOverview extends StatelessWidget {
  const _MonthOverview({required this.summary});
  final CalendarMonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)] : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(color: AppColors.blue.withValues(alpha: 0.24), blurRadius: 22, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                child: Text(
                  calendarTitle(summary.year, summary.monthNumber),
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                ),
              ),
              const Spacer(),
              Icon(Icons.calendar_month_rounded, size: 18, color: Colors.white.withValues(alpha: 0.85)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('¥', style: AppTheme.numberStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9))),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  formatYuan(summary.totalExpenseCents),
                  style: AppTheme.numberStyle(fontSize: 36, fontWeight: FontWeight.w700, color: Colors.white, height: 1.04),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('支出', style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _OverviewStat(label: '收入', value: '¥${formatYuan(summary.totalIncomeCents)}', color: const Color(0xFFB8F5D2)),
              ),
              Expanded(
                child: _OverviewStat(
                  label: '结余',
                  value: '¥${formatYuan(summary.totalIncomeCents - summary.totalExpenseCents)}',
                  color: AppColors.lemon,
                ),
              ),
              Expanded(
                child: _OverviewStat(
                  label: '记账天数',
                  value: '${summary.days.values.where((d) => d.hasActivity).length} 天',
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OverviewStat extends StatelessWidget {
  const _OverviewStat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(value, style: AppTheme.numberStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: color), maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _CalendarGrid extends StatelessWidget {
  const _CalendarGrid({
    required this.summary,
    required this.today,
    required this.selectedDate,
    required this.onSelect,
  });

  final CalendarMonthSummary summary;
  final DateTime today;
  final String? selectedDate;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    final leading = summary.firstWeekday - 1;
    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const SizedBox(height: 64));
    }
    final todayStr = dateOfLocal(today);
    for (var d = 1; d <= summary.daysInMonth; d++) {
      final date = '${summary.month}-${d.toString().padLeft(2, '0')}';
      final day = summary.days[date];
      final isToday = date == todayStr;
      final isSelected = date == selectedDate;
      final isFuture = date.compareTo(todayStr) > 0;
      final expense = day?.expenseCents ?? 0;
      final income = day?.incomeCents ?? 0;
      cells.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onSelect(date),
          child: Container(
            height: 64,
            margin: const EdgeInsets.all(2),
            padding: const EdgeInsets.fromLTRB(4, 5, 4, 4),
            decoration: BoxDecoration(
              color: isSelected ? scheme.primary : (isToday ? scheme.primaryContainer.withValues(alpha: 0.55) : Colors.transparent),
              borderRadius: BorderRadius.circular(15),
              border: isToday && !isSelected ? Border.all(color: scheme.primary.withValues(alpha: 0.55), width: 1.2) : null,
            ),
            child: Column(
              children: [
                Text(
                  '$d',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isToday || isSelected ? FontWeight.w900 : FontWeight.w700,
                    color: isSelected ? scheme.onPrimary : (isFuture ? scheme.onSurfaceVariant.withValues(alpha: 0.45) : scheme.onSurface),
                  ),
                ),
                const Spacer(),
                if (expense > 0)
                  Text(
                    compactYuan(expense),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: AppTheme.numberStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? scheme.onPrimary : AppColors.tangerine,
                    ),
                  ),
                if (expense > 0 && income > 0)
                  Container(
                    width: 4,
                    height: 4,
                    margin: const EdgeInsets.only(top: 1),
                    decoration: BoxDecoration(color: isSelected ? scheme.onPrimary : AppColors.green, shape: BoxShape.circle),
                  )
                else if (income > 0 && expense == 0)
                  Text(
                    '+${compactYuan(income)}',
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: AppTheme.numberStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? scheme.onPrimary : AppColors.green,
                    ),
                  )
                else
                  const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      );
    }
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      radius: 24,
      child: Column(
        children: [
          Row(
            children: weekdays
                .map((w) => Expanded(
                      child: Center(
                        child: Text(w, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 4),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.68,
            children: cells,
          ),
        ],
      ),
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.date,
    required this.transactions,
    required this.data,
    required this.onOpen,
  });

  final String date;
  final List<TxRecord> transactions;
  final LedgerData data;
  final ValueChanged<TxRecord> onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    var expense = 0;
    var income = 0;
    for (final tx in transactions) {
      if (tx.type == 'EXPENSE') expense += tx.amountCents;
      if (tx.type == 'INCOME') income += tx.amountCents;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: formatDateLabel(date)),
        const SizedBox(height: 6),
        Row(
          children: [
            TagPill(label: '支出 ¥${formatYuan(expense)}', color: AppColors.tangerine, dense: true),
            const SizedBox(width: 6),
            TagPill(label: '收入 ¥${formatYuan(income)}', color: AppColors.green, dense: true),
            const Spacer(),
            Text('${transactions.length} 笔', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
          ],
        ),
        const SizedBox(height: 10),
        if (transactions.isEmpty)
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text('这天没有记录', style: theme.textTheme.bodySmall),
            ),
          )
        else
          ...transactions.map((tx) {
            final cat = data.categoryById(tx.categoryId);
            final acc = data.accountById(tx.accountId);
            final toAcc = data.accountById(tx.toAccountId);
            final isTransfer = tx.type == 'TRANSFER';
            final title = tx.merchant.trim().isNotEmpty
                ? tx.merchant.trim()
                : (isTransfer ? '${acc?.name ?? ''} → ${toAcc?.name ?? ''}' : (cat?.name ?? '未分类'));
            final subtitleParts = <String>[
              if (tx.merchant.trim().isNotEmpty) cat?.name ?? (isTransfer ? '转账' : '未分类'),
              acc?.name ?? '',
              formatTimeLabel(tx.occurredAt),
              if (tx.note.trim().isNotEmpty) tx.note.trim(),
            ].where((e) => e.isNotEmpty).toList();
            final amountColor = tx.type == 'EXPENSE'
                ? scheme.onSurface
                : (tx.type == 'INCOME' ? AppColors.green : scheme.primary);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SoftCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                radius: 18,
                shadow: false,
                onTap: () => onOpen(tx),
                child: Row(
                  children: [
                    isTransfer
                        ? IconAvatar(icon: Icons.swap_horiz_rounded, size: 40, color: scheme.primary)
                        : CategoryAvatar(icon: cat?.icon, name: cat?.name ?? '未', colorHex: cat?.color, size: 40),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                          const SizedBox(height: 2),
                          Text(subtitleParts.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${tx.type == 'EXPENSE' ? '-' : (tx.type == 'INCOME' ? '+' : '')}¥${formatYuan(tx.amountCents)}',
                      style: AppTheme.numberStyle(fontSize: 15, fontWeight: FontWeight.w700, color: amountColor),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
