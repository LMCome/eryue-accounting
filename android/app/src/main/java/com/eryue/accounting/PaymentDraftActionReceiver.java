package com.eryue.accounting;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 处理支付确认通知上的「忽略」按钮：删除草稿并撤掉通知。 */
public class PaymentDraftActionReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String draftId = intent.getStringExtra(NotificationHelper.EXTRA_DRAFT_ID);
        if (draftId == null) return;
        PaymentNotificationListener.removeDraft(context, draftId);
    }
}
