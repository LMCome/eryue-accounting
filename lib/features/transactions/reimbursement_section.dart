import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/reimbursements.dart';
import '../../providers.dart';

/// 账单详情页里的报销区块：标记待报销、登记多次到账、查看与删除到账记录。
class ReimbursementSection extends ConsumerWidget {
  const ReimbursementSection({super.key, required this.tx, required this.entries});

  final TxRecord tx;
  final List<ReimbursementEntryRecord> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final data = ref.watch(ledgerDataProvider).valueOrNull;
    final mine = entries.where((e) => e.deletedAt == null && e.transactionId == tx.id).toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final summary = reimbursementSummaryFor(tx, entries);
    final accounts = data?.accounts ?? const <AccountRecord>[];
    final accountName = <String, String>{for (final a in accounts) a.id: a.name};
    final statusColor = switch (summary.code) {
      'full' => AppColors.green,
      'partial' => AppColors.blue,
      'over' => AppColors.tangerine,
      'pending' => AppColors.gold,
      _ => theme.colorScheme.onSurfaceVariant,
    };
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconAvatar(icon: Icons.assignment_return_outlined, size: 38, color: summary.isTracked ? statusColor : theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('报销', style: theme.textTheme.titleMedium),
                        const SizedBox(width: 8),
                        TagPill(label: summary.label, color: statusColor, dense: true),
                      ],
                    ),
                    if (summary.isTracked) ...[
                      const SizedBox(height: 2),
                      Text(
                        summary.code == 'over'
                            ? '已到账 ¥${formatYuan(summary.receivedCents)} · 超出支出 ¥${formatYuan(summary.receivedCents - summary.expenseCents)}'
                            : '已到账 ¥${formatYuan(summary.receivedCents)} · 待报销 ¥${formatYuan(summary.remainingCents)}',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
              Switch.adaptive(
                value: summary.wanted,
                onChanged: (v) => ref.read(repositoryProvider).setReimburseWanted(tx.id, v),
              ),
            ],
          ),
          if (summary.isTracked) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: summary.progress,
                minHeight: 7,
                backgroundColor: statusColor.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text('原支出 ¥${formatYuan(tx.amountCents)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                const Spacer(),
                Text(
                  '已回收 ${(summary.progress * 100).round()}%',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w800, color: statusColor),
                ),
              ],
            ),
            if (mine.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final e in mine) _EntryRow(entry: e, accountName: accountName[e.accountId] ?? '已删除账户', onDelete: () => _deleteEntry(context, ref, e)),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => _showEntrySheet(context, ref, tx, summary),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(summary.remainingCents > 0 ? '登记报销到账（还差 ¥${formatYuan(summary.remainingCents)}）' : '继续登记报销到账'),
              ),
            ),
          ] else ...[
            const SizedBox(height: 4),
            Text('打开右侧开关即可标记为「待报销」；报销到账后登记金额和入账账户，可分多次登记。', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, height: 1.4)),
          ],
        ],
      ),
    );
  }

  Future<void> _deleteEntry(BuildContext context, WidgetRef ref, ReimbursementEntryRecord e) async {
    final ok = await confirmDialog(
      context,
      title: '删除这条报销到账？',
      message: '删除后已到账金额减少 ¥${formatYuan(e.amountCents)}，对应入账账户余额会同步回退。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteReimbursementEntry(e.id);
    if (!context.mounted) return;
    showAppSnack(context, '已删除报销到账记录');
  }

  Future<void> _showEntrySheet(BuildContext context, WidgetRef ref, TxRecord tx, ReimbursementSummary summary) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReimbursementEntrySheet(tx: tx, summary: summary),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.accountName, required this.onDelete});
  final ReimbursementEntryRecord entry;
  final String accountName;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
        decoration: BoxDecoration(
          color: AppColors.green.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('+¥${formatYuan(entry.amountCents)} · $accountName', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                  Text(
                    '${entry.occurredDate}${entry.note.isEmpty ? '' : ' · ${entry.note}'}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '删除这条到账',
              icon: Icon(Icons.close_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReimbursementEntrySheet extends ConsumerStatefulWidget {
  const _ReimbursementEntrySheet({required this.tx, required this.summary});
  final TxRecord tx;
  final ReimbursementSummary summary;

  @override
  ConsumerState<_ReimbursementEntrySheet> createState() => _ReimbursementEntrySheetState();
}

class _ReimbursementEntrySheetState extends ConsumerState<_ReimbursementEntrySheet> {
  late final TextEditingController _amount;
  final TextEditingController _note = TextEditingController();
  late String _accountId;
  late DateTime _occurredAt;
  bool _saving = false;
  int? _parsed;

  @override
  void initState() {
    super.initState();
    final defaultAmount = widget.summary.remainingCents > 0 ? widget.summary.remainingCents : widget.tx.amountCents;
    _amount = TextEditingController(text: formatYuan(defaultAmount, symbol: false));
    _parsed = defaultAmount;
    _amount.addListener(_onChanged);
    final data = ref.read(ledgerDataProvider).valueOrNull;
    final activeAccounts = data?.accounts.where((a) => !a.isArchived).toList() ?? const <AccountRecord>[];
    final preferred = activeAccounts.where((a) => a.id == widget.tx.accountId).firstOrNull;
    _accountId = preferred?.id ?? (activeAccounts.isNotEmpty ? activeAccounts.first.id : '');
    _occurredAt = DateTime.now();
  }

  @override
  void dispose() {
    _amount.removeListener(_onChanged);
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onChanged() {
    final next = parseYuanToCents(_amount.text);
    if (next != _parsed) setState(() => _parsed = next);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(widget.tx.occurredAt.isNotEmpty ? DateTime.tryParse(widget.tx.occurredAt)?.year ?? now.year - 1 : now.year - 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      locale: const Locale('zh', 'CN'),
      helpText: '选择到账日期',
    );
    if (picked != null && mounted) {
      setState(() => _occurredAt = DateTime(picked.year, picked.month, picked.day, _occurredAt.hour, _occurredAt.minute));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final cents = _parsed;
    if (cents == null) {
      showAppSnack(context, '请输入正确的报销金额', error: true);
      return;
    }
    if (_accountId.isEmpty) {
      showAppSnack(context, '还没有可用账户，请先添加账户', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).saveReimbursementEntry(
            transactionId: widget.tx.id,
            accountId: _accountId,
            amountCents: cents,
            occurredLocal: _occurredAt,
            note: _note.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showAppSnack(context, '已登记报销到账 ¥${formatYuan(cents)}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(context, '登记失败：$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = ref.watch(ledgerDataProvider).valueOrNull;
    final accounts = data?.accounts.where((a) => !a.isArchived).toList() ?? const <AccountRecord>[];
    final cents = _parsed;
    final totalAfter = widget.summary.receivedCents + (cents ?? 0);
    final remainAfter = widget.tx.amountCents - totalAfter;
    final afterLabel = remainAfter < 0 ? '超额报销' : (remainAfter == 0 ? '已报销' : '部分报销');
    final afterColor = remainAfter < 0 ? AppColors.tangerine : (remainAfter == 0 ? AppColors.green : AppColors.blue);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 30, offset: const Offset(0, -8))],
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 5,
                    decoration: BoxDecoration(color: scheme.outlineVariant.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const IconAvatar(icon: Icons.assignment_return_outlined, size: 44, color: AppColors.green),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('登记报销到账', style: theme.textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          Text('原支出 ¥${formatYuan(widget.tx.amountCents)} · 已到账 ¥${formatYuan(widget.summary.receivedCents)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('本次到账金额', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    prefixText: '¥ ',
                    prefixStyle: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
                    filled: true,
                    fillColor: AppColors.green.withValues(alpha: 0.09),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: AppColors.green, width: 1.6)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (widget.summary.remainingCents > 0)
                      ActionChip(
                        label: Text('补齐剩余 ¥${formatYuan(widget.summary.remainingCents)}'),
                        onPressed: () => _amount.text = formatYuan(widget.summary.remainingCents, symbol: false),
                        visualDensity: VisualDensity.compact,
                      ),
                    const Spacer(),
                    if (cents != null && cents > 0)
                      TagPill(
                        label: '${widget.summary.label} → $afterLabel',
                        color: afterColor,
                        dense: true,
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('入账账户', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                if (accounts.isEmpty)
                  Text('还没有可用账户', style: theme.textTheme.bodySmall)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: accounts.map((a) {
                      return ChoiceChip(
                        label: Text(a.name),
                        selected: _accountId == a.id,
                        onSelected: (_) => setState(() => _accountId = a.id),
                      );
                    }).toList(),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Text('到账日期', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.event_rounded, size: 17),
                      label: Text('${_occurredAt.year}/${_occurredAt.month}/${_occurredAt.day}', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _note,
                  maxLength: 80,
                  decoration: InputDecoration(
                    hintText: '备注（选填），例如：学院报销第一批',
                    counterText: '',
                    filled: true,
                    fillColor: scheme.surfaceContainerHighest.withValues(alpha: theme.brightness == Brightness.light ? 0.4 : 0.35),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving || cents == null || _accountId.isEmpty ? null : _save,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 52), backgroundColor: AppColors.green),
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded, size: 20),
                    label: Text(_saving ? '保存中…' : '确认登记到账'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
