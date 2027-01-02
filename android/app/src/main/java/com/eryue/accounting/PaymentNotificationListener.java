package com.eryue.accounting;

import android.app.Notification;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

public class PaymentNotificationListener extends NotificationListenerService {
    private static final String DRAFTS_KEY = "eryue_notification_drafts_v1";
    private static final int MAX_DRAFTS = 30;
    private static final String[] LOG_STRONG_KEYWORDS = {
            "支付成功", "付款成功", "已支付", "已付款", "实付", "支出", "消费", "扣款", "交易提醒", "交易成功",
            "付款金额", "支付金额", "交易金额", "订单支付", "退款", "收款到账", "待支付", "待付款", "支付失败",
            "付款失败", "订单已支付", "订单支付成功", "转账", "转账成功", "你发起了一笔转账"
    };

    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        if (sbn == null || sbn.getNotification() == null) return;
        String pkg = sbn.getPackageName();
        if (!PaymentParser.isSupportedPackage(pkg)) return;
        try {
            Notification notification = sbn.getNotification();
            Bundle extras = notification.extras;
            String title = safeString(extras == null ? null : extras.getCharSequence(Notification.EXTRA_TITLE));
            String text = safeString(extras == null ? null : extras.getCharSequence(Notification.EXTRA_TEXT));
            String bigText = safeString(extras == null ? null : extras.getCharSequence(Notification.EXTRA_BIG_TEXT));
            String lines = extractLines(notification);
            String ticker = safeString(notification.tickerText);
            String extraTexts = extractExtraTexts(extras);
            String raw = joinDistinct(title, text, bigText, lines, ticker, extraTexts);
            if (raw.isEmpty()) return;
            long postedAt = sbn.getPostTime() > 0 ? sbn.getPostTime() : System.currentTimeMillis();
            String channelId = "";
            if (Build.VERSION.SDK_INT >= 26) {
                try {
                    channelId = notification.getChannelId();
                } catch (Exception ignored) {}
            }

            PaymentParser.Parsed parsed = PaymentParser.parse(pkg, title, text, bigText, lines, channelId == null ? "" : channelId);
            if (parsed.expense && parsed.amountCents > 0) {
                if (AutoBookStore.isEnabled(this)) {
                    JSONObject record = AutoBookStore.recordAutoPayment(this, parsed, pkg, sbn.getKey(), raw, postedAt);
                    if (record == null) return; // 重复/跨应用重复已在 store 里写日志
                    String draftId = record.optString("id", "");
                    String category = record.optString("categoryName", parsed.categoryName);
                    String account = record.optString("accountName", parsed.accountName);
                    NotificationHelper.postAutoBooked(this, draftId, record.optString("merchant", parsed.merchant),
                            record.optLong("amountCents", parsed.amountCents), category, account);
                    NativeBridge.notifyAutoBookDraft(draftId);
                    return;
                }
                appendLog(pkg, title, text, bigText, raw, "skipped", "自动入账已关闭，转为待确认",
                        parsed.amountCents, parsed.merchant, parsed.categoryName);
                String draftId = saveDraft(this, pkg, parsed.merchant, parsed.amountCents, raw, postedAt);
                if (draftId != null) {
                    NotificationHelper.postPaymentConfirm(this, draftId, pkg, parsed.merchant, parsed.amountCents);
                }
                return;
            }
            if (shouldLogIgnored(title, raw)) {
                appendLog(pkg, title, text, bigText, raw, "ignored", parsed.reason, parsed.amountCents,
                        parsed.merchant, parsed.categoryName);
            }
        } catch (Exception ignored) {
        }
    }

    private static boolean shouldLogIgnored(String title, String raw) {
        if (raw == null || raw.isEmpty()) return false;
        boolean strong = title != null && title.contains("交易提醒");
        if (!strong) {
            for (String k : LOG_STRONG_KEYWORDS) {
                if (raw.contains(k)) {
                    strong = true;
                    break;
                }
            }
        }
        if (!strong) return false;
        if (raw.contains("¥") || raw.contains("￥") || raw.contains("元") || raw.contains("金额")
                || raw.contains("支付失败") || raw.contains("付款失败") || raw.contains("待支付")
                || raw.contains("待付款") || raw.contains("退款") || raw.contains("收款到账")) return true;
        for (String k : new String[]{"支付成功", "付款成功", "订单支付成功", "订单已支付", "已支付", "已付款"}) {
            if (raw.contains(k)) return true;
        }
        return false;
    }

    private void appendLog(String pkg, String title, String text, String bigText, String raw,
                           String status, String reason, long amountCents, String merchant, String categoryName) {
        JSONObject log = new JSONObject();
        try {
            log.put("capturedAtMs", System.currentTimeMillis());
            log.put("packageName", pkg);
            log.put("title", truncate(title, 80));
            log.put("text", truncate(text, 160));
            log.put("bigText", truncate(bigText, 220));
            log.put("raw", truncate(raw, 500));
            log.put("status", status);
            log.put("reason", reason == null ? "" : reason);
            log.put("amountCents", amountCents);
            log.put("merchant", truncate(merchant, 40));
            log.put("categoryName", categoryName == null ? "" : categoryName);
            log.put("txId", "");
        } catch (Exception ignored) {}
        AutoBookStore.appendLog(this, log);
    }

    /** 处理自动记账通知上的「撤销」：标记撤销请求、撤掉通知并通知 Flutter 立即删除。 */
    static void handleUndo(Context context, String draftId) {
        if (draftId == null || draftId.isEmpty()) return;
        JSONObject rec = AutoBookStore.requestUndo(context, draftId);
        NotificationHelper.cancelAutoBooked(context, draftId);
        if (rec != null) {
            NativeBridge.notifyAutoBookUndo(draftId);
        }
    }

    private static String truncate(String value, int max) {
        if (value == null) return "";
        return value.length() <= max ? value : value.substring(0, max);
    }

    private static String safeString(CharSequence cs) {
        return cs == null ? "" : cs.toString().trim();
    }

    private static String extractLines(Notification notification) {
        try {
            if (notification.extras == null) return "";
            CharSequence[] lines = notification.extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES);
            if (lines == null) return "";
            StringBuilder sb = new StringBuilder();
            for (CharSequence line : lines) {
                String s = safeString(line);
                if (s.isEmpty()) continue;
                if (sb.length() > 0) sb.append(' ');
                sb.append(s);
            }
            return sb.toString();
        } catch (Exception e) {
            return "";
        }
    }

    /** 读取系统标准附加字段与厂商自定义文本字段（如微信支付通知里的 display_name=商户名）。 */
    private static String extractExtraTexts(Bundle extras) {
        if (extras == null) return "";
        StringBuilder sb = new StringBuilder();
        appendText(sb, extras.getCharSequence(Notification.EXTRA_SUB_TEXT));
        appendText(sb, extras.getCharSequence(Notification.EXTRA_SUMMARY_TEXT));
        appendText(sb, extras.getCharSequence(Notification.EXTRA_INFO_TEXT));
        try {
            for (String key : extras.keySet()) {
                if (key == null || key.startsWith("android.")) continue;
                String lower = key.toLowerCase(Locale.ROOT);
                boolean relevant = lower.contains("title") || lower.contains("text") || lower.contains("content")
                        || lower.contains("desc") || lower.contains("display") || lower.contains("merchant")
                        || lower.contains("summary") || lower.contains("amount") || lower.contains("money")
                        || lower.equals("name");
                if (!relevant) continue;
                Object val = extras.get(key);
                if (val instanceof CharSequence || val instanceof String) {
                    String s = val.toString().trim();
                    if (!s.isEmpty() && s.length() <= 200) appendText(sb, s);
                }
            }
        } catch (Exception ignored) {}
        return sb.toString();
    }

    private static String joinDistinct(String... parts) {
        StringBuilder sb = new StringBuilder();
        List<String> seen = new ArrayList<>();
        for (String part : parts) {
            String s = safeString(part);
            if (s.isEmpty() || seen.contains(s)) continue;
            seen.add(s);
            if (sb.length() > 0) sb.append(' ');
            sb.append(s);
        }
        return sb.toString().replaceAll("\\s+", " ").trim();
    }

    private static void appendText(StringBuilder sb, CharSequence cs) {
        if (cs == null) return;
        String s = cs.toString().trim();
        if (s.isEmpty()) return;
        if (sb.length() > 0) sb.append(' ');
        sb.append(s);
    }

    private static synchronized String saveDraft(Context context, String pkg, String merchant, long amountCents, String raw, long capturedAt) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        JSONArray array = readArray(prefs);
        for (int i = 0; i < array.length(); i++) {
            JSONObject obj = array.optJSONObject(i);
            if (obj == null) continue;
            if (raw.equals(obj.optString("raw")) && Math.abs(capturedAt - obj.optLong("capturedAtMs")) < 60000) {
                return obj.optString("id", null);
            }
        }
        try {
            String newId = UUID.randomUUID().toString();
            JSONObject item = new JSONObject();
            item.put("id", newId);
            item.put("packageName", pkg);
            item.put("merchant", merchant);
            item.put("amountCents", amountCents);
            item.put("raw", raw);
            item.put("capturedAtMs", capturedAt);
            JSONArray next = new JSONArray();
            next.put(item);
            int keep = Math.min(array.length(), MAX_DRAFTS - 1);
            for (int i = 0; i < keep; i++) next.put(array.get(i));
            prefs.edit().putString(DRAFTS_KEY, next.toString()).apply();
            return newId;
        } catch (Exception ignored) {
            return null;
        }
    }

    private static JSONArray readArray(SharedPreferences prefs) {
        String raw = prefs.getString(DRAFTS_KEY, "[]");
        try {
            return new JSONArray(raw == null ? "[]" : raw);
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    static String readDraftsJson(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        return prefs.getString(DRAFTS_KEY, "[]");
    }

    static String findDraftJson(Context context, String id) {
        if (id == null) return null;
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        JSONArray array = readArray(prefs);
        for (int i = 0; i < array.length(); i++) {
            JSONObject obj = array.optJSONObject(i);
            if (obj != null && id.equals(obj.optString("id"))) return obj.toString();
        }
        return null;
    }

    static void removeDraft(Context context, String id) {
        if (id == null) return;
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        JSONArray array = readArray(prefs);
        JSONArray next = new JSONArray();
        for (int i = 0; i < array.length(); i++) {
            JSONObject obj = array.optJSONObject(i);
            if (obj != null && !id.equals(obj.optString("id"))) next.put(obj);
        }
        prefs.edit().putString(DRAFTS_KEY, next.toString()).apply();
        NotificationHelper.cancelPaymentConfirm(context, id);
    }

    static void clearDrafts(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        prefs.edit().putString(DRAFTS_KEY, "[]").apply();
    }

    static boolean isAccessEnabled(Context context) {
        try {
            String enabled = Settings.Secure.getString(context.getContentResolver(), "enabled_notification_listeners");
            if (enabled == null) return false;
            ComponentName component = new ComponentName(context, PaymentNotificationListener.class);
            return enabled.contains(component.flattenToString()) || enabled.contains(context.getPackageName());
        } catch (Exception e) {
            return false;
        }
    }
}
