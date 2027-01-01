import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../domain/savings_plan.dart';
import '../../providers.dart';

class SavingsPlanPage extends ConsumerStatefulWidget {
  const SavingsPlanPage({super.key, this.today, this.initialPlanId, this.autoOpenDeposit = false});
  final DateTime? today;
  final String? initialPlanId;
  final bool autoOpenDeposit;

  @override
  ConsumerState<SavingsPlanPage> createState() => _SavingsPlanPageState();
}

class _SavingsPlanPageState extends ConsumerState<SavingsPlanPage> {
  List<SavingsPlan> _plans = const [];
  bool _loading = true;
  bool _autoDepositOpened = false;

  void _maybeAutoDeposit() {
    if (!widget.autoOpenDeposit || _autoDepositOpened || widget.initialPlanId == null) return;
    final id = widget.initialPlanId!;
    SavingsPlan? plan;
    for (final p in _plans) {
      if (p.id == id) plan = p;
    }
    if (plan == null || plan.isCompleted) return;
    _autoDepositOpened = true;
    final target = plan;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _deposit(target, withdraw: false);
    });
  }

  bool get _loggedIn => ref.read(sessionProvider).loggedIn;

  void _invalidateRelated() {
    ref.invalidate(followupsProvider);
    ref.invalidate(followupsSummaryProvider);
    ref.invalidate(healthV2Provider);
  }

  DateTime get _today {
    final now = widget.today ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (_loggedIn) {
      try {
        final raw = await ref.read(apiClientProvider).get('/savings-plans');
        final list = ((raw as Map)['data'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => SavingsPlan.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.id.isNotEmpty && p.name.isNotEmpty)
            .toList();
        await SavingsPlanStore.save(list);
        if (!mounted) return;
        setState(() {
          _plans = list;
          _loading = false;
        });
        _maybeAutoDeposit();
        return;
      } catch (_) {
        // 服务器不可达时回退到本机镜像，保持离线可用。
      }
    }
    final plans = await SavingsPlanStore.load();
    if (!mounted) return;
    setState(() {
      _plans = plans;
      _loading = false;
    });
    _maybeAutoDeposit();
  }

  Future<void> _persist(List<SavingsPlan> next) async {
    setState(() => _plans = next);
    await SavingsPlanStore.save(next);
  }

  Future<void> _edit({SavingsPlan? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final targetCtrl = TextEditingController(
      text: existing == null ? '' : formatYuan(existing.targetCents, symbol: false),
    );
    final periodCtrl = TextEditingController(
      text: existing?.periodAmountCents == null ? '' : formatYuan(existing!.periodAmountCents!, symbol: false),
    );
    final durationCtrl = TextEditingController(text: existing?.durationPeriods?.toString() ?? '');
    String cadence = existing?.cadence ?? 'NONE';
    int weekday = existing?.remindWeekday ?? 1;
    int monthDay = existing?.remindDay ?? 1;
    TimeOfDay remindTime = _parseTime(existing?.remindTime) ?? const TimeOfDay(hour: 9, minute: 0);
    String? deadline = existing?.deadline;
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? '新建存钱计划' : '修改存钱计划'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  maxLength: 20,
                  decoration: const InputDecoration(labelText: '计划名称', hintText: '例如：旅行基金', counterText: ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '目标金额（元）', prefixText: '¥ '),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final now = _today;
                          final initial = deadline == null ? now.add(const Duration(days: 90)) : (DateTime.tryParse(deadline!) ?? now);
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: initial.isBefore(now) ? now : initial,
                            firstDate: now,
                            lastDate: DateTime(now.year + 10),
                          );
                          if (picked != null) {
                            setDialogState(() => deadline = dateOfLocal(picked));
                          }
                        },
                        icon: const Icon(Icons.event_rounded, size: 17),
                        label: Text(deadline ?? '截止日期（可选）'),
                      ),
                    ),
                    if (deadline != null)
                      IconButton(
                        tooltip: '清除日期',
                        onPressed: () => setDialogState(() => deadline = null),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('定期攒钱', style: Theme.of(ctx).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(label: const Text('不定期'), selected: cadence == 'NONE', onSelected: (_) => setDialogState(() => cadence = 'NONE')),
                    ChoiceChip(label: const Text('每周'), selected: cadence == 'WEEKLY', onSelected: (_) => setDialogState(() => cadence = 'WEEKLY')),
                    ChoiceChip(label: const Text('每月'), selected: cadence == 'MONTHLY', onSelected: (_) => setDialogState(() => cadence = 'MONTHLY')),
                  ],
                ),
                if (cadence != 'NONE') ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: periodCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: '每期金额（元）', prefixText: '¥ ', hintText: cadence == 'WEEKLY' ? '例如：100' : '例如：500'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: durationCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: '持续期数（可选）', hintText: cadence == 'WEEKLY' ? '周数' : '月数'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: cadence == 'WEEKLY'
                            ? DropdownButtonFormField<int>(
                                initialValue: weekday,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: '提醒日'),
                                items: [
                                  for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(['周一', '周二', '周三', '周四', '周五', '周六', '周日'][i - 1])),
                                ],
                                onChanged: (v) => setDialogState(() => weekday = v ?? 1),
                              )
                            : DropdownButtonFormField<int>(
                                initialValue: monthDay,
                                isExpanded: true,
                                decoration: const InputDecoration(labelText: '提醒日'),
                                items: [for (var i = 1; i <= 28; i++) DropdownMenuItem(value: i, child: Text('每月 $i 号'))],
                                onChanged: (v) => setDialogState(() => monthDay = v ?? 1),
                              ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(context: ctx, initialTime: remindTime);
                            if (picked != null) setDialogState(() => remindTime = picked);
                          },
                          icon: const Icon(Icons.alarm_rounded, size: 17),
                          label: Text('${remindTime.hour.toString().padLeft(2, '0')}:${remindTime.minute.toString().padLeft(2, '0')} 提醒'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('到提醒日当天，跟进中心会提醒你按计划存入；不会自动扣款。', style: Theme.of(ctx).textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                ],
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final name = nameCtrl.text.trim();
                final target = _parseYuanToCents(targetCtrl.text);
                if (name.isEmpty) {
                  setDialogState(() => error = '给计划起个名字');
                  return;
                }
                if (target == null || target <= 0) {
                  setDialogState(() => error = '请输入大于 0 的目标金额');
                  return;
                }
                if (cadence != 'NONE') {
                  final period = _parseYuanToCents(periodCtrl.text);
                  if (period == null || period <= 0) {
                    setDialogState(() => error = '定期攒钱需要填写大于 0 的每期金额');
                    return;
                  }
                  if (durationCtrl.text.trim().isNotEmpty) {
                    final n = int.tryParse(durationCtrl.text.trim());
                    if (n == null || n < 1 || n > 520) {
                      setDialogState(() => error = '持续期数需在 1–520 之间');
                      return;
                    }
                  }
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final name = nameCtrl.text.trim();
    final target = _parseYuanToCents(targetCtrl.text) ?? 0;
    final period = cadence == 'NONE' ? null : _parseYuanToCents(periodCtrl.text);
    final duration = cadence == 'NONE' || durationCtrl.text.trim().isEmpty ? null : int.tryParse(durationCtrl.text.trim());
    final timeText = '${remindTime.hour.toString().padLeft(2, '0')}:${remindTime.minute.toString().padLeft(2, '0')}';
    final scheduleFields = <String, dynamic>{
      'cadence': cadence,
      if (cadence != 'NONE') ...{
        'periodAmountCents': period,
        'durationPeriods': ?duration,
        if (cadence == 'WEEKLY') 'remindWeekday': weekday,
        if (cadence == 'MONTHLY') 'remindDay': monthDay,
        'remindTime': timeText,
      },
    };
    if (_loggedIn) {
      try {
        final api = ref.read(apiClientProvider);
        if (existing == null) {
          await api.post('/savings-plans', data: {
            'name': name,
            'targetCents': target,
            'deadline': ?deadline,
            ...scheduleFields,
          });
        } else {
          await api.patch('/savings-plans/${existing.id}', data: {
            'name': name,
            'targetCents': target,
            'deadline': deadline,
            ...scheduleFields,
          });
        }
        await _load();
        _invalidateRelated();
        if (!mounted) return;
        showAppSnack(context, existing == null ? '攒钱计划已创建' : '攒钱计划已更新');
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        showAppSnack(context, e.message, error: true);
        return;
      }
    }
    if (existing == null) {
      final plan = SavingsPlan(
        id: const Uuid().v4(),
        name: name,
        targetCents: target,
        savedCents: 0,
        deadline: deadline,
        createdAt: currentDate(),
        cadence: cadence,
        periodAmountCents: period,
        durationPeriods: duration,
        remindWeekday: cadence == 'WEEKLY' ? weekday : null,
        remindDay: cadence == 'MONTHLY' ? monthDay : null,
        remindTime: cadence == 'NONE' ? null : timeText,
      );
      await _persist([..._plans, plan]);
    } else {
      await _persist(_plans
          .map((p) => p.id == existing.id
              ? SavingsPlan(
                  id: p.id,
                  name: name,
                  targetCents: target,
                  savedCents: p.savedCents,
                  deadline: deadline,
                  createdAt: p.createdAt,
                  cadence: cadence,
                  periodAmountCents: period,
                  durationPeriods: duration,
                  remindWeekday: cadence == 'WEEKLY' ? weekday : null,
                  remindDay: cadence == 'MONTHLY' ? monthDay : null,
                  remindTime: cadence == 'NONE' ? null : timeText,
                )
              : p)
          .toList());
    }
  }

  TimeOfDay? _parseTime(String? raw) {
    final parts = (raw ?? '').split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  Future<void> _deposit(SavingsPlan plan, {required bool withdraw}) async {
    final perPeriod = !withdraw && plan.hasCadence && plan.suggestedPeriodCents > 0;
    final amountCtrl = TextEditingController(
      text: perPeriod ? formatYuan(plan.suggestedPeriodCents, symbol: false) : '',
    );
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(withdraw ? '从「${plan.name}」取回' : '存入「${plan.name}」'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: amountCtrl,
                autofocus: !perPeriod,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '金额（元）', prefixText: '¥ '),
              ),
              if (perPeriod) ...[
                const SizedBox(height: 8),
                Text('按计划本期应存 ¥${formatYuan(plan.suggestedPeriodCents)}（${plan.cadenceUnitLabel}，可修改）', style: Theme.of(ctx).textTheme.bodySmall),
              ],
              if (withdraw) ...[
                const SizedBox(height: 8),
                Text('当前已存 ¥${formatYuan(plan.savedCents)}', style: Theme.of(ctx).textTheme.bodySmall),
              ],
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error, fontSize: 12.5)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final cents = _parseYuanToCents(amountCtrl.text);
                if (cents == null || cents <= 0) {
                  setDialogState(() => error = '请输入大于 0 的金额');
                  return;
                }
                if (withdraw && cents > plan.savedCents) {
                  setDialogState(() => error = '取回金额不能超过已存金额');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(withdraw ? '取回' : '存入'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final cents = _parseYuanToCents(amountCtrl.text) ?? 0;
    if (_loggedIn) {
      try {
        await ref.read(apiClientProvider).post('/savings-plans/${plan.id}/contribute', data: {
          'amountCents': cents,
          'action': withdraw ? 'WITHDRAW' : 'DEPOSIT',
        });
        await _load();
        _invalidateRelated();
        if (!mounted) return;
        showAppSnack(context, withdraw ? '已取回 ¥${formatYuan(cents)}' : '已存入 ¥${formatYuan(cents)}');
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        showAppSnack(context, e.message, error: true);
        return;
      }
    }
    final nextSaved = withdraw ? plan.savedCents - cents : plan.savedCents + cents;
    await _persist(_plans.map((p) => p.id == plan.id ? p.copyWith(savedCents: nextSaved < 0 ? 0 : nextSaved) : p).toList());
    if (!mounted) return;
    showAppSnack(context, withdraw ? '已取回 ¥${formatYuan(cents)}' : '已存入 ¥${formatYuan(cents)}');
  }

  Future<void> _delete(SavingsPlan plan) async {
    final ok = await confirmDialog(
      context,
      title: '删除「${plan.name}」？',
      message: '删除后这个存钱计划无法恢复。',
      confirmText: '删除',
      destructive: true,
    );
    if (!ok) return;
    if (_loggedIn) {
      try {
        await ref.read(apiClientProvider).delete('/savings-plans/${plan.id}');
        await _load();
        _invalidateRelated();
        if (!mounted) return;
        showAppSnack(context, '已删除「${plan.name}」');
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        showAppSnack(context, e.message, error: true);
        return;
      }
    }
    await _persist(_plans.where((p) => p.id != plan.id).toList());
  }

  int? _parseYuanToCents(String raw) {
    final text = raw.trim().replaceAll(',', '');
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || value < 0 || value.isNaN || value.isInfinite) return null;
    return (value * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('存钱计划'),
        actions: [
          IconButton(
            tooltip: '新建计划',
            onPressed: () => _edit(),
            icon: Icon(Icons.add_rounded, color: theme.colorScheme.primary),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _plans.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const MascotImage(size: 96),
                        const SizedBox(height: 14),
                        Text('还没有存钱计划', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => _edit(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('新建第一个计划'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
                  children: [
                    _SummaryCard(plans: _plans),
                    const SizedBox(height: 14),
                    ..._plans.map((plan) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _PlanCard(
                            plan: plan,
                            today: _today,
                            onDeposit: () => _deposit(plan, withdraw: false),
                            onWithdraw: () => _deposit(plan, withdraw: true),
                            onEdit: () => _edit(existing: plan),
                            onDelete: () => _delete(plan),
                          ),
                        )),
                  ],
                ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.plans});
  final List<SavingsPlan> plans;

  @override
  Widget build(BuildContext context) {
    var target = 0;
    var saved = 0;
    for (final p in plans) {
      target += p.targetCents;
      saved += p.savedCents;
    }
    final ratio = target <= 0 ? 0.0 : (saved / target).clamp(0.0, 1.0).toDouble();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFF8A3D), Color(0xFFFFB35C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(color: AppColors.tangerine.withValues(alpha: 0.26), blurRadius: 22, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('已为计划存下', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(999)),
                child: Text('${plans.length} 个计划', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('¥', style: AppTheme.numberStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.92))),
              const SizedBox(width: 4),
              Text(
                formatYuan(saved),
                style: AppTheme.numberStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white, height: 1.05),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('目标 ¥${formatYuan(target)}', style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(height: 6),
          Text('整体进度 ${(ratio * 100).toStringAsFixed(0)}%', style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.today,
    required this.onDeposit,
    required this.onWithdraw,
    required this.onEdit,
    required this.onDelete,
  });

  final SavingsPlan plan;
  final DateTime today;
  final VoidCallback onDeposit;
  final VoidCallback onWithdraw;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final days = plan.daysLeft(today);
    final String? deadlineLabel;
    if (plan.deadline == null || plan.deadline!.isEmpty) {
      deadlineLabel = null;
    } else if (plan.isCompleted) {
      deadlineLabel = '已达成';
    } else if (days != null && days < 0) {
      deadlineLabel = '已超期 ${-days} 天';
    } else if (days == 0) {
      deadlineLabel = '今天截止';
    } else {
      deadlineLabel = '还剩 $days 天';
    }
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: plan.isCompleted ? AppColors.green.withValues(alpha: 0.16) : AppColors.orangeSoft,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  plan.isCompleted ? Icons.emoji_events_rounded : Icons.savings_rounded,
                  size: 20,
                  color: plan.isCompleted ? AppColors.green : AppColors.tangerine,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(plan.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(
                      plan.deadline == null || plan.deadline!.isEmpty ? '不设期限' : '截止 ${plan.deadline}',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (deadlineLabel != null)
                TagPill(
                  label: deadlineLabel,
                  color: plan.isCompleted ? AppColors.green : ((days != null && days < 0) ? AppColors.danger : AppColors.blue),
                  dense: true,
                ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                iconSize: 20,
                icon: Icon(Icons.more_horiz_rounded, color: scheme.onSurfaceVariant),
                onSelected: (value) {
                  if (value == 'edit') onEdit();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('修改计划')),
                  PopupMenuItem(value: 'delete', child: Text('删除计划')),
                ],
              ),
            ],
          ),
          if (plan.hasCadence) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(
                color: AppColors.orangeSoft.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.repeat_rounded, size: 15, color: AppColors.tangerine),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          plan.scheduleLabel,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, color: AppColors.tangerine, fontWeight: FontWeight.w800),
                        ),
                        if (!plan.isCompleted)
                          Builder(builder: (_) {
                            final next = plan.nextRemind(today);
                            if (next == null) return const SizedBox.shrink();
                            final label = '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
                            return Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Text(next == today ? '今天提醒 · 点「存入」自动填本期金额' : '下次提醒 $label', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11)),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '¥${formatYuan(plan.savedCents)}',
                style: AppTheme.numberStyle(fontSize: 22, fontWeight: FontWeight.w700, color: plan.isCompleted ? AppColors.green : scheme.onSurface),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('/ ¥${formatYuan(plan.targetCents)}', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5)),
              ),
              const Spacer(),
              Text(
                '${(plan.progress * 100).toStringAsFixed(0)}%',
                style: AppTheme.numberStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: plan.isCompleted ? AppColors.green : AppColors.tangerine),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: plan.progress,
              minHeight: 8,
              backgroundColor: scheme.outlineVariant.withValues(alpha: 0.35),
              valueColor: AlwaysStoppedAnimation<Color>(plan.isCompleted ? AppColors.green : AppColors.tangerine),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.isCompleted ? '目标达成' : '还差 ¥${formatYuan(plan.remainingCents)}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
              if (plan.savedCents > 0)
                TextButton(
                  onPressed: onWithdraw,
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  child: const Text('取回'),
                ),
              FilledButton.tonalIcon(
                onPressed: onDeposit,
                style: FilledButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 14)),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('存入'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
