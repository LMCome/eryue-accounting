package com.eryue.accounting;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 处理通知上的按钮：支付确认通知「忽略」删除草稿；自动记账通知「撤销」删除已记交易。 */
public class PaymentDraftActionReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String draftId = intent.getStringExtra(NotificationHelper.EXTRA_DRAFT_ID);
        if (draftId == null) return;
        if (NotificationHelper.ACTION_UNDO_AUTO_BOOK.equals(intent.getAction())) {
            PaymentNotificationListener.handleUndo(context, draftId);
            return;
        }
        PaymentNotificationListener.removeDraft(context, draftId);
    }
}
