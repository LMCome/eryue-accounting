package com.eryue.accounting;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;

final class NotificationHelper {
    private static final String CHANNEL_ID = "eryue_reminders";
    private static final String CHANNEL_NAME = "记账提醒与预算提醒";
    private static final String PAYMENT_CHANNEL_ID = "eryue_payment_confirm";
    private static final String PAYMENT_CHANNEL_NAME = "支付确认记账";
    static final String ACTION_OPEN_PAYMENT_DRAFT = "com.eryue.accounting.OPEN_PAYMENT_DRAFT";
    static final String ACTION_IGNORE_PAYMENT_DRAFT = "com.eryue.accounting.IGNORE_PAYMENT_DRAFT";
    static final String EXTRA_DRAFT_ID = "eryue_payment_draft_id";

    private NotificationHelper() {}

    static void ensureChannel(Context context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager == null) return;
            if (manager.getNotificationChannel(CHANNEL_ID) == null) {
                NotificationChannel channel = new NotificationChannel(CHANNEL_ID, CHANNEL_NAME, NotificationManager.IMPORTANCE_DEFAULT);
                channel.setDescription("每日记账提醒、预算超支提醒");
                manager.createNotificationChannel(channel);
            }
            if (manager.getNotificationChannel(PAYMENT_CHANNEL_ID) == null) {
                NotificationChannel pay = new NotificationChannel(PAYMENT_CHANNEL_ID, PAYMENT_CHANNEL_NAME, NotificationManager.IMPORTANCE_HIGH);
                pay.setDescription("识别到微信、支付宝、云闪付支付通知后，提醒你一键记一笔");
                pay.enableVibration(true);
                manager.createNotificationChannel(pay);
            }
        }
    }

    static boolean canNotify(Context context) {
        if (Build.VERSION.SDK_INT >= 33) {
            return context.checkSelfPermission("android.permission.POST_NOTIFICATIONS") == PackageManager.PERMISSION_GRANTED;
        }
        return true;
    }

    static void post(Context context, int id, String title, String text) {
        if (!canNotify(context)) return;
        ensureChannel(context);
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return;
        Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        PendingIntent pi = null;
        if (launch != null) {
            launch.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            pi = PendingIntent.getActivity(context, 200 + id, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        }
        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(context, CHANNEL_ID)
                : new Notification.Builder(context);
        builder.setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(text)
                .setAutoCancel(true)
                .setContentIntent(pi);
        manager.notify(id, builder.build());
    }

    static void postDailyReminder(Context context) {
        post(context, 3101, "今天记账了吗？", "花 10 秒记一笔，月底不迷糊");
    }

    static void postBudgetOver(Context context, String monthLabel, String text) {
        post(context, 3102, monthLabel + "预算提醒", text);
    }

    private static int paymentNotificationId(String draftId) {
        return 5000 + (draftId == null ? 0 : (draftId.hashCode() & 0x3fffffff) % 100000);
    }

    private static String sourceLabel(String pkg) {
        if ("com.tencent.mm".equals(pkg)) return "微信支付";
        if ("com.eg.android.AlipayGphone".equals(pkg)) return "支付宝";
        if ("com.unionpay".equals(pkg)) return "云闪付";
        return "支付通知";
    }

    private static PendingIntent openDraftIntent(Context context, String draftId, int extraRequest) {
        Intent intent = new Intent(context, MainActivity.class);
        intent.setAction(ACTION_OPEN_PAYMENT_DRAFT);
        intent.putExtra(EXTRA_DRAFT_ID, draftId);
        intent.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getActivity(context, 7000 + extraRequest, intent, flags);
    }

    /** 支付通知解析成功后，发一条本地确认通知：点「记一笔」打开预填记账页，点「忽略」丢弃草稿。 */
    static void postPaymentConfirm(Context context, String draftId, String pkg, String merchant, long amountCents) {
        if (!canNotify(context)) return;
        ensureChannel(context);
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return;
        String amount = String.format(java.util.Locale.CHINA, "%.2f", amountCents / 100.0);
        String title = "检测到一笔支出 · ¥" + amount;
        String body = sourceLabel(pkg) + " · " + (merchant == null || merchant.isEmpty() ? "未知商家" : merchant) + " · 点这里记一笔";
        PendingIntent open = openDraftIntent(context, draftId, 0);

        Intent ignoreIntent = new Intent(context, PaymentDraftActionReceiver.class);
        ignoreIntent.setAction(ACTION_IGNORE_PAYMENT_DRAFT);
        ignoreIntent.putExtra(EXTRA_DRAFT_ID, draftId);
        PendingIntent ignore = PendingIntent.getBroadcast(
                context, 8000 + (draftId.hashCode() & 0xffff), ignoreIntent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);

        Notification.Builder builder = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                ? new Notification.Builder(context, PAYMENT_CHANNEL_ID)
                : new Notification.Builder(context);
        builder.setSmallIcon(R.mipmap.ic_launcher)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(new Notification.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_REMINDER)
                .setPriority(Notification.PRIORITY_HIGH)
                .setWhen(System.currentTimeMillis())
                .setShowWhen(true)
                .setContentIntent(open)
                .addAction(0, "记一笔", open)
                .addAction(0, "忽略", ignore);
        manager.notify(paymentNotificationId(draftId), builder.build());
    }

    static void cancelPaymentConfirm(Context context, String draftId) {
        try {
            NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (manager != null) manager.cancel(paymentNotificationId(draftId));
        } catch (Exception ignored) {
        }
    }
}
