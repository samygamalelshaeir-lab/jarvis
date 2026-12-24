package com.samyg.jarvis

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import java.util.Calendar
import java.util.Locale

/// حلقة الاستماع في الخلفية: بتسمع كلمة التنبيه، بعدها بتاخد الأمر،
/// وبعدها بترد بالصوت من غير ما الشاشة تفتح.
///
/// القاعدة اللي بنمشي عليها: كل خطأ أو مهلة بترجع تسلّح المستمع تاني
/// (بقاعدة انتظار بسيطة)، ومفيش حالة بتخليه ساكت خالص.
class VoiceLoop(
    private val ctx: Context,
    private val onState: (String) -> Unit,
) {
    companion object {
        const val IDLE = 0
        const val COMMAND = 1

        /// الناس بتقول الاسم بطرق مختلفة، فالمطابقة واسعة.
        private val WAKE = listOf(
            "جارفيس", "يارفيس", "جارفس", "جرافيس", "يا جارفيس", "جارفيز",
            "jarvis", "garvis", "hey jarvis", "hey jarvis",
        )

        fun norm(s: String): String = s.lowercase(Locale.ROOT)
            .replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا')
            .replace('ة', 'ه').replace('ى', 'ي')
            .replace("\u0640", "")

        fun hasWake(s: String): Boolean {
            val n = norm(s)
            return WAKE.any { n.contains(norm(it)) }
        }

        /// اسم الخطأ بالعربي، عشان يبان في الإعدادات بدل رقم مجهول.
        fun errName(code: Int): String = when (code) {
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "ERROR_NETWORK_TIMEOUT(1) الشبكة بطيئة"
            SpeechRecognizer.ERROR_NETWORK -> "ERROR_NETWORK(2) الشبكة"
            SpeechRecognizer.ERROR_AUDIO -> "ERROR_AUDIO(3) الميكروفون"
            SpeechRecognizer.ERROR_SERVER -> "ERROR_SERVER(4) سيرفر جوجل"
            SpeechRecognizer.ERROR_CLIENT -> "ERROR_CLIENT(5) المستمع اتقفل"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "ERROR_SPEECH_TIMEOUT(6) مفيش كلام"
            SpeechRecognizer.ERROR_NO_MATCH -> "ERROR_NO_MATCH(7) مسمعتش كلام"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "ERROR_RECOGNIZER_BUSY(8) في مستمع تاني واخد المايك"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "ERROR_INSUFFICIENT_PERMISSIONS(9) إذن الميكروفون"
            SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> "ERROR_LANGUAGE_NOT_SUPPORTED(12) اللغة"
            SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "ERROR_LANGUAGE_UNAVAILABLE(13) اللغة"
            SpeechRecognizer.ERROR_TOO_MANY_REQUESTS -> "ERROR_TOO_MANY_REQUESTS(14) طلبات كتير"
            SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> "ERROR_SERVER_DISCONNECTED(11) السيرفر فصل"
            else -> "خطأ $code"
        }

        /// أخطاء الصمت العادي مش عطل، فمش بنسجلها.
        fun isRealError(code: Int): Boolean = code != SpeechRecognizer.ERROR_NO_MATCH &&
            code != SpeechRecognizer.ERROR_SPEECH_TIMEOUT
    }

    private val h = Handler(Looper.getMainLooper())
    private var sr: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var state = IDLE
    private var failures = 0
    private var stopped = false

    fun start() {
        stopped = false
        initTts()
        createRecognizer()
        listen()
    }

    /// لما التطبيق يبقى في المقدمة: الخدمة بتسيب الميكروفون فوراً، لأن
    /// أندرويد مش بيسمح بجلسة تعرف واحدة شغالة مرتين في نفس التطبيق.
    fun pause() {
        stopped = true
        h.removeCallbacksAndMessages(null)
        try { sr?.cancel() } catch (_: Exception) {}
        try { sr?.destroy() } catch (_: Exception) {}
        sr = null
        onState("paused")
    }

    fun resume() {
        if (stopped) start() else listen()
    }

    fun stop() {
        stopped = true
        h.removeCallbacksAndMessages(null)
        try { sr?.destroy() } catch (_: Exception) {}
        sr = null
        try { tts?.stop(); tts?.shutdown() } catch (_: Exception) {}
        tts = null
        onState("stopped")
    }

    private fun prefs() = ctx.getSharedPreferences("jarvis", Context.MODE_PRIVATE)

    /// آخر خطأ حقيقي، بالاسم والوقت، عشان شاشة الإعدادات تعرضه.
    private fun recordError(code: Int) {
        try {
            val p = prefs()
            p.edit()
                .putString("mic_err", errName(code))
                .putLong("mic_err_at", System.currentTimeMillis())
                .putInt("mic_err_count", p.getInt("mic_err_count", 0) + 1)
                .apply()
        } catch (_: Exception) {}
    }

    private fun initTts() {
        if (tts != null) return
        tts = TextToSpeech(ctx) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (!ttsReady) return@TextToSpeech
            val p = prefs()
            try {
                tts?.setSpeechRate(p.getFloat("tts_rate", 0.5f))
                tts?.setPitch(p.getFloat("tts_pitch", 1.0f))
                tts?.language = Locale("ar", "EG")
                val vn = p.getString("voice_name", "") ?: ""
                if (vn.isNotEmpty()) {
                    tts?.voices?.firstOrNull { it.name == vn }?.let { tts?.voice = it }
                }
            } catch (_: Exception) {}
        }
    }

    private fun speak(text: String, then: (() -> Unit)? = null) {
        if (!ttsReady) { then?.invoke(); return }
        try {
            tts?.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {}
                override fun onDone(utteranceId: String?) {
                    h.post { if (!stopped) then?.invoke() }
                }
                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    h.post { if (!stopped) then?.invoke() }
                }
            })
            tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "jarvis_bg")
        } catch (_: Exception) {
            then?.invoke()
        }
    }

    private fun createRecognizer() {
        if (!SpeechRecognizer.isRecognitionAvailable(ctx)) {
            onState("unavailable")
            return
        }
        try {
            sr?.destroy()
        } catch (_: Exception) {}
        sr = SpeechRecognizer.createSpeechRecognizer(ctx).also { r ->
            r.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(partialResults: Bundle?) {
                    val text = partialResults
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.joinToString(" ") ?: return
                    if (state == IDLE && hasWake(text)) {
                        state = COMMAND
                        failures = 0
                        onState("awake")
                        try { sr?.cancel() } catch (_: Exception) {}
                        speak("أيوه يا سامي؟") { listenCommand() }
                    }
                }
                override fun onResults(results: Bundle?) {
                    val text = results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.joinToString(" ") ?: ""
                    if (state == COMMAND) {
                        state = IDLE
                        if (text.isBlank()) {
                            speak("مسمعتش الأمر.") { listen() }
                        } else {
                            handleCommand(text)
                        }
                    } else {
                        // نتيجة عادية من غير كلمة التنبيه: نرجع نسمع
                        if (hasWake(text)) {
                            state = COMMAND
                            onState("awake")
                            speak("أيوه يا سامي؟") { listenCommand() }
                        } else {
                            listen()
                        }
                    }
                }
                override fun onError(error: Int) {
                    state = IDLE
                    failures++
                    if (isRealError(error)) recordError(error)
                    onState("error:$error")
                    // كل خطأ بيرجع يسلّح تاني، بانتظار بسيط وبحد أقصى.
                    val wait = (300L * failures.coerceAtMost(6)).coerceAtMost(2000L)
                    h.postDelayed({ if (!stopped) listen() }, wait)
                }
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
        }
    }

    private fun intent(language: String) = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, language)
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 3)
        putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, ctx.packageName)
    }

    private fun listen() {
        if (stopped) return
        if (sr == null) createRecognizer()
        try {
            sr?.cancel()
            sr?.startListening(intent("ar-EG"))
            onState("listening")
        } catch (e: Exception) {
            failures++
            h.postDelayed({ if (!stopped) listen() }, 800)
        }
    }

    private fun listenCommand() {
        if (stopped) return
        try {
            sr?.cancel()
            sr?.startListening(intent("ar-EG"))
            onState("command")
        } catch (_: Exception) {
            h.postDelayed({ if (!stopped) listen() }, 600)
        }
    }

    // ---------- تنفيذ الأوامر من غير ما التطبيق يفتح ----------

    private fun handleCommand(raw: String) {
        val t = norm(raw)
        val reply: String = when {
            Regex("(اسكت|بطل|كفايه|خلصنا|stop)").containsMatchIn(t) -> "تحت أمرك."
            Regex("(الساعه|الوقت|كام ساعه|time)").containsMatchIn(t) -> {
                val c = Calendar.getInstance()
                val h12 = if (c.get(Calendar.HOUR) == 0) 12 else c.get(Calendar.HOUR)
                val m = c.get(Calendar.MINUTE).toString().padStart(2, '0')
                "الساعة $h12:$m."
            }
            Regex("(التاريخ|النهارده|تاريخ اليوم|date)").containsMatchIn(t) -> {
                val c = Calendar.getInstance()
                val days = arrayOf("الأحد","الاثنين","الثلاثاء","الأربعاء","الخميس","الجمعة","السبت")
                val months = arrayOf("يناير","فبراير","مارس","أبريل","مايو","يونيو","يوليو","أغسطس","سبتمبر","أكتوبر","نوفمبر","ديسمبر")
                "النهاردة ${days[c.get(Calendar.DAY_OF_WEEK) - 1]} ${c.get(Calendar.DAY_OF_MONTH)} ${months[c.get(Calendar.MONTH)]}."
            }
            Regex("(بطاري|الشاحن|battery)").containsMatchIn(t) -> {
                val bm = ctx.getSystemService(Context.BATTERY_SERVICE) as android.os.BatteryManager
                "البطارية ${bm.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY)}%."
            }
            Regex("(كشاف|فلاش|flashlight)").containsMatchIn(t) -> torch(t)
            Regex("(صوت|volume)").containsMatchIn(t) -> volume(t)
            Regex("(افتح|شغل|open)").containsMatchIn(t) -> openApp(t)
            else -> "الأمر ده محتاج التطبيق. افتح جارفيس وأنا أنفذه."
        }
        speak(reply) { listen() }
    }

    private fun torch(t: String): String {
        val on = Regex("(شغل|افتح|علي|on)").containsMatchIn(t)
        return try {
            val cm = ctx.getSystemService(Context.CAMERA_SERVICE) as android.hardware.camera2.CameraManager
            val id = cm.cameraIdList.firstOrNull { cam ->
                cm.getCameraCharacteristics(cam)
                    .get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            } ?: return "مفيش كشاف على الجهاز ده."
            cm.setTorchMode(id, on)
            if (on) "شغلت الكشاف." else "طفيته."
        } catch (e: Exception) {
            "مش عرفت أتحكم في الكشاف."
        }
    }

    private fun volume(t: String): String {
        val up = Regex("(اعلي|زود|ارفع|up|louder)").containsMatchIn(t)
        return try {
            val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.adjustStreamVolume(
                AudioManager.STREAM_MUSIC,
                if (up) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER,
                AudioManager.FLAG_SHOW_UI
            )
            if (up) "علّيت الصوت." else "وطّيت الصوت."
        } catch (e: Exception) {
            "مش عرفت أظبط الصوت."
        }
    }

    private fun openApp(t: String): String {
        val name = t.replace(Regex("(افتح|شغل|open|التطبيق|تطبيق)"), " ").trim()
        val known = mapOf(
            "whatsapp" to "com.whatsapp", "واتس" to "com.whatsapp", "واتساب" to "com.whatsapp",
            "youtube" to "com.google.android.youtube", "يوتيوب" to "com.google.android.youtube",
            "camera" to "camera", "كاميرا" to "camera", "الكاميرا" to "camera",
            "phone" to "dialer", "تلفون" to "dialer",
            "instagram" to "com.instagram.android", "انستجرام" to "com.instagram.android",
            "facebook" to "com.facebook.katana", "فيسبوك" to "com.facebook.katana",
            "telegram" to "org.telegram.messenger", "تليجرام" to "org.telegram.messenger",
        )
        val key = known.keys.firstOrNull { name.contains(it) } ?: return "مش عارف أفتح $name."
        val pkg = known[key]!!
        return try {
            val i = if (pkg == "camera" || pkg == "dialer") {
                Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_APP_CALENDAR)
            } else {
                ctx.packageManager.getLaunchIntentForPackage(pkg)
            }
            if (i == null) "التطبيق ده مش متسطّب." else {
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ctx.startActivity(i)
                "فتحت $key."
            }
        } catch (e: Exception) {
            "مش عرفت أفتح $key."
        }
    }
}
