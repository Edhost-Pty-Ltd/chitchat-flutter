package com.edhost.chitchat

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.util.Log
import androidx.core.content.edit
import androidx.core.net.toUri

/**
 * "Continue with <number>" across ChitChat and ChitChat Business.
 *
 * Each app keeps the numbers signed in on this phone in its own private
 * prefs ([publish]) and serves them through [SharedAccountsProvider]. The
 * provider is guarded by a signature permission, so only an app signed with
 * the same key (the other ChitChat app) can read it. Only phone numbers are
 * shared, never tokens.
 */
object SharedAccounts {
    private const val TAG = "SharedAccounts"
    private const val PREFS = "chitchat_shared_accounts"
    private const val KEY = "numbers"
    private val APPS = listOf("com.edhost.chitchat", "com.edhost.chitchatbusiness")

    fun authority(pkg: String) = "$pkg.sharedaccounts"

    fun publish(context: Context, numbers: List<String>) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit {
            putString(KEY, numbers.joinToString("\n"))
        }
    }

    fun mine(context: Context): List<String> =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY, null)
            ?.split("\n")
            ?.filter { it.isNotBlank() }
            ?: emptyList()

    /** Numbers the other ChitChat app published (empty if it is not installed). */
    fun fromOtherApps(context: Context): List<String> {
        val out = mutableListOf<String>()
        for (pkg in APPS) {
            if (pkg == context.packageName) continue
            try {
                context.contentResolver.query("content://${authority(pkg)}/numbers".toUri(), null, null, null, null)?.use { c ->
                    val col = c.getColumnIndex("number")
                    while (col >= 0 && c.moveToNext()) {
                        val n = c.getString(col)
                        if (!n.isNullOrBlank() && n !in out) out.add(n)
                    }
                }
            } catch (e: Exception) {
                // Not installed, or signed with a different key.
                Log.d(TAG, "no numbers from $pkg: ${e.message}")
            }
        }
        return out
    }
}

class SharedAccountsProvider : ContentProvider() {
    override fun onCreate() = true

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        val cursor = MatrixCursor(arrayOf("number"))
        val ctx = context ?: return cursor
        for (n in SharedAccounts.mine(ctx)) cursor.addRow(arrayOf(n))
        return cursor
    }

    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
}
