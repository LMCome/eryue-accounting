package com.eryue.accounting;

import android.app.Activity;
import android.content.ClipData;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.provider.Settings;
import android.speech.RecognizerIntent;

import androidx.annotation.NonNull;
import androidx.core.content.FileProvider;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class NativeBridge implements MethodChannel.MethodCallHandler {
    public static final String PREFS = "eryue_native_prefs";
    public static final String CHANNEL_NAME = "eryue/native";
    public static final int REQ_VOICE = 4401;
    public static final int REQ_NOTIFICATION_PERMISSION = 4402;

    private static NativeBridge instance;
    private final Activity activity;
    private final MethodChannel channel;

    private NativeBridge(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        this.channel = new MethodChannel(messenger, CHANNEL_NAME);
        this.channel.setMethodCallHandler(this);
    }

    public static synchronized void attach(Activity activity, BinaryMessenger messenger) {
        if (instance != null) {
            instance.channel.setMethodCallHandler(null);
        }
        instance = new NativeBridge(activity, messenger);
    }

    public static synchronized void detach(Activity activity) {
        if (instance != null && instance.activity == activity) {
            instance.channel.setMethodCallHandler(null);
            instance = null;
        }
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "syncWidgets": {
                    Map<?, ?> args = call.arguments instanceof Map ? (Map<?, ?>) call.arguments : new HashMap<>();
                    Map<String, Object> values = new HashMap<>();
                    for (Map.Entry<?, ?> e : args.entrySet()) {
                        values.put(String.valueOf(e.getKey()), e.getValue());
                    }
                    WidgetUpdater.saveData(activity, values);
                    WidgetUpdater.updateAll(activity);
                    boolean over = Boolean.TRUE.equals(values.get("budgetOver"));
                    String month = String.valueOf(values.getOrDefault("month", ""));
                    SharedPreferences prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
                    if (over && !month.isEmpty() && !month.equals(prefs.getString("last_budget_over_month", ""))) {
                        prefs.edit().putString("last_budget_over_month", month).apply();
                        NotificationHelper.postBudgetOver(
                                activity,
                                String.valueOf(values.getOrDefault("monthLabel", "本月")),
                                "本月预算已超支，点开看看花销明细");
                    }
                    result.success(true);
                    break;
                }
                case "requestNotificationPermission": {
                    if (Build.VERSION.SDK_INT >= 33
                            && activity.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
                        activity.requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, REQ_NOTIFICATION_PERMISSION);
                    }
                    result.success(true);
                    break;
                }
                case "scheduleReminder": {
                    boolean enabled = Boolean.TRUE.equals(call.argument("enabled"));
                    Integer hour = call.argument("hour");
                    Integer minute = call.argument("minute");
                    int h = hour == null ? 21 : hour;
                    int m = minute == null ? 0 : minute;
                    SharedPreferences prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
                    prefs.edit()
                            .putBoolean("reminder_enabled", enabled)
                            .putInt("reminder_hour", h)
                            .putInt("reminder_minute", m)
                            .apply();
                    if (enabled) {
                        ReminderScheduler.schedule(activity, h, m);
                    } else {
                        ReminderScheduler.cancel(activity);
                    }
                    result.success(true);
                    break;
                }
                case "startVoiceInput": {
                    startVoiceInput(result);
                    break;
                }
                case "openNotificationAccessSettings": {
                    Intent intent = new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS);
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    activity.startActivity(intent);
                    result.success(true);
                    break;
                }
                case "isNotificationAccessEnabled": {
                    result.success(PaymentNotificationListener.isAccessEnabled(activity));
                    break;
                }
                case "getNotificationDrafts": {
                    result.success(PaymentNotificationListener.readDraftsJson(activity));
                    break;
                }
                case "removeNotificationDraft": {
                    String id = call.argument("id");
                    PaymentNotificationListener.removeDraft(activity, id);
                    result.success(true);
                    break;
                }
                case "clearNotificationDrafts": {
                    PaymentNotificationListener.clearDrafts(activity);
                    result.success(true);
                    break;
                }
                case "getNotificationDraft": {
                    String id = call.argument("id");
                    result.success(PaymentNotificationListener.findDraftJson(activity, id));
                    break;
                }
                case "takePendingPaymentDraft": {
                    SharedPreferences prefs = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
                    String id = prefs.getString("pending_payment_draft_id", null);
                    if (id != null) prefs.edit().remove("pending_payment_draft_id").apply();
                    result.success(id);
                    break;
                }
                case "isAutoBookEnabled": {
                    result.success(AutoBookStore.isEnabled(activity));
                    break;
                }
                case "setAutoBookEnabled": {
                    boolean enabled = Boolean.TRUE.equals(call.argument("enabled"));
                    AutoBookStore.setEnabled(activity, enabled);
                    result.success(true);
                    break;
                }
                case "getAutoBookPendingSaves": {
                    result.success(AutoBookStore.pendingSaves(activity).toString());
                    break;
                }
                case "getAutoBookPendingUndos": {
                    result.success(AutoBookStore.pendingUndos(activity).toString());
                    break;
                }
                case "markAutoBookBooked": {
                    String id = call.argument("id");
                    result.success(id != null && AutoBookStore.markBooked(activity, id) != null);
                    break;
                }
                case "markAutoBookFailed": {
                    String id = call.argument("id");
                    String error = call.argument("error");
                    result.success(id != null && AutoBookStore.markFailed(activity, id, error) != null);
                    break;
                }
                case "finishAutoBookUndo": {
                    String id = call.argument("id");
                    result.success(id != null && AutoBookStore.finishUndo(activity, id) != null);
                    break;
                }
                case "getAutoBookLogs": {
                    result.success(AutoBookStore.getLogs(activity).toString());
                    break;
                }
                case "clearAutoBookLogs": {
                    AutoBookStore.clearLogs(activity);
                    result.success(true);
                    break;
                }
                case "openAppSettings": {
                    Intent intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + activity.getPackageName()));
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    activity.startActivity(intent);
                    result.success(true);
                    break;
                }
                case "saveImageToGallery": {
                    String path = call.argument("path");
                    result.success(saveImageToGallery(path));
                    break;
                }
                case "getVersionInfo": {
                    result.success(getVersionInfo());
                    break;
                }
                case "canRequestPackageInstalls": {
                    result.success(canRequestPackageInstalls());
                    break;
                }
                case "openInstallPermissionSettings": {
                    openInstallPermissionSettings();
                    result.success(true);
                    break;
                }
                case "installApk": {
                    String path = call.argument("path");
                    result.success(installApk(path));
                    break;
                }
                case "verifyApk": {
                    String path = call.argument("path");
                    Integer versionCode = call.argument("versionCode");
                    result.success(verifyApk(path, versionCode == null ? -1 : versionCode));
                    break;
                }
                case "sha256File": {
                    String path = call.argument("path");
                    result.success(sha256File(path));
                    break;
                }
                default:
                    result.notImplemented();
                    break;
            }
        } catch (Exception e) {
            result.error("NATIVE_ERROR", e.getMessage() == null ? e.toString() : e.getMessage(), null);
        }
    }

    public static void setPendingPaymentDraft(Context context, String draftId) {
        if (draftId == null) return;
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString("pending_payment_draft_id", draftId).apply();
    }

    public static void notifyPendingPaymentDraft(String draftId) {
        if (instance != null && draftId != null) {
            instance.channel.invokeMethod("onPaymentDraftOpen", draftId);
        }
    }

    /** 微信支付自动记账草稿创建后，若 Flutter 引擎存活则立即通知 Dart 入账。 */
    public static void notifyAutoBookDraft(String draftId) {
        if (instance != null && draftId != null) {
            instance.channel.invokeMethod("onAutoBookDraft", draftId);
        }
    }

    /** 通知栏「撤销」后，若 Flutter 引擎存活则立即通知 Dart 删除对应交易。 */
    public static void notifyAutoBookUndo(String draftId) {
        if (instance != null && draftId != null) {
            instance.channel.invokeMethod("onAutoBookUndo", draftId);
        }
    }

    private boolean saveImageToGallery(String path) {
        if (path == null) return false;
        File src = new File(path);
        if (!src.isFile()) return false;
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                ContentValues values = new ContentValues();
                values.put(MediaStore.Images.Media.DISPLAY_NAME, src.getName());
                values.put(MediaStore.Images.Media.MIME_TYPE, "image/png");
                values.put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Eryue");
                values.put(MediaStore.Images.Media.IS_PENDING, 1);
                Uri uri = activity.getContentResolver().insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values);
                if (uri == null) return false;
                try (InputStream in = new FileInputStream(src); OutputStream out = activity.getContentResolver().openOutputStream(uri)) {
                    if (out == null) return false;
                    copy(in, out);
                }
                ContentValues done = new ContentValues();
                done.put(MediaStore.Images.Media.IS_PENDING, 0);
                activity.getContentResolver().update(uri, done, null, null);
                return true;
            }
            File dir = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "Eryue");
            if (!dir.exists() && !dir.mkdirs()) return false;
            File dst = new File(dir, src.getName());
            try (InputStream in = new FileInputStream(src); OutputStream out = new FileOutputStream(dst)) {
                copy(in, out);
            }
            MediaScannerConnection.scanFile(activity, new String[]{dst.getAbsolutePath()}, new String[]{"image/png"}, null);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private static void copy(InputStream in, OutputStream out) throws Exception {
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        out.flush();
    }

    private Map<String, Object> getVersionInfo() throws Exception {
        PackageInfo info = activity.getPackageManager().getPackageInfo(activity.getPackageName(), 0);
        long code = Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
        Map<String, Object> out = new HashMap<>();
        out.put("versionName", info.versionName == null ? "" : info.versionName);
        out.put("versionCode", code);
        return out;
    }

    private boolean canRequestPackageInstalls() {
        return Build.VERSION.SDK_INT < 26 || activity.getPackageManager().canRequestPackageInstalls();
    }

    private void openInstallPermissionSettings() {
        Intent intent = new Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + activity.getPackageName())
        );
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        activity.startActivity(intent);
    }

    private boolean installApk(String path) {
        if (path == null || path.isEmpty()) return false;
        File file = new File(path);
        if (!file.isFile()) return false;
        try {
            Uri uri = FileProvider.getUriForFile(activity, activity.getPackageName() + ".fileprovider", file);
            Intent intent = new Intent(Intent.ACTION_VIEW);
            intent.setDataAndType(uri, "application/vnd.android.package-archive");
            intent.setClipData(ClipData.newRawUri("apk", uri));
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            activity.startActivity(intent);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private boolean verifyApk(String path, int versionCode) {
        if (path == null || versionCode < 0) return false;
        try {
            PackageInfo archive = activity.getPackageManager().getPackageArchiveInfo(path, 0);
            if (archive == null || !activity.getPackageName().equals(archive.packageName)) return false;
            long code = Build.VERSION.SDK_INT >= 28 ? archive.getLongVersionCode() : archive.versionCode;
            return code == versionCode;
        } catch (Exception e) {
            return false;
        }
    }

    private String sha256File(String path) throws Exception {
        if (path == null || path.isEmpty()) return null;
        File file = new File(path);
        if (!file.isFile()) return null;
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new FileInputStream(file)) {
            byte[] buf = new byte[64 * 1024];
            int n;
            while ((n = in.read(buf)) > 0) digest.update(buf, 0, n);
        }
        StringBuilder sb = new StringBuilder();
        for (byte b : digest.digest()) {
            sb.append(String.format(Locale.US, "%02x", b & 0xff));
        }
        return sb.toString();
    }

    private void startVoiceInput(MethodChannel.Result result) {        try {
            Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
            intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN");
            intent.putExtra(RecognizerIntent.EXTRA_PROMPT, "说一句话记账，例如：午饭25");
            intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);
            activity.startActivityForResult(intent, REQ_VOICE);
            result.success(true);
        } catch (Exception e) {
            result.error("NO_SPEECH", "没有可用的语音识别服务", null);
        }
    }

    public static void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != REQ_VOICE || instance == null) return;
        Map<String, Object> payload = new HashMap<>();
        if (resultCode == Activity.RESULT_OK && data != null) {
            ArrayList<String> results = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
            if (results != null && !results.isEmpty()) {
                payload.put("text", results.get(0));
                payload.put("error", null);
            } else {
                payload.put("text", null);
                payload.put("error", "没有听清，再说一次");
            }
        } else if (resultCode == Activity.RESULT_CANCELED) {
            payload.put("text", null);
            payload.put("error", "已取消语音输入");
        } else {
            payload.put("text", null);
            payload.put("error", "语音识别失败，请重试");
        }
        instance.channel.invokeMethod("onVoiceResult", payload);
    }
}
