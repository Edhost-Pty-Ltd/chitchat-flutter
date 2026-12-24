package com.edhost.chitchat

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat

/**
 * Foreground service of type mediaProjection, running while the screen is
 * shared in a call.
 *
 * Android 10+ refuses MediaProjectionManager.getMediaProjection() (called by
 * flutter_webrtc when the screen track starts) unless the app is running a
 * foreground service of this type, and Android 14+ only lets that service start
 * after the user accepted the screen-capture prompt. CallController therefore:
 *   1. asks for capture permission (flutter_webrtc keeps the grant),
 *   2. starts this service through the "chitchat/screen_share" channel and
 *      waits until it is in the foreground,
 *   3. publishes the screen track, which reuses the grant from step 1.
 */
class ScreenShareService : Service() {

    companion object {
        private const val TAG = "ScreenShareService"
        private const val CHANNEL_ID = "screen_share_service"
        private const val NOTIFICATION_ID = 2001

        /** Completes the pending start: true once startForeground() succeeded. Main thread only. */
        private var pending: ((Boolean) -> Unit)? = null

        /**
         * Starts the service and reports through [done] whether it reached the
         * foreground.
         *
         * Uses startService(), not startForegroundService(): the app is on screen
         * here, and without the startForegroundService() contract a failed
         * startForeground() can stop the service without the system crashing the
         * app for "did not then call startForeground()".
         */
        fun start(context: Context, done: (Boolean) -> Unit) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                done(true) // Before Android 10, screen capture needs no service.
                return
            }
            pending?.invoke(false)
            pending = done
            try {
                context.startService(Intent(context, ScreenShareService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "Could not start the screen-share service", e)
                pending = null
                done(false)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ScreenShareService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val ok = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    buildNotification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
            } else {
                startForeground(NOTIFICATION_ID, buildNotification())
            }
            true
        } catch (e: Exception) {
            // Android 14+ throws SecurityException here if the capture prompt
            // was not accepted first.
            Log.w(TAG, "startForeground(mediaProjection) failed", e)
            false
        }
        pending?.invoke(ok)
        pending = null
        if (!ok) stopSelf()
        return START_NOT_STICKY
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Screen sharing", NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) },
            )
        }
        // Tapping the notification brings the call back.
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(
                this,
                0,
                it,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Sharing your screen")
            .setContentText("Everyone on the call can see your screen.")
            .setContentIntent(open)
            .setOngoing(true)
            .setSilent(true)
            .build()
    }
}
