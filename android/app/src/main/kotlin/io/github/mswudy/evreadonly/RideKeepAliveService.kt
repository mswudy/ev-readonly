package io.github.mswudy.evreadonly

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps the Flutter process alive while the Dart ride recorder is collecting
 * BLE samples in the background. This service never touches Bluetooth itself
 * and never starts a second Flutter engine; it only owns the ongoing
 * notification and foreground-service lifetime.
 *
 * START_NOT_STICKY + stopWithTask: if the OS or the user tears down the task,
 * the Dart recorder is gone too. We stop instead of showing a stale
 * "recording" notification or pretending the gap never happened.
 */
class RideKeepAliveService : Service() {
    companion object {
        const val CHANNEL_ID = "ride_recording"
        const val NOTIFICATION_ID = 4711
        const val EXTRA_WITH_LOCATION = "withLocation"

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "骑行记录",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "骑行记录期间保持进程存活；通知不包含位置或车辆数据"
            }
            manager.createNotificationChannel(channel)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val withLocation = intent?.getBooleanExtra(EXTRA_WITH_LOCATION, false) == true
        try {
            val notification = buildNotification(withLocation)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForegroundCompat(notification, withLocation)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isRunning = true
            acquireWakeLock()
        } catch (_: Exception) {
            // Android 12+ may reject a background FGS start, and Android 14+
            // may reject a missing prerequisite permission. Stop cleanly and
            // let the Dart caller fall back to foreground-only recording.
            isRunning = false
            releaseWakeLock()
            stopSelf()
            return START_NOT_STICKY
        }
        return START_NOT_STICKY
    }

    /**
     * Keeps BLE connected-device recording even if the location foreground
     * service type is unavailable (for example the location permission was
     * revoked). The location type is only requested when the Dart caller says
     * GPS is enabled and permitted; the backend still verifies the permission.
     */
    private fun startForegroundCompat(notification: Notification, withLocation: Boolean) {
        val connected = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        if (!withLocation) {
            startForeground(NOTIFICATION_ID, notification, connected)
            return
        }
        try {
            startForeground(
                NOTIFICATION_ID,
                notification,
                connected or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } catch (_: Exception) {
            startForeground(NOTIFICATION_ID, notification, connected)
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        isRunning = false
        releaseWakeLock()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        releaseWakeLock()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    /**
     * A foreground service keeps the process alive but does not by itself keep
     * the CPU awake with the screen off. A partial wake lock lets the 1 s trip
     * timer and BLE polling keep running in a pocket. It is released in every
     * exit path (stop, task removal, destroy, process death).
     */
    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        try {
            val power = getSystemService(PowerManager::class.java)
            wakeLock = power.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "evreadonly:ride_recording",
            ).apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: Exception) {
            // Recording still works while the CPU happens to stay awake.
            wakeLock = null
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        } finally {
            wakeLock = null
        }
    }

    private fun buildNotification(withLocation: Boolean): Notification {
        val launch = Intent(this, MainActivity::class.java)
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = PendingIntent.getActivity(this, 0, launch, pendingFlags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_ride)
            .setContentTitle("骑行记录中")
            .setContentText(
                if (withLocation) {
                    "正在本机记录里程、时速、电耗与位置（不上传）"
                } else {
                    "正在本机记录里程、时速与电耗"
                },
            )
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
    }
}
