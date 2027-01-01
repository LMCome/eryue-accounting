import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../providers.dart';
import '../accounts/accounts_page.dart';
import '../ai/ai_chat_page.dart';
import '../ai/ai_memory_page.dart';
import '../assets/assets_page.dart';
import '../ai/ai_parse_page.dart';
import '../budget/budget_page.dart';
import '../categories/categories_page.dart';
import '../export/export_page.dart';
import '../followups/followups_page.dart';
import '../health/health_page.dart';
import '../import/bill_import_page.dart';
import '../notifications/notification_drafts_page.dart';
import '../recurring/recurring_page.dart';
import '../reimbursements/reimbursements_page.dart';
import '../reminders/reminders_page.dart';
import '../rules/category_rules_page.dart';
import '../savings/savings_plan_page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _clearLocal(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: '清除本机账本数据？',
      message: '将清空本机并重新拉取服务器快照，未同步修改会丢失。',
      confirmText: '清除并重新拉取',
      destructive: true,
    );
    if (!ok) return;
    final db = ref.read(dbProvider);
    await db.clearBusinessData();
    await ref.read(repositoryProvider).setCursor(0);
    ref.invalidate(ledgerDataProvider);
    final result = await ref.read(syncProvider.notifier).syncNow(clearLocalFirst: true);
    if (!context.mounted) return;
    showAppSnack(context, result.ok ? '已清空本机并重新拉取服务器快照' : '本机已清空，但拉取失败：${result.error}', error: !result.ok);
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: '退出登录？',
      message: '本机账本数据仍保留，下次登录可继续使用。',
      confirmText: '退出登录',
    );
    if (!ok) return;
    await ref.read(sessionProvider.notifier).logout();
  }

  Future<void> _pickTheme(BuildContext context, WidgetRef ref, ThemeMode current) async {
    final picked = await showModalBottomSheet<ThemeMode>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Align(alignment: Alignment.centerLeft, child: Text('外观主题', style: Theme.of(ctx).textTheme.titleLarge)),
              ),
              for (final item in const [
                (ThemeMode.system, '跟随系统', Icons.brightness_auto_rounded),
                (ThemeMode.light, '浅色', Icons.light_mode_rounded),
                (ThemeMode.dark, '深色', Icons.dark_mode_rounded),
              ])
                ListTile(
                  leading: Icon(item.$3),
                  title: Text(item.$2),
                  trailing: current == item.$1 ? Icon(Icons.check_circle_rounded, color: Theme.of(ctx).colorScheme.primary) : null,
                  onTap: () => Navigator.pop(ctx, item.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      await ref.read(themeProvider.notifier).setMode(picked);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final light = theme.brightness == Brightness.light;
    final session = ref.watch(sessionProvider);
    final sync = ref.watch(syncProvider);
    final themeMode = ref.watch(themeProvider);
    final themeLabel = switch (themeMode) {
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
      _ => '跟随系统',
    };
    final hostLabel = session.serverUrl == null ? '—' : (Uri.tryParse(session.serverUrl!)?.host ?? session.serverUrl!);
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
        children: [
          SafeArea(
            bottom: false,
            child: Row(
              children: [
                Expanded(child: Text('我的', style: theme.textTheme.headlineSmall)),
                const MascotImage(size: 52),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: light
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
            child: Row(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    color: AppColors.lemon,
                    borderRadius: BorderRadius.circular(19),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '贰',
                    style: AppTheme.cjkTitleStyle(fontSize: 26, color: AppColors.ink, letterSpacing: 0, height: 1.0),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.username ?? '我',
                        style: AppTheme.cjkTitleStyle(fontSize: 22, color: Colors.white, letterSpacing: 0.5),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        session.serverUrl ?? '未设置服务器',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(999)),
                  child: const SyncBadge(compact: true),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: '数据与同步'),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
            child: Row(
              children: [
                IconAvatar(
                  icon: sync.syncing ? Icons.sync_rounded : (sync.error != null ? Icons.cloud_off_rounded : Icons.cloud_done_outlined),
                  color: sync.error != null ? scheme.error : scheme.primary,
                  size: 42,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sync.syncing ? '正在同步…' : (sync.error != null ? '同步遇到问题' : '已同步'),
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sync.error != null
                            ? sync.error!
                            : (sync.lastSyncedAt == null
                                ? '尚未同步'
                                : '${formatDateTimeLabel(sync.lastSyncedAt!)} · 待上传 ${sync.pending} 条'),
                        style: theme.textTheme.bodySmall?.copyWith(color: sync.error != null ? scheme.error : null),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: sync.syncing ? null : () => ref.read(syncProvider.notifier).syncNow(),
                  child: const Text('立即同步'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _MenuGroup(
            children: [
              _MenuTile(
                icon: Icons.table_view_rounded,
                color: AppColors.green,
                title: '导出账单 CSV / Excel',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ExportPage())),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: '账本管理'),
          _MenuGroup(
            children: [
              _MenuTile(
                icon: Icons.file_upload_rounded,
                color: AppColors.green,
                title: '账单导入',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BillImportPage())),
              ),
              _MenuTile(
                icon: Icons.event_repeat_rounded,
                color: AppColors.blue,
                title: '周期记账',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RecurringPage())),
              ),
              _MenuTile(
                icon: Icons.alarm_rounded,
                color: AppColors.blue,
                title: '每日记账提醒',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemindersPage())),
              ),
              _MenuTile(
                icon: Icons.notifications_active_rounded,
                color: AppColors.tangerine,
                title: '通知监听记账',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationDraftsPage())),
              ),
              _MenuTile(
                icon: Icons.savings_rounded,
                color: AppColors.green,
                title: '存钱计划',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SavingsPlanPage())),
              ),
              _MenuTile(
                icon: Icons.auto_fix_high_rounded,
                color: AppColors.tangerine,
                title: '自动分类规则',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CategoryRulesPage())),
              ),
              _MenuTile(
                icon: Icons.account_balance_wallet_rounded,
                color: AppColors.blue,
                title: '账户管理',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountsPage())),
              ),
              _MenuTile(
                icon: Icons.category_rounded,
                color: AppColors.tangerine,
                title: '分类与标签',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CategoriesPage())),
              ),
              _MenuTile(
                icon: Icons.savings_rounded,
                color: AppColors.gold,
                title: '预算管理',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BudgetPage())),
              ),
              _MenuTile(
                icon: Icons.favorite_rounded,
                color: AppColors.tangerine,
                title: '财务健康',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HealthPage())),
              ),
              _MenuTile(
                icon: Icons.trending_up_rounded,
                color: AppColors.green,
                title: '资产趋势',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AssetsPage())),
              ),
              _MenuTile(
                icon: Icons.assignment_return_rounded,
                color: AppColors.green,
                title: '报销管理',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReimbursementsPage())),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: 'AI 能力'),
          _MenuGroup(
            children: [
              _MenuTile(
                icon: Icons.auto_awesome_rounded,
                color: AppColors.gold,
                title: 'AI 记一笔',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiParsePage())),
              ),
              _MenuTile(
                icon: Icons.chat_bubble_rounded,
                color: AppColors.blue,
                title: 'AI 账本助手',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiChatPage())),
              ),
              _MenuTile(
                icon: Icons.psychology_alt_rounded,
                color: const Color(0xFF7C5CFF),
                title: 'AI 记忆',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AiMemoryPage())),
              ),
              _MenuTile(
                icon: Icons.notifications_active_rounded,
                color: AppColors.tangerine,
                title: '跟进中心',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FollowupsPage())),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const SectionHeader(title: '偏好与设置'),
          _MenuGroup(
            children: [
              _MenuTile(
                icon: Icons.palette_rounded,
                color: const Color(0xFF9B72CF),
                title: '外观主题',
                trailingText: themeLabel,
                onTap: () => _pickTheme(context, ref, themeMode),
              ),
              _MenuTile(
                icon: Icons.dns_rounded,
                color: const Color(0xFF6F7C8A),
                title: '服务器地址',
                trailingText: hostLabel,
                onTap: () => showAppSnack(context, '退出登录后可更换服务器'),
              ),
              _MenuTile(
                icon: Icons.delete_sweep_outlined,
                color: AppColors.danger,
                title: '清除本机数据并重新拉取',
                onTap: () => _clearLocal(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _logout(context, ref),
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.25)),
                backgroundColor: light ? Colors.white : null,
              ),
              icon: Icon(Icons.logout_rounded, size: 18, color: scheme.error),
              label: Text('退出登录', style: TextStyle(color: scheme.error)),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: Text('贰月记账 v1.4.0', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i != children.length - 1)
              Divider(indent: 56, height: 1, color: scheme.outlineVariant.withValues(alpha: 0.65)),
          ],
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
    this.trailingText,
  });

  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onTap;
  final String? trailingText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            IconAvatar(icon: icon, color: color, size: 38),
            const SizedBox(width: 11),
            Expanded(
              child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
            if (trailingText != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: Text(
                  trailingText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            Icon(Icons.chevron_right_rounded, color: theme.colorScheme.onSurfaceVariant, size: 20),
          ],
        ),
      ),
    );
  }
}
