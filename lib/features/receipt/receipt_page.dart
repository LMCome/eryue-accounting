import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/formatters.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';

class ReceiptPage extends ConsumerStatefulWidget {
  const ReceiptPage({super.key, this.initialMonth});
  final String? initialMonth;

  @override
  ConsumerState<ReceiptPage> createState() => _ReceiptPageState();
}

class _ReceiptPageState extends ConsumerState<ReceiptPage> {
  final GlobalKey _captureKey = GlobalKey();
  String _mode = 'month';
  late String _month;
  late int _year;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth ?? currentMonth();
    _year = int.tryParse(_month.split('-').first) ?? DateTime.now().year;
  }

  int get _monthNumber => int.tryParse(_month.split('-').last) ?? 1;

  Future<File> _capture() async {
    final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) throw StateError('小票还没有准备好');
    await WidgetsBinding.instance.endOfFrame;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('生成图片失败');
    final dir = await getTemporaryDirectory();
    final name = _mode == 'month' ? 'eryue_receipt_$_month.png' : 'eryue_annual_$_year.png';
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _capture();
      final ok = await NativeBridge.saveImageToGallery(file.path);
      if (!mounted) return;
      showAppSnack(context, ok == true ? '小票已保存到相册' : '保存失败，可以先用「分享」发给好友或保存到文件', error: ok != true);
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, '生成小票失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await _capture();
      final title = _mode == 'month' ? '$_monthNumber 月消费小票' : '$_year 年度消费总结';
      await Share.shareXFiles([XFile(file.path)], subject: '贰月记账 · $title');
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, '分享失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeMonth(int delta) {
    final next = shiftMonth(_month, delta);
    final y = int.tryParse(next.split('-').first) ?? _year;
    setState(() {
      _month = next;
      _year = y;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final async = ref.watch(ledgerDataProvider);
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('消费小票')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: dark ? scheme.surfaceContainerHighest.withValues(alpha: 0.6) : AppColors.blueSoft.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          _ModeTab(label: '月度小票', selected: _mode == 'month', onTap: () => setState(() => _mode = 'month')),
                          _ModeTab(label: '年度总结', selected: _mode == 'year', onTap: () => setState(() => _mode = 'year')),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _RoundIconButton(
                          icon: Icons.chevron_left_rounded,
                          onTap: () {
                            if (_mode == 'month') {
                              _changeMonth(-1);
                            } else {
                              setState(() => _year -= 1);
                            }
                          },
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              _mode == 'month' ? '${_month.replaceFirst('-', ' 年 ')} 月' : '$_year 年',
                              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ),
                        _RoundIconButton(
                          icon: Icons.chevron_right_rounded,
                          onTap: () {
                            final nowY = DateTime.now().year;
                            final nowM = currentMonth();
                            if (_mode == 'month') {
                              if (_month.compareTo(nowM) < 0) _changeMonth(1);
                            } else if (_year < nowY) {
                              setState(() => _year += 1);
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: RepaintBoundary(
                        key: _captureKey,
                        child: _mode == 'month'
                            ? _MonthlyReceipt(month: _month, data: data)
                            : _AnnualReceipt(year: _year, data: data),
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border(top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _save,
                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: const Icon(Icons.download_rounded, size: 19),
                          label: const Text('保存图片'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _share,
                          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                          icon: _busy
                              ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.share_rounded, size: 18),
                          label: Text(_busy ? '生成中…' : '分享小票'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: selected ? Colors.white : scheme.onSurfaceVariant),
          ),
        ),
      ),
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: const CircleBorder(),
      elevation: 0,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6))),
          child: Icon(icon, size: 20, color: scheme.onSurface),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 小票纸张外观
// ---------------------------------------------------------------------------

const _paper = Color(0xFFFFF8EA);
const _paperBackdrop = Color(0xFFEDE1CE);
const _ink = Color(0xFF2A211B);
const _inkSoft = Color(0xFF6F6256);
const _lineWarm = Color(0xFFE3D3BA);
const _orangeStamp = Color(0xFFE8602C);
const _blueStamp = Color(0xFF2F5BEA);
const _greenInk = Color(0xFF248A5C);

class _ReceiptFrame extends StatelessWidget {
  const _ReceiptFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _paperBackdrop,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
      child: CustomPaint(
        painter: _ReceiptPainter(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
          child: child,
        ),
      ),
    );
  }
}

class _ReceiptPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const tooth = 11.0;
    final count = (size.width / tooth).floor();
    final startX = (size.width - count * tooth) / 2;
    final path = Path()
      ..moveTo(0, 8)
      ..quadraticBezierTo(0, 0, 8, 0)
      ..lineTo(size.width - 8, 0)
      ..quadraticBezierTo(size.width, 0, size.width, 8)
      ..lineTo(size.width, size.height - 9);
    for (var i = count - 1; i >= 0; i--) {
      final x1 = startX + i * tooth;
      path
        ..lineTo(x1 + tooth * 0.5, size.height)
        ..lineTo(x1, size.height - 9);
    }
    path
      ..lineTo(0, 8)
      ..close();
    canvas.drawShadow(path, const Color(0x553B2A18), 7, false);
    canvas.drawPath(path, Paint()..color = _paper);
    // 内侧细虚线，像票据撕口
    final borderPaint = Paint()
      ..color = const Color(0x33B9A589)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _ReceiptPainter oldDelegate) => false;
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider({this.height = 20});
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: const CustomPaint(painter: _DashPainter(_lineWarm)),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.3;
    var x = 0.0;
    final y = size.height / 2;
    while (x < size.width) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 5, size.width), y), p);
      x += 9;
    }
  }

  @override
  bool shouldRepaint(covariant _DashPainter oldDelegate) => oldDelegate.color != color;
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.top, required this.bottom, required this.color, this.angle = -0.14, this.width = 94});
  final String top;
  final String bottom;
  final Color color;
  final double angle;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: angle,
      child: Container(
        width: width,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.85), width: 2.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(top, style: TextStyle(fontFamily: AppTheme.displayCjkFont, fontSize: 12.5, color: color, height: 1.1, letterSpacing: 1)),
            const SizedBox(height: 2),
            Text(bottom, style: AppTheme.numberStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color, letterSpacing: 0.7)),
          ],
        ),
      ),
    );
  }
}

TextStyle _paperNumber(double size, {FontWeight weight = FontWeight.w700, Color color = _ink, double? height}) =>
    AppTheme.numberStyle(fontSize: size, fontWeight: weight, color: color, height: height);

TextStyle _paperTitle(double size) => AppTheme.cjkTitleStyle(fontSize: size, color: _ink, letterSpacing: 1.0);

// ---------------------------------------------------------------------------
// 月度小票
// ---------------------------------------------------------------------------

class _MonthlyReceipt extends StatelessWidget {
  const _MonthlyReceipt({required this.month, required this.data});
  final String month;
  final LedgerData data;

  @override
  Widget build(BuildContext context) {
    final stats = LocalStatsService.monthly(
      month: month,
      catType: 'EXPENSE',
      transactions: data.transactions,
      categories: data.categories,
      budgets: data.budgets,
      accounts: data.accounts,
      reimbursements: data.reimbursementEntries,
      topLimit: 1,
    );
    final catMap = {for (final c in data.categories) c.id: c};
    final topCats = stats.categories.take(5).toList();
    final largest = stats.topTransactions.isEmpty ? null : stats.topTransactions.first;
    final part = month.split('-');
    final yearNum = part.isNotEmpty ? part[0] : '';
    final monthNum = part.length > 1 ? int.tryParse(part[1]) ?? 0 : 0;
    final budget = stats.summary.budget;
    final budgetPct = budget?.progress ?? 0;
    final realCount = stats.transactionCount;
    final hasSpend = stats.expenseCents > 0;
    final largestCat = largest?.categoryId == null ? null : catMap[largest!.categoryId];
    final reimb = stats.reimbursementCents;
    return _ReceiptFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ERYUE · MONTHLY RECEIPT', style: AppTheme.numberStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _inkSoft, letterSpacing: 1.4)),
                    const SizedBox(height: 8),
                    Text('$monthNum月消费小票', style: _paperTitle(28)),
                    const SizedBox(height: 6),
                    Text('$yearNum 年 $monthNum 月 · 1 日 — ${monthLastDate(month).substring(8)} 日', style: const TextStyle(fontSize: 11.5, color: _inkSoft, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(999)),
                    child: Text('NO. $yearNum${monthNum.toString().padLeft(2, '0')}', style: AppTheme.numberStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _paper, letterSpacing: 0.8)),
                  ),
                  const SizedBox(height: 8),
                  const MascotImage(size: 66),
                ],
              ),
            ],
          ),
          const _DashedDivider(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('本月总支出', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _inkSoft, letterSpacing: 0.5)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Text('¥', style: _paperNumber(22, weight: FontWeight.w600, color: _orangeStamp)),
                          ),
                          const SizedBox(width: 4),
                          Text(hasSpend ? formatYuan(stats.expenseCents) : '0.00', style: _paperNumber(44, height: 1.0)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (stats.savingsRate != null)
                _Stamp(
                  top: '结余率',
                  bottom: '${(stats.savingsRate! * 100).round()}%',
                  color: stats.savingsRate! >= 0 ? _blueStamp : _orangeStamp,
                  angle: -0.12,
                  width: 82,
                ),
            ],
          ),
          if (reimb > 0) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(color: _greenInk.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(8)),
              child: Text('含报销回收 ¥${formatYuan(reimb)} · 实际支出 ¥${formatYuan(stats.expenseCents - reimb < 0 ? 0 : stats.expenseCents - reimb)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _greenInk)),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFF6EBD8), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(child: _MiniStat(label: '本月收入', value: '¥${formatYuan(stats.incomeCents)}', color: _greenInk)),
                Container(width: 1, height: 24, color: _lineWarm),
                Expanded(child: _MiniStat(label: '本月结余', value: '¥${formatYuan(stats.balanceCents)}', color: stats.balanceCents >= 0 ? _blueStamp : _orangeStamp)),
                Container(width: 1, height: 24, color: _lineWarm),
                Expanded(child: _MiniStat(label: '记账笔数', value: '$realCount 笔', color: _ink)),
              ],
            ),
          ),
          const _DashedDivider(height: 22),
          Text('消费去向 TOP ${topCats.length > 5 ? 5 : topCats.length}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _ink, letterSpacing: 0.4)),
          const SizedBox(height: 8),
          if (topCats.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('这个月还没有支出，小票上是空白的。', style: TextStyle(fontSize: 12, color: _inkSoft)),
            )
          else
            ...topCats.map((c) {
              final pct = stats.expenseCents > 0 ? (c.amountCents / stats.expenseCents) : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(color: hexColor(c.color).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
                          child: Icon(categoryIconData(c.icon, c.name), size: 15, color: hexColor(c.color)),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(c.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink)),
                        ),
                        Text('${c.transactionCount} 笔', style: const TextStyle(fontSize: 10.5, color: _inkSoft, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 10),
                        Text('¥${formatYuan(c.amountCents)}', style: _paperNumber(14.5, color: _ink)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const SizedBox(width: 37),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: pct.clamp(0, 1).toDouble(),
                              minHeight: 5,
                              backgroundColor: _lineWarm.withValues(alpha: 0.7),
                              valueColor: AlwaysStoppedAnimation<Color>(hexColor(c.color)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 38,
                          child: Text('${(pct * 100).toStringAsFixed(0)}%', textAlign: TextAlign.right, style: _paperNumber(10.5, weight: FontWeight.w600, color: _inkSoft)),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
          const _DashedDivider(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('最大单笔', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _ink)),
                    const SizedBox(height: 6),
                    if (largest == null)
                      const Text('暂无', style: TextStyle(fontSize: 12, color: _inkSoft))
                    else ...[
                      Text(
                        (largest.merchant != null && largest.merchant!.isNotEmpty) ? largest.merchant! : (largest.categoryName.isNotEmpty ? largest.categoryName : '一笔支出'),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: _ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${largest.occurredDate.substring(5)} · ${largestCat?.name ?? largest.categoryName}',
                        style: const TextStyle(fontSize: 11, color: _inkSoft, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              if (largest != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('-¥${formatYuan(largest.amountCents)}', style: _paperNumber(20, color: _orangeStamp)),
                    const SizedBox(height: 2),
                    const Text('单笔最高', style: TextStyle(fontSize: 10, color: _inkSoft, fontWeight: FontWeight.w600)),
                  ],
                ),
            ],
          ),
          const _DashedDivider(height: 22),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('记账 ${_recordDaysLabel(stats, data, month)} 天', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _inkSoft)),
                    const SizedBox(height: 3),
                    Text(
                      budget == null
                          ? '还没有设置本月预算'
                          : (budget.isOverBudget
                              ? '预算超支 ¥${formatYuan(budget.spentCents - budget.amountCents)}'
                              : '预算用了 ${(budgetPct * 100).round()}% · 还剩 ¥${formatYuan(budget.remainingCents)}'),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _inkSoft),
                    ),
                  ],
                ),
              ),
              _Stamp(
                top: '贰月记账',
                bottom: '本月小票',
                color: _orangeStamp,
                angle: -0.1,
                width: 88,
              ),
            ],
          ),
          if (budget != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: budgetPct.clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: _lineWarm.withValues(alpha: 0.7),
                valueColor: AlwaysStoppedAnimation<Color>(budget.isOverBudget ? _orangeStamp : _blueStamp),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFF6EBD8), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                const MascotImage(size: 30),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    hasSpend
                        ? _monthOneLiner(stats, topCats, data, month)
                        : '这个月还没有记账，下个月一起把小票填满。',
                    style: const TextStyle(fontSize: 11.5, height: 1.35, fontWeight: FontWeight.w700, color: _inkSoft),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Container(height: 1, color: _lineWarm),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('贰月记账 · 每一笔都算数', style: AppTheme.numberStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _inkSoft, letterSpacing: 0.6)),
              ),
              Expanded(child: Container(height: 1, color: _lineWarm)),
            ],
          ),
        ],
      ),
    );
  }

  int _recordDaysLabel(MonthlyStats stats, LedgerData data, String month) {
    final days = data.transactions
        .where((t) => t.deletedAt == null && t.occurredDate.startsWith('$month-') && (t.type == 'EXPENSE' || t.type == 'INCOME'))
        .map((t) => t.occurredDate)
        .toSet()
        .length;
    return days;
  }

  String _monthOneLiner(MonthlyStats stats, List<CategoryStat> topCats, LedgerData data, String month) {
    if (topCats.isEmpty) return '这个月还没有支出，下个月继续加油。';
    final top = topCats.first;
    final share = stats.expenseCents > 0 ? (top.amountCents * 100 / stats.expenseCents).round() : 0;
    final prev = stats.previousMonth;
    final prefix = '${top.name}花得最多，占 $share%';
    final prevExpense = stats.expenseCents - stats.expenseDeltaCents;
    if (prevExpense <= 0) return '$prefix，共 ${stats.transactionCount} 笔。';
    if (stats.expenseDeltaCents > 0) return '$prefix；比 ${formatMonthLabel(prev)} 多花 ¥${formatYuan(stats.expenseDeltaCents.abs())}。';
    if (stats.expenseDeltaCents < 0) return '$prefix；比 ${formatMonthLabel(prev)} 少花 ¥${formatYuan(stats.expenseDeltaCents.abs())}。';
    return '$prefix，共 ${stats.transactionCount} 笔。';
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: _inkSoft, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: _paperNumber(13.5, color: color)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 年度总结（同纸张风格长卷）
// ---------------------------------------------------------------------------

class _AnnualReceipt extends StatelessWidget {
  const _AnnualReceipt({required this.year, required this.data});
  final int year;
  final LedgerData data;

  @override
  Widget build(BuildContext context) {
    var totalExpense = 0;
    var totalIncome = 0;
    var totalReimburse = 0;
    final catTotals = <String, int>{};
    final catCounts = <String, int>{};
    final monthExpenses = List<int>.filled(12, 0);
    final daySet = <String>{};
    TxRecord? largest;
    var expenseCount = 0;
    final catMap = {for (final c in data.categories) c.id: c};
    for (final tx in data.transactions) {
      if (tx.deletedAt != null || !tx.occurredDate.startsWith('$year-')) continue;
      if (tx.type == 'EXPENSE') {
        totalExpense += tx.amountCents;
        expenseCount++;
        daySet.add(tx.occurredDate);
        final m = int.tryParse(tx.occurredDate.split('-').elementAt(1)) ?? 1;
        monthExpenses[(m - 1).clamp(0, 11)] += tx.amountCents;
        if (tx.categoryId != null) {
          final cat = catMap[tx.categoryId];
          final topId = cat?.parentId ?? cat?.id;
          if (topId != null) {
            catTotals[topId] = (catTotals[topId] ?? 0) + tx.amountCents;
            catCounts[topId] = (catCounts[topId] ?? 0) + 1;
          }
        }
        if (largest == null || tx.amountCents > largest.amountCents) largest = tx;
      } else if (tx.type == 'INCOME') {
        totalIncome += tx.amountCents;
        daySet.add(tx.occurredDate);
      }
    }
    for (final e in data.reimbursementEntries) {
      if (e.deletedAt == null && e.occurredDate.startsWith('$year-')) totalReimburse += e.amountCents;
    }
    final cats = catTotals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final activeMonths = monthExpenses.where((v) => v > 0).length;
    final maxMonth = monthExpenses.reduce(math.max);
    final top5 = cats.take(5).toList();
    final balance = totalIncome + totalReimburse - totalExpense;
    final largestCat = largest?.categoryId == null ? null : catMap[largest!.categoryId];
    final bestIdx = maxMonth > 0 ? monthExpenses.indexOf(maxMonth) : -1;
    return _ReceiptFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ERYUE · ANNUAL SCROLL', style: AppTheme.numberStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _inkSoft, letterSpacing: 1.4)),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('$year 年度消费总结', style: _paperTitle(25)),
                    ),
                    const SizedBox(height: 6),
                    Text('12 个月 · 记账 ${daySet.length} 天 · $expenseCount 笔支出', style: const TextStyle(fontSize: 11.5, color: _inkSoft, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MascotImage(size: 68),
                ],
              ),
            ],
          ),
          const _DashedDivider(height: 16),
          const Text('全年总支出', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _inkSoft)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('¥', style: _paperNumber(22, weight: FontWeight.w600, color: _orangeStamp)),
              ),
              const SizedBox(width: 4),
              Text(expenseCount > 0 ? formatYuan(totalExpense) : '0.00', style: _paperNumber(42, height: 1.0)),
            ],
          ),
          if (totalReimburse > 0) ...[
            const SizedBox(height: 6),
            Text('含报销回收 ¥${formatYuan(totalReimburse)} · 实际支出 ¥${formatYuan(totalExpense - totalReimburse < 0 ? 0 : totalExpense - totalReimburse)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _greenInk)),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFF6EBD8), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                Expanded(child: _MiniStat(label: '全年收入', value: '¥${formatYuan(totalIncome)}', color: _greenInk)),
                Container(width: 1, height: 24, color: _lineWarm),
                Expanded(child: _MiniStat(label: '全年结余', value: '¥${formatYuan(balance)}', color: balance >= 0 ? _blueStamp : _orangeStamp)),
                Container(width: 1, height: 24, color: _lineWarm),
                Expanded(child: _MiniStat(label: '有支出月份', value: '$activeMonths / 12', color: _ink)),
              ],
            ),
          ),
          const _DashedDivider(height: 20),
          const Text('每月支出走势', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 10),
          SizedBox(
            height: 118,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(12, (i) {
                final value = monthExpenses[i];
                final ratio = maxMonth <= 0 ? 0.0 : value / maxMonth;
                final isBest = i == bestIdx;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (isBest && value > 0)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text('最多', style: _paperNumber(7.5, weight: FontWeight.w600, color: _orangeStamp)),
                          ),
                        Container(
                          height: value <= 0 ? 3 : 14 + 62 * ratio,
                          decoration: BoxDecoration(
                            color: value <= 0 ? _lineWarm : (isBest ? _orangeStamp : _blueStamp.withValues(alpha: 0.72)),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('${i + 1}', style: _paperNumber(8.5, weight: FontWeight.w600, color: _inkSoft)),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
          if (bestIdx >= 0 && maxMonth > 0) ...[
            const SizedBox(height: 4),
            Text('${bestIdx + 1} 月花得最多，共 ¥${formatYuan(maxMonth)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _inkSoft)),
          ],
          const _DashedDivider(height: 20),
          Text('年度消费 TOP ${top5.length}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 8),
          if (top5.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('这一年还没有支出记录。', style: TextStyle(fontSize: 12, color: _inkSoft)),
            )
          else
            ...top5.asMap().entries.map((entry) {
              final rank = entry.key + 1;
              final item = entry.value;
              final cat = catMap[item.key];
              final color = hexColor(cat?.color ?? '#3568FF');
              final pct = totalExpense > 0 ? item.value / totalExpense : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: rank == 1 ? _orangeStamp : const Color(0xFFF0E2CC), shape: BoxShape.circle),
                      child: Text('$rank', style: _paperNumber(11, color: rank == 1 ? _paper : _inkSoft)),
                    ),
                    const SizedBox(width: 9),
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
                      child: Icon(categoryIconData(cat?.icon, cat?.name ?? ''), size: 15, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(cat?.name ?? '其他', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
                          const SizedBox(height: 2),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(value: pct.clamp(0, 1).toDouble(), minHeight: 4, backgroundColor: _lineWarm.withValues(alpha: 0.7), valueColor: AlwaysStoppedAnimation<Color>(color)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('¥${formatYuan(item.value)}', style: _paperNumber(13.5)),
                        Text('${(pct * 100).toStringAsFixed(0)}%', style: _paperNumber(9.5, weight: FontWeight.w600, color: _inkSoft)),
                      ],
                    ),
                  ],
                ),
              );
            }),
          const _DashedDivider(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('年度最大单笔', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _ink)),
                    const SizedBox(height: 5),
                    if (largest == null)
                      const Text('暂无', style: TextStyle(fontSize: 12, color: _inkSoft))
                    else ...[
                      Text(
                        (largest.merchant.isNotEmpty ? largest.merchant : (largestCat?.name ?? '一笔支出')),
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: _ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text('${largest.occurredDate} · ${largestCat?.name ?? ''}', style: const TextStyle(fontSize: 11, color: _inkSoft, fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
              if (largest != null)
                Text('-¥${formatYuan(largest.amountCents)}', style: _paperNumber(20, color: _orangeStamp)),
            ],
          ),
          const SizedBox(height: 14),
          Center(
            child: _Stamp(top: '贰月记账', bottom: '年度总结 · $year', color: _blueStamp, angle: -0.06, width: 128),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: const Color(0xFFF6EBD8), borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                const MascotImage(size: 30),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    expenseCount == 0
                        ? '这一年还没有记账，新的一年从第一笔开始。'
                        : (totalReimburse > 0
                            ? '记账 ${daySet.length} 天，共 $expenseCount 笔支出；报销帮你回收了 ¥${formatYuan(totalReimburse)}。'
                            : '记账 ${daySet.length} 天，共 $expenseCount 笔支出；每一笔都算数。'),
                    style: const TextStyle(fontSize: 11.5, height: 1.35, fontWeight: FontWeight.w700, color: _inkSoft),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const _ReceiptFooter(),
        ],
      ),
    );
  }
}

class _ReceiptFooter extends StatelessWidget {
  const _ReceiptFooter();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Container(height: 1, color: _lineWarm)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text('贰月记账 · 每一笔都算数', style: AppTheme.numberStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _inkSoft, letterSpacing: 0.6)),
        ),
        Expanded(child: Container(height: 1, color: _lineWarm)),
      ],
    );
  }
}
