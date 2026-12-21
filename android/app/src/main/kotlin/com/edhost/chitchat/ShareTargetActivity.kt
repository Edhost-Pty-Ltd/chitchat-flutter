package com.edhost.chitchat

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Transparent trampoline that receives intents from other apps (share sheet)
 * and hands them to MainActivity via [ReceiveSharingIntentPlugin].
 *
 * It is transparent (Theme.Translucent.NoTitleBar) so the user sees the
 * ChitChat contact-picker appearing over the source app, exactly like WhatsApp.
 */
class ShareTargetActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Forward the share intent to the main Flutter activity and finish.
        val forward = Intent(this, MainActivity::class.java).apply {
            action  = intent.action
            type    = intent.type
            flags   = Intent.FLAG_ACTIVITY_NEW_TASK or
                      Intent.FLAG_ACTIVITY_CLEAR_TOP or
                      Intent.FLAG_GRANT_READ_URI_PERMISSION
            // Copy the payload.
            intent.clipData?.let { clipData = it }
            intent.extras?.let { putExtras(it) }
            // Single-item shares: preserve EXTRA_STREAM.
            (intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))?.let {
                putExtra(Intent.EXTRA_STREAM, it)
            }
            // Multi-item shares.
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let {
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, it)
            }
            intent.getStringExtra(Intent.EXTRA_TEXT)?.let {
                putExtra(Intent.EXTRA_TEXT, it)
            }
        }
        startActivity(forward)
        finish()
    }
}
