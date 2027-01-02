import 'dart:convert';

import 'package:flutter/services.dart';

typedef VoiceResultHandler = void Function(String? text, String? error);
typedef PaymentDraftHandler = void Function(String draftId);

/// 与 Android 原生层的轻桥：桌面小组件、本地提醒、通知监听草稿、系统语音识别。
class NativeBridge {
  NativeBridge._();

  static const MethodChannel _channel = MethodChannel('eryue/native');
  static bool _initialized = false;
  static VoiceResultHandler? onVoiceResult;
  static PaymentDraftHandler? onPaymentDraftOpen;
  static PaymentDraftHandler? onAutoBookDraft;
  static PaymentDraftHandler? onAutoBookUndo;

  static void init() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onVoiceResult' && call.arguments is Map) {
        final map = call.arguments as Map;
        onVoiceResult?.call(map['text']?.toString(), map['error']?.toString());
      } else if (call.method == 'onPaymentDraftOpen' && call.arguments is String) {
        final id = (call.arguments as String).trim();
        if (id.isNotEmpty) onPaymentDraftOpen?.call(id);
      } else if (call.method == 'onAutoBookDraft' && call.arguments is String) {
        final id = (call.arguments as String).trim();
        if (id.isNotEmpty) onAutoBookDraft?.call(id);
      } else if (call.method == 'onAutoBookUndo' && call.arguments is String) {
        final id = (call.arguments as String).trim();
        if (id.isNotEmpty) onAutoBookUndo?.call(id);
      }
      return null;
    });
  }

  static Future<T?> _invoke<T>(String method, [dynamic arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> syncWidgets({
    required String month,
    required String monthLabel,
    required String monthExpense,
    required bool hasBudget,
    required String budgetRemaining,
    required int budgetPercent,
    required String budgetSub,
    required bool budgetOver,
  }) async {
    await _invoke<bool>('syncWidgets', {
      'month': month,
      'monthLabel': monthLabel,
      'monthExpense': monthExpense,
      'hasBudget': hasBudget,
      'budgetRemaining': budgetRemaining,
      'budgetPercent': budgetPercent,
      'budgetSub': budgetSub,
      'budgetOver': budgetOver,
    });
  }

  static Future<void> requestNotificationPermission() async {
    await _invoke<bool>('requestNotificationPermission');
  }

  static Future<void> scheduleReminder({required bool enabled, required int hour, required int minute}) async {
    await _invoke<bool>('scheduleReminder', {'enabled': enabled, 'hour': hour, 'minute': minute});
  }

  static Future<void> startVoiceInput() async {
    try {
      await _channel.invokeMethod('startVoiceInput');
    } on MissingPluginException {
      onVoiceResult?.call(null, '当前环境不支持语音输入');
    } on PlatformException catch (e) {
      onVoiceResult?.call(null, e.message ?? '语音识别不可用');
    }
  }

  static Future<void> openNotificationAccessSettings() async {
    await _invoke<bool>('openNotificationAccessSettings');
  }

  static Future<bool> isNotificationAccessEnabled() async {
    final value = await _invoke<bool>('isNotificationAccessEnabled');
    return value ?? false;
  }

  static Future<List<Map<String, dynamic>>> getNotificationDrafts() async {
    final raw = await _invoke<String>('getNotificationDrafts');
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> removeNotificationDraft(String id) async {
    await _invoke<bool>('removeNotificationDraft', {'id': id});
  }

  static Future<void> clearNotificationDrafts() async {
    await _invoke<bool>('clearNotificationDrafts');
  }

  static Future<bool> saveImageToGallery(String path) async {
    final ok = await _invoke<bool>('saveImageToGallery', {'path': path});
    return ok ?? false;
  }

  /// 支付确认通知里点「记一笔」时由原生写入的待处理草稿 id；读取后清除。
  static Future<String?> takePendingPaymentDraft() async {
    final id = await _invoke<String>('takePendingPaymentDraft');
    if (id == null || id.isEmpty) return null;
    return id;
  }

  static Future<Map<String, dynamic>?> getNotificationDraft(String id) async {
    final raw = await _invoke<String>('getNotificationDraft', {'id': id});
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  // ---------------------------------------------------------------------------
  // 微信支付自动记账
  // ---------------------------------------------------------------------------

  static Future<bool> isAutoBookEnabled() async {
    final value = await _invoke<bool>('isAutoBookEnabled');
    return value ?? true;
  }

  static Future<void> setAutoBookEnabled(bool enabled) async {
    await _invoke<bool>('setAutoBookEnabled', {'enabled': enabled});
  }

  static Future<List<Map<String, dynamic>>> _getJsonList(String method) async {
    final raw = await _invoke<String>(method);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<Map<String, dynamic>>> getAutoBookPendingSaves() => _getJsonList('getAutoBookPendingSaves');

  static Future<List<Map<String, dynamic>>> getAutoBookPendingUndos() => _getJsonList('getAutoBookPendingUndos');

  static Future<void> markAutoBookBooked(String id) async {
    await _invoke<bool>('markAutoBookBooked', {'id': id});
  }

  static Future<void> markAutoBookFailed(String id, String error) async {
    await _invoke<bool>('markAutoBookFailed', {'id': id, 'error': error});
  }

  static Future<void> finishAutoBookUndo(String id) async {
    await _invoke<bool>('finishAutoBookUndo', {'id': id});
  }

  static Future<List<Map<String, dynamic>>> getAutoBookLogs() => _getJsonList('getAutoBookLogs');

  static Future<void> clearAutoBookLogs() async {
    await _invoke<bool>('clearAutoBookLogs');
  }

  static Future<void> openAppSettings() async {
    await _invoke<bool>('openAppSettings');
  }

  // ---------------------------------------------------------------------------
  // 应用内更新
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>?> getVersionInfo() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('getVersionInfo');
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (_) {}
    return null;
  }

  static Future<bool> canRequestPackageInstalls() async {
    final value = await _invoke<bool>('canRequestPackageInstalls');
    return value ?? false;
  }

  static Future<void> openInstallPermissionSettings() async {
    await _invoke<bool>('openInstallPermissionSettings');
  }

  static Future<bool> installApk(String path) async {
    final ok = await _invoke<bool>('installApk', {'path': path});
    return ok ?? false;
  }

  static Future<bool> verifyApk(String path, int versionCode) async {
    final ok = await _invoke<bool>('verifyApk', {'path': path, 'versionCode': versionCode});
    return ok ?? false;
  }

  static Future<String?> sha256File(String path) async {
    return _invoke<String>('sha256File', {'path': path});
  }
}
