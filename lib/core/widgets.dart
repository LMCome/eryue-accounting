import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../providers.dart';
import 'formatters.dart';
import 'theme.dart';

/// 圆润白卡片：蓝白主视觉里的基础承载体。
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.gradient,
    this.onTap,
    this.border,
    this.radius = 24,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Gradient? gradient;
  final VoidCallback? onTap;
  final BoxBorder? border;
  final double radius;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final light = Theme.of(context).brightness == Brightness.light;
    final bg = color ?? scheme.surface;
    final radiusValue = BorderRadius.circular(radius);
    final inner = Material(
      type: MaterialType.transparency,
      borderRadius: radiusValue,
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              borderRadius: radiusValue,
              child: Padding(padding: padding, child: child),
            ),
    );
    return Container(
      decoration: BoxDecoration(
        color: gradient == null ? bg : null,
        gradient: gradient,
        borderRadius: radiusValue,
        border: border ?? (light ? null : Border.all(color: scheme.outlineVariant.withValues(alpha: 0.7))),
        boxShadow: [
          if (shadow && light)
            BoxShadow(
              color: const Color(0xFF3568FF).withValues(alpha: 0.07),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
        ],
      ),
      child: inner,
    );
  }
}

/// 分区标题：只保留标题与动作，不再在标题下挂说明小字。
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.cjkTitleStyle(fontSize: 19, color: scheme.onSurface, letterSpacing: 0.5),
            ),
          ),
          if (actionLabel != null && onAction != null)
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onAction,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  actionLabel!,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: scheme.onPrimaryContainer),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MascotImage extends StatelessWidget {
  const MascotImage({super.key, this.size = 96, this.align = Alignment.center});
  final double size;
  final Alignment align;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: align,
      child: Image.asset(
        'assets/images/mascot.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(Icons.pets_rounded, size: size * 0.6, color: AppColors.tangerine),
      ),
    );
  }
}

class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.label, this.color, this.icon, this.dense = false});
  final String label;
  final Color? color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 11, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 11 : 13, color: c),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(fontSize: dense ? 11 : 12, fontWeight: FontWeight.w800, color: c),
          ),
        ],
      ),
    );
  }
}

class AmountText extends StatelessWidget {
  const AmountText(
    this.cents, {
    super.key,
    this.style,
    this.color,
    this.showSign = false,
    this.fixed = false,
    this.symbol = true,
  });

  final int cents;
  final TextStyle? style;
  final Color? color;
  final bool showSign;
  final bool fixed;
  final bool symbol;

  @override
  Widget build(BuildContext context) {
    final text = fixed
        ? formatYuanFixed(cents, symbol: symbol)
        : formatYuan(cents, symbol: symbol, showPlus: showSign);
    final merged = (style ?? const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)).copyWith(
      color: color,
      fontFamily: AppTheme.displayFont,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Text(
      text,
      style: merged,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class IconAvatar extends StatelessWidget {
  const IconAvatar({
    super.key,
    required this.icon,
    this.color = AppColors.blue,
    this.size = 44,
    this.radius,
  });

  final IconData icon;
  final Color color;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(radius ?? size * 0.34),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: size * 0.5, color: color),
    );
  }
}

class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({
    super.key,
    this.icon,
    this.name,
    this.colorHex,
    this.size = 44,
  });

  final String? icon;
  final String? name;
  final String? colorHex;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = hexColor(colorHex);
    return IconAvatar(
      icon: categoryIconData(icon, name),
      color: color,
      size: size,
    );
  }
}

class RoundedProgressBar extends StatelessWidget {
  const RoundedProgressBar({
    super.key,
    required this.value,
    this.height = 8,
    this.color,
    this.backgroundColor,
  });

  final double value;
  final double height;
  final Color? color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: LinearProgressIndicator(
        value: v,
        minHeight: height,
        backgroundColor: backgroundColor ?? scheme.surfaceContainerHighest,
        valueColor: AlwaysStoppedAnimation<Color>(color ?? scheme.primary),
      ),
    );
  }
}

class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 16 : 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (compact)
              IconAvatar(icon: icon, color: scheme.primary, size: 54)
            else
              Container(
                width: 128,
                height: 128,
                decoration: BoxDecoration(
                  color: light ? AppColors.blueSoft.withValues(alpha: 0.65) : scheme.primaryContainer.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const MascotImage(size: 110),
              ),
            SizedBox(height: compact ? 12 : 14),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(subtitle!, style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
              ),
            if (actionLabel != null && onAction != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
              ),
          ],
        ),
      ),
    );
  }
}

class SyncBadge extends ConsumerWidget {
  const SyncBadge({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(syncProvider);
    final scheme = Theme.of(context).colorScheme;
    String label;
    IconData icon;
    Color color;
    if (state.syncing) {
      label = '同步中';
      icon = Icons.sync_rounded;
      color = scheme.primary;
    } else if (state.error != null) {
      label = state.pending > 0 ? '待同步 ${state.pending}' : '同步失败';
      icon = Icons.cloud_off_rounded;
      color = scheme.error;
    } else if (state.pending > 0) {
      label = '待同步 ${state.pending}';
      icon = Icons.cloud_upload_outlined;
      color = AppColors.gold;
    } else {
      label = '已同步';
      icon = Icons.cloud_done_rounded;
      color = AppColors.success;
    }
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        ref.read(syncProvider.notifier).syncNow();
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12, vertical: compact ? 5 : 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.syncing)
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 1.8, color: color),
              )
            else
              Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: compact ? 11 : 12, fontWeight: FontWeight.w800, color: color)),
          ],
        ),
      ),
    );
  }
}

class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({super.key, required this.month, required this.onChanged, this.compact = false});
  final String month;
  final ValueChanged<String> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          if (Theme.of(context).brightness == Brightness.light)
            BoxShadow(color: const Color(0xFF3568FF).withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ArrowButton(
            icon: Icons.chevron_left_rounded,
            onTap: () => onChanged(shiftMonth(month, -1)),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () async {
              final picked = await showMonthPicker(context, month);
              if (picked != null && picked != month) onChanged(picked);
            },
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 10, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatMonthLabel(month),
                    style: TextStyle(
                      fontSize: compact ? 15 : 17,
                      fontWeight: FontWeight.w900,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
          _ArrowButton(
            icon: Icons.chevron_right_rounded,
            onTap: () => onChanged(shiftMonth(month, 1)),
          ),
        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 20, color: scheme.onSurface),
      ),
    );
  }
}

Future<String?> showMonthPicker(BuildContext context, String current) async {
  var year = int.parse(current.split('-')[0]);
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final scheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setState(() => year--),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text('$year 年', style: Theme.of(ctx).textTheme.titleLarge),
                    IconButton(
                      onPressed: () => setState(() => year++),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 12,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    childAspectRatio: 2.0,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                  ),
                  itemBuilder: (ctx, i) {
                    final m = i + 1;
                    final value = '$year-${m.toString().padLeft(2, '0')}';
                    final selected = value == current;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.pop(ctx, value),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? scheme.primary : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '$m月',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: selected ? scheme.onPrimary : scheme.onSurface,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.data,
    required this.tx,
    this.onTap,
    this.showDate = false,
    this.dense = false,
  });

  final LedgerData data;
  final TxRecord tx;
  final VoidCallback? onTap;
  final bool showDate;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cat = data.categoryById(tx.categoryId);
    final account = data.accountById(tx.accountId);
    final toAccount = data.accountById(tx.toAccountId);
    final isTransfer = tx.type == 'TRANSFER';
    final title = isTransfer ? '转账' : (cat?.name ?? '未分类');
    final subtitleParts = <String>[];
    if (tx.merchant.isNotEmpty) subtitleParts.add(tx.merchant);
    if (tx.note.isNotEmpty) subtitleParts.add(tx.note);
    if (!isTransfer && account != null) subtitleParts.add(account.name);
    final subtitle = isTransfer
        ? '${account?.name ?? '—'} → ${toAccount?.name ?? '—'}${tx.note.isNotEmpty ? ' · ${tx.note}' : ''}'
        : subtitleParts.join(' · ');
    final amountColor = tx.type == 'EXPENSE'
        ? scheme.onSurface
        : tx.type == 'INCOME'
            ? AppColors.success
            : AppColors.blue;
    final displayColor = isTransfer ? scheme.onSurface : amountColor;
    final occ = localTimeOfOccurred(tx.occurredAt);
    final timeText = showDate
        ? '${formatDateLabel(tx.occurredDate, withWeekday: false)} ${occ.hour.toString().padLeft(2, '0')}:${occ.minute.toString().padLeft(2, '0')}'
        : '${occ.hour.toString().padLeft(2, '0')}:${occ.minute.toString().padLeft(2, '0')}';

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: dense ? 2 : 4, vertical: dense ? 8 : 10),
        child: Row(
          children: [
            if (isTransfer)
              const IconAvatar(icon: Icons.swap_horiz_rounded, color: AppColors.tangerine, size: 46)
            else
              CategoryAvatar(icon: cat?.icon, name: cat?.name, colorHex: cat?.color, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AmountText(
                  tx.type == 'EXPENSE' ? -tx.amountCents : tx.amountCents,
                  showSign: !isTransfer,
                  color: displayColor,
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  isTransfer ? (showDate ? timeText : '转账') : timeText,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void showAppSnack(BuildContext context, String message, {SnackBarAction? action, bool error = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      action: action,
      backgroundColor: error ? scheme.error : null,
      duration: const Duration(seconds: 3),
      persist: false,
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '确定',
  String cancelText = '取消',
  bool destructive = false,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelText)),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error)
              : null,
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return res == true;
}

Future<String?> inputDialog(
  BuildContext context, {
  required String title,
  String? initial,
  String hint = '',
  TextInputType? keyboardType,
  int maxLines = 1,
}) async {
  final controller = TextEditingController(text: initial ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: keyboardType,
        maxLines: maxLines,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('确定')),
      ],
    ),
  );
  controller.dispose();
  return result;
}
