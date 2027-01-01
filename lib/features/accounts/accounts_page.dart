import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/database.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';

class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  Future<void> _editAccount(BuildContext context, WidgetRef ref, {AccountRecord? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final balanceCtrl = TextEditingController(
      text: existing == null ? '' : formatYuan(existing.openingBalanceCents, symbol: false),
    );
    var type = existing?.type ?? 'CASH';
    var color = existing?.color ?? '#3568FF';
    const colors = ['#3568FF', '#FF8A3D', '#F0A21C', '#1FA463', '#9B72CF', '#4B9A8F', '#F15B5B', '#6F7C8A'];
    final formKey = GlobalKey<FormState>();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(existing == null ? '添加账户' : '编辑账户', style: Theme.of(ctx).textTheme.titleLarge),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: nameCtrl,
                      autofocus: existing == null,
                      maxLength: 20,
                      decoration: const InputDecoration(labelText: '账户名称', hintText: '储蓄卡、校园卡', counterText: ''),
                      validator: (v) => (v == null || v.trim().isEmpty) ? '请填写账户名称' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: type,
                      decoration: const InputDecoration(labelText: '账户类型'),
                      items: expenseAccountTypes.map((t) {
                        return DropdownMenuItem(value: t, child: Text(accountTypeLabel(t)));
                      }).toList(),
                      onChanged: (v) => setSheet(() => type = v ?? 'CASH'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: balanceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]'))],
                      decoration: const InputDecoration(
                        labelText: '期初余额',
                        prefixText: '¥ ',
                        hintText: '可填 0 或负数',
                      ),
                      validator: (v) {
                        final raw = (v ?? '').trim();
                        if (raw.isEmpty) return '请填写期初余额（可填 0）';
                        final neg = raw.startsWith('-');
                        final cents = parseYuanToCents(neg ? raw.substring(1) : raw, allowZero: true);
                        if (cents == null) return '金额格式不正确（最多两位小数）';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    Text('账户颜色', style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: colors.map((c) {
                        final selected = color == c;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => setSheet(() => color = c),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: hexColor(c),
                              shape: BoxShape.circle,
                              border: selected ? Border.all(color: Theme.of(ctx).colorScheme.onSurface, width: 2.5) : null,
                            ),
                            child: selected ? const Icon(Icons.check_rounded, color: Colors.white, size: 18) : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          if (!formKey.currentState!.validate()) return;
                          final raw = balanceCtrl.text.trim();
                          final neg = raw.startsWith('-');
                          final cents = parseYuanToCents(neg ? raw.substring(1) : raw, allowZero: true) ?? 0;
                          final opening = neg ? -cents : cents;
                          await ref.read(repositoryProvider).saveAccount(
                                id: existing?.id,
                                name: nameCtrl.text.trim(),
                                type: type,
                                openingBalanceCents: opening,
                                isArchived: existing?.isArchived ?? false,
                                color: color,
                                icon: existing?.icon,
                                sortOrder: existing?.sortOrder,
                              );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        },
                        child: const Text('保存账户'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    balanceCtrl.dispose();
    if (saved == true && context.mounted) showAppSnack(context, '账户已保存');
  }

  Future<void> _toggleArchive(BuildContext context, WidgetRef ref, AccountRecord a) async {
    await ref.read(repositoryProvider).saveAccount(
          id: a.id,
          name: a.name,
          type: a.type,
          openingBalanceCents: a.openingBalanceCents,
          isArchived: !a.isArchived,
          color: a.color,
          icon: a.icon,
          sortOrder: a.sortOrder,
          createdAt: a.createdAt,
        );
    if (context.mounted) showAppSnack(context, !a.isArchived ? '已归档「${a.name}」' : '已取消归档');
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, AccountRecord a, List<TxRecord> txs) async {
    final refCount = txs.where((t) => t.deletedAt == null && (t.accountId == a.id || t.toAccountId == a.id)).length;
    if (refCount > 0) {
      showAppSnack(context, '「${a.name}」还有 $refCount 笔交易，不能删除；可以改为归档', error: true);
      return;
    }
    final data = ref.read(ledgerDataProvider).valueOrNull;
    final extraCount = (data?.balanceAdjustments.where((x) => x.deletedAt == null && x.accountId == a.id).length ?? 0) +
        (data?.reimbursementEntries.where((x) => x.deletedAt == null && x.accountId == a.id).length ?? 0);
    if (extraCount > 0) {
      showAppSnack(context, '「${a.name}」还有 $extraCount 条调账/报销入账流水，不能删除；可以改为归档', error: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '删除账户「${a.name}」？',
      message: '删除后会同步到服务器，且无法恢复。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(repositoryProvider).deleteAccount(a.id);
    if (context.mounted) showAppSnack(context, '账户已删除');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final async = ref.watch(ledgerDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('账户管理'),
        actions: [
          IconButton(
            tooltip: '添加账户',
            onPressed: () => _editAccount(context, ref),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (data) {
          final balances = LocalStatsService.accountBalances(data.accounts, data.transactions);
          final active = data.accounts.where((a) => !a.isArchived).toList();
          final archived = data.accounts.where((a) => a.isArchived).toList();
          final total = active.fold<int>(0, (sum, a) => sum + (balances[a.id] ?? 0));
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: theme.brightness == Brightness.light
                        ? [const Color(0xFF3568FF), const Color(0xFF5B86FF)]
                        : [const Color(0xFF2949B8), const Color(0xFF1B2E75)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.blue.withValues(alpha: 0.26),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Stack(
                  children: [
                    Positioned(
                      right: -26,
                      bottom: -36,
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(color: AppColors.lemon.withValues(alpha: 0.18), shape: BoxShape.circle),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('账户净资产', style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 13.5, fontWeight: FontWeight.w700)),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(999)),
                              child: Text(
                                '${active.length} 个账户',
                                style: const TextStyle(color: AppColors.ink, fontSize: 11.5, fontWeight: FontWeight.w900),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '¥${formatYuan(total)}',
                          style: AppTheme.numberStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.05,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionHeader(
                title: '使用中的账户',
                actionLabel: '添加',
                onAction: () => _editAccount(context, ref),
              ),
              if (active.isEmpty)
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: AppEmptyState(
                    icon: Icons.account_balance_wallet_outlined,
                    title: '还没有账户',
                    compact: true,
                    actionLabel: '添加账户',
                    onAction: () => _editAccount(context, ref),
                  ),
                )
              else
                ...active.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _AccountTile(
                        account: a,
                        balanceCents: balances[a.id] ?? 0,
                        onTap: () => _editAccount(context, ref, existing: a),
                        onArchive: () => _toggleArchive(context, ref, a),
                        onDelete: () => _delete(context, ref, a, data.transactions),
                      ),
                    )),
              if (archived.isNotEmpty) ...[
                const SizedBox(height: 14),
                SectionHeader(title: '已归档'),
                ...archived.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _AccountTile(
                        account: a,
                        balanceCents: balances[a.id] ?? 0,
                        dimmed: true,
                        onTap: () => _editAccount(context, ref, existing: a),
                        onArchive: () => _toggleArchive(context, ref, a),
                        onDelete: () => _delete(context, ref, a, data.transactions),
                      ),
                    )),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.balanceCents,
    required this.onTap,
    required this.onArchive,
    required this.onDelete,
    this.dimmed = false,
  });

  final AccountRecord account;
  final int balanceCents;
  final VoidCallback onTap;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = hexColor(account.color);
    return Opacity(
      opacity: dimmed ? 0.65 : 1,
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        onTap: onTap,
        child: Row(
          children: [
            IconAvatar(icon: accountIconData(account.type), color: color, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          account.name,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (account.isArchived) ...[
                        const SizedBox(width: 6),
                        const TagPill(label: '已归档', color: AppColors.muted, dense: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(accountTypeLabel(account.type), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            AmountText(
              balanceCents,
              color: balanceCents < 0 ? scheme.error : scheme.onSurface,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            PopupMenuButton<String>(
              tooltip: '更多',
              onSelected: (v) {
                if (v == 'archive') onArchive();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(value: 'archive', child: Text(account.isArchived ? '取消归档' : '归档账户')),
                const PopupMenuItem(value: 'delete', child: Text('删除账户')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.more_vert_rounded, size: 20, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
