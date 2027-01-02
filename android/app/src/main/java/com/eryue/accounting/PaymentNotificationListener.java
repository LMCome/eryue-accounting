package com.eryue.accounting;

import android.app.Notification;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class PaymentNotificationListener extends NotificationListenerService {
    private static final String DRAFTS_KEY = "eryue_notification_drafts_v1";
    private static final int MAX_DRAFTS = 30;
    private static final String WECHAT_PKG = "com.tencent.mm";
    private static final String[] PAY_PACKAGES = {
            "com.tencent.mm",
            "com.eg.android.AlipayGphone",
            "com.unionpay"
    };
    private static final Pattern AMOUNT_CURRENCY = Pattern.compile("(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)");
    private static final Pattern AMOUNT_YUAN = Pattern.compile("([0-9]+(?:\\.[0-9]{1,2})?)\\s*元");
    private static final Pattern MERCHANT_TO = Pattern.compile("向(.{1,16}?)付款");
    private static final Pattern MERCHANT_AT = Pattern.compile("在(.{1,16}?)(?:消费|付款|支付)");
    private static final String[] WECHAT_LOG_KEYWORDS = {
            "微信支付", "支付", "付款", "收款", "到账", "退款", "红包", "转账", "零钱", "消费", "扣款", "支出"
    };

    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        if (sbn == null || sbn.getNotification() == null) return;
        String pkg = sbn.getPackageName();
        if (!isPaymentPackage(pkg)) return;
        try {
            Notification notification = sbn.getNotification();
            String title = safeString(notification.extras == null ? null : notification.extras.getCharSequence(Notification.EXTRA_TITLE));
            String text = safeString(notification.extras == null ? null : notification.extras.getCharSequence(Notification.EXTRA_TEXT));
            String bigText = safeString(notification.extras == null ? null : notification.extras.getCharSequence(Notification.EXTRA_BIG_TEXT));
            String lines = extractLines(notification);
            String ticker = safeString(notification.tickerText);
            String raw = joinDistinct(title, text, bigText, lines, ticker);
            if (raw.isEmpty()) return;
            long postedAt = sbn.getPostTime() > 0 ? sbn.getPostTime() : System.currentTimeMillis();

            if (WECHAT_PKG.equals(pkg)) {
                handleWechatNotification(sbn, title, text, bigText, lines, raw, postedAt);
                return;
            }

            // 支付宝 / 云闪付：保持原「检测到支出 -> 确认后记一笔」流程
            long amountCents = parseAmountCents(raw);
            if (amountCents <= 0) return;
            if (!looksLikeExpensePayment(raw)) return;
            String merchant = extractMerchant(pkg, title, raw);
            String draftId = saveDraft(this, pkg, merchant, amountCents, raw, postedAt);
            if (draftId != null) {
                NotificationHelper.postPaymentConfirm(this, draftId, pkg, merchant, amountCents);
            }
        } catch (Exception ignored) {
        }
    }

    private void handleWechatNotification(StatusBarNotification sbn, String title, String text, String bigText,
                                          String lines, String raw, long postedAt) {
        if (!isWechatPayRelated(raw)) return;
        String channelId = "";
        if (Build.VERSION.SDK_INT >= 26) {
            try {
                channelId = sbn.getNotification().getChannelId();
            } catch (Exception ignored) {}
        }
        PaymentParser.Parsed parsed = PaymentParser.parseWechat(title, text, bigText, lines, channelId == null ? "" : channelId);
        if (parsed.expense && parsed.amountCents > 0) {
            if (AutoBookStore.isEnabled(this)) {
                JSONObject record = AutoBookStore.recordWechatPayment(this, parsed, WECHAT_PKG, sbn.getKey(), raw, postedAt);
                if (record == null) return; // 重复通知已在 store 里写日志
                String draftId = record.optString("id", "");
                String category = record.optString("categoryName", parsed.categoryName);
                String account = record.optString("accountName", parsed.accountName);
                NotificationHelper.postAutoBooked(this, draftId, record.optString("merchant", parsed.merchant),
                        record.optLong("amountCents", parsed.amountCents), category, account);
                NativeBridge.notifyAutoBookDraft(draftId);
                return;
            }
            // 自动入账开关关闭时，退回待确认草稿，避免漏记
            appendWechatLog(title, text, bigText, raw, "skipped", "自动入账已关闭，转为待确认", parsed.amountCents, parsed.merchant, parsed.categoryName);
            String draftId = saveDraft(this, WECHAT_PKG, parsed.merchant, parsed.amountCents, raw, postedAt);
            if (draftId != null) {
                NotificationHelper.postPaymentConfirm(this, draftId, WECHAT_PKG, parsed.merchant, parsed.amountCents);
            }
            return;
        }
        appendWechatLog(title, text, bigText, raw, "ignored", parsed.reason, parsed.amountCents, parsed.merchant, parsed.categoryName);
    }

    private static boolean isWechatPayRelated(String raw) {
        if (raw == null || raw.isEmpty()) return false;
        for (String k : WECHAT_LOG_KEYWORDS) {
            if (raw.contains(k)) return true;
        }
        return false;
    }

    private void appendWechatLog(String title, String text, String bigText, String raw,
                                 String status, String reason, long amountCents,
                                 String merchant, String categoryName) {
        JSONObject log = new JSONObject();
        try {
            log.put("capturedAtMs", System.currentTimeMillis());
            log.put("packageName", WECHAT_PKG);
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

    private static boolean isPaymentPackage(String pkg) {
        for (String p : PAY_PACKAGES) {
            if (p.equals(pkg)) return true;
        }
        return false;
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

    private static long parseAmountCents(String raw) {
        Matcher m = AMOUNT_CURRENCY.matcher(raw);
        if (!m.find()) {
            m = AMOUNT_YUAN.matcher(raw);
            if (!m.find()) return 0;
        }
        try {
            String value = m.group(1);
            double yuan = Double.parseDouble(value);
            if (yuan <= 0 || yuan > 10000000) return 0;
            return Math.round(yuan * 100);
        } catch (Exception e) {
            return 0;
        }
    }

    private static boolean looksLikeExpensePayment(String raw) {
        if (raw.contains("收款到账") || raw.contains("成功收款") || raw.contains("收款成功")
                || raw.contains("退款") || raw.contains("收入") || raw.contains("转入")) {
            return false;
        }
        String[] keys = {"支付成功", "付款成功", "已支付", "已付款", "消费", "扣款", "支出", "付款", "支付"};
        for (String k : keys) {
            if (raw.contains(k)) return true;
        }
        return false;
    }

    private static String extractMerchant(String pkg, String title, String raw) {
        Matcher to = MERCHANT_TO.matcher(raw);
        if (to.find()) return to.group(1).trim();
        Matcher at = MERCHANT_AT.matcher(raw);
        if (at.find()) return at.group(1).trim();
        String generic = pkg.equals(WECHAT_PKG) ? "微信支付" : (pkg.equals("com.eg.android.AlipayGphone") ? "支付宝" : "云闪付");
        if (!title.isEmpty() && !title.equals("微信") && !title.equals("微信支付") && !title.equals("支付宝") && !title.equals("支付通知")) {
            return title;
        }
        return generic;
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
