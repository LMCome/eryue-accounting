package com.eryue.accounting;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.widget.RemoteViews;

import java.util.Locale;
import java.util.Map;

final class WidgetUpdater {
    private WidgetUpdater() {}

    static void saveData(Context context, Map<String, Object> values) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        SharedPreferences.Editor editor = prefs.edit();
        putString(editor, values, "month");
        putString(editor, values, "monthLabel");
        putString(editor, values, "monthExpense");
        putString(editor, values, "budgetRemaining");
        putString(editor, values, "budgetSub");
        Object pct = values.get("budgetPercent");
        editor.putInt("budgetPercent", pct instanceof Number ? ((Number) pct).intValue() : 0);
        Object has = values.get("hasBudget");
        editor.putBoolean("hasBudget", Boolean.TRUE.equals(has) || "true".equals(String.valueOf(has)));
        editor.putString("widget_updated_at", String.valueOf(System.currentTimeMillis()));
        editor.apply();
    }

    private static void putString(SharedPreferences.Editor editor, Map<String, Object> values, String key) {
        Object v = values.get(key);
        editor.putString(key, v == null ? "" : String.valueOf(v));
    }

    static void updateAll(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] expenseIds = manager.getAppWidgetIds(new ComponentName(context, MonthExpenseWidget.class));
        for (int id : expenseIds) {
            manager.updateAppWidget(id, buildMonthExpense(context));
        }
        int[] budgetIds = manager.getAppWidgetIds(new ComponentName(context, BudgetWidget.class));
        for (int id : budgetIds) {
            manager.updateAppWidget(id, buildBudget(context));
        }
    }

    static RemoteViews buildMonthExpense(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.widget_month_expense);
        String label = prefs.getString("monthLabel", "本月支出");
        String amount = prefs.getString("monthExpense", "¥0.00");
        views.setTextViewText(R.id.widget_month_label, label);
        views.setTextViewText(R.id.widget_month_amount, amount);
        bindLaunch(context, views);
        return views;
    }

    static RemoteViews buildBudget(Context context) {
        SharedPreferences prefs = context.getSharedPreferences(NativeBridge.PREFS, Context.MODE_PRIVATE);
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.widget_budget);
        boolean has = prefs.getBoolean("hasBudget", false);
        int percent = Math.max(0, Math.min(100, prefs.getInt("budgetPercent", 0)));
        String remaining = prefs.getString("budgetRemaining", "");
        String sub = prefs.getString("budgetSub", "");
        views.setTextViewText(R.id.widget_budget_remaining, has ? remaining : "未设置");
        views.setTextViewText(R.id.widget_budget_sub, has ? sub : "去预算页设置总预算");
        views.setProgressBar(R.id.widget_budget_progress, 100, has ? percent : 0, false);
        bindLaunch(context, views);
        return views;
    }

    private static void bindLaunch(Context context, RemoteViews views) {
        Intent launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (launch == null) return;
        launch.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        PendingIntent pi = PendingIntent.getActivity(
                context, 100, launch, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        views.setOnClickPendingIntent(R.id.widget_root, pi);
    }

    static String formatYuan(long cents) {
        return String.format(Locale.CHINA, "¥%.2f", cents / 100.0);
    }
}
