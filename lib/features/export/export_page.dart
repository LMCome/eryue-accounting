import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../providers.dart';

class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  String _preset = 'thisMonth';
  DateTimeRange? _customRange;
  bool _exporting = false;
  String _format = 'csv';

  (DateTime, DateTime) _range() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_preset) {
      case 'lastMonth':
        final start = DateTime(now.year, now.month - 1, 1);
        final end = DateTime(now.year, now.month, 1).subtract(const Duration(days: 1));
        return (start, end);
      case 'thisYear':
        return (DateTime(now.year, 1, 1), today);
      case 'last30':
        return (today.subtract(const Duration(days: 29)), today);
      case 'custom':
        final r = _customRange;
        if (r != null) return (r.start, r.end);
        return (DateTime(now.year, now.month, 1), today);
      case 'thisMonth':
      default:
        return (DateTime(now.year, now.month, 1), today);
    }
  }

  String _labelFor(String preset) {
    switch (preset) {
      case 'lastMonth':
        return '上月';
      case 'thisYear':
        return '今年';
      case 'last30':
        return '近 30 天';
      case 'custom':
        return '自定义';
      default:
        return '本月';
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _customRange ?? DateTimeRange(start: DateTime(now.year, now.month, 1), end: now),
      locale: const Locale('zh', 'CN'),
      helpText: '选择导出日期范围',
      saveText: '确定',
    );
    if (r != null && mounted) {
      setState(() {
        _customRange = r;
        _preset = 'custom';
      });
    }
  }

  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final (start, end) = _range();
      final from = dateOfLocal(start);
      final to = dateOfLocal(end);
      final ext = _format == 'xlsx' ? 'xlsx' : 'csv';
      final bytes = await ref.read(apiClientProvider).getBytes('/export/transactions.$ext', query: {'from': from, 'to': to});
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'eryue_transactions_${from}_$to.$ext'));
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      setState(() => _exporting = false);
      await showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导出完成', style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text('日期范围：$from 至 $to', style: Theme.of(ctx).textTheme.bodyMedium),
                const SizedBox(height: 4),
                Text(
                  '${(bytes.length / 1024).toStringAsFixed(1)} KB · ${ext == 'xlsx' ? 'Excel 工作簿' : 'CSV · UTF-8'}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(file.path, style: Theme.of(ctx).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      await Share.shareXFiles([XFile(file.path)], subject: '贰月记账账单导出 $from ~ $to');
                    },
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('分享 / 发送'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, '导出失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = ref.watch(ledgerDataProvider).valueOrNull;
    final (start, end) = _range();
    final from = dateOfLocal(start);
    final to = dateOfLocal(end);
    final count = data?.transactions.where((t) => t.occurredDate.compareTo(from) >= 0 && t.occurredDate.compareTo(to) <= 0).length ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('导出账单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
        children: [
          SoftCard(
            padding: const EdgeInsets.all(18),
            radius: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(16)),
                      child: const Icon(Icons.table_view_rounded, color: AppColors.ink, size: 23),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text('导出账单', style: theme.textTheme.titleLarge?.copyWith(fontSize: 22)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: AppColors.blueSoft, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        _format == 'xlsx' ? 'XLSX' : 'CSV',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: AppColors.blueDark),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text('日期范围', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['thisMonth', 'lastMonth', 'thisYear', 'last30', 'custom'].map((key) {
                    final selected = _preset == key;
                    return ChoiceChip(
                      label: Text(_labelFor(key)),
                      selected: selected,
                      onSelected: (_) {
                        if (key == 'custom') {
                          _pickCustomRange();
                        } else {
                          setState(() => _preset = key);
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: theme.brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.55) : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.date_range_rounded, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$from 至 $to · $count 笔',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('导出格式', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('CSV'),
                      selected: _format == 'csv',
                      onSelected: (_) => setState(() => _format = 'csv'),
                    ),
                    ChoiceChip(
                      label: const Text('Excel (.xlsx)'),
                      selected: _format == 'xlsx',
                      onSelected: (_) => setState(() => _format = 'xlsx'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _exporting ? null : _export,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                    icon: _exporting
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.download_rounded, size: 19),
                    label: Text(_exporting ? '正在导出…' : '导出并分享 ${_format == 'xlsx' ? 'Excel' : 'CSV'}'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text('CSV · UTF-8   /   Excel · XLSX', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
