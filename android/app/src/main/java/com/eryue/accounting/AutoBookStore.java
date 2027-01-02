package com.eryue.accounting;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;
import java.util.UUID;

/**
 * 自动记账队列 + 诊断日志。持久化在 SharedPreferences，由原生通知监听写入，
 * Flutter 端（NativeBridge/MainShell）在进程存活时立即消费，进程被杀则下次打开时自动补记。
 */
public final class AutoBookStore {
    private AutoBookStore() {}

    private static final String PREFS = "eryue_native_prefs";
    private static final String KEY_ENABLED = "auto_book_enabled_v1";
    private static final String KEY_RECORDS = "auto_book_records_v1";
    private static final String KEY_LOGS = "auto_book_logs_v1";
    private static final int MAX_RECORDS = 200;
    private static final int MAX_LOGS = 40;

    public static synchronized boolean isEnabled(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        return prefs.getBoolean(KEY_ENABLED, true);
    }

    public static synchronized void setEnabled(Context context, boolean enabled) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_ENABLED, enabled).apply();
    }

    public static synchronized JSONArray getLogs(Context context) {
        return readArray(context, KEY_LOGS);
    }

    public static synchronized void appendLog(Context context, JSONObject log) {
        if (log == null) return;
        JSONArray logs = readArray(context, KEY_LOGS);
        JSONArray next = new JSONArray();
        next.put(log);
        for (int i = 0; i < logs.length() && next.length() < MAX_LOGS; i++) {
            Object item = logs.opt(i);
            if (item instanceof JSONObject) next.put(item);
        }
        writeArray(context, KEY_LOGS, next);
    }

    public static synchronized void clearLogs(Context context) {
        writeArray(context, KEY_LOGS, new JSONArray());
    }

    /** 记录一条微信支付通知，返回新记录；重复通知返回 null（并写入诊断日志）。 */
    public static synchronized JSONObject recordWechatPayment(
            Context context,
            PaymentParser.Parsed parsed,
            String packageName,
            String notificationKey,
            String raw,
            long postTimeMs) {
        if (parsed == null || !parsed.expense || parsed.amountCents <= 0) return null;
        JSONArray records = readArray(context, KEY_RECORDS);
        long now = System.currentTimeMillis();
        long capturedAt = sanitizeTime(postTimeMs, now);
        String rawHash = sha256(raw == null ? "" : raw);
        String key = notificationKey == null ? "" : notificationKey;

        JSONObject duplicate = null;
        for (int i = 0; i < records.length(); i++) {
            JSONObject r = records.optJSONObject(i);
            if (r == null) continue;
            if (r.optLong("amountCents", 0) != parsed.amountCents) continue;
            if (!packageName.equals(r.optString("packageName", ""))) continue;
            long recCaptured = r.optLong("capturedAtMs", 0);
            long diff = Math.abs(capturedAt - recCaptured);
            if (diff > 10 * 60 * 1000L) continue;
            boolean sameKey = !key.isEmpty() && key.equals(r.optString("notificationKey", ""));
            boolean sameHash = rawHash.equals(r.optString("rawHash", ""));
            if (sameKey && sameHash && diff <= 15_000L) {
                duplicate = r;
                break;
            }
            if (sameHash && diff <= 8_000L) {
                duplicate = r;
                break;
            }
            if (sameKey && diff <= 12_000L) {
                // 同一条通知的更新：若旧记录还是待处理，且新文本给出更具体的商户，合并更新
                if ("pending".equals(r.optString("status", ""))) {
                    boolean oldGeneric = "微信支付".equals(r.optString("merchant", "")) || r.optString("merchant", "").isEmpty();
                    boolean newSpecific = parsed.merchant != null && !parsed.merchant.isEmpty() && !"微信支付".equals(parsed.merchant);
                    if (oldGeneric && newSpecific) {
                        try {
                            r.put("merchant", parsed.merchant);
                            r.put("note", parsed.note);
                            r.put("categoryName", parsed.categoryName);
                            r.put("accountName", parsed.accountName);
                            r.put("raw", truncate(raw, 1000));
                            r.put("rawHash", rawHash);
                            writeArray(context, KEY_RECORDS, records);
                            appendLog(context, buildLog("updated", "通知更新已合并", parsed, parsed.amountCents, parsed.merchant, parsed.categoryName, r.optString("txId", ""), raw));
                        } catch (Exception ignored) {}
                    }
                }
                duplicate = r;
                break;
            }
        }
        if (duplicate != null) {
            appendLog(context, buildLog("skipped", "重复通知，已忽略", parsed, parsed.amountCents, parsed.merchant, parsed.categoryName, duplicate.optString("txId", ""), raw));
            return null;
        }

        JSONObject record = new JSONObject();
        try {
            String id = UUID.randomUUID().toString();
            String txId = UUID.randomUUID().toString();
            String occurredAt = formatIso(capturedAt);
            record.put("id", id);
            record.put("txId", txId);
            record.put("packageName", packageName);
            record.put("amountCents", parsed.amountCents);
            record.put("merchant", truncate(parsed.merchant, 40));
            record.put("categoryName", parsed.categoryName);
            record.put("accountName", parsed.accountName == null || parsed.accountName.isEmpty() ? "零钱通" : parsed.accountName);
            record.put("note", truncate(parsed.note, 80));
            record.put("raw", truncate(raw, 1000));
            record.put("occurredAt", occurredAt);
            record.put("occurredDate", occurredAt.substring(0, 10));
            record.put("capturedAtMs", capturedAt);
            record.put("createdAtMs", now);
            record.put("notificationKey", key);
            record.put("rawHash", rawHash);
            record.put("status", "pending");
            record.put("error", "");
        } catch (Exception e) {
            return null;
        }

        JSONArray next = new JSONArray();
        next.put(record);
        for (int i = 0; i < records.length() && next.length() < MAX_RECORDS; i++) {
            JSONObject r = records.optJSONObject(i);
            if (r == null) continue;
            String status = r.optString("status", "");
            if (!"pending".equals(status) && !"undo_requested".equals(status)) {
                long age = now - r.optLong("createdAtMs", 0);
                if (age > 45L * 24 * 3600 * 1000) continue;
            }
            next.put(r);
        }
        writeArray(context, KEY_RECORDS, next);
        appendLog(context, buildLog("booked", "已自动记账", parsed, parsed.amountCents, parsed.merchant, parsed.categoryName, record.optString("txId", ""), raw));
        return record;
    }

    public static synchronized JSONArray pendingSaves(Context context) {
        return filterByStatus(context, "pending");
    }

    public static synchronized JSONArray pendingUndos(Context context) {
        return filterByStatus(context, "undo_requested");
    }

    public static synchronized JSONObject findRecord(Context context, String draftId) {
        JSONArray records = readArray(context, KEY_RECORDS);
        for (int i = 0; i < records.length(); i++) {
            JSONObject r = records.optJSONObject(i);
            if (r != null && draftId.equals(r.optString("id", ""))) return r;
        }
        return null;
    }

    public static synchronized JSONObject markBooked(Context context, String draftId) {
        JSONObject existing = findRecord(context, draftId);
        if (existing != null) {
            String status = existing.optString("status", "");
            // 写入期间用户已点撤销：保留 undo_requested/undone，交给 Dart 第二轮撤销删除刚写入的交易
            if ("undo_requested".equals(status) || "undone".equals(status)) return existing;
        }
        return updateStatus(context, draftId, "booked", "");
    }

    public static synchronized JSONObject markFailed(Context context, String draftId, String error) {
        JSONObject r = updateStatus(context, draftId, "failed", error == null ? "" : error);
        appendLog(context, buildLog("failed", "自动记账失败:" + (error == null ? "" : error), null, 0, "", "", r == null ? "" : r.optString("txId", ""), ""));
        return r;
    }

    public static synchronized JSONObject requestUndo(Context context, String draftId) {
        JSONObject existing = findRecord(context, draftId);
        if (existing == null) return null;
        String status = existing.optString("status", "");
        if ("undo_requested".equals(status) || "undone".equals(status) || "failed".equals(status)) return existing;
        JSONObject updated = updateStatus(context, draftId, "undo_requested", "");
        appendLog(context, buildLog("undo", "用户撤销自动记账", null, updated == null ? 0 : updated.optLong("amountCents", 0),
                updated == null ? "" : updated.optString("merchant", ""), updated == null ? "" : updated.optString("categoryName", ""),
                updated == null ? "" : updated.optString("txId", ""), ""));
        return updated;
    }

    public static synchronized JSONObject finishUndo(Context context, String draftId) {
        return updateStatus(context, draftId, "undone", "");
    }

    private static JSONArray filterByStatus(Context context, String status) {
        JSONArray records = readArray(context, KEY_RECORDS);
        JSONArray result = new JSONArray();
        for (int i = 0; i < records.length(); i++) {
            JSONObject r = records.optJSONObject(i);
            if (r != null && status.equals(r.optString("status", ""))) result.put(r);
        }
        return result;
    }

    private static JSONObject updateStatus(Context context, String draftId, String status, String error) {
        JSONArray records = readArray(context, KEY_RECORDS);
        JSONObject target = null;
        for (int i = 0; i < records.length(); i++) {
            JSONObject r = records.optJSONObject(i);
            if (r == null || !draftId.equals(r.optString("id", ""))) continue;
            try {
                r.put("status", status);
                if (error != null) r.put("error", error);
                if ("booked".equals(status) || "undo_requested".equals(status) || "undone".equals(status)) {
                    r.put("processedAtMs", System.currentTimeMillis());
                }
            } catch (Exception ignored) {}
            target = r;
            break;
        }
        if (target != null) writeArray(context, KEY_RECORDS, records);
        return target;
    }

    private static JSONObject buildLog(String status, String reason, PaymentParser.Parsed parsed,
                                       long amountCents, String merchant, String categoryName, String txId, String raw) {
        JSONObject log = new JSONObject();
        try {
            log.put("capturedAtMs", System.currentTimeMillis());
            log.put("packageName", "com.tencent.mm");
            log.put("title", "");
            log.put("text", "");
            log.put("bigText", "");
            log.put("raw", truncate(raw, 600));
            log.put("status", status);
            log.put("reason", reason);
            log.put("amountCents", amountCents);
            log.put("merchant", truncate(merchant, 40));
            log.put("categoryName", categoryName == null ? "" : categoryName);
            log.put("txId", txId == null ? "" : txId);
        } catch (Exception ignored) {}
        return log;
    }

    private static long sanitizeTime(long postTime, long now) {
        if (postTime <= 0) return now;
        if (postTime > now + 60_000L) return now;
        if (postTime < now - 7L * 24 * 3600 * 1000) return now;
        return postTime;
    }

    private static String formatIso(long epochMs) {
        SimpleDateFormat fmt = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ssXXX", Locale.US);
        fmt.setTimeZone(TimeZone.getDefault());
        return fmt.format(new Date(epochMs));
    }

    private static String sha256(String value) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] digest = md.digest(value.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            for (byte b : digest) sb.append(String.format(Locale.US, "%02x", b));
            return sb.toString();
        } catch (Exception e) {
            return Integer.toHexString(value.hashCode());
        }
    }

    private static String truncate(String value, int max) {
        if (value == null) return "";
        return value.length() <= max ? value : value.substring(0, max);
    }

    private static JSONArray readArray(Context context, String key) {
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        String raw = prefs.getString(key, "[]");
        try {
            return new JSONArray(raw == null ? "[]" : raw);
        } catch (Exception e) {
            return new JSONArray();
        }
    }

    private static void writeArray(Context context, String key, JSONArray array) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(key, array.toString()).commit();
    }
}
