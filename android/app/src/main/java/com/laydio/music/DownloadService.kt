package com.laydio.music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/** Keeps the app running while songs are being saved, so a download finishes after the app is left. */
class DownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        running = this
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Downloads", NotificationManager.IMPORTANCE_LOW))
        if (Build.VERSION.SDK_INT >= 29) startForeground(ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(ID, notification())
        // Everything may have finished before the service was up.
        update()
        return START_NOT_STICKY
    }

    fun update() {
        if (Downloads.waiting == 0) { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf(); running = null }
        else getSystemService(NotificationManager::class.java).notify(ID, notification())
    }

    private fun notification(): Notification {
        val n = Downloads.waiting
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, CHANNEL).setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(if (n == 1) "Downloading 1 song" else "Downloading $n songs").setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).build()
    }

    /** Android limits how long this kind of service may run; what is left is picked up when the app is next opened. */
    override fun onTimeout(startId: Int, fgsType: Int) { stopSelf(); running = null }

    override fun onDestroy() { if (running === this) running = null; super.onDestroy() }

    companion object {
        private const val CHANNEL = "downloads"
        private const val ID = 7
        var running: DownloadService? = null
            private set
    }
}
