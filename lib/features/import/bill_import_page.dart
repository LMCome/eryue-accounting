import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/bill_import.dart';
import '../../domain/category_rules.dart';
import '../../providers.dart';

class BillImportPage extends ConsumerStatefulWidget {
  const BillImportPage({super.key, this.initialText});
  final String? initialText;

  @override
  ConsumerState<BillImportPage> createState() => _BillImportPageState();
}

class _BillImportPageState extends ConsumerState<BillImportPage> {
  BillParseResult? _parsed;
  String? _fileName;
  List<CategoryRule> _rules = const [];
  Set<String> _existingSigs = const {};
  final Set<int> _selected = {};
  String? _accountId;
  bool _parsing = false;
  bool _importing = false;
  int _importProgress = 0;
  int _importTotal = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialText;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final parsed = BillImportService.parseText(initial);
        await _applyParsed(parsed, null, notifyError: false);
      });
    }
  }

  Future<void> _applyParsed(BillParseResult parsed, String? fileName, {bool notifyError = true}) async {
    final data = ref.read(ledgerDataProvider).valueOrNull;
    final rules = data == null ? <CategoryRule>[] : await CategoryRulesStore.loadOrSeed(data.categories);
    final existing = <String>{
      if (data != null)
        for (final t in data.transactions)
          if (t.deletedAt == null) txRecordSignature(t),
    };
    if (!mounted) return;
    final displayName = fileName ??
        (parsed.source == BillSource.wechat
            ? '微信支付账单.csv'
            : (parsed.source == BillSource.alipay ? '支付宝账单.csv' : '账单.csv'));
    setState(() {
      _fileName = displayName;
      _parsed = parsed;
      _rules = rules;
      _existingSigs = existing;
      _selected
        ..clear()
        ..addAll([
          for (var i = 0; i < parsed.rows.length; i++)
            if (!existing.contains(parsed.rows[i].signature)) i,
        ]);
    });
    if (notifyError && parsed.error != null) {
      showAppSnack(context, parsed.error!, error: true);
    }
  }

  Future<void> _pickFile() async {
    if (_parsing || _importing) return;
    setState(() => _parsing = true);
    try {
      final file = await openFile();
      if (file == null) {
        if (mounted) setState(() => _parsing = false);
        return;
      }
      final Uint8List bytes = await file.readAsBytes();
      final parsed = BillImportService.parseBytes(bytes);
      if (!mounted) return;
      setState(() => _parsing = false);
      await _applyParsed(parsed, file.name);
    } catch (e) {
      if (!mounted) return;
      setState(() => _parsing = false);
      showAppSnack(context, '读取账单失败：$e', error: true);
    }
  }

  String? _categoryForRow(ParsedBillRow row, List<CategoryRecord> categories) {
    final rule = CategoryRuleEngine.match(
      rules: _rules,
      categories: categories,
      txType: row.type,
      merchant: row.merchant,
      note: row.note,
    );
    if (rule != null) return rule.categoryId;
    return defaultImportCategoryId(type: row.type, categories: categories);
  }

  Future<void> _importSelected(List<AccountRecord> accounts, List<CategoryRecord> categories) async {
    final parsed = _parsed;
    if (parsed == null || _importing || _selected.isEmpty) return;
    final accountId = _accountId ?? defaultImportAccountId(source: parsed.source, accounts: accounts);
    if (accountId.isEmpty) {
      showAppSnack(context, '请先添加一个可用账户', error: true);
      return;
    }
    final indices = _selected.toList()..sort();
    setState(() {
      _importing = true;
      _importProgress = 0;
      _importTotal = indices.length;
    });
    final repo = ref.read(repositoryProvider);
    var imported = 0;
    try {
      for (final idx in indices) {
        final row = parsed.rows[idx];
        final categoryId = _categoryForRow(row, categories);
        if (categoryId == null) {
          throw StateError('缺少可用的${row.type == 'INCOME' ? '收入' : '支出'}分类');
        }
        await repo.saveTransaction(
          type: row.type,
          amountCents: row.amountCents,
          accountId: accountId,
          categoryId: categoryId,
          occurredLocal: row.occurredLocal,
          occurredAt: row.occurredAt,
          note: row.note,
          merchant: row.merchant,
          source: 'IMPORT',
        );
        imported++;
        if (mounted) setState(() => _importProgress = imported);
      }
      if (!mounted) return;
      setState(() {
        _importing = false;
        _parsed = null;
        _fileName = null;
        _selected.clear();
      });
      ref.invalidate(ledgerDataProvider);
      showAppSnack(context, '已导入 $imported 笔账单，正在同步到你的服务器');
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      ref.invalidate(ledgerDataProvider);
      showAppSnack(context, '已导入 $imported 笔，后续失败：$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final asyncData = ref.watch(ledgerDataProvider);
    final data = asyncData.valueOrNull;
    final accounts = data?.accounts.where((a) => a.deletedAt == null && !a.isArchived).toList() ?? const <AccountRecord>[];
    final categories = data?.categories.where((c) => c.deletedAt == null).toList() ?? const <CategoryRecord>[];
    final parsed = _parsed;
    final effectiveAccountId = _accountId ?? (parsed == null ? '' : defaultImportAccountId(source: parsed.source, accounts: accounts));
    final duplicates = parsed == null
        ? 0
        : parsed.rows.where((r) => _existingSigs.contains(r.signature)).length;
    final freshCount = parsed == null ? 0 : parsed.rows.length - duplicates;

    return Scaffold(
      appBar: AppBar(title: const Text('账单导入')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ImportHero(
                    parsing: _parsing,
                    fileName: _fileName,
                    onPick: _pickFile,
                  ),
                  if (parsed != null && parsed.error == null) ...[
                    const SizedBox(height: 16),
                    _ImportSummaryCard(
                      source: parsed.source,
                      total: parsed.rows.length,
                      fresh: freshCount,
                      duplicates: duplicates,
                      selected: _selected.length,
                    ),
                    const SizedBox(height: 18),
                    const SectionHeader(title: '导入到账户'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: accounts.map((a) {
                        final selected = effectiveAccountId == a.id;
                        return ChoiceChip(
                          avatar: Icon(
                            accountIconData(a.type),
                            size: 16,
                            color: selected ? scheme.onPrimary : hexColor(a.color),
                          ),
                          label: Text(a.name),
                          selected: selected,
                          onSelected: _importing ? null : (_) => setState(() => _accountId = a.id),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(child: SectionHeader(title: '账单明细 ${parsed.rows.length} 笔')),
                        if (parsed.rows.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: TextButton(
                              onPressed: _importing
                                  ? null
                                  : () => setState(() {
                                        final selectable = <int>[
                                          for (var i = 0; i < parsed.rows.length; i++)
                                            if (!_existingSigs.contains(parsed.rows[i].signature)) i,
                                        ];
                                        if (_selected.length == selectable.length) {
                                          _selected.clear();
                                        } else {
                                          _selected
                                            ..clear()
                                            ..addAll(selectable);
                                        }
                                      }),
                              child: Text(_selected.length == freshCount && freshCount > 0 ? '取消全选' : '全选'),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (parsed != null && parsed.error == null && parsed.rows.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverToBoxAdapter(
                child: SoftCard(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text('没有可导入的收支记录', style: theme.textTheme.titleMedium),
                    ),
                  ),
                ),
              ),
            ),
          if (parsed != null && parsed.error == null)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverList.builder(
                itemCount: parsed.rows.length,
                itemBuilder: (ctx, i) {
                  final row = parsed.rows[i];
                  final duplicate = _existingSigs.contains(row.signature);
                  final checked = _selected.contains(i) && !duplicate;
                  final categoryId = _categoryForRow(row, categories);
                  CategoryRecord? category;
                  for (final c in categories) {
                    if (c.id == categoryId) {
                      category = c;
                      break;
                    }
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _BillRowTile(
                      row: row,
                      category: category,
                      duplicate: duplicate,
                      checked: checked,
                      onTap: duplicate || _importing ? null : () => setState(() => checked ? _selected.remove(i) : _selected.add(i)),
                    ),
                  );
                },
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
      bottomNavigationBar: parsed != null && parsed.error == null && parsed.rows.isNotEmpty
          ? SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF20335F).withValues(alpha: 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: FilledButton(
                  onPressed: _importing || _selected.isEmpty || accounts.isEmpty
                      ? null
                      : () => _importSelected(accounts, categories),
                  child: Text(
                    _importing
                        ? '导入中 $_importProgress/$_importTotal'
                        : (_selected.isEmpty ? '请选择要导入的账单' : '导入 ${_selected.length} 笔'),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _ImportHero extends StatelessWidget {
  const _ImportHero({required this.parsing, required this.fileName, required this.onPick});
  final bool parsing;
  final String? fileName;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : AppColors.ink;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark ? [const Color(0xFF3B3320), const Color(0xFF45301F)] : [AppColors.lemon, const Color(0xFFFFC84D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          if (!dark)
            BoxShadow(
              color: const Color(0xFFF0A21C).withValues(alpha: 0.24),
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
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(17)),
                child: const Icon(Icons.file_upload_rounded, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '微信 / 支付宝账单',
                      style: AppTheme.cjkTitleStyle(fontSize: 21, color: ink, letterSpacing: 0.5),
                    ),
                    if (fileName != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        fileName!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink.withValues(alpha: 0.65)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _SourcePill(label: '微信支付', color: const Color(0xFF07C160)),
              const SizedBox(width: 8),
              _SourcePill(label: '支付宝', color: const Color(0xFF1677FF)),
              const Spacer(),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: parsing ? null : onPick,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 46),
                backgroundColor: dark ? AppColors.lemon : AppColors.ink,
                foregroundColor: dark ? AppColors.ink : Colors.white,
                textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
              ),
              icon: parsing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.folder_open_rounded, size: 20),
              label: Text(parsing ? '正在解析…' : (fileName == null ? '选择账单文件' : '重新选择文件')),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.86), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
        ],
      ),
    );
  }
}

class _ImportSummaryCard extends StatelessWidget {
  const _ImportSummaryCard({
    required this.source,
    required this.total,
    required this.fresh,
    required this.duplicates,
    required this.selected,
  });

  final BillSource source;
  final int total;
  final int fresh;
  final int duplicates;
  final int selected;

  @override
  Widget build(BuildContext context) {
    final color = source == BillSource.wechat ? const Color(0xFF07C160) : const Color(0xFF1677FF);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconAvatar(
                icon: source == BillSource.wechat ? Icons.chat_bubble_rounded : Icons.account_balance_wallet_rounded,
                color: color,
                size: 40,
              ),
              const SizedBox(width: 10),
              Text('${source.label}账单', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              TagPill(label: '已选 $selected', color: color),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _Metric(label: '总计', value: '$total', color: Theme.of(context).colorScheme.onSurface)),
              Expanded(child: _Metric(label: '新记录', value: '$fresh', color: color)),
              Expanded(child: _Metric(label: '重复', value: '$duplicates', color: AppColors.tangerine)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: AppTheme.numberStyle(fontSize: 23, fontWeight: FontWeight.w700, color: color)),
        const SizedBox(height: 2),
        Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _BillRowTile extends StatelessWidget {
  const _BillRowTile({
    required this.row,
    required this.category,
    required this.duplicate,
    required this.checked,
    this.onTap,
  });

  final ParsedBillRow row;
  final CategoryRecord? category;
  final bool duplicate;
  final bool checked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isIncome = row.type == 'INCOME';
    final color = isIncome ? AppColors.green : scheme.onSurface;
    final dt = row.occurredLocal;
    final timeText = '${dt.month}月${dt.day}日 ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final noteLine = row.note.trim().isEmpty ? timeText : '$timeText · ${row.note.trim()}';
    return Opacity(
      opacity: duplicate ? 0.55 : 1,
      child: SoftCard(
        radius: 20,
        padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
        onTap: onTap,
        child: Row(
          children: [
            SizedBox(
              width: 34,
              child: Checkbox(
                value: checked,
                onChanged: duplicate ? null : (_) => onTap?.call(),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
            ),
            CategoryAvatar(
              icon: category?.icon,
              name: category?.name,
              colorHex: category?.color,
              size: 40,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          row.merchant,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
                        ),
                      ),
                      if (duplicate) ...[
                        const SizedBox(width: 6),
                        const TagPill(label: '重复', color: AppColors.tangerine, dense: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    noteLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${isIncome ? '+' : '-'}¥${formatYuan(row.amountCents)}',
                  style: AppTheme.numberStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  category?.name ?? '未分类',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
