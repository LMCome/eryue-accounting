import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/ai_models.dart';
import '../../domain/finance_health.dart';
import '../../domain/insights.dart';
import '../../domain/local_stats.dart';
import '../../providers.dart';
import '../ai/ai_chat_page.dart';
import '../ai/ai_parse_page.dart';
import '../budget/budget_page.dart';
import '../followups/followups_page.dart';
import '../health/health_page.dart';
import '../transactions/record_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, required this.onOpenTab});
  final ValueChanged<int> onOpenTab;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  late String _month;
  bool _monthEdited = false;
  final _aiInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _month = currentMonth();
  }

  @override
  void dispose() {
    _aiInput.dispose();
    super.dispose();
  }

  Future<void> _askAi([String? preset]) async {
    final text = (preset ?? _aiInput.text).trim();
    if (text.isEmpty) {
      await _openFollowups();
      return;
    }
    _aiInput.clear();
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AiChatPage(initialPrompt: text)),
    );
    ref.invalidate(followupsSummaryProvider);
    ref.invalidate(followupsProvider);
    ref.invalidate(healthV2Provider);
  }

  Future<void> _openFollowups() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FollowupsPage()));
    ref.invalidate(followupsSummaryProvider);
    ref.invalidate(followupsProvider);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nowMonth = currentMonth();
    if (_month != nowMonth && !_monthEdited) {
      _month = nowMonth;
    }
  }

  void _setMonth(String m) {
    setState(() {
      _month = m;
      _monthEdited = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(ledgerDataProvider);
    final followupSummary = ref.watch(followupsSummaryProvider).valueOrNull ?? const FollowupSummary(openCount: 0, highCount: 0);
    final loggedIn = ref.watch(sessionProvider.select((s) => s.loggedIn));
    final fhs = loggedIn ? ref.watch(healthV2Provider(_month)).valueOrNull : null;
    return Scaffold(
      body: asyncData.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('账本加载失败：$e')),
        data: (data) {
          final summary = LocalStatsService.summary(
            month: _month,
            transactions: data.transactions,
            budgets: data.budgets,
            categories: data.categories,
            reimbursements: data.reimbursementEntries,
          );
          final health = LocalStatsService.financialHealth(
            month: _month,
            transactions: data.transactions,
            accounts: data.accounts,
            budgets: data.budgets,
            adjustments: data.balanceAdjustments,
            reimbursements: data.reimbursementEntries,
          );
          final monthTxs = data.transactions.where((t) => t.occurredDate.startsWith('$_month-')).toList();
          final recent = monthTxs.take(5).toList();
          final stats = LocalStatsService.monthly(
            month: _month,
            catType: 'EXPENSE',
            transactions: data.transactions,
            categories: data.categories,
            budgets: data.budgets,
            accounts: data.accounts,
            reimbursements: data.reimbursementEntries,
            topLimit: 3,
          );
          final insights = buildMonthInsights(
            month: _month,
            transactions: data.transactions,
            categories: data.categories,
          );
          return RefreshIndicator(
            onRefresh: () => ref.read(syncProvider.notifier).syncNow(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 120),
              children: [
                SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(color: AppColors.lemon, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text('贰月记账', style: Theme.of(context).textTheme.headlineSmall)),
                      const SyncBadge(),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    MonthSwitcher(month: _month, onChanged: _setMonth),
                    const Spacer(),
                    if (_month != currentMonth())
                      TextButton(
                        onPressed: () => _setMonth(currentMonth()),
                        child: const Text('回到本月'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                _HeroCard(
                  summary: summary,
                  month: _month,
                  onBudgetTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => BudgetPage(initialMonth: _month)),
                  ),
                ),
                const SizedBox(height: 12),
                _AskBar(
                  controller: _aiInput,
                  onSend: () => _askAi(),
                  onMic: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiParsePage())),
                ),
                if (followupSummary.openCount > 0 && followupSummary.top != null) ...[
                  const SizedBox(height: 12),
                  _FollowupStrip(summary: followupSummary, onTap: _openFollowups),
                ],
                const SizedBox(height: 14),
                _BentoArea(
                  summary: summary,
                  health: health,
                  serverHealthScore: fhs != null && fhs.hasData ? fhs.score : null,
                  healthWarning: fhs?.warning ?? false,
                  onAiParse: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiParsePage())),
                  onAiChat: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiChatPage())),
                  onBudget: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => BudgetPage(initialMonth: _month))),
                  onHealth: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => HealthPage(initialMonth: _month))),
                ),
                if (insights.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _InsightCard(insights: insights),
                ],
                if (stats.categories.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  _TopCategoriesCard(categories: stats.categories, onAll: () => widget.onOpenTab(2)),
                ],
                const SizedBox(height: 22),
                SectionHeader(
                  title: '最近明细',
                  actionLabel: '全部',
                  onAction: () => widget.onOpenTab(1),
                ),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: recent.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              const MascotImage(size: 78),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('还没有记录', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                                    const SizedBox(height: 8),
                                    FilledButton.tonal(
                                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecordPage())),
                                      style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16)),
                                      child: const Text('记一笔'),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < recent.length; i++) ...[
                              TransactionTile(
                                data: data,
                                tx: recent[i],
                                showDate: true,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => RecordPage(initialTx: recent[i])),
                                ),
                              ),
                              if (i != recent.length - 1)
                                Divider(indent: 56, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.7)),
                            ],
                          ],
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

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.summary, required this.month, required this.onBudgetTap});
  final LocalMonthSummary summary;
  final String month;
  final VoidCallback onBudgetTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final budget = summary.budget;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: dark
              ? [const Color(0xFF2949B8), const Color(0xFF1B2E75)]
              : [const Color(0xFF3568FF), const Color(0xFF5B86FF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: AppColors.blue.withValues(alpha: dark ? 0.2 : 0.28),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -36,
            top: -44,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle),
            ),
          ),
          Positioned(
            right: 54,
            bottom: -62,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(color: AppColors.lemon.withValues(alpha: 0.16), shape: BoxShape.circle),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${formatMonthLabel(month)}支出',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    if (summary.savingsRate != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.lemon,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '结余率 ${formatPct(summary.savingsRate)}',
                          style: const TextStyle(color: AppColors.ink, fontSize: 12, fontWeight: FontWeight.w900),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '¥',
                      style: AppTheme.numberStyle(fontSize: 24, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.9)),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        formatYuan(summary.expenseCents),
                        style: AppTheme.numberStyle(
                          fontSize: 46,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.02,
                          letterSpacing: -1,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _HeroMini(label: '收入', value: '¥${formatYuan(summary.incomeCents)}')),
                    Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.2)),
                    const SizedBox(width: 14),
                    Expanded(child: _HeroMini(label: '结余', value: '¥${formatYuan(summary.balanceCents)}')),
                    Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.2)),
                    const SizedBox(width: 14),
                    Expanded(child: _HeroMini(label: '笔数', value: '${summary.transactionCount} 笔')),
                  ],
                ),
                const SizedBox(height: 16),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onBudgetTap,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: budget == null
                        ? Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(color: AppColors.lemon, borderRadius: BorderRadius.circular(12)),
                                child: const Icon(Icons.savings_rounded, color: AppColors.ink, size: 19),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text('设置本月预算', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 20),
                            ],
                          )
                        : Column(
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.savings_rounded, color: AppColors.lemon, size: 19),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      '预算 ¥${formatYuan(budget.amountCents)}',
                                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  Text(
                                    formatPct(budget.progress, digits: 0),
                                    style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 19),
                                ],
                              ),
                              const SizedBox(height: 9),
                              RoundedProgressBar(
                                value: budget.progress.toDouble(),
                                height: 8,
                                color: budget.isOverBudget ? const Color(0xFFFFB09B) : AppColors.lemon,
                                backgroundColor: Colors.white.withValues(alpha: 0.22),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      budget.isOverBudget
                                          ? '超支 ¥${formatYuan(budget.spentCents - budget.amountCents)}'
                                          : '还剩 ¥${formatYuan(budget.remainingCents)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  if (!budget.isOverBudget && budget.dailyAllowanceCents > 0) ...[
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        '今日可用 ¥${formatYuan(budget.dailyAllowanceCents)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 11.5, fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AskBar extends StatelessWidget {
  const _AskBar({required this.controller, required this.onSend, required this.onMic});
  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onMic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(
        color: dark ? theme.colorScheme.surfaceContainerHigh : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.blue.withValues(alpha: 0.16)),
        boxShadow: [
          if (!dark)
            BoxShadow(color: const Color(0xFF20335F).withValues(alpha: 0.07), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            clipBehavior: Clip.antiAlias,
            decoration: const BoxDecoration(color: AppColors.lemonSoft, shape: BoxShape.circle),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: MascotImage(size: 34),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(),
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 10),
                hintText: '问胖橘：还能花多少？',
              ),
            ),
          ),
          IconButton(
            tooltip: '语音/图片记一笔',
            onPressed: onMic,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.mic_none_rounded, size: 22, color: AppColors.inkSoft),
          ),
          GestureDetector(
            onTap: onSend,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [AppColors.blue, Color(0xFF5D8CFF)]),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: AppColors.blue.withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4))],
              ),
              child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
    );
  }
}

class _FollowupStrip extends StatelessWidget {
  const _FollowupStrip({required this.summary, required this.onTap});
  final FollowupSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final top = summary.top!;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: dark
                  ? [const Color(0xFF3B3320), const Color(0xFF2F2A22)]
                  : [const Color(0xFFFFF3C9), const Color(0xFFFFE8D8)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.tangerine.withValues(alpha: 0.22)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: top.isHigh ? AppColors.tangerine : AppColors.gold,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  top.kind == 'SAVINGS_DEADLINE' ? Icons.flag_rounded : Icons.notifications_active_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  top.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: dark ? 0.14 : 0.72), borderRadius: BorderRadius.circular(999)),
                child: Text(
                  '${summary.openCount} 件待跟进',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: top.isHigh ? AppColors.tangerine : AppColors.gold,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, size: 19, color: AppColors.inkSoft),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMini extends StatelessWidget {
  const _HeroMini({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 11.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.numberStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
        ),
      ],
    );
  }
}

class _BentoArea extends StatelessWidget {
  const _BentoArea({
    required this.summary,
    required this.health,
    required this.onAiParse,
    required this.onAiChat,
    required this.onBudget,
    required this.onHealth,
    this.serverHealthScore,
    this.healthWarning = false,
  });

  final LocalMonthSummary summary;
  final FinancialHealthResult health;
  final VoidCallback onAiParse;
  final VoidCallback onAiChat;
  final VoidCallback onBudget;
  final VoidCallback onHealth;
  final int? serverHealthScore;
  final bool healthWarning;

  @override
  Widget build(BuildContext context) {
    final budget = summary.budget;
    final healthScore = serverHealthScore ?? (health.hasData ? health.score : null);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _AiParseCard(onTap: onAiParse),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _BudgetBento(
                progress: budget?.progress.toDouble() ?? 0,
                amountText: budget == null ? '未设置' : '¥${formatYuan(budget.amountCents)}',
                percentText: budget == null ? '—' : formatPct(budget.progress, digits: 0),
                over: budget?.isOverBudget ?? false,
                onTap: onBudget,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SoftCard(
                radius: 22,
                padding: const EdgeInsets.all(13),
                color: Theme.of(context).brightness == Brightness.light ? AppColors.blueSoft.withValues(alpha: 0.72) : null,
                onTap: onAiChat,
                child: SizedBox(
                  height: 62,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(color: AppColors.blue, borderRadius: BorderRadius.circular(12)),
                            child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 18),
                          ),
                          const Spacer(),
                          const Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.blue),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        'AI 助手',
                        style: AppTheme.cjkTitleStyle(fontSize: 17, color: Theme.of(context).colorScheme.onSurface, letterSpacing: 0.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SoftCard(
                radius: 22,
                padding: const EdgeInsets.all(13),
                onTap: onHealth,
                child: SizedBox(
                  height: 62,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(color: AppColors.orangeSoft, borderRadius: BorderRadius.circular(12)),
                            child: const Icon(Icons.favorite_rounded, color: AppColors.tangerine, size: 18),
                          ),
                          const Spacer(),
                          Text(
                            healthScore != null ? '$healthScore' : '—',
                            style: AppTheme.numberStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: healthScore == null
                                  ? Theme.of(context).colorScheme.onSurfaceVariant
                                  : (healthWarning ? AppColors.gold : AppColors.tangerine),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        '财务健康',
                        style: AppTheme.cjkTitleStyle(fontSize: 17, color: Theme.of(context).colorScheme.onSurface, letterSpacing: 0.4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AiParseCard extends StatelessWidget {
  const _AiParseCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Container(
        height: 164,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF3B3320) : AppColors.lemon,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            if (!dark)
              BoxShadow(
                color: const Color(0xFFF0A21C).withValues(alpha: 0.22),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              Positioned(
                left: 14,
                top: 14,
                child: Text(
                  'AI 记一笔',
                  style: AppTheme.cjkTitleStyle(
                    fontSize: 18,
                    color: dark ? Colors.white : AppColors.ink,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                bottom: 14,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(999)),
                  child: const Text('说一句 →', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w800)),
                ),
              ),
              const Positioned(
                right: -8,
                bottom: -8,
                child: MascotImage(size: 120),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BudgetBento extends StatelessWidget {
  const _BudgetBento({
    required this.progress,
    required this.amountText,
    required this.percentText,
    required this.over,
    required this.onTap,
  });
  final double progress;
  final String amountText;
  final String percentText;
  final bool over;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SoftCard(
      radius: 24,
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: SizedBox(
        height: 136,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('预算', style: AppTheme.cjkTitleStyle(fontSize: 18, color: scheme.onSurface, letterSpacing: 0.4)),
                const Spacer(),
                Icon(Icons.chevron_right_rounded, size: 19, color: scheme.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: 2),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: 70,
                  height: 70,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 70,
                        height: 70,
                        child: CircularProgressIndicator(
                          value: progress.isNaN ? 0 : progress.clamp(0, 1),
                          strokeWidth: 8,
                          strokeCap: StrokeCap.round,
                          backgroundColor: scheme.surfaceContainerHighest,
                          color: over ? scheme.error : (progress > 0.85 ? AppColors.gold : scheme.primary),
                        ),
                      ),
                      Text(
                        percentText,
                        style: AppTheme.numberStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: over ? scheme.error : scheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              width: double.infinity,
              child: Text(
                amountText,
                textAlign: TextAlign.center,
                style: AppTheme.numberStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: over ? scheme.error : scheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.insights});
  final List<SpendingInsight> insights;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: '本月洞察'),
          for (var i = 0; i < insights.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == insights.length - 1 ? 8 : 10),
              child: Row(
                children: [
                  _insightAvatar(insights[i].kind),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      insights[i].text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _insightAvatar(InsightKind kind) {
    return switch (kind) {
      InsightKind.trendDown => const IconAvatar(icon: Icons.trending_down_rounded, color: AppColors.green, size: 36),
      InsightKind.trendUp => const IconAvatar(icon: Icons.trending_up_rounded, color: AppColors.tangerine, size: 36),
      InsightKind.steady => const IconAvatar(icon: Icons.trending_flat_rounded, color: AppColors.blue, size: 36),
      InsightKind.weekday => const IconAvatar(icon: Icons.calendar_month_rounded, color: AppColors.gold, size: 36),
      InsightKind.largest => const IconAvatar(icon: Icons.local_fire_department_rounded, color: Color(0xFF9B72CF), size: 36),
    };
  }
}

class _TopCategoriesCard extends StatelessWidget {
  const _TopCategoriesCard({required this.categories, required this.onAll});
  final List<CategoryStat> categories;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(title: '支出 Top 3', actionLabel: '完整统计', onAction: onAll),
          ...categories.take(3).map((c) {
            final color = hexColor(c.color);
            return Padding(
              padding: const EdgeInsets.only(bottom: 13),
              child: Row(
                children: [
                  CategoryAvatar(icon: c.icon, name: c.name, colorHex: c.color, size: 42),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5))),
                            Text(formatPct(c.share, digits: 0), style: theme.textTheme.bodySmall),
                            const SizedBox(width: 8),
                            AmountText(c.amountCents, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          ],
                        ),
                        const SizedBox(height: 7),
                        RoundedProgressBar(value: c.share.toDouble(), color: color, height: 7),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
