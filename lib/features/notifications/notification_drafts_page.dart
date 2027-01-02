import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/formatters.dart';
import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../transactions/record_page.dart';

class NotificationDraftsPage extends StatefulWidget {
  const NotificationDraftsPage({super.key});

  @override
  State<NotificationDraftsPage> createState() => _NotificationDraftsPageState();
}

class _NotificationDraftsPageState extends State<NotificationDraftsPage> with WidgetsBindingObserver {
  bool _loading = true;
  bool _accessEnabled = false;
  bool _autoEnabled = true;
  List<Map<String, dynamic>> _drafts = const [];
  List<Map<String, dynamic>> _logs = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_load);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final enabled = await NativeBridge.isNotificationAccessEnabled();
    final autoEnabled = await NativeBridge.isAutoBookEnabled();
    final drafts = await NativeBridge.getNotificationDrafts();
    final logs = await NativeBridge.getAutoBookLogs();
    if (!mounted) return;
    setState(() {
      _accessEnabled = enabled;
      _autoEnabled = autoEnabled;
      _drafts = drafts;
      _logs = logs;
      _loading = false;
    });
  }

  Future<void> _toggleAuto(bool value) async {
    setState(() => _autoEnabled = value);
    await NativeBridge.setAutoBookEnabled(value);
    if (!mounted) return;
    showAppSnack(context, value ? '已开启 6 个 App 支付自动入账' : '已关闭自动入账，支付后将转为待确认通知');
  }

  Future<void> _openAccess() async {
    await NativeBridge.requestNotificationPermission();
    await NativeBridge.openNotificationAccessSettings();
  }

  Future<void> _clearLogs() async {
    if (_logs.isEmpty) return;
    await NativeBridge.clearAutoBookLogs();
    await _load();
    if (!mounted) return;
    showAppSnack(context, '已清空识别记录');
  }

  String _sourceLabel(String? pkg) {
    switch (pkg) {
      case 'com.tencent.mm':
        return '微信';
      case 'com.eg.android.AlipayGphone':
        return '支付宝';
      case 'com.unionpay':
        return '云闪付';
      case 'com.jingdong.app.mall':
      case 'com.jd.jrapp':
        return '京东';
      case 'com.taobao.taobao':
        return '淘宝';
      case 'me.ele':
        return '淘宝闪购';
      default:
        return '支付通知';
    }
  }

  Color _sourceColor(String? pkg) {
    switch (pkg) {
      case 'com.tencent.mm':
        return AppColors.green;
      case 'com.eg.android.AlipayGphone':
        return AppColors.blue;
      case 'com.jingdong.app.mall':
      case 'com.jd.jrapp':
        return AppColors.danger;
      case 'com.taobao.taobao':
      case 'me.ele':
        return AppColors.tangerine;
      default:
        return AppColors.blue;
    }
  }

  Future<void> _record(Map<String, dynamic> draft) async {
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
    if (ok == true) {
      final id = draft['id']?.toString();
      if (id != null) await NativeBridge.removeNotificationDraft(id);
      await _load();
    }
  }

  Future<void> _dismiss(Map<String, dynamic> draft) async {
    final id = draft['id']?.toString();
    if (id == null) return;
    await NativeBridge.removeNotificationDraft(id);
    await _load();
  }

  Future<void> _clearAll() async {
    if (_drafts.isEmpty) return;
    await NativeBridge.clearNotificationDrafts();
    await _load();
    if (!mounted) return;
    showAppSnack(context, '已清空通知草稿');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('自动记账与通知'),
        actions: [
          if (_drafts.isNotEmpty) TextButton(onPressed: _clearAll, child: const Text('清空')),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
                children: [
                  SoftCard(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    radius: 22,
                    child: Row(
                      children: [
                        IconAvatar(
                          icon: _accessEnabled ? Icons.verified_user_rounded : Icons.notifications_off_rounded,
                          size: 44,
                          color: _accessEnabled ? AppColors.green : AppColors.tangerine,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_accessEnabled ? '通知读取已开启' : '通知读取未开启', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                              const SizedBox(height: 2),
                              Text(
                                _accessEnabled ? '支付通知到达后自动识别' : '开启后才能识别支付通知',
                                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        if (!_accessEnabled)
                          FilledButton.tonal(onPressed: _openAccess, child: const Text('去开启')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SoftCard(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
                    radius: 22,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const IconAvatar(icon: Icons.auto_mode_rounded, size: 42, color: AppColors.tangerine),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('支付自动入账', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                                  SizedBox(height: 2),
                                  Text('支持 6 个常用 App', style: TextStyle(fontSize: 11.5)),
                                ],
                              ),
                            ),
                            Switch(value: _autoEnabled, onChanged: _toggleAuto),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: const [
                              TagPill(label: '微信', color: AppColors.green, dense: true),
                              TagPill(label: '支付宝', color: AppColors.blue, dense: true),
                              TagPill(label: '云闪付', color: AppColors.blue, dense: true),
                              TagPill(label: '京东', color: AppColors.danger, dense: true),
                              TagPill(label: '淘宝', color: AppColors.tangerine, dense: true),
                              TagPill(label: '淘宝闪购', color: AppColors.tangerine, dense: true),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  SoftCard(
                    padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                    radius: 22,
                    child: Row(
                      children: [
                        const IconAvatar(icon: Icons.battery_charging_full_rounded, size: 42, color: AppColors.blue),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('后台保活', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                              SizedBox(height: 2),
                              Text('允许自启动和后台运行，减少漏读', style: TextStyle(fontSize: 11.5)),
                            ],
                          ),
                        ),
                        TextButton(onPressed: NativeBridge.openAppSettings, child: const Text('去设置')),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_logs.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('最近识别 · ${_logs.length}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                          ),
                          TextButton(onPressed: _clearLogs, child: const Text('清空记录')),
                        ],
                      ),
                    ),
                    for (final log in _logs) _logCard(log, theme),
                    const SizedBox(height: 6),
                  ],
                  if (_drafts.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Text('待确认 · ${_drafts.length}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                    ),
                    for (final draft in _drafts) _draftCard(draft, theme),
                  ],
                  if (_logs.isEmpty && _drafts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: AppEmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: '还没有识别记录',
                        subtitle: '微信、支付宝、云闪付等支付后会出现在这里',
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  (Color, String) _logBadge(String status) {
    switch (status) {
      case 'booked':
        return (AppColors.green, '已自动入账');
      case 'updated':
        return (AppColors.green, '已合并');
      case 'skipped':
        return (AppColors.tangerine, '已跳过');
      case 'undo':
        return (AppColors.tangerine, '已撤销');
      case 'failed':
        return (AppColors.danger, '入账失败');
      default:
        return (AppColors.blue, '未计入');
    }
  }

  Widget _logCard(Map<String, dynamic> log, ThemeData theme) {
    final status = log['status']?.toString() ?? '';
    final reason = log['reason']?.toString() ?? '';
    final pkg = log['packageName']?.toString();
    final rawTitle = log['title']?.toString().trim() ?? '';
    final raw = log['raw']?.toString().trim() ?? '';
    final merchant = log['merchant']?.toString().trim() ?? '';
    final category = log['categoryName']?.toString().trim() ?? '';
    final amountCents = (log['amountCents'] as num?)?.toInt() ?? 0;
    final capturedMs = (log['capturedAtMs'] as num?)?.toInt();
    final captured = capturedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(capturedMs);
    final (color, badge) = _logBadge(status);
    final source = _sourceLabel(pkg);
    final headline = rawTitle.isNotEmpty ? rawTitle : (merchant.isNotEmpty ? merchant : source);
    final detail = merchant.isNotEmpty && merchant != headline
        ? '$merchant${category.isEmpty ? '' : ' · $category'}'
        : ((status == 'booked' || status == 'updated') && category.isNotEmpty ? category : reason);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconAvatar(icon: Icons.chat_bubble_rounded, size: 36, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                ),
                if (amountCents > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '-¥${formatYuan(amountCents)}',
                    style: AppTheme.numberStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.danger),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TagPill(label: badge, color: color, dense: true),
                if (detail.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                  ),
                ],
                if (captured != null) ...[
                  const SizedBox(width: 6),
                  Text('$source · ${DateFormat('M月d日 HH:mm').format(captured)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 10.5)),
                ],
              ],
            ),
            if (raw.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(raw, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.4)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _draftCard(Map<String, dynamic> draft, ThemeData theme) {
    final pkg = draft['packageName']?.toString();
    final merchant = draft['merchant']?.toString() ?? '';
    final raw = draft['raw']?.toString() ?? '';
    final amountCents = (draft['amountCents'] as num?)?.toInt() ?? 0;
    final capturedMs = (draft['capturedAtMs'] as num?)?.toInt();
    final captured = capturedMs == null ? null : DateTime.fromMillisecondsSinceEpoch(capturedMs);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        radius: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconAvatar(icon: Icons.payments_rounded, size: 40, color: _sourceColor(pkg)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(merchant, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                          const SizedBox(width: 6),
                          TagPill(label: _sourceLabel(pkg), color: _sourceColor(pkg), dense: true),
                        ],
                      ),
                      if (captured != null)
                        Text(DateFormat('M月d日 HH:mm').format(captured), style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
                    ],
                  ),
                ),
                Text(
                  '-¥${formatYuan(amountCents)}',
                  style: AppTheme.numberStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.danger),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
              child: Text(raw, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, height: 1.4)),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: () => _dismiss(draft), child: const Text('忽略')),
                const SizedBox(width: 4),
                FilledButton.tonal(onPressed: () => _record(draft), child: const Text('记一笔')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
