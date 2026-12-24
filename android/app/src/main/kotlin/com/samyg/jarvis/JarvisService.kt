package com.samyg.jarvis

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder

/// خدمة أمامية بسيطة: بتفضل شغالة بعد ما التليفون يقوم، وبتعرض إشعار
/// ظاهر دايمًا. الإشعار مش مخفي عن قصد: تطبيق بيستخدم الميكروفون لازم
/// يبان للمستخدم، وأندرويد نفسه بيمنع غير كده.
class JarvisService : Service() {
    companion object {
        const val CHANNEL_ID = "jarvis_service"
        const val NOTIF_ID = 1001
        const val ACTION_START = "com.samyg.jarvis.START_SERVICE"
        const val ACTION_STOP = "com.samyg.jarvis.STOP_SERVICE"

        fun start(ctx: Context) {
            val i = Intent(ctx, JarvisService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i)
            else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, JarvisService::class.java))
        }

        /// الخدمة الشغالة دلوقتي، عشان الواجهة تقدر توقف/تشغّل الحلقة.
        private var running: JarvisService? = null

        fun pauseLoop() {
            running?.loop?.pause()
        }

        fun resumeLoop() {
            running?.loop?.resume()
        }

        fun isEnabled(ctx: Context): Boolean {
            val p = ctx.getSharedPreferences("jarvis", Context.MODE_PRIVATE)
            return p.getBoolean("autostart", false)
        }

        fun setEnabled(ctx: Context, v: Boolean) {
            ctx.getSharedPreferences("jarvis", Context.MODE_PRIVATE)
                .edit().putBoolean("autostart", v).apply()
        }
    }

    private var loop: VoiceLoop? = null
    private var state = "stopped"

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        val p = getSharedPreferences("jarvis", Context.MODE_PRIVATE)
        val on = p.getBoolean("bg_listen", false)
        val uiForeground = p.getBoolean("ui_foreground", false)
        if (on && !uiForeground) startLoop()
    }

    private fun startLoop() {
        if (loop != null) return
        loop = VoiceLoop(this) { st ->
            state = st
            updateNotification()
        }
        loop?.start()
    }

    private fun stopLoop() {
        loop?.stop()
        loop = null
        state = "stopped"
    }

    override fun onDestroy() {
        running = null
        stopLoop()
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopLoop()
            stopSelf()
            return START_NOT_STICKY
        }
        createChannel()
        val wantLoop = getSharedPreferences("jarvis", Context.MODE_PRIVATE)
            .getBoolean("bg_listen", false)
        if (wantLoop) startLoop() else stopLoop()
        try {
            startForeground(NOTIF_ID, notification())
        } catch (e: Exception) {
            // أندرويد ١٤+ بيرفض خدمة ميكروفون من الخلفية في حالات معينة.
            // بدل ما التطبيق يقع، بنقفل الخدمة بهدوء.
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID, "جارفيس شغال",
                NotificationManager.IMPORTANCE_LOW
            )
            ch.description = "بيبان طول ما جارفيس شغال في الخلفية"
            nm.createNotificationChannel(ch)
        }
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
            Notification.Builder(this, CHANNEL_ID)
        else
            @Suppress("DEPRECATION") Notification.Builder(this)
        val text = when {
            loop == null -> "الاستماع في الخلفية متوقف. تقدر تشغله من إعدادات جارفيس."
            state == "unavailable" -> "التليفون رافض خدمة التعرف على الكلام في الخلفية."
            else -> "بيسمع كلمة «جارفيس» وهو في الخلفية. ده بياكل بطارية أكتر."
        }
        return b.setContentTitle("جارفيس شغال")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
    }

    private fun updateNotification() {
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIF_ID, notification())
        } catch (_: Exception) {}
    }
}

/// بيفتح الخدمة لوحده بعد ما التليفون يقوم — بس لو المستخدم فعّلها.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == "android.intent.action.QUICKBOOT_POWERON"
        ) {
            if (JarvisService.isEnabled(ctx)) {
                JarvisService.start(ctx)
            }
        }
    }
}
