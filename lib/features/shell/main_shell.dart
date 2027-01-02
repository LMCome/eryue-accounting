import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_updater.dart';
import '../../core/auto_book.dart';
import '../../core/formatters.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../../domain/local_stats.dart';
import '../../domain/recurring.dart';
import '../../providers.dart';
import '../home/home_page.dart';
import '../settings/settings_page.dart';
import '../stats/stats_page.dart';
import '../transactions/record_page.dart';
import '../transactions/transactions_page.dart';
import '../update/update_dialog.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> with WidgetsBindingObserver {
  int _index = 0;
  ProviderSubscription<AsyncValue<LedgerData>>? _ledgerSub;
  bool _openingPaymentDraft = false;
  bool _processingAutoBooks = false;
  bool _autoBookAgain = false;
  bool _checkingUpdate = false;
  bool _updateDialogOpen = false;

  @override
  void initState() {
    super.initState();
    NativeBridge.init();
    NativeBridge.onPaymentDraftOpen = (_) => _checkPendingPaymentDraft();
    NativeBridge.onAutoBookDraft = (_) => _drainAutoBookQueue();
    NativeBridge.onAutoBookUndo = (_) => _drainAutoBookQueue();
    WidgetsBinding.instance.addObserver(this);
    _ledgerSub = ref.listenManual<AsyncValue<LedgerData>>(ledgerDataProvider, (previous, next) {
      final data = next.valueOrNull;
      if (data != null) _syncWidgets(data);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runRecurring(notify: false);
      final data = ref.read(ledgerDataProvider).valueOrNull;
      if (data != null) _syncWidgets(data);
      _drainAutoBookQueue();
      _checkPendingPaymentDraft();
      _checkForUpdate();
    });
  }

  Future<void> _drainAutoBookQueue() async {
    if (!mounted) return;
    if (_processingAutoBooks) {
      _autoBookAgain = true;
      return;
    }
    _processingAutoBooks = true;
    try {
      do {
        _autoBookAgain = false;
        final result = await drainAutoBookQueue(
          repo: ref.read(repositoryProvider),
          getPendingSaves: NativeBridge.getAutoBookPendingSaves,
          getPendingUndos: NativeBridge.getAutoBookPendingUndos,
          markBooked: NativeBridge.markAutoBookBooked,
          markFailed: NativeBridge.markAutoBookFailed,
          finishUndo: NativeBridge.finishAutoBookUndo,
        );
        if (result.changed && mounted) {
          ref.invalidate(ledgerDataProvider);
          ref.read(syncProvider.notifier).syncNow(silent: true);
        }
      } while (_autoBookAgain);
    } finally {
      _processingAutoBooks = false;
    }
  }

  Future<void> _checkForUpdate() async {
    if (_checkingUpdate || _updateDialogOpen || !mounted) return;
    _checkingUpdate = true;
    try {
      final result = await AppUpdater.checkForUpdate();
      final info = result.info;
      if (info == null || !mounted) return;
      _updateDialogOpen = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        useSafeArea: true,
        builder: (_) => UpdateDialog(
          info: info,
          currentVersionName: result.currentVersionName,
          currentVersionCode: result.currentVersionCode,
        ),
      );
      if (mounted) _updateDialogOpen = false;
    } catch (_) {
      // 检查更新失败不影响正常记账
    } finally {
      _checkingUpdate = false;
    }
  }

  Future<void> _checkPendingPaymentDraft() async {
    if (_openingPaymentDraft || !mounted) return;
    final id = await NativeBridge.takePendingPaymentDraft();
    if (id == null || !mounted) return;
    _openingPaymentDraft = true;
    try {
      final draft = await NativeBridge.getNotificationDraft(id);
      if (draft == null || !mounted) return;
      final amountCents = (draft['amountCents'] as num?)?.toInt() ?? 0;
      final merchant = draft['merchant']?.toString() ?? '';
      final capturedMs = (draft['capturedAtMs'] as num?)?.toInt();
      final occurred = capturedMs != null ? DateTime.fromMillisecondsSinceEpoch(capturedMs) : DateTime.now();
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => RecordPage(
            draft: RecordDraft(
              type: 'EXPENSE',
              amountCents: amountCents,
              merchant: merchant,
              note: '通知自动识别',
              source: 'MANUAL',
              occurredLocal: occurred,
            ),
          ),
        ),
      );
      if (ok == true) await NativeBridge.removeNotificationDraft(id);
    } finally {
      _openingPaymentDraft = false;
    }
  }

  void _syncWidgets(LedgerData data) {
    final month = currentMonth();
    final summary = LocalStatsService.summary(
      month: month,
      transactions: data.transactions,
      budgets: data.budgets,
      categories: data.categories,
      reimbursements: data.reimbursementEntries,
    );
    final snap = LocalStatsService.budgetSnapshot(
      month: month,
      transactions: data.transactions,
      budgets: data.budgets,
      categories: data.categories,
      reimbursements: data.reimbursementEntries,
    );
    final total = snap.total;
    final now = DateTime.now();
    final hasBudget = total != null && total.amountCents > 0;
    final percent = hasBudget ? ((total.spentCents * 100) / total.amountCents).round().clamp(0, 100) : 0;
    NativeBridge.syncWidgets(
      month: month,
      monthLabel: '${now.month}月支出',
      monthExpense: '¥${formatYuan(summary.expenseCents)}',
      hasBudget: hasBudget,
      budgetRemaining: hasBudget ? '¥${formatYuan(total.remainingCents > 0 ? total.remainingCents : 0)}' : '未设置',
      budgetPercent: percent,
      budgetSub: hasBudget ? '已用 $percent%${total.isOverBudget ? ' · 已超支' : ''}' : '去预算页设置总预算',
      budgetOver: hasBudget && total.isOverBudget,
    );
  }

  Future<void> _runRecurring({bool notify = false}) async {
    final result = await RecurringService.processDue(repo: ref.read(repositoryProvider));
    if (!mounted || result.generated <= 0) return;
    ref.invalidate(ledgerDataProvider);
    if (notify) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('已自动生成 ${result.generated} 笔周期账单'), persist: false));
    }
  }

  @override
  void dispose() {
    if (NativeBridge.onAutoBookDraft != null) NativeBridge.onAutoBookDraft = null;
    if (NativeBridge.onAutoBookUndo != null) NativeBridge.onAutoBookUndo = null;
    _ledgerSub?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(syncProvider.notifier).syncNow(silent: true);
      _runRecurring(notify: true);
      _drainAutoBookQueue();
      _checkPendingPaymentDraft();
      _checkForUpdate();
    }
  }

  void _switchTab(int i) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _index = i);
  }

  Future<void> _openRecord() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const RecordPage()),
    );
    if (!mounted) return;
    if (result == 'saved') {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('已记一笔，已加入同步队列'),
          persist: false,
          action: SnackBarAction(
            label: '查看明细',
            textColor: AppColors.lemon,
            onPressed: () => _switchTab(1),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(onOpenTab: _switchTab),
      const TransactionsPage(),
      const StatsPage(),
      const SettingsPage(),
    ];
    final scheme = Theme.of(context).colorScheme;
    final light = Theme.of(context).brightness == Brightness.light;
    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _index, children: pages),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Container(
        width: 62,
        height: 62,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: FloatingActionButton(
          onPressed: _openRecord,
          elevation: 0,
          highlightElevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          child: const Icon(Icons.add_rounded, size: 34),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            if (light)
              BoxShadow(
                color: const Color(0xFF20335F).withValues(alpha: 0.10),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(
              children: [
                Expanded(child: _NavItem(icon: Icons.home_rounded, label: '首页', selected: _index == 0, onTap: () => _switchTab(0))),
                Expanded(child: _NavItem(icon: Icons.receipt_long_rounded, label: '明细', selected: _index == 1, onTap: () => _switchTab(1))),
                const SizedBox(width: 74),
                Expanded(child: _NavItem(icon: Icons.pie_chart_rounded, label: '统计', selected: _index == 2, onTap: () => _switchTab(2))),
                Expanded(child: _NavItem(icon: Icons.person_rounded, label: '我的', selected: _index == 3, onTap: () => _switchTab(3))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: selected ? scheme.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Icon(icon, size: 23, color: color),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w900 : FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
