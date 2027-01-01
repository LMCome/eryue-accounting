import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../providers.dart';

Future<void> showBalanceAdjustmentSheet(
  BuildContext context,
  WidgetRef ref, {
  required AccountRecord account,
  required int balanceCents,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BalanceAdjustmentSheet(account: account, balanceCents: balanceCents),
  );
}

class _BalanceAdjustmentSheet extends ConsumerStatefulWidget {
  const _BalanceAdjustmentSheet({required this.account, required this.balanceCents});

  final AccountRecord account;
  final int balanceCents;

  @override
  ConsumerState<_BalanceAdjustmentSheet> createState() => _BalanceAdjustmentSheetState();
}

class _BalanceAdjustmentSheetState extends ConsumerState<_BalanceAdjustmentSheet> {
  late final TextEditingController _actual;
  final TextEditingController _note = TextEditingController();
  String _reason = '对账补齐';
  bool _saving = false;
  int? _parsedActual;

  @override
  void initState() {
    super.initState();
    _actual = TextEditingController(text: formatYuan(widget.balanceCents, symbol: false));
    _actual.addListener(_onChanged);
    _parsedActual = widget.balanceCents;
  }

  @override
  void dispose() {
    _actual.removeListener(_onChanged);
    _actual.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onChanged() {
    final next = _parseSignedYuan(_actual.text);
    if (next != _parsedActual) setState(() => _parsedActual = next);
  }

  int? _parseSignedYuan(String raw) {
    var text = raw.trim().replaceAll(',', '').replaceAll('¥', '').replaceAll(' ', '');
    if (text.isEmpty) return null;
    var negative = false;
    if (text.startsWith('-')) {
      negative = true;
      text = text.substring(1);
    }
    final cents = parseYuanToCents(text, allowZero: true);
    if (cents == null) return null;
    return negative ? -cents : cents;
  }

  Future<void> _save() async {
    final actual = _parsedActual;
    if (_saving) return;
    if (actual == null) {
      showAppSnack(context, '请输入正确的余额金额', error: true);
      return;
    }
    final delta = actual - widget.balanceCents;
    if (delta == 0) {
      showAppSnack(context, '余额没有变化，无需调账');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(repositoryProvider).saveBalanceAdjustment(
            accountId: widget.account.id,
            amountCents: delta,
            beforeBalanceCents: widget.balanceCents,
            afterBalanceCents: actual,
            occurredLocal: DateTime.now(),
            reason: _reason,
            note: _note.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showAppSnack(context, '已保存调账 · 余额更新为 ¥${formatYuan(actual)}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(context, '调账失败：$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final actual = _parsedActual;
    final delta = actual == null ? null : actual - widget.balanceCents;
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
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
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
                    IconAvatar(icon: Icons.tune_rounded, size: 44, color: AppColors.blue),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('调整余额', style: theme.textTheme.titleLarge?.copyWith(fontSize: 21, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          Text('${widget.account.name} · 只改余额，不计入收支和预算', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: dark ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)] : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('账本当前余额', style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              '¥${formatYuan(widget.balanceCents)}',
                              style: AppTheme.numberStyle(fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(999)),
                        child: Text('手动对账', style: TextStyle(color: Colors.white.withValues(alpha: 0.95), fontSize: 11.5, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text('实际余额', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                TextField(
                  controller: _actual,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  autofocus: false,
                  style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(
                    prefixText: '¥ ',
                    prefixStyle: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurfaceVariant),
                    hintText: '以银行/支付 App 显示为准',
                    filled: true,
                    fillColor: theme.brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.45) : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
                  ),
                ),
                const SizedBox(height: 10),
                _DeltaPreview(delta: delta, actualCents: actual),
                const SizedBox(height: 14),
                Text('原因', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['对账补齐', '漏记补上', '利息/手续费', '其他'].map((r) {
                    final on = _reason == r;
                    return ChoiceChip(
                      label: Text(r),
                      selected: on,
                      onSelected: (_) => setState(() => _reason = r),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  maxLength: 80,
                  decoration: InputDecoration(
                    hintText: '备注（选填），例如：银行卡实际余额校准',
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
                    onPressed: _saving || delta == null || delta == 0 ? null : _save,
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check_rounded, size: 20),
                    label: Text(_saving ? '保存中…' : (delta == null ? '请输入实际余额' : (delta == 0 ? '余额无变化' : '确认调账'))),
                  ),
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    '保存后会生成一条可撤销的调账流水，并随账本同步到服务器',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                    textAlign: TextAlign.center,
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

class _DeltaPreview extends StatelessWidget {
  const _DeltaPreview({required this.delta, required this.actualCents});
  final int? delta;
  final int? actualCents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final d = delta;
    if (d == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: scheme.errorContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 17, color: scheme.error),
            const SizedBox(width: 7),
            Text('金额格式不正确', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: scheme.error)),
          ],
        ),
      );
    }
    if (d == 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, size: 17, color: scheme.onSurfaceVariant),
            const SizedBox(width: 7),
            Text('与实际余额一致，不需要调整', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: scheme.onSurfaceVariant)),
          ],
        ),
      );
    }
    final up = d > 0;
    final color = up ? AppColors.green : AppColors.tangerine;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(up ? Icons.trending_up_rounded : Icons.trending_down_rounded, size: 18, color: color),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '${up ? '余额调增' : '余额调减'} ¥${formatYuan(d.abs())}，保存后余额变为 ¥${formatYuan(actualCents ?? (d > 0 ? d : -d))}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
