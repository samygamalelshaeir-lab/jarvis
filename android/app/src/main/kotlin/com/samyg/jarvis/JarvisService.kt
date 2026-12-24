package com.samyg.jarvis

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/// خدمة أمامية: بتفضل شغالة بعد ما التليفون يقوم، وبتعرض إشعار ظاهر دايمًا.
/// كل حاجة بتحصل جواها بتتكتب في التفضيلات عشان شاشة الإعدادات تقدر تقراها،
/// بدل ما المستخدم يقول «مش شغال» وإحنا نخمّن.
class JarvisService : Service() {
    companion object {
        const val CHANNEL_ID = "jarvis_service"
        const val BOOT_CHANNEL_ID = "jarvis_boot"
        const val NOTIF_ID = 1001
        const val BOOT_NOTIF_ID = 1002
        const val ACTION_START = "com.samyg.jarvis.START_SERVICE"
        const val ACTION_STOP = "com.samyg.jarvis.STOP_SERVICE"
        const val EXTRA_FORCE = "force"

        /// الخدمة الشغالة دلوقتي، أو null لو مش موجودة.
        private var running: JarvisService? = null

        fun prefs(ctx: Context) =
            ctx.getSharedPreferences("jarvis", Context.MODE_PRIVATE)

        fun start(ctx: Context, force: Boolean = false) {
            val i = Intent(ctx, JarvisService::class.java)
                .setAction(ACTION_START)
                .putExtra(EXTRA_FORCE, force)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(i)
            else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.stopService(Intent(ctx, JarvisService::class.java))
        }

        fun isRunning(): Boolean = running != null

        fun stateOf(ctx: Context): String =
            prefs(ctx).getString("svc_state", "stopped") ?: "stopped"

        /// الواجهة بقت قدام: الحلقة تسيب الميكروفون فورًا.
        fun uiForeground(ctx: Context) {
            prefs(ctx).edit().putBoolean("ui_foreground", true).apply()
            running?.let {
                it.loop?.pause()
                it.setState("paused_ui")
                it.updateNotification()
            }
        }

        /// الواجهة راحت للخلفية: الحلقة ترجع تسمع (لو الاستماع مفعّل).
        fun uiBackground(ctx: Context) {
            prefs(ctx).edit().putBoolean("ui_foreground", false).apply()
            running?.applyLoop()
        }

        fun isEnabled(ctx: Context): Boolean = prefs(ctx).getBoolean("autostart", false)

        fun setEnabled(ctx: Context, v: Boolean) {
            prefs(ctx).edit().putBoolean("autostart", v).apply()
        }

        fun bgListenOn(ctx: Context): Boolean = prefs(ctx).getBoolean("bg_listen", false)

        /// علامة إن الواجهة بتبدأ اختبار: الحلقة تسمح لنفسها تشتغل حتى لو التطبيق قدام.
        fun beginTest(ctx: Context) {
            prefs(ctx).edit().putLong("test_until", System.currentTimeMillis() + 9000L).apply()
        }

        /// هل الواجهة قدام دلوقتي؟
        /// الإشارة الأساسية من النظام نفسه (importance)، والاحتياطية نبضة الواجهة.
        /// لو الواجهة ماتت من غير ما تنضّف، النبضة تقف وتقدم، فالخدمة تاخد الميكروفون.
        fun uiAlive(ctx: Context): Boolean {
            val p = prefs(ctx)
            val beat = p.getLong("ui_beat_at", 0L)
            val fresh = beat > 0 && System.currentTimeMillis() - beat < 6000L
            val imp = try {
                val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                am.runningAppProcesses?.firstOrNull { it.pid == android.os.Process.myPid() }?.importance
            } catch (_: Exception) {
                null
            }
            val visible = imp == android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            return visible || fresh
        }

        fun noteBootRefused(ctx: Context, why: String) {
            prefs(ctx).edit()
                .putString("boot_refused", why)
                .putLong("boot_at", System.currentTimeMillis())
                .apply()
        }

        /// إشعار عادي (مش خدمة) بيقول للمستخدم إنه يفتح التطبيق مرة بعد الريستارت.
        fun bootNotice(ctx: Context) {
            try {
                val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val ch = NotificationChannel(
                        BOOT_CHANNEL_ID, "جارفيس بعد الريستارت",
                        NotificationManager.IMPORTANCE_DEFAULT
                    )
                    ch.description = "بيطلب منك تفتح جارفيس مرة بعد ما التليفون يقوم"
                    nm.createNotificationChannel(ch)
                }
                val open = PendingIntent.getActivity(
                    ctx, 0, Intent(ctx, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    Notification.Builder(ctx, BOOT_CHANNEL_ID)
                else
                    @Suppress("DEPRECATION") Notification.Builder(ctx)
                val n = b.setContentTitle("جارفيس محتاج تفتحه مرة")
                    .setContentText("بعد ريستارت التليفون، أندرويد مش بيسمح للميكروفون يشتغل لوحده. افتح جارفيس مرة وهو هيفضل شغال.")
                    .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                    .setContentIntent(open)
                    .setAutoCancel(true)
                    .build()
                nm.notify(BOOT_NOTIF_ID, n)
            } catch (_: Exception) {}
        }
    }

    private var loop: VoiceLoop? = null
    private val h = android.os.Handler(android.os.Looper.getMainLooper())
    private val poll = object : Runnable {
        override fun run() {
            try { applyLoop() } catch (_: Exception) {}
            h.postDelayed(this, 2000L)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        createChannel()
        val p = prefs(this)
        val wasAlive = p.getBoolean("svc_alive", false)
        val e = p.edit()
            .putBoolean("svc_alive", true)
            .putInt("svc_starts", p.getInt("svc_starts", 0) + 1)
            .putLong("svc_last_start", System.currentTimeMillis())
            .putString("svc_state", "starting")
        // لو العلم كان لسه مرفوع من نسخة قديمة، يبقى التليفون قتل الخدمة من غير ما تقفل.
        if (wasAlive) e.putInt("svc_deaths", p.getInt("svc_deaths", 0) + 1)
        e.apply()
    }

    private fun setState(s: String) {
        prefs(this).edit().putString("svc_state", s).apply()
    }

    /// القرار الوحيد: هل الحلقة تسمع ولا تسيب الميكروفون؟
    private fun applyLoop(force: Boolean = false) {
        val p = prefs(this)
        val want = p.getBoolean("bg_listen", false)
        val testing = System.currentTimeMillis() < p.getLong("test_until", 0L)
        val ui = uiAlive(this)
        if (!want) {
            stopLoop()
            setState("off")
            updateNotification()
            return
        }
        if (ui && !force && !testing) {
            loop?.pause()
            setState("paused_ui")
            updateNotification()
            return
        }
        startLoop()
    }

    private fun startLoop() {
        if (loop == null) {
            loop = VoiceLoop(this) { st ->
                setState(st)
                updateNotification()
            }
        }
        loop?.resume()
        updateNotification()
    }

    private fun stopLoop() {
        loop?.stop()
        loop = null
    }

    override fun onDestroy() {
        h.removeCallbacks(poll)
        running = null
        stopLoop()
        prefs(this).edit()
            .putBoolean("svc_alive", false)
            .putString("svc_state", "destroyed")
            .apply()
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopLoop()
            setState("stopped")
            prefs(this).edit().putBoolean("svc_alive", false).apply()
            stopSelf()
            return START_NOT_STICKY
        }
        createChannel()
        // الأول: الخدمة تبقى أمامية. من غير كده أندرويد مش بيدّي الميكروفون
        // لتطبيق في الخلفية، والمستمع بيفشل من أول لحظة.
        if (!goForeground()) return START_NOT_STICKY
        applyLoop(intent?.getBooleanExtra(EXTRA_FORCE, false) == true)
        // مراقبة مستمرة: لو الواجهة ظهرت أو اختفت، الميكروفون يتنقل من غير انتظار.
        h.removeCallbacks(poll)
        h.postDelayed(poll, 2000L)
        return START_STICKY
    }

    private fun goForeground(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(
                    NOTIF_ID, notification(),
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            } else {
                startForeground(NOTIF_ID, notification())
            }
            prefs(this).edit().remove("svc_refusal").apply()
            true
        } catch (t: Throwable) {
            // أندرويد ١٤+ بيرفض خدمة ميكروفون تبدأ من الخلفية.
            // بنسجّل السبب بدل ما نبلعه، وبعدها نقفل بهدوء.
            val why = t.javaClass.simpleName + ": " + (t.message ?: "")
            prefs(this).edit()
                .putString("svc_refusal", why)
                .putLong("svc_refusal_at", System.currentTimeMillis())
                .putBoolean("svc_alive", false)
                .putString("svc_state", "refused")
                .apply()
            stopSelf()
            false
        }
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
        val st = prefs(this).getString("svc_state", "starting") ?: "starting"
        val err = prefs(this).getString("mic_err", "") ?: ""
        val text = when {
            st == "off" || st == "stopped" ->
                "الاستماع في الخلفية متوقف. تقدر تشغله من إعدادات جارفيس."
            st == "paused_ui" ->
                "التطبيق مفتوح، فالميكروفون مع الواجهة. هيسمع تاني أول ما تخرج."
            st == "unavailable" ->
                "التليفون رافض خدمة التعرف على الكلام في الخلفية."
            st == "refused" ->
                "أندرويد رفض تشغيل الخدمة. افتح جارفيس مرة بعد الريستارت."
            st.startsWith("error") || err.isNotEmpty() ->
                "المستمع مش راضي يشتغل: $err"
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

/// بيفتح الخدمة بعد ما التليفون يقوم. على أندرويد ١٤+ ده مش مسموح لخدمة
/// ميكروفون، فبدل ما نفشل في صمت بنبعت إشعار يقول للمستخدم يفتح التطبيق.
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val a = intent.action
        if (a != Intent.ACTION_BOOT_COMPLETED && a != "android.intent.action.QUICKBOOT_POWERON") return
        if (!JarvisService.bgListenOn(ctx) && !JarvisService.isEnabled(ctx)) return
        if (Build.VERSION.SDK_INT >= 34) {
            JarvisService.noteBootRefused(ctx, "android14_background_mic_fgs")
            JarvisService.bootNotice(ctx)
            return
        }
        try {
            JarvisService.start(ctx)
        } catch (t: Throwable) {
            JarvisService.noteBootRefused(ctx, t.javaClass.simpleName)
            JarvisService.bootNotice(ctx)
        }
    }
}
