package com.eryue.accounting;

import android.app.Notification;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.provider.Settings;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.UUID;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class PaymentNotificationListener extends NotificationListenerService {
    private static final String DRAFTS_KEY = "eryue_notification_drafts_v1";
    private static final int MAX_DRAFTS = 30;
    private static final String[] PAY_PACKAGES = {
            "com.tencent.mm",
            "com.eg.android.AlipayGphone",
            "com.unionpay"
    };
    private static final Pattern AMOUNT_CURRENCY = Pattern.compile("(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)");
    private static final Pattern AMOUNT_YUAN = Pattern.compile("([0-9]+(?:\\.[0-9]{1,2})?)\\s*元");
    private static final Pattern MERCHANT_TO = Pattern.compile("向(.{1,16}?)付款");
    private static final Pattern MERCHANT_AT = Pattern.compile("在(.{1,16}?)(?:消费|付款|支付)");

    @Override
    public void onNotificationPosted(StatusBarNotification sbn) {
        if (sbn == null || sbn.getNotification() == null) return;
        String pkg = sbn.getPackageName();
        if (!isPaymentPackage(pkg)) return;
        try {
            String raw = extractText(sbn.getNotification());
            if (raw.isEmpty()) return;
            long amountCents = parseAmountCents(raw);
            if (amountCents <= 0) return;
            if (!looksLikeExpensePayment(raw)) return;
            String title = safeString(sbn.getNotification().extras.getCharSequence(Notification.EXTRA_TITLE));
            String merchant = extractMerchant(pkg, title, raw);
            String draftId = saveDraft(this, pkg, merchant, amountCents, raw, sbn.getPostTime() > 0 ? sbn.getPostTime() : System.currentTimeMillis());
            if (draftId != null) {
                NotificationHelper.postPaymentConfirm(this, draftId, pkg, merchant, amountCents);
            }
        } catch (Exception ignored) {
        }
    }

    private static boolean isPaymentPackage(String pkg) {
        for (String p : PAY_PACKAGES) {
            if (p.equals(pkg)) return true;
        }
        return false;
    }

    private static String safeString(CharSequence cs) {
        return cs == null ? "" : cs.toString().trim();
    }

    private static String extractText(Notification notification) {
        Bundle extras = notification.extras;
        if (extras == null) return "";
        StringBuilder sb = new StringBuilder();
        appendText(sb, extras.getCharSequence(Notification.EXTRA_TITLE));
        appendText(sb, extras.getCharSequence(Notification.EXTRA_TEXT));
        appendText(sb, extras.getCharSequence(Notification.EXTRA_BIG_TEXT));
        CharSequence[] lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES);
        if (lines != null) {
            for (CharSequence line : lines) appendText(sb, line);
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
        String generic = pkg.equals("com.tencent.mm") ? "微信支付" : (pkg.equals("com.eg.android.AlipayGphone") ? "支付宝" : "云闪付");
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
