import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/ai_models.dart';
import '../../providers.dart';
import '../budget/budget_page.dart';
import '../health/health_page.dart';
import '../savings/savings_plan_page.dart';
import '../stats/stats_page.dart';

class FollowupsPage extends ConsumerStatefulWidget {
  const FollowupsPage({super.key});

  @override
  ConsumerState<FollowupsPage> createState() => _FollowupsPageState();
}

class _FollowupsPageState extends ConsumerState<FollowupsPage> {
  bool _dismissing = false;

  Future<void> _open(FollowupItem item) async {
    final Widget? page = switch (item.action) {
      'OPEN_BUDGET' => const BudgetPage(),
      'OPEN_SAVINGS' => SavingsPlanPage(
          initialPlanId: item.actionData['planId']?.toString(),
          autoOpenDeposit: item.actionData['suggestAutoDeposit'] == true,
        ),
      'OPEN_HEALTH' => const HealthPage(),
      'OPEN_STATS' => const StatsPage(),
      _ => null,
    };
    if (page == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    ref.invalidate(followupsProvider);
    ref.invalidate(followupsSummaryProvider);
  }

  Future<void> _dismiss(FollowupItem item) async {
    if (_dismissing) return;
    setState(() => _dismissing = true);
    try {
      await ref.read(apiClientProvider).post('/ai/followups/${item.id}/dismiss');
      ref.invalidate(followupsProvider);
      ref.invalidate(followupsSummaryProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      showAppSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _dismissing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(followupsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('跟进中心')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e is ApiException ? e.message : '跟进加载失败'),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => ref.invalidate(followupsProvider), child: const Text('重新加载')),
            ],
          ),
        ),
        data: (items) {
          final high = items.where((e) => e.isHigh).length;
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(followupsProvider);
              ref.invalidate(followupsSummaryProvider);
              await ref.read(followupsProvider.future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: [
                _FollowupHero(total: items.length, high: high),
                const SizedBox(height: 16),
                if (items.isEmpty)
                  const _EmptyFollowups()
                else
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _FollowupCard(
                        item: item,
                        busy: _dismissing,
                        onOpen: () => _open(item),
                        onDismiss: () => _dismiss(item),
                      ),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FollowupHero extends StatelessWidget {
  const _FollowupHero({required this.total, required this.high});
  final int total;
  final int high;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 16, 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF8A3D), Color(0xFFFFB65C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [BoxShadow(color: AppColors.tangerine.withValues(alpha: 0.26), blurRadius: 22, offset: const Offset(0, 10))],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('胖橘帮你盯着', style: theme.textTheme.labelLarge?.copyWith(color: Colors.white.withValues(alpha: 0.9), fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$total', style: AppTheme.numberStyle(fontSize: 46, color: Colors.white, height: 1)),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Text('件待跟进', style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Column(
            children: [
              Container(
                width: 62,
                height: 62,
                padding: const EdgeInsets.all(4),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(22)),
                child: const MascotImage(size: 54),
              ),
              if (high > 0) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                  child: Text('$high 件优先', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.tangerine)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _FollowupCard extends StatelessWidget {
  const _FollowupCard({required this.item, required this.busy, required this.onOpen, required this.onDismiss});
  final FollowupItem item;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  (IconData, Color) _visual() {
    return switch (item.kind) {
      'BUDGET_GUARD' => (Icons.account_balance_wallet_outlined, AppColors.tangerine),
      'SAVINGS_DEADLINE' => (Icons.flag_outlined, AppColors.green),
      'SAVINGS_REMINDER' => (Icons.alarm_rounded, AppColors.tangerine),
      'NO_BUDGET' => (Icons.donut_large_rounded, AppColors.blue),
      'NO_SAVINGS_PLAN' => (Icons.savings_outlined, AppColors.gold),
      'HEALTH_WARNING' => (Icons.favorite_border_rounded, AppColors.danger),
      _ => (Icons.notifications_none_rounded, AppColors.blue),
    };
  }

  String _actionLabel() {
    if (item.action == 'OPEN_SAVINGS' && item.actionData['suggestAutoDeposit'] == true) return '去存这一期';
    return switch (item.action) {
      'OPEN_BUDGET' => '查看预算',
      'OPEN_SAVINGS' => '去攒钱计划',
      'OPEN_HEALTH' => '查看健康分',
      'OPEN_STATS' => '看支出排行',
      _ => '去处理',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, color) = _visual();
    final high = item.isHigh;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withValues(alpha: high ? 0.42 : 0.22)),
        boxShadow: [BoxShadow(color: const Color(0xFF20335F).withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 5))],
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: high ? color : color.withValues(alpha: 0.4)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 13, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                          child: Icon(icon, size: 18, color: color),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(item.title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900, fontSize: 15, height: 1.3)),
                        ),
                        if (high)
                          TagPill(label: '优先', color: color, dense: true)
                        else if (item.priority == 'LOW')
                          const TagPill(label: '随手', color: AppColors.muted, dense: true),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(item.body, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.inkSoft, height: 1.5, fontSize: 13.5)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        TextButton(
                          onPressed: busy ? null : onDismiss,
                          style: TextButton.styleFrom(foregroundColor: AppColors.muted, minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 8)),
                          child: const Text('知道了'),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: onOpen,
                          style: FilledButton.styleFrom(
                            backgroundColor: color.withValues(alpha: 0.14),
                            foregroundColor: color,
                            elevation: 0,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                          ),
                          icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                          label: Text(_actionLabel(), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFollowups extends StatelessWidget {
  const _EmptyFollowups();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 42),
      child: Column(
        children: [
          const MascotImage(size: 92),
          const SizedBox(height: 10),
          Text('暂时没有要跟进的事', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('预算、攒钱目标和健康分有变化时会出现在这里', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.muted)),
        ],
      ),
    );
  }
}
