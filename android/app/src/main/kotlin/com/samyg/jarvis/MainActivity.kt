package com.samyg.jarvis

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraManager
import android.Manifest
import android.content.pm.PackageManager
import android.provider.DocumentsContract
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CH = "jarvis/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "jarvis/level")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    levelSink = sink
                }
                override fun onCancel(args: Any?) {
                    levelSink = null
                }
            })
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "jarvis/hand")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
                    handSink = sink
                }
                override fun onCancel(args: Any?) {
                    handSink = null
                }
            })
        val chan = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CH)
        ch = chan
        chan
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "battery" -> {
                            val bm = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                            result.success(bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY))
                        }
                        "torch" -> result.success(torch(call.argument<Boolean>("on") ?: false))
                        "volume" -> {
                            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            val d = call.argument<Int>("delta") ?: 0
                            am.adjustStreamVolume(AudioManager.STREAM_MUSIC, d, AudioManager.FLAG_SHOW_UI)
                            result.success(true)
                        }
                        "setAlarm" -> {
                            val h = call.argument<Int>("hour") ?: -1
                            val m = call.argument<Int>("minute") ?: 0
                            val label = call.argument<String>("label") ?: "منبه"
                            result.success(AlarmHelper.schedule(this, h, m, label, 0))
                        }
                        "setTimer" -> {
                            val s = call.argument<Int>("seconds") ?: 0
                            val label = call.argument<String>("label") ?: "مؤقت"
                            result.success(AlarmHelper.schedule(this, -1, -1, label, s))
                        }
                        "openApp" -> result.success(openApp(call.argument<String>("name") ?: ""))
                        "dial" -> {
                            val n = call.argument<String>("number") ?: ""
                            val i = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$n"))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success(true)
                        }
                        "recordPcm" -> {
                            val ms = call.argument<Int>("ms") ?: 1600
                            result.success(recordPcm(ms))
                        }
                        "captureFrame" -> result.success(captureFrame())
                        "detectFace" -> result.success(detectFace())
                        "detectHand" -> result.success(detectHand())
                        "setBgListen" -> {
                            val on = call.argument<Boolean>("on") ?: false
                            getSharedPreferences("jarvis", Context.MODE_PRIVATE)
                                .edit().putBoolean("bg_listen", on).apply()
                            if (on) {
                                // ملحوظة: مش بنلمس إعداد التشغيل التلقائي هنا. ده قرار المستخدم لوحده.
                                // وبنبدأ من غير force: لو الواجهة قدام، الحلقة تستنى لحد ما تخرج.
                                JarvisService.start(this)
                            } else {
                                JarvisService.stop(this)
                            }
                            result.success(true)
                        }
                        "pauseBgLoop" -> {
                            JarvisService.uiForeground(this)
                            result.success(true)
                        }
                        "resumeBgLoop" -> {
                            JarvisService.uiBackground(this)
                            result.success(true)
                        }
                        "pickFiles" -> {
                            pickResult = result
                            openFilePicker()
                        }
                        "openUrl" -> {
                            val u = call.argument<String>("url") ?: ""
                            try {
                                if (u.isNotEmpty()) {
                                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                    result.success(true)
                                } else result.success(false)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "diag" -> result.success(diagMap())
                        "selfTest" -> {
                            runSelfTest()
                            result.success(true)
                        }
                        "bgListenStatus" -> result.success(
                            if (android.speech.SpeechRecognizer.isRecognitionAvailable(this))
                                "available" else "unavailable")
                        "listVoices" -> listVoices(result)
                        "openWifiSettings" -> {
                            try {
                                startActivity(Intent(android.provider.Settings.ACTION_WIFI_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "openBluetoothSettings" -> {
                            try {
                                startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "findContact" -> result.success(findContact(call.argument<String>("name") ?: ""))
                        "sms" -> {
                            val num = call.argument<String>("number") ?: ""
                            try {
                                startActivity(Intent(Intent.ACTION_SENDTO,
                                    Uri.parse("smsto:" + Uri.encode(num)))
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "openTtsSettings" -> {
                            try {
                                startActivity(Intent("com.android.settings.TTS_SETTINGS")
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "pickFolder" -> result.success(pickFolder())
                        "folderName" -> result.success(folderName())
                        "findFile" -> result.success(findFile(call.argument<String>("query") ?: ""))
                        "openFile" -> result.success(openFile(call.argument<String>("name") ?: ""))
                        "setReminder" -> result.success(setReminder(
                            call.argument<String>("text") ?: "",
                            (call.argument<Any>("at") as? Number)?.toLong() ?: 0L))
                        "setAutostart" -> {
                            val on = call.argument<Boolean>("on") ?: false
                            JarvisService.setEnabled(this, on)
                            if (on) JarvisService.start(this) else JarvisService.stop(this)
                            result.success(true)
                        }
                        "autostartEnabled" -> result.success(JarvisService.isEnabled(this))
                        "batteryExempt" -> {
                            val pm = getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
                            result.success(pm.isIgnoringBatteryOptimizations(packageName))
                        }
                        "requestBatteryExempt" -> {
                            try {
                                val i = Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                i.data = android.net.Uri.parse("package:$packageName")
                                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(i)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "openAutostartSettings" -> {
                            result.success(openAutostartSettings())
                        }
                        "openSpeechSettings" -> {
                            try {
                                val i = Intent(android.provider.Settings.ACTION_VOICE_INPUT_SETTINGS)
                                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(i)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                        "startHandStream" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                checkSelfPermission(Manifest.permission.CAMERA) !=
                                PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.CAMERA), 42)
                            }
                            startHandStream()
                            result.success(true)
                        }
                        "stopHandStream" -> {
                            stopHandStream()
                            result.success(true)
                        }
                        "requestCamera" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                checkSelfPermission(Manifest.permission.CAMERA) !=
                                PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.CAMERA), 42)
                            }
                            result.success(true)
                        }
                        "requestMic" -> {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                                checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
                                PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 41)
                            }
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
    }

    private var handLandmarker: HandLandmarker? = null
    private var liveLandmarker: HandLandmarker? = null
    private var handSink: EventChannel.EventSink? = null
    private var ch: MethodChannel? = null
    private var pickResult: MethodChannel.Result? = null
    private val beat = android.os.Handler(android.os.Looper.getMainLooper())
    private val beatTask = object : Runnable {
        override fun run() {
            // النبضة بتتكتب بس طول ما الشاشة فعلاً على التطبيق (التركيز مع الواجهة).
            // لو النظام ساب onPause من غير ما ينادي، فقدان التركيز بيوقف النبضة،
            // والخدمة بتاخد الميكروفون تاني لوحدها.
            val focused = try { hasWindowFocus() } catch (_: Exception) { false }
            prefs().edit().putLong("ui_beat_at", if (focused) System.currentTimeMillis() else 0L).apply()
            beat.postDelayed(this, 2000L)
        }
    }
    private var levelSink: EventChannel.EventSink? = null
    private val levelHandler = android.os.Handler(android.os.Looper.getMainLooper())
    private var cameraProvider: ProcessCameraProvider? = null
    private val analysisExecutor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var framesSeen = 0
    private var fpsWindowStart = 0L
    private var lastFps = 0.0
    private var lastStamp = 0L

    /// ستريم كاميرا متصل: كل فريم بيروح للموديل على طول (LIVE_STREAM)
    /// والنتيجة بتتبعت لـDart عن طريق EventChannel.
    private fun startHandStream() {
        if (liveLandmarker == null) {
            try {
                // GPU الأول (أسرع بكتير في الفيديو)، ولو مش متاح على الجهاز
                // بنرجع لـCPU بدل ما الكاميرا تفضل ميتة.
                var base = BaseOptions.builder()
                    .setModelAssetPath("hand_landmarker.task")
                    .setDelegate(Delegate.GPU)
                    .build()
                val opts = HandLandmarker.HandLandmarkerOptions.builder()
                    .setBaseOptions(base)
                    .setNumHands(1)
                    .setRunningMode(RunningMode.LIVE_STREAM)
                    .setMinHandDetectionConfidence(0.5f)
                    .setMinHandPresenceConfidence(0.5f)
                    .setMinTrackingConfidence(0.5f)
                    .setResultListener { result, _ ->
                        val hands = result.landmarks()
                        val map = HashMap<String, Any>()
                        if (hands.isEmpty()) {
                            map["found"] = false
                        } else {
                            val pts = hands[0]
                            val flat = DoubleArray(pts.size * 3)
                            for (i in pts.indices) {
                                flat[i * 3] = pts[i].x().toDouble()
                                flat[i * 3 + 1] = pts[i].y().toDouble()
                                flat[i * 3 + 2] = pts[i].z().toDouble()
                            }
                            map["found"] = true
                            map["pts"] = flat
                            val handed = result.handednesses()
                            if (handed.isNotEmpty() && handed[0].isNotEmpty()) {
                                map["label"] = handed[0][0].categoryName()
                            }
                        }
                        map["fps"] = lastFps
                        mainHandler.post { handSink?.success(map) }
                    }
                    .build()
                try {
                    liveLandmarker = HandLandmarker.createFromOptions(this, opts)
                } catch (gpuErr: Throwable) {
                    base = BaseOptions.builder()
                        .setModelAssetPath("hand_landmarker.task")
                        .setDelegate(Delegate.CPU)
                        .build()
                    val cpuOpts = HandLandmarker.HandLandmarkerOptions.builder()
                        .setBaseOptions(base)
                        .setNumHands(1)
                        .setRunningMode(RunningMode.LIVE_STREAM)
                        .setMinHandDetectionConfidence(0.5f)
                        .setMinHandPresenceConfidence(0.5f)
                        .setMinTrackingConfidence(0.5f)
                        .setResultListener { result, _ ->
                            val hands = result.landmarks()
                            val map = HashMap<String, Any>()
                            if (hands.isEmpty()) {
                                map["found"] = false
                            } else {
                                val pts = hands[0]
                                val flat = DoubleArray(pts.size * 3)
                                for (i in pts.indices) {
                                    flat[i * 3] = pts[i].x().toDouble()
                                    flat[i * 3 + 1] = pts[i].y().toDouble()
                                    flat[i * 3 + 2] = pts[i].z().toDouble()
                                }
                                map["found"] = true
                                map["pts"] = flat
                            }
                            map["fps"] = lastFps
                            mainHandler.post { handSink?.success(map) }
                        }
                        .build()
                    liveLandmarker = HandLandmarker.createFromOptions(this, cpuOpts)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    handSink?.error("hand_model", e.message, null)
                }
                return
            }
        }
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                val provider = future.get()
                cameraProvider = provider
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysis.setAnalyzer(analysisExecutor) { proxy: ImageProxy ->
                    try {
                        val bmp0 = proxy.toBitmap()
                        val rot = proxy.imageInfo.rotationDegrees
                        val bmp = if (rot == 0) bmp0 else {
                            val m = android.graphics.Matrix()
                            m.postRotate(rot.toFloat())
                            android.graphics.Bitmap.createBitmap(
                                bmp0, 0, 0, bmp0.width, bmp0.height, m, true)
                        }
                        framesSeen++
                        val now = SystemClock.uptimeMillis()
                        if (fpsWindowStart == 0L) fpsWindowStart = now
                        if (now - fpsWindowStart >= 1000) {
                            lastFps = framesSeen * 1000.0 / (now - fpsWindowStart)
                            framesSeen = 0
                            fpsWindowStart = now
                        }
                        val stamp = if (now > lastStamp) now else lastStamp + 1
                        lastStamp = stamp
                        liveLandmarker?.detectAsync(BitmapImageBuilder(bmp).build(), stamp)
                    } catch (e: Exception) {
                        // فريم وحش: بنتخطاه
                    } finally {
                        proxy.close()
                    }
                }
                provider.unbindAll()
                provider.bindToLifecycle(this, CameraSelector.DEFAULT_BACK_CAMERA, analysis)
            } catch (e: Exception) {
                mainHandler.post { handSink?.error("camera", e.message, null) }
            }
        }, androidx.core.content.ContextCompat.getMainExecutor(this))
    }

    private fun stopHandStream() {
        try {
            cameraProvider?.unbindAll()
        } catch (e: Exception) {}
        cameraProvider = null
    }

    /// كشف إيد واحدة بـMediaPipe وإرجاع ٢١ نقطة (x,y,z) مطبعة 0..1.
    private fun detectHand(): Map<String, Any> {
        val out = HashMap<String, Any>()
        out["found"] = false
        try {
            if (handLandmarker == null) {
                val base = BaseOptions.builder()
                    .setModelAssetPath("hand_landmarker.task")
                    .build()
                val opts = HandLandmarker.HandLandmarkerOptions.builder()
                    .setBaseOptions(base)
                    .setNumHands(1)
                    .setRunningMode(RunningMode.IMAGE)
                    .setMinHandDetectionConfidence(0.5f)
                    .setMinHandPresenceConfidence(0.5f)
                    .setMinTrackingConfidence(0.5f)
                    .build()
                handLandmarker = HandLandmarker.createFromOptions(this, opts)
            }
            val jpeg = captureFrame()
            if (jpeg.isEmpty()) return out
            val full = android.graphics.BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)
                ?: return out
            val targetW = 640
            val scale = targetW.toFloat() / full.width
            val bmp = android.graphics.Bitmap.createScaledBitmap(
                full, targetW, (full.height * scale).toInt(), true)
            val res = handLandmarker!!.detect(BitmapImageBuilder(bmp).build())
            val hands = res.landmarks()
            if (hands.isEmpty()) return out
            val pts = hands[0]
            val flat = DoubleArray(pts.size * 3)
            for (i in pts.indices) {
                flat[i * 3] = pts[i].x().toDouble()
                flat[i * 3 + 1] = pts[i].y().toDouble()
                flat[i * 3 + 2] = pts[i].z().toDouble()
            }
            out["found"] = true
            out["pts"] = flat
            val handed = res.handednesses()
            if (handed.isNotEmpty() && handed[0].isNotEmpty()) {
                out["label"] = handed[0][0].categoryName()
            }
            return out
        } catch (e: Exception) {
            out["error"] = e.message ?: "hand error"
            return out
        }
    }

    /// كشف وش واحد في الفريم اللي الكاميرا شافته، وبيرجع مستطيل الوش
    /// + صورة مصغرة 16x16 رمادي. التعرف نفسه (المقارنة) في Dart.
    @Suppress("DEPRECATION")
    private fun detectFace(): Map<String, Any> {
        val jpeg = captureFrame()
        val out = HashMap<String, Any>()
        out["found"] = false
        if (jpeg.isEmpty()) return out
        try {
            val full = android.graphics.BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)
                ?: return out
            val targetW = 640
            val scale = targetW.toFloat() / full.width
            val bmp = android.graphics.Bitmap.createScaledBitmap(
                full, targetW, (full.height * scale).toInt(), true)
            val w = bmp.width
            val h = bmp.height
            val rgb = android.graphics.Bitmap.createBitmap(w, h, android.graphics.Bitmap.Config.RGB_565)
            val canvas = android.graphics.Canvas(rgb)
            canvas.drawBitmap(bmp, 0f, 0f, null)
            val detector = android.media.FaceDetector(w, h, 3)
            val faces = arrayOfNulls<android.media.FaceDetector.Face>(3)
            val n = detector.findFaces(rgb, faces)
            if (n <= 0) return out
            var best: android.media.FaceDetector.Face? = null
            var bestConf = -1f
            for (i in 0 until n) {
                val f = faces[i] ?: continue
                val c = f.confidence()
                if (c > bestConf) { bestConf = c; best = f }
            }
            val face = best ?: return out
            val mid = android.graphics.PointF()
            face.getMidPoint(mid)
            val eyes = face.eyesDistance()
            val fw = eyes * 2.2f
            val fh = eyes * 2.9f
            out["found"] = true
            out["cx"] = (mid.x / w).toDouble()
            out["cy"] = (mid.y / h).toDouble()
            out["w"] = (fw / w).toDouble()
            out["h"] = (fh / h).toDouble()
            out["confidence"] = bestConf.toDouble()
            val thumb = android.graphics.Bitmap.createBitmap(16, 16, android.graphics.Bitmap.Config.ARGB_8888)
            val tc = android.graphics.Canvas(thumb)
            val srcLeft = (mid.x - fw / 2).toInt().coerceIn(0, w - 1)
            val srcTop = (mid.y - fh / 2).toInt().coerceIn(0, h - 1)
            val srcW = fw.toInt().coerceAtMost(w - srcLeft).coerceAtLeast(1)
            val srcH = fh.toInt().coerceAtMost(h - srcTop).coerceAtLeast(1)
            tc.drawBitmap(bmp, android.graphics.Rect(srcLeft, srcTop, srcLeft + srcW, srcTop + srcH),
                android.graphics.Rect(0, 0, 16, 16), android.graphics.Paint())
            val px = IntArray(256)
            thumb.getPixels(px, 0, 16, 0, 0, 16, 16)
            val gray = ByteArray(256)
            for (i in 0 until 256) {
                val p = px[i]
                val r = (p shr 16) and 0xFF
                val g = (p shr 8) and 0xFF
                val b = p and 0xFF
                gray[i] = ((r * 0.299 + g * 0.587 + b * 0.114).toInt()).toByte()
            }
            out["thumb"] = gray
            return out
        } catch (e: Exception) {
            return out
        }
    }

    @Suppress("DEPRECATION")
    private fun captureFrame(): ByteArray {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 42)
            return ByteArray(0)
        }
        var cam: android.hardware.Camera? = null
        val latch = java.util.concurrent.CountDownLatch(1)
        var out: ByteArray = ByteArray(0)
        try {
            cam = android.hardware.Camera.open()
            val params = cam.parameters
            params.pictureFormat = android.graphics.ImageFormat.JPEG
            val sizes = params.supportedPictureSizes
            if (sizes != null && sizes.isNotEmpty()) {
                val best = sizes.filter { it.width <= 1280 }
                    .maxByOrNull { it.width * it.height }
                    ?: sizes.minByOrNull { it.width }
                if (best != null) params.setPictureSize(best.width, best.height)
            }
            cam.parameters = params
            cam.setPreviewTexture(android.graphics.SurfaceTexture(0))
            cam.startPreview()
            cam.takePicture(null, null) { data, _ ->
                out = data ?: ByteArray(0)
                latch.countDown()
            }
            latch.await(6, java.util.concurrent.TimeUnit.SECONDS)
        } catch (e: Exception) {
            return ByteArray(0)
        } finally {
            try { cam?.stopPreview() } catch (e: Exception) {}
            try { cam?.release() } catch (e: Exception) {}
        }
        return out
    }

    private fun recordPcm(ms: Int): ByteArray {
        val sr = 16000
        val want = sr * ms / 1000
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            return ByteArray(0)
        }
        val minBuf = AudioRecord.getMinBufferSize(
            sr, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (minBuf <= 0) return ByteArray(0)
        val buf = ShortArray(want)
        var ar: AudioRecord? = null
        try {
            ar = AudioRecord(MediaRecorder.AudioSource.MIC, sr,
                AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                maxOf(minBuf, want * 2))
            if (ar.state != AudioRecord.STATE_INITIALIZED) return ByteArray(0)
            ar.startRecording()
            var read = 0
            while (read < want) {
                val before = read
                val r = ar.read(buf, read, want - read)
                if (r <= 0) break
                read += r
                // مستوى الصوت الحقيقي أثناء التسجيل عشان المستخدم يشوف إن الميكروفون سامعه.
                var sum = 0.0
                for (i in before until read) {
                    val v = buf[i].toDouble() / 32768.0
                    sum += v * v
                }
                val n = (read - before).coerceAtLeast(1)
                val rms = kotlin.math.sqrt(sum / n)
                val level = (rms * 6.0).coerceIn(0.0, 1.0)
                levelHandler.post { levelSink?.success(level) }
            }
            ar.stop()
            val out = ByteArray(read * 2)
            for (i in 0 until read) {
                val v = buf[i].toInt()
                out[i * 2] = (v and 0xFF).toByte()
                out[i * 2 + 1] = ((v shr 8) and 0xFF).toByte()
            }
            return out
        } catch (e: Exception) {
            return ByteArray(0)
        } finally {
            try { ar?.release() } catch (e: Exception) {}
        }
    }

    /// دور على جهة اتصال بالاسم. لو الإذن مش متاح بنطلبه وبنرجع null
    /// والتطبيق بيقول للمستخدم إنه مش لاقي — مفيش تخمين.
    private fun findContact(name: String): String? {
        val q = name.trim()
        if (q.isEmpty()) return null
        if (Build.VERSION.SDK_INT >= 23 &&
            checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), 6161)
            return null
        }
        return try {
            val uri = android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_URI
            val proj = arrayOf(
                android.provider.ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                android.provider.ContactsContract.CommonDataKinds.Phone.NUMBER)
            contentResolver.query(uri, proj, null, null, null)?.use { c ->
                var best: String? = null
                while (c.moveToNext()) {
                    val n = c.getString(0) ?: continue
                    val num = c.getString(1) ?: continue
                    val nn = norm(n)
                    if (nn == norm(q)) return num.replace(" ", "")
                    if (best == null && nn.contains(norm(q))) best = num.replace(" ", "")
                }
                best
            }
        } catch (e: Exception) {
            null
        }
    }

    private var ttsProbe: android.speech.tts.TextToSpeech? = null
    private var voicesCache: List<Map<String, String>>? = null
    private var pendingVoices: MethodChannel.Result? = null

    /// بنسأل محرك الصوت عن الأصوات العربية المتسطبة على الجهاز ده.
    /// الاسم واللغة وخصائص الصوت بترجع زي ما المحرك بيقولها.
    private fun listVoices(result: MethodChannel.Result) {
        voicesCache?.let { result.success(it); return }
        pendingVoices = result
        if (ttsProbe != null) return
        ttsProbe = android.speech.tts.TextToSpeech(applicationContext) { status ->
            val out = ArrayList<Map<String, String>>()
            if (status == android.speech.tts.TextToSpeech.SUCCESS) {
                try {
                    for (v in ttsProbe?.voices ?: emptySet<android.speech.tts.Voice>()) {
                        val loc = v.locale?.toString() ?: continue
                        if (!loc.startsWith("ar")) continue
                        val feats = (v.features ?: emptySet<String>()).joinToString(",").lowercase()
                        val gender = when {
                            feats.contains("female") -> "female"
                            feats.contains("male") -> "male"
                            else -> ""
                        }
                        out.add(mapOf("name" to v.name, "locale" to loc, "gender" to gender))
                    }
                } catch (e: Exception) {}
            }
            out.sortBy { it["name"] }
            voicesCache = out
            pendingVoices?.success(out)
            pendingVoices = null
        }
    }

    private fun prefs() = getSharedPreferences("jarvis", Context.MODE_PRIVATE)

    private fun pickFolder(): Boolean {
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        startActivityForResult(i, 4242)
        return true
    }

    private fun folderName(): String = prefs().getString("folder_name", "") ?: ""

    override fun onResume() {
        super.onResume()
        // الواجهة بترجع: الخدمة تسيب الميكروفون فوراً.
        JarvisService.uiForeground(this)
        beat.removeCallbacks(beatTask)
        beat.post(beatTask)
    }

    override fun onPause() {
        // الواجهة راحت للخلفية: الحلقة ترجع تسمع (لو مفعّلة).
        beat.removeCallbacks(beatTask)
        prefs().edit().putLong("ui_beat_at", 0L).apply()
        JarvisService.uiBackground(this)
        super.onPause()
    }

    /// كل اللي شاشة الإعدادات محتاجة تعرفه عن الخدمة، في مكان واحد.
    private fun diagMap(): Map<String, Any?> {
        val p = getSharedPreferences("jarvis", Context.MODE_PRIVATE)
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
        val micOk = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        val notifOk = if (Build.VERSION.SDK_INT >= 33)
            checkSelfPermission("android.permission.POST_NOTIFICATIONS") ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        else true
        return mapOf(
            "alive" to JarvisService.isRunning(),
            "starts" to p.getInt("svc_starts", 0),
            "deaths" to p.getInt("svc_deaths", 0),
            "lastStart" to p.getLong("svc_last_start", 0L),
            "state" to (p.getString("svc_state", "stopped") ?: "stopped"),
            "refusal" to (p.getString("svc_refusal", "") ?: ""),
            "refusalAt" to p.getLong("svc_refusal_at", 0L),
            "micErr" to (p.getString("mic_err", "") ?: ""),
            "micErrAt" to p.getLong("mic_err_at", 0L),
            "micErrCount" to p.getInt("mic_err_count", 0),
            "bootRefused" to (p.getString("boot_refused", "") ?: ""),
            "bootAt" to p.getLong("boot_at", 0L),
            "sdk" to Build.VERSION.SDK_INT,
            "android" to Build.VERSION.RELEASE,
            "micOk" to micOk,
            "notifOk" to notifOk,
            "notifOn" to nm.areNotificationsEnabled(),
            "bgListen" to p.getBoolean("bg_listen", false),
            "beat" to p.getLong("ui_beat_at", 0L),
            "uiAlive" to JarvisService.uiAlive(this),
            "autostart" to p.getBoolean("autostart", false),
            "recogAvailable" to android.speech.SpeechRecognizer.isRecognitionAvailable(this),
        )
    }

    private fun selfStep(n: Int, text: String) {
        try {
            ch?.invokeMethod("selfTestStep", mapOf("n" to n, "text" to text))
        } catch (_: Exception) {}
    }

    /// اختبار من جوه التطبيق: بيشغّل الخدمة خطوة خطوة وبيقول بالعربي إيه اللي حصل.
    private fun runSelfTest() {
        val main = android.os.Handler(android.os.Looper.getMainLooper())
        val p = getSharedPreferences("jarvis", Context.MODE_PRIVATE)
        val micOk = checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        selfStep(1, if (micOk) "إذن الميكروفون: ممنوح" else "إذن الميكروفون: مرفوض - لازم تسمح بالميكروفون الأول")
        val rec = android.speech.SpeechRecognizer.isRecognitionAvailable(this)
        selfStep(2, if (rec) "خدمة التعرف على الكلام: موجودة على التليفون"
            else "خدمة التعرف على الكلام: مش موجودة - نزّل Speech Recognition من جوجل بلاي")
        if (!micOk || !rec) {
            selfStep(9, "الاختبار وقف هنا.")
            main.postDelayed({ try { ch?.invokeMethod("selfTestDone", null) } catch (_: Exception) {} }, 200)
            return
        }
        if (!p.getBoolean("bg_listen", false)) {
            selfStep(3, "الاستماع في الخلفية مقفول. شغّله الأول وبعدين جرّب.")
            selfStep(9, "الاختبار وقف هنا.")
            main.postDelayed({ try { ch?.invokeMethod("selfTestDone", null) } catch (_: Exception) {} }, 200)
            return
        }
        selfStep(3, "بشغّل الخدمة...")
        JarvisService.beginTest(this)
        try {
            JarvisService.start(this, true)
        } catch (t: Throwable) {
            selfStep(4, "أندرويد رفض تشغيل الخدمة: ${t.javaClass.simpleName}")
        }
        main.postDelayed({
            val alive = JarvisService.isRunning()
            val refusal = p.getString("svc_refusal", "") ?: ""
            if (alive) {
                selfStep(4, "الخدمة الأمامية: شغالة. المفروض تشوف إشعار «جارفيس شغال» في شريط الإشعارات.")
            } else {
                selfStep(4, "الخدمة الأمامية: أندرويد رفضها" +
                    (if (refusal.isNotEmpty()) " ($refusal)" else "") +
                    ". الحل: افتح التطبيق مرة بعد كل ريستارت، وخلي البطارية «بدون قيود».")
            }
        }, 1800)
        main.postDelayed({
            val st = JarvisService.stateOf(this)
            val err = p.getString("mic_err", "") ?: ""
            when {
                st == "listening" || st == "awake" || st == "command" ->
                    selfStep(5, "المستمع: بيسمع دلوقتي ✓ - قول «جارفيس» وهو هيرد.")
                st.startsWith("error") || err.isNotEmpty() ->
                    selfStep(5, "المستمع: فشل - $err")
                st == "paused_ui" ->
                    selfStep(5, "المستمع: متوقف لأن التطبيق قدام. اقفل التطبيق وهو هيسمع.")
                else ->
                    selfStep(5, "المستمع: الحالة «$st» - مفيش تأكيد إنه سامع.")
            }
            // نرجّع الحالة الطبيعية: التطبيق قدام، فالميكروفون للواجهة.
            JarvisService.uiForeground(this)
            try { ch?.invokeMethod("selfTestDone", null) } catch (_: Exception) {}
        }, 6500)
    }

    /// منتقي ملفات النظام: أكتر من ملف، وأي نوع. الملف بيتنسخ لمساحة
    /// التطبيق المؤقتة ويفضل على التليفون لحد ما المستخدم يبعته.
    private fun openFilePicker() {
        try {
            val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
            }
            startActivityForResult(i, 4243)
        } catch (e: Exception) {
            pickResult?.success(ArrayList<Map<String, Any?>>())
            pickResult = null
        }
    }

    private fun pickedInfo(uri: Uri): Map<String, Any?> {
        var name = "ملف"
        var size = 0L
        try {
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val ni = c.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    val si = c.getColumnIndex(android.provider.OpenableColumns.SIZE)
                    if (ni >= 0 && !c.isNull(ni)) name = c.getString(ni) ?: name
                    if (si >= 0 && !c.isNull(si)) size = c.getLong(si)
                }
            }
        } catch (_: Exception) {}
        val mime = contentResolver.getType(uri) ?: "application/octet-stream"
        var path = ""
        try {
            val f = java.io.File(cacheDir, "att_" + System.currentTimeMillis() + "_" + name.replace('/', '_'))
            contentResolver.openInputStream(uri)?.use { ins ->
                f.outputStream().use { outs -> ins.copyTo(outs) }
            }
            path = f.absolutePath
            if (f.length() > 0) size = f.length()
        } catch (_: Exception) {}
        var dur = 0L
        if (mime.startsWith("audio") || mime.startsWith("video")) {
            try {
                val mmr = android.media.MediaMetadataRetriever()
                mmr.setDataSource(path)
                dur = mmr.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull() ?: 0L
                mmr.release()
            } catch (_: Exception) {}
        }
        return mapOf(
            "name" to name, "mime" to mime, "size" to size,
            "path" to path, "durationMs" to dur,
        )
    }

    private fun handlePickResult(resultCode: Int, data: Intent?) {
        val out = ArrayList<Map<String, Any?>>()
        if (resultCode == RESULT_OK && data != null) {
            val uris = ArrayList<Uri>()
            val clip = data.clipData
            if (clip != null) {
                for (i in 0 until clip.itemCount) clip.getItemAt(i)?.uri?.let { uris.add(it) }
            } else {
                data.data?.let { uris.add(it) }
            }
            for (u in uris) {
                try { out.add(pickedInfo(u)) } catch (_: Exception) {}
            }
        }
        pickResult?.success(out)
        pickResult = null
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4243) {
            handlePickResult(resultCode, data)
            return
        }
        if (requestCode != 4242 || resultCode != RESULT_OK) return
        val uri: Uri = data?.data ?: return
        try {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: Exception) {}
        val raw = uri.lastPathSegment ?: "مجلد"
        val name = raw.substringAfterLast(':').ifEmpty { raw.substringAfterLast('/') }.ifEmpty { "مجلد" }
        prefs().edit().putString("folder_uri", uri.toString()).putString("folder_name", name).apply()
    }

    private fun norm(s: String): String = s.lowercase()
        .replace('أ', 'ا').replace('إ', 'ا').replace('آ', 'ا')
        .replace('ة', 'ه').replace('ى', 'ي')

    /// كل الملفات اللي جوه المجلد المسموح بس (٣ مستويات). مفيش أي مسح للموبايل.
    private fun treeFiles(): List<Triple<String, Uri, String>> {
        val raw = prefs().getString("folder_uri", null) ?: return emptyList()
        val tree = Uri.parse(raw)
        val out = ArrayList<Triple<String, Uri, String>>()
        fun walk(dir: Uri, depth: Int) {
            if (depth > 3) return
            try {
                val kids = DocumentsContract.buildChildDocumentsUriUsingTree(
                    dir, DocumentsContract.getDocumentId(dir))
                contentResolver.query(kids, arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE), null, null, null)?.use { c ->
                    while (c.moveToNext()) {
                        val id = c.getString(0) ?: continue
                        val nm = c.getString(1) ?: ""
                        val mime = c.getString(2) ?: ""
                        val docUri = DocumentsContract.buildDocumentUriUsingTree(tree, id)
                        if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                            walk(docUri, depth + 1)
                        } else {
                            out.add(Triple(nm, docUri, mime))
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        walk(tree, 0)
        return out
    }

    private fun findFile(query: String): List<Map<String, String>> {
        val q = norm(query.trim())
        if (q.isEmpty()) return emptyList()
        return treeFiles().filter { norm(it.first).contains(q) }.take(5)
            .map { mapOf("name" to it.first, "uri" to it.second.toString(), "mime" to it.third) }
    }

    private fun openFile(name: String): Boolean {
        val all = findFile(name)
        val target = all.firstOrNull { norm(it["name"] ?: "") == norm(name) } ?: all.firstOrNull()
            ?: return false
        val uri = Uri.parse(target["uri"])
        val mime = target["mime"]?.ifEmpty { "*/*" } ?: "*/*"
        val i = Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        return try {
            startActivity(i)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun setReminder(text: String, at: Long): Boolean {
        if (text.isBlank() || at <= System.currentTimeMillis()) return false
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 5151)
            return false
        }
        val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val i = Intent(this, ReminderReceiver::class.java).putExtra("text", text)
        val pi = PendingIntent.getBroadcast(this, (at / 1000L).toInt(), i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        try {
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            }
        } catch (_: Exception) {
            return false
        }
        return true
    }

    /// إعدادات التشغيل التلقائي لكل شركة. أندرويد مش بيوحّدها، فبنفتح
    /// اللي بنعرفه وبنرجع الاسم عشان التطبيق يقول للمستخدم يعمل إيه.
    private fun openAutostartSettings(): String {
        val brand = Build.MANUFACTURER.lowercase()
        val candidates = mutableListOf<Intent>()
        when {
            brand.contains("xiaomi") || brand.contains("redmi") || brand.contains("poco") -> {
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity")))
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.miui.securitycenter",
                    "com.miui.powercenter.PowerSettings")))
            }
            brand.contains("samsung") -> {
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.samsung.android.lool",
                    "com.samsung.android.sm.ui.battery.BatteryActivity")))
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.samsung.android.forest",
                    "com.samsung.android.forest.settings.BatterySettings")))
            }
            brand.contains("huawei") || brand.contains("honor") -> {
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity")))
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.huawei.systemmanager",
                    "com.huawei.systemmanager.optimize.process.ProtectActivity")))
            }
            brand.contains("oppo") || brand.contains("realme") || brand.contains("oneplus") -> {
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.coloros.safecenter",
                    "com.coloros.safecenter.permission.startup.StartupAppListActivity")))
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.oplus.safecenter",
                    "com.oplus.safecenter.startupapp.StartupAppListActivity")))
            }
            brand.contains("vivo") || brand.contains("iqoo") -> {
                candidates.add(Intent().setComponent(android.content.ComponentName(
                    "com.vivo.permissionmanager",
                    "com.vivo.permissionmanager.activity.BgStartUpManagerActivity")))
            }
        }
        candidates.add(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = android.net.Uri.parse("package:$packageName")
        })
        for (i in candidates) {
            try {
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                return brand
            } catch (e: Exception) {
                continue
            }
        }
        return brand
    }

    private fun torch(on: Boolean): Boolean {
        return try {
            val cm = getSystemService(Context.CAMERA_SERVICE) as CameraManager
            val id = cm.cameraIdList.firstOrNull { cam ->
                cm.getCameraCharacteristics(cam)
                    .get(android.hardware.camera2.CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
            } ?: return false
            cm.setTorchMode(id, on)
            true
        } catch (e: Exception) {
            false
        }
    }

    private fun openApp(name: String): Boolean {
        val pm = packageManager
        val wanted = name.trim().lowercase()
        val known = mapOf(
            "whatsapp" to "com.whatsapp", "واتس" to "com.whatsapp", "واتساب" to "com.whatsapp",
            "youtube" to "com.google.android.youtube", "يوتيوب" to "com.google.android.youtube",
            "camera" to "camera", "كاميرا" to "camera", "الكاميرا" to "camera",
            "phone" to "dialer", "تلفون" to "dialer", "التلفون" to "dialer",
            "settings" to "settings", "الاعدادات" to "settings", "إعدادات" to "settings",
            "chrome" to "com.android.chrome", "كروم" to "com.android.chrome",
            "instagram" to "com.instagram.android", "انستجرام" to "com.instagram.android",
            "facebook" to "com.facebook.katana", "فيسبوك" to "com.facebook.katana",
            "telegram" to "org.telegram.messenger", "تليجرام" to "org.telegram.messenger",
            "maps" to "com.google.android.apps.maps", "الخرايط" to "com.google.android.apps.maps",
            "clock" to "clock", "الساعه" to "clock", "المنبه" to "clock",
            "calculator" to "calculator", "الحاسبه" to "calculator",
            "gmail" to "com.google.android.gm", "جيميل" to "com.google.android.gm"
        )
        val direct = known[wanted]
        if (direct != null && !direct.startsWith("com.") == false) {
            val i = pm.getLaunchIntentForPackage(direct)
            if (i != null) { i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK); startActivity(i); return true }
        }
        val apps = pm.getInstalledApplications(0)
        for (a in apps) {
            val label = pm.getApplicationLabel(a).toString().lowercase()
            if (label.contains(wanted) || a.packageName.lowercase().contains(wanted)) {
                val i = pm.getLaunchIntentForPackage(a.packageName) ?: continue
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                return true
            }
        }
        return false
    }
}

object AlarmHelper {
    const val CHANNEL_ID = "jarvis_alarms"

    fun schedule(ctx: Context, hour: Int, minute: Int, label: String, inSeconds: Int): Boolean {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val at: Long = if (inSeconds > 0) {
            System.currentTimeMillis() + inSeconds * 1000L
        } else {
            val now = java.util.Calendar.getInstance()
            val c = java.util.Calendar.getInstance()
            c.set(java.util.Calendar.HOUR_OF_DAY, hour)
            c.set(java.util.Calendar.MINUTE, minute)
            c.set(java.util.Calendar.SECOND, 0)
            if (c.timeInMillis <= now.timeInMillis) c.add(java.util.Calendar.DAY_OF_YEAR, 1)
            c.timeInMillis
        }
        val i = Intent(ctx, AlarmReceiver::class.java).apply {
            putExtra("label", label)
        }
        val id = (System.currentTimeMillis() % 100000).toInt()
        val pi = PendingIntent.getBroadcast(
            ctx, id, i,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !am.canScheduleExactAlarms()) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            }
            true
        } catch (e: Exception) {
            false
        }
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val label = intent.getStringExtra("label") ?: "منبه"
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(AlarmHelper.CHANNEL_ID, "منبهات جارفيس",
                    NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val n = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            android.app.Notification.Builder(ctx, AlarmHelper.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            android.app.Notification.Builder(ctx)
        }
        val notif = n.setContentTitle("جارفيس")
            .setContentText(label)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setAutoCancel(true)
            .build()
        nm.notify((System.currentTimeMillis() % 100000).toInt(), notif)
    }
}

/// مستقبل التذكير: بيبني إشعار عادي لما الميعاد يوصل.
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val text = intent.getStringExtra("text") ?: "تذكير من جارفيس"
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel("jarvis_reminders", "تذكيرات جارفيس", NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, "jarvis_reminders")
        else Notification.Builder(context)
        b.setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("جارفيس")
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(open)
        try {
            nm.notify((System.currentTimeMillis() % 100000).toInt(), b.build())
        } catch (_: Exception) {}
    }
}
