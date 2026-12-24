package com.edhost.chitchat

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.util.Log
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import java.net.URL

/**
 * Publishes Android Direct-Share / Sharing-Shortcuts for the user's most
 * recent ChitChat conversations so that they appear in the system Sharesheet.
 *
 * Flutter calls `chitchat/shortcuts#push` with a list of conversations whenever
 * the inbox changes meaningfully. The list is ordered by the app-level ranking
 * (recency x frequency x consistency) already computed in Dart.
 *
 * API level compatibility:
 *  - API 23+ : ShortcutManagerCompat (androidx fallback shim)
 *  - API 25+ : Direct Share via getDynamicShortcuts
 *  - API 29+ : share-target category in shortcuts (best Sharesheet integration)
 */
object ShareShortcutsManager {

    private const val TAG = "ShareShortcuts"
    private const val CATEGORY = "com.edhost.chitchat.SHARE_TARGET"

    private data class Conv(
        val chatId: String,
        val name: String,
        val uid: String,
        val avatarUrl: String?,
    )

    /**
     * @param conversations List of maps, each with keys:
     *   chatId, name, uid, avatarUrl (nullable), rank
     */
    @Suppress("UNCHECKED_CAST")
    fun push(context: Context, conversations: List<Map<String, Any?>>) {
        val maxRank = ShortcutManagerCompat.getMaxShortcutCountPerActivity(context).coerceAtMost(5)

        val valid = conversations.mapNotNull { conv ->
            val chatId = (conv["chatId"] as? String)?.trim().orEmpty()
            val name   = (conv["name"]   as? String)?.trim().orEmpty()
            if (chatId.isEmpty() || name.isEmpty()) return@mapNotNull null
            Conv(
                chatId    = chatId,
                name      = name,
                uid       = (conv["uid"]       as? String)?.trim().orEmpty(),
                avatarUrl = (conv["avatarUrl"] as? String)?.trim().takeIf { it?.isNotEmpty() == true },
            )
        }.take(maxRank)

        if (valid.isEmpty()) return

        val shortcuts = mutableListOf<ShortcutInfoCompat>()
        valid.forEachIndexed { index, conv ->
            try {
                val launchIntent = Intent(context, ShareTargetActivity::class.java).apply {
                    action = Intent.ACTION_DEFAULT
                    putExtra("shortcut_chat_id", conv.chatId)
                    putExtra("shortcut_uid", conv.uid)
                    putExtra("shortcut_name", conv.name)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
                val shortcut = ShortcutInfoCompat.Builder(context, "chitchat_${conv.chatId}")
                    .setShortLabel(conv.name)
                    .setLongLabel(conv.name)
                    .setIcon(loadRoundAvatar(context, conv.avatarUrl, conv.name))
                    .setCategories(setOf(CATEGORY))
                    .setIntent(launchIntent)
                    .setRank(index)
                    .setLongLived(true)
                    .build()
                shortcuts.add(shortcut)
            } catch (e: Exception) {
                Log.w(TAG, "Skipping shortcut chatId=${conv.chatId}: ${e.message}")
            }
        }

        try {
            ShortcutManagerCompat.addDynamicShortcuts(context, shortcuts)
            Log.d(TAG, "Published ${shortcuts.size} share shortcuts")
        } catch (e: Exception) {
            Log.w(TAG, "Failed to publish shortcuts: ${e.message}")
        }
    }

    fun clear(context: Context) {
        try {
            ShortcutManagerCompat.removeAllDynamicShortcuts(context)
            Log.d(TAG, "Cleared all share shortcuts")
        } catch (e: Exception) {
            Log.w(TAG, "Failed to clear shortcuts: ${e.message}")
        }
    }

    // ── Avatar helpers ─────────────────────────────────────────────────────────

    private fun loadRoundAvatar(context: Context, avatarUrl: String?, name: String): IconCompat {
        if (!avatarUrl.isNullOrBlank() && avatarUrl.startsWith("http")) {
            runCatching {
                val bytes    = URL(avatarUrl).openStream().use { it.readBytes() }
                val original = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (original != null) return IconCompat.createWithAdaptiveBitmap(circleCrop(original))
            }.onFailure {
                Log.d(TAG, "Avatar download failed for $name: ${it.message}")
            }
        }
        return IconCompat.createWithAdaptiveBitmap(initialAvatar(name))
    }

    private fun circleCrop(src: Bitmap): Bitmap {
        val size   = src.width.coerceAtMost(src.height)
        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val paint  = Paint(Paint.ANTI_ALIAS_FLAG)
        val rect   = Rect(0, 0, size, size)
        canvas.drawARGB(0, 0, 0, 0)
        canvas.drawOval(RectF(rect), paint)
        paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
        val xOff = (src.width  - size) / 2
        val yOff = (src.height - size) / 2
        canvas.drawBitmap(src, Rect(xOff, yOff, xOff + size, yOff + size), rect, paint)
        return output
    }

    private fun initialAvatar(name: String): Bitmap {
        val size   = 192
        val output = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val bg     = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF1A82C4.toInt() }
        canvas.drawOval(RectF(0f, 0f, size.toFloat(), size.toFloat()), bg)
        val initial = name.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "?"
        val text    = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color     = Color.WHITE
            textSize  = size * 0.42f
            textAlign = Paint.Align.CENTER
        }
        canvas.drawText(initial, size / 2f, (size / 2f) - (text.descent() + text.ascent()) / 2f, text)
        return output
    }
}
