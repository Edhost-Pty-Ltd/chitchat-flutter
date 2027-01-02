package com.edhost.chitchat

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.util.Log
import androidx.core.content.IntentCompat

/**
 * Transparent trampoline that receives intents from other apps (share sheet)
 * and hands them to MainActivity via [ShareHandler].
 *
 * It is transparent (Theme.Translucent.NoTitleBar) so the user sees the
 * ChitChat contact-picker appearing over the source app, exactly like WhatsApp.
 */
class ShareTargetActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        Log.d("ShareTargetActivity", "========================================")
        Log.d("ShareTargetActivity", "onCreate called - Received share intent!")
        Log.d("ShareTargetActivity", "Action: ${intent.action}")
        Log.d("ShareTargetActivity", "Type: ${intent.type}")
        Log.d("ShareTargetActivity", "Data: ${intent.data}")

        // Log what we're receiving
        intent.getStringExtra(Intent.EXTRA_TEXT)?.let {
            Log.d("ShareTargetActivity", "EXTRA_TEXT: $it")
        }
        val single = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
        val multiple = IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
        single?.let {
            Log.d("ShareTargetActivity", "EXTRA_STREAM (single): $it")
        }
        multiple?.let {
            Log.d("ShareTargetActivity", "EXTRA_STREAM (multiple): ${it.size} items")
            it.forEachIndexed { index, uri ->
                Log.d("ShareTargetActivity", "  Item $index: $uri")
            }
        }
        intent.clipData?.let { clipData ->
            Log.d("ShareTargetActivity", "ClipData: ${clipData.itemCount} items")
            for (i in 0 until clipData.itemCount) {
                Log.d("ShareTargetActivity", "  ClipData item $i: ${clipData.getItemAt(i).uri}")
            }
        }

        Log.d("ShareTargetActivity", "Forwarding to MainActivity...")
        Log.d("ShareTargetActivity", "========================================")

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
            single?.let {
                putExtra(Intent.EXTRA_STREAM, it)
            }
            // Multi-item shares.
            multiple?.let {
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
