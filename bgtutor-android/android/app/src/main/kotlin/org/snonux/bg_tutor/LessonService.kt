package org.snonux.bg_tutor

import android.app.*
import android.content.Intent
import android.os.Build
import android.os.PowerManager

// Keep the existing Flutter lesson available while the phone is locked.
// Never restart recording after process death or a swipe from recents.
class LessonService : Service() {
    companion object {
        var onStopRequested: (() -> Unit)? = null
        private const val CHANNEL = "hands_free"
    }
    private var wake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            onStopRequested?.invoke()
            stopSelf()
        } else {
            startForeground(17, notification())
            if (wake == null) {
                val power = getSystemService(PowerManager::class.java)
                wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "bg_tutor:lesson")
                wake?.acquire(60 * 60 * 1000L)
            }
        }
        return START_NOT_STICKY
    }

    private fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "Hands-free lessons", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, CHANNEL)
        } else Notification.Builder(this)
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1,
            Intent(this, LessonService::class.java).setAction("stop"), PendingIntent.FLAG_IMMUTABLE)
        return builder.setSmallIcon(R.drawable.ic_voice)
            .setContentTitle("BG Tutor · Hands-free")
            .setContentText("Microphone active · Speak to interrupt")
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(R.drawable.ic_voice, "Stop hands-free", stop)
            .build()
    }

    override fun onDestroy() {
        wake?.let { if (it.isHeld) it.release() }
        super.onDestroy()
    }
}
