import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/native_bridge.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  static const _enabledKey = 'eryue_reminder_enabled_v1';
  static const _hourKey = 'eryue_reminder_hour_v1';
  static const _minuteKey = 'eryue_reminder_minute_v1';

  bool _enabled = false;
  int _hour = 21;
  int _minute = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _enabled = prefs.getBool(_enabledKey) ?? false;
        _hour = prefs.getInt(_hourKey) ?? 21;
        _minute = prefs.getInt(_minuteKey) ?? 0;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, _enabled);
      await prefs.setInt(_hourKey, _hour);
      await prefs.setInt(_minuteKey, _minute);
    } catch (_) {}
    await NativeBridge.scheduleReminder(enabled: _enabled, hour: _hour, minute: _minute);
  }

  Future<void> _toggle(bool value) async {
    setState(() => _enabled = value);
    if (value) {
      await NativeBridge.requestNotificationPermission();
    }
    await _save();
    if (!mounted) return;
    showAppSnack(context, value ? '每天 ${_two(_hour)}:${_two(_minute)} 提醒你记账' : '已关闭每日提醒');
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
      helpText: '选择每日提醒时间',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _hour = picked.hour;
      _minute = picked.minute;
    });
    await _save();
    if (!mounted) return;
    showAppSnack(context, '提醒时间已改为 ${_two(_hour)}:${_two(_minute)}');
  }

  String _two(int v) => v.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('记账提醒')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: theme.brightness == Brightness.light
                          ? [const Color(0xFF3568FF), const Color(0xFF5B86FF)]
                          : [const Color(0xFF2949B8), const Color(0xFF1B2E75)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(26),
                    boxShadow: [
                      BoxShadow(color: AppColors.blue.withValues(alpha: 0.26), blurRadius: 24, offset: const Offset(0, 10)),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(16)),
                        child: const Icon(Icons.alarm_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('每日记账提醒', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 3),
                            Text(
                              _enabled ? '每天 ${_two(_hour)}:${_two(_minute)}' : '未开启',
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.86), fontSize: 12.5, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      Switch(
                        value: _enabled,
                        onChanged: _toggle,
                        activeThumbColor: AppColors.ink,
                        activeTrackColor: AppColors.lemon,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  radius: 22,
                  child: Row(
                    children: [
                      IconAvatar(icon: Icons.schedule_rounded, size: 42, color: AppColors.tangerine),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('提醒时间', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(
                              '${_two(_hour)}:${_two(_minute)}',
                              style: AppTheme.numberStyle(fontSize: 24, fontWeight: FontWeight.w700, color: scheme.onSurface),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(onPressed: _pickTime, child: const Text('修改时间')),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SoftCard(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  radius: 22,
                  child: Row(
                    children: [
                      const IconAvatar(icon: Icons.notifications_active_rounded, size: 42, color: AppColors.green),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('预算超支提醒', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                            const SizedBox(height: 2),
                            Text('本月总预算超支时通知一次', style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5)),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          await NativeBridge.requestNotificationPermission();
                          if (!context.mounted) return;
                          showAppSnack(context, '已请求通知权限');
                        },
                        child: const Text('开启通知'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
