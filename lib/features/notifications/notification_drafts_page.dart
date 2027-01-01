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
  List<Map<String, dynamic>> _drafts = const [];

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
    final drafts = await NativeBridge.getNotificationDrafts();
    if (!mounted) return;
    setState(() {
      _accessEnabled = enabled;
      _drafts = drafts;
      _loading = false;
    });
  }

  String _sourceLabel(String? pkg) {
    switch (pkg) {
      case 'com.tencent.mm':
        return '微信';
      case 'com.eg.android.AlipayGphone':
        return '支付宝';
      case 'com.unionpay':
        return '云闪付';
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
      default:
        return AppColors.tangerine;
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
        title: const Text('通知监听记账'),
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
                                _accessEnabled ? '支付后会弹出确认通知，点「记一笔」直接带入金额和商家' : '开启后识别支付通知并弹出确认通知，确认后才入账',
                                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        if (!_accessEnabled)
                          FilledButton.tonal(
                            onPressed: () async {
                              await NativeBridge.requestNotificationPermission();
                              await NativeBridge.openNotificationAccessSettings();
                            },
                            child: const Text('去开启'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_drafts.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 48),
                      child: AppEmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: '还没有待确认的支付通知',
                        subtitle: '支付后下拉刷新看看',
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                      child: Text('待确认 · ${_drafts.length}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900)),
                    ),
                    for (final draft in _drafts) _draftCard(draft, theme),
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
