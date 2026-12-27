package com.recitequran.app

import android.Manifest
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/**
 * Keeps a meeting going while the app is minimized or the screen is off: without it
 * Android silences the microphone, and later stops the whole app.
 *
 * Only in builds with backgroundCalls=true, as Google Play wants a declaration for
 * it: see android/BACKGROUND_CALLS.md. In all others [start] does nothing.
 */
class MaglisCallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        isRunning = intent != null && showNotification(intent)
        if (!isRunning) stopSelf()
        // Never brought back by Android itself: the meeting would be gone.
        return START_NOT_STICKY
    }

    private fun showNotification(texts: Intent): Boolean {
        val open = packageManager.getLaunchIntentForPackage(packageName)?.setPackage(null)
            ?: return false
        NotificationManagerCompat.from(this).createNotificationChannel(
            NotificationChannelCompat.Builder(CHANNEL_ID, NotificationManagerCompat.IMPORTANCE_LOW)
                .setName(texts.getStringExtra("channel")).setShowBadge(false).build()
        )
        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(0xFF1A66E8.toInt())
            .setContentTitle(texts.getStringExtra("title"))
            .setContentText(texts.getStringExtra("text"))
            .setContentIntent(PendingIntent.getActivity(this, 0, open, MaglisReminder.FLAGS))
            .addAction(
                0,
                texts.getStringExtra("leave"),
                MaglisReminder.broadcast(this, MaglisReminder.LEAVE)
            )
            .setOngoing(true)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (_: RuntimeException) {
            false // The meeting goes on as in a build without this service.
        }
    }

    /** The app was swiped away, and the meeting with it. */
    override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

    override fun onDestroy() {
        isRunning = false
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "maglis_voice_call_channel"
        private const val NOTIFICATION_ID = 2001

        /** Whether the meeting would go on if the app were minimized now. */
        var isRunning = false
            private set

        /** Only while the app is on the screen: Android forbids it later. */
        fun start(context: Context, channel: String, title: String, text: String, leave: String) {
            if (!isInThisBuild(context) || !mayUseMicrophone(context)) return
            try {
                // Not startForegroundService(): that ends the app if the service is
                // refused, and an app on the screen does not need it.
                context.startService(
                    Intent(context, MaglisCallService::class.java)
                        .putExtra("channel", channel).putExtra("title", title)
                        .putExtra("text", text).putExtra("leave", leave)
                )
            } catch (_: RuntimeException) {
            }
        }

        private fun isInThisBuild(context: Context) = try {
            context.packageManager
                .getServiceInfo(ComponentName(context, MaglisCallService::class.java), 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }

        private fun mayUseMicrophone(context: Context) =
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED
    }
}
