package com.eryue.accounting

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handlePaymentIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NativeBridge.attach(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handlePaymentIntent(intent)
    }

    private fun handlePaymentIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.action != NotificationHelper.ACTION_OPEN_PAYMENT_DRAFT) return
        val draftId = intent.getStringExtra(NotificationHelper.EXTRA_DRAFT_ID)
        if (draftId.isNullOrEmpty()) return
        NativeBridge.setPendingPaymentDraft(this, draftId)
        NativeBridge.notifyPendingPaymentDraft(draftId)
        intent.removeExtra(NotificationHelper.EXTRA_DRAFT_ID)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        NativeBridge.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        NativeBridge.detach(this)
        super.onDestroy()
    }
}
