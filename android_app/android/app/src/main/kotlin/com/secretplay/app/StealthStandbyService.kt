package com.secretplay.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Base64
import androidx.core.app.NotificationCompat
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * 24/7 Native Android Background & Lock-Screen Engine.
 * Connects directly to the user's personal Cloudflare Inbox WebSocket (/inbox-ws)
 * using OkHttp, so disguised alerts, floating heartbeats, and lock-screen neon sketches/stickers
 * trigger immediately even when Flutter is killed or the user is inside other apps!
 */
class StealthStandbyService : Service() {
    companion object {
        const val PREFS_NAME = "sp_native_standby"
        const val KEY_DEVICE_ID = "device_id"
        const val KEY_WS_BASE = "ws_base"
        const val KEY_GT_POSITION = "gt_position"
        const val KEY_GT_DURATION = "gt_duration"
        const val KEY_GT_VIBRATE = "gt_vibrate"
        const val KEY_GT_SOUND = "gt_sound"
        const val KEY_GT_INTENSITY = "gt_intensity"
        const val KEY_GT_REDUCED_MOTION = "gt_reduced_motion"
        const val KEY_GT_DISPLAY_SCOPE = "gt_display_scope"
        const val KEY_GT_ALLOWED_PACKAGES = "gt_allowed_packages"
        const val DEFAULT_WS_BASE = "wss://secretplay-relay.jhadi1668.workers.dev"

        const val CHANNEL_ID = "cyber_circuit_energy_channel"
        const val ALERT_CHANNEL_ID = "cyber_circuit_bonus_channel"
        const val NOTIFICATION_ID = 2009
        const val ACTION_START = "ACTION_START_STANDBY"
        const val ACTION_STOP = "ACTION_STOP_STANDBY"

        private val staticReactionClient: OkHttpClient by lazy {
            OkHttpClient.Builder()
                .connectTimeout(15, TimeUnit.SECONDS)
                .build()
        }

        fun sendReactionToPeerStatic(
            context: Context,
            targetDeviceId: String,
            reactionType: String
        ) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val myDeviceId = prefs.getString(KEY_DEVICE_ID, "") ?: ""
                val wsBase = (prefs.getString(KEY_WS_BASE, DEFAULT_WS_BASE) ?: DEFAULT_WS_BASE).trimEnd('/')
                if (myDeviceId.isEmpty() || targetDeviceId.isEmpty()) return

                val httpBase = wsBase
                    .replaceFirst("wss://", "https://")
                    .replaceFirst("ws://", "http://")
                    .trimEnd('/')

                val title = when (reactionType) {
                    "mega_heart" -> "شوک تپش قلب زنده!"
                    "spark" -> "جرقه طلایی و ستاره"
                    "bolt" -> "موج انرژی سایبری!"
                    "hug" -> "بغل مجازی گرم!"
                    "status_free" -> "🟢 الان آزادم، بیا چت!"
                    "status_soon" -> "⏳ چند دقیقه دیگه میام پیشت"
                    "status_busy" -> "🔴 فعلاً پیش جمع‌ام (سر فرصت پیام میدم)"
                    else -> "ارسال عشق و قلب نئونی"
                }

                val payload = JSONObject().apply {
                    put("recipientDeviceId", targetDeviceId)
                    put("senderDeviceId", myDeviceId)
                    put("eventType", "reaction_burst")
                    put("reactionType", reactionType)
                    put("title", title)
                    put("body", title)
                }

                val mediaType = "application/json; charset=utf-8".toMediaType()
                val req = Request.Builder()
                    .url("$httpBase/inbox/push")
                    .post(payload.toString().toRequestBody(mediaType))
                    .build()

                staticReactionClient.newCall(req).enqueue(object : Callback {
                    override fun onFailure(call: Call, e: IOException) {}
                    override fun onResponse(call: Call, response: Response) {
                        response.close()
                    }
                })
            } catch (_: Exception) {}
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var okHttpClient: OkHttpClient? = null
    private var inboxSocket: WebSocket? = null
    private var isStopped = false
    private var reconnectAttempt = 0
    private val seenEventIds = LinkedHashSet<String>()

    private val reconnectRunnable = Runnable {
        if (!isStopped) {
            connectInboxSocket()
        }
    }

    private val heartbeatPingRunnable = object : Runnable {
        override fun run() {
            if (isStopped) return
            try {
                val pingJson = JSONObject().apply {
                    put("type", "ping")
                    put("version", 1)
                    put("timestamp", System.currentTimeMillis())
                }
                inboxSocket?.send(pingJson.toString())
            } catch (_: Exception) {}
            mainHandler.postDelayed(this, 25_000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannels()
        okHttpClient = OkHttpClient.Builder()
            .pingInterval(20, TimeUnit.SECONDS)
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(0, TimeUnit.SECONDS)
            .build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                isStopped = true
                mainHandler.removeCallbacks(reconnectRunnable)
                mainHandler.removeCallbacks(heartbeatPingRunnable)
                inboxSocket?.close(1000, "Stopped")
                inboxSocket = null
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                isStopped = false
                startForeground(NOTIFICATION_ID, buildDisguisedServiceNotification())
                connectInboxSocket()
            }
        }
        return START_STICKY
    }

    private fun connectInboxSocket() {
        if (isStopped) return
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val deviceId = prefs.getString(KEY_DEVICE_ID, "") ?: ""
        val wsBase = (prefs.getString(KEY_WS_BASE, DEFAULT_WS_BASE) ?: DEFAULT_WS_BASE).trimEnd('/')
        if (deviceId.isEmpty()) return

        mainHandler.removeCallbacks(heartbeatPingRunnable)
        inboxSocket?.cancel()
        val url = "$wsBase/inbox-ws?deviceId=$deviceId"
        val request = Request.Builder().url(url).build()
        inboxSocket = okHttpClient?.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                reconnectAttempt = 0
                mainHandler.removeCallbacks(heartbeatPingRunnable)
                mainHandler.postDelayed(heartbeatPingRunnable, 25_000L)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                try {
                    val obj = JSONObject(text)
                    if (obj.optString("type") == "inbox_event") {
                        val eventId = obj.optString("eventId")
                        if (eventId.isNotEmpty()) {
                            try {
                                val ack = JSONObject().apply {
                                    put("type", "inbox_ack")
                                    put("eventId", eventId)
                                }
                                webSocket.send(ack.toString())
                            } catch (_: Exception) {}
                        }
                        handleInboxEvent(obj)
                    }
                } catch (_: Exception) {}
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                mainHandler.removeCallbacks(heartbeatPingRunnable)
                scheduleReconnect()
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                mainHandler.removeCallbacks(heartbeatPingRunnable)
                scheduleReconnect()
            }
        })
    }

    private fun scheduleReconnect() {
        if (isStopped) return
        val delayMs = when (reconnectAttempt) {
            0 -> 2000L
            1 -> 4000L
            2 -> 8000L
            else -> 15000L
        }
        reconnectAttempt++
        mainHandler.removeCallbacks(reconnectRunnable)
        mainHandler.postDelayed(reconnectRunnable, delayMs)
    }

    private fun handleInboxEvent(obj: JSONObject) {
        val eventId = obj.optString("eventId")
        if (eventId.isNotEmpty()) {
            synchronized(seenEventIds) {
                if (seenEventIds.contains(eventId)) return
                if (seenEventIds.size >= 120) {
                    val first = seenEventIds.iterator().next()
                    seenEventIds.remove(first)
                }
                seenEventIds.add(eventId)
            }
        }

        // When SecretPlay itself is actively open on screen, Flutter's in-app Ghost Touch
        // overlay renders the live animation directly — avoid duplicate native popups!
        if (MainActivity.isAppInForeground) {
            return
        }

        val eventType = obj.optString("eventType", "new_msg")
        when (eventType) {
            "heartbeat_pulse" -> {
                vibratePattern(longArrayOf(0, 90, 80, 150, 260, 90, 80, 150))
                playChimeIfEnabled("mega_heart")
                wakeScreenBriefly(3500L)
                val shownOverlay = NativeOverlayRenderer.showFloatingHeartbeat(this)
                if (!shownOverlay) {
                    val popupIntent = HologramPopupActivity.buildHeartbeatIntent(this)
                    val locked = NativeOverlayRenderer.isDeviceLockedOrScreenOff(this)
                    if (locked) {
                        try {
                            startActivity(popupIntent)
                        } catch (_: Exception) {}
                    }
                    postHologramAlertNotification(
                        id = 3011,
                        title = "❤️ تپش قلب زنده • Ghost Touch",
                        body = "برای مشاهده هولوگرام تپش قلب ضربه بزنید",
                        targetIntent = popupIntent,
                        fullScreen = locked,
                        previewBitmap = null
                    )
                }
            }
            "reaction_burst" -> {
                val reactionType = obj.optString("reactionType", "heart")
                val title = obj.optString("title", "⚡ FARHA")
                vibratePattern(longArrayOf(0, 80, 70, 140))
                playChimeIfEnabled(reactionType)
                wakeScreenBriefly(3500L)
                val shownOverlay = NativeOverlayRenderer.showFloatingReactionBurst(this, reactionType)
                if (!shownOverlay) {
                    val popupIntent = HologramPopupActivity.buildReactionIntent(this, reactionType)
                    val locked = NativeOverlayRenderer.isDeviceLockedOrScreenOff(this)
                    if (locked) {
                        try {
                            startActivity(popupIntent)
                        } catch (_: Exception) {}
                    }
                    postHologramAlertNotification(
                        id = 3013,
                        title = "✨ واکنش هولوگرام • Ghost Touch",
                        body = if (title.isNotEmpty()) title else "واکنش ویژه دریافت شد — ضربه برای نمایش",
                        targetIntent = popupIntent,
                        fullScreen = locked,
                        previewBitmap = null
                    )
                }
            }
            "stealth_ping" -> {
                vibratePattern(longArrayOf(0, 110, 80, 110, 260, 220))
                wakeScreenBriefly(3000L)
                NativeOverlayRenderer.showFloatingStealthBanner(
                    this,
                    "🎮 FARHA",
                    "جایزه الماس روزانه شما آماده است! 💎"
                )
                postDisguisedHeadsUp(
                    id = 3009,
                    title = "🎮 FARHA",
                    body = "جایزه روزانه شما آماده است! 💎",
                    fullScreen = false
                )
            }
            "flash_hologram" -> {
                val senderDeviceId = obj.optString("senderDeviceId")
                val emoji = obj.optString("emoji")
                val title = obj.optString("title")
                val body = obj.optString("body")
                val mediaBase64 = obj.optString("mediaBase64")
                val colorHex = obj.optString("colorHex", "#FF3D9A")
                val hologramStyle = obj.optString("hologramStyle", "holographicCard")
                val cardDataJson = obj.optString("cardDataJson")
                var cloakMode = "open"
                var vibePattern = "heartbeat"
                var decoyTitle = "⚡ FARHA • همگام‌سازی انرژی مرحله"
                if (cardDataJson.isNotEmpty()) {
                    try {
                        val metaObj = JSONObject(cardDataJson)
                        val cm = metaObj.optString("cloakMode", "")
                        if (cm.isNotEmpty()) cloakMode = cm
                        val vp = metaObj.optString("vibePattern", "")
                        if (vp.isNotEmpty()) vibePattern = vp
                        val dt = metaObj.optString("decoyTitle", "")
                        if (dt.isNotEmpty()) decoyTitle = dt
                    } catch (_: Exception) {}
                }
                val defaultDur = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .getInt(KEY_GT_DURATION, 7)
                val vanishSec = obj.optInt("flashSeconds", defaultDur)

                wakeScreenBriefly(6500L)
                val timings = when (vibePattern) {
                    "morseLove", "morse" -> longArrayOf(0, 70, 60, 70, 90, 220, 90, 70)
                    "softWave" -> longArrayOf(0, 55, 120, 55)
                    "doubleShock" -> longArrayOf(0, 180, 70, 240, 90, 180)
                    "silent" -> LongArray(0)
                    else -> longArrayOf(0, 140, 70, 220)
                }
                if (timings.isNotEmpty()) {
                    vibratePattern(timings)
                }
                if (vibePattern != "silent") {
                    playChimeIfEnabled("entrance")
                }
                val shownOverlay = NativeOverlayRenderer.showFloatingHologram(
                    context = this,
                    emoji = emoji,
                    title = title,
                    body = body,
                    pngBase64 = mediaBase64,
                    colorHex = colorHex,
                    vanishSec = vanishSec,
                    hologramStyle = hologramStyle,
                    senderDeviceId = senderDeviceId,
                    cardDataJson = cardDataJson,
                    onSendReaction = { key ->
                        if (senderDeviceId.isNotEmpty()) {
                            sendReactionToPeerStatic(this, senderDeviceId, key)
                        }
                    }
                )
                if (!shownOverlay) {
                    val popupIntent = HologramPopupActivity.buildHologramIntent(
                        context = this,
                        emoji = emoji,
                        title = title,
                        body = body,
                        pngBase64 = mediaBase64,
                        colorHex = colorHex,
                        vanishSec = vanishSec,
                        hologramStyle = hologramStyle,
                        senderDeviceId = senderDeviceId,
                        cardDataJson = cardDataJson
                    )
                    val locked = NativeOverlayRenderer.isDeviceLockedOrScreenOff(this)
                    if (locked) {
                        try {
                            startActivity(popupIntent)
                        } catch (_: Exception) {}
                    }
                    val isCloaked = cloakMode != "open"
                    val previewBmp = if (isCloaked) null else decodeCompactPreviewBitmap(mediaBase64)
                    val notifTitle = if (isCloaked) {
                        decoyTitle
                    } else {
                        when {
                            title.isNotEmpty() -> title
                            emoji.isNotEmpty() -> "$emoji هولوگرام زنده"
                            else -> "⚡ FARHA • هولوگرام زنده"
                        }
                    }
                    val notifBody = if (isCloaked) {
                        "برای همگام‌سازی ضربه بزنید ⚡"
                    } else {
                        when {
                            body.isNotEmpty() -> body
                            else -> "ضربه بزنید تا هولوگرام روی صفحه باز شود ✨"
                        }
                    }
                    postHologramAlertNotification(
                        id = 3001,
                        title = notifTitle,
                        body = notifBody,
                        targetIntent = popupIntent,
                        fullScreen = locked,
                        previewBitmap = previewBmp
                    )
                }
            }
            "incoming_call" -> {
                wakeScreenBriefly(7000L)
                vibratePattern(longArrayOf(0, 350, 200, 350, 200, 350))
                postDisguisedHeadsUp(
                    id = 3012,
                    title = "⚡ FARHA Live",
                    body = "چالش دو نفره زنده در حال شروع است! 🎯",
                    fullScreen = true
                )
            }
            else -> {
                vibratePattern(longArrayOf(0, 80, 60, 80))
                postDisguisedHeadsUp(
                    id = 3010,
                    title = "🎮 FARHA",
                    body = "یک مرحله جدید باز شد! بزن بریم 🎯",
                    fullScreen = false
                )
            }
        }
    }

    private fun wakeScreenBriefly(durationMs: Long) {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            @Suppress("DEPRECATION")
            val wl = pm.newWakeLock(
                PowerManager.FULL_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                "secretplay:inbox_wakeup"
            )
            wl.acquire(durationMs)
        } catch (_: Exception) {}
    }

    private fun vibratePattern(timings: LongArray) {
        try {
            val vibrateEnabled = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(KEY_GT_VIBRATE, true)
            if (!vibrateEnabled) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator.vibrate(VibrationEffect.createWaveform(timings, -1))
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    v.vibrate(VibrationEffect.createWaveform(timings, -1))
                } else {
                    @Suppress("DEPRECATION")
                    v.vibrate(timings, -1)
                }
            }
        } catch (_: Exception) {}
    }

    private fun playChimeIfEnabled(style: String = "default") {
        try {
            val soundEnabled = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .getBoolean(KEY_GT_SOUND, true)
            if (!soundEnabled) return
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (am.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
            val tone = when (style) {
                "mega_heart", "heart" -> ToneGenerator.TONE_PROP_BEEP2
                "bolt" -> ToneGenerator.TONE_PROP_ACK
                "spark" -> ToneGenerator.TONE_PROP_PROMPT
                else -> ToneGenerator.TONE_PROP_BEEP
            }
            val tg = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 55)
            tg.startTone(tone, 140)
            mainHandler.postDelayed({
                try {
                    tg.release()
                } catch (_: Exception) {}
            }, 240L)
        } catch (_: Exception) {}
    }

    private fun decodeCompactPreviewBitmap(mediaBase64: String): Bitmap? {
        if (mediaBase64.isEmpty()) return null
        return try {
            val bytes = Base64.decode(mediaBase64, Base64.DEFAULT)
            val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
            val maxDim = 320
            if (raw.width <= maxDim && raw.height <= maxDim) {
                raw
            } else {
                val ratio = minOf(maxDim.toFloat() / raw.width, maxDim.toFloat() / raw.height)
                val w = (raw.width * ratio).toInt().coerceAtLeast(1)
                val h = (raw.height * ratio).toInt().coerceAtLeast(1)
                Bitmap.createScaledBitmap(raw, w, h, true)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun postHologramAlertNotification(
        id: Int,
        title: String,
        body: String,
        targetIntent: Intent,
        fullScreen: Boolean,
        previewBitmap: Bitmap?
    ) {
        try {
            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pi = PendingIntent.getActivity(this, id, targetIntent, pendingFlags)

            val builder = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.star_big_on)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(pi)

            if (previewBitmap != null) {
                builder.setLargeIcon(previewBitmap)
                builder.setStyle(
                    NotificationCompat.BigPictureStyle()
                        .bigPicture(previewBitmap)
                        .setSummaryText(body)
                )
            }

            if (fullScreen) {
                builder.setCategory(NotificationCompat.CATEGORY_CALL)
                builder.setFullScreenIntent(pi, true)
            }

            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(id, builder.build())
        } catch (_: Exception) {}
    }

    private fun postDisguisedHeadsUp(id: Int, title: String, body: String, fullScreen: Boolean) {
        try {
            val openIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra(MainActivity.EXTRA_FORCE_GAME_COVER, true)
            }
            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val pi = PendingIntent.getActivity(this, id, openIntent, pendingFlags)

            val builder = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
                .setSmallIcon(android.R.drawable.star_big_on)
                .setContentTitle(title)
                .setContentText(body)
                .setPriority(NotificationCompat.PRIORITY_MAX)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .setContentIntent(pi)

            if (fullScreen) {
                builder.setCategory(NotificationCompat.CATEGORY_CALL)
                builder.setFullScreenIntent(pi, true)
            }

            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.notify(id, builder.build())
        } catch (_: Exception) {}
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val standbyChannel = NotificationChannel(
                CHANNEL_ID,
                "FARHA Energy Sync",
                NotificationManager.IMPORTANCE_MIN
            ).apply {
                description = "Background puzzle energy recharge status"
                setShowBadge(false)
            }
            val alertChannel = NotificationChannel(
                ALERT_CHANNEL_ID,
                "FARHA Daily Rewards",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Daily bonus and live challenge alerts"
                enableVibration(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(standbyChannel)
            manager.createNotificationChannel(alertChannel)
        }
    }

    private fun buildDisguisedServiceNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_FORCE_GAME_COVER, true)
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(this, 2009, openIntent, pendingFlags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("FARHA")
            .setContentText("انرژی مراحل بازی در حال شارژ...")
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setOngoing(true)
            .setSilent(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_MIN)
            .setContentIntent(pi)
            .build()
    }

    override fun onDestroy() {
        isStopped = true
        mainHandler.removeCallbacks(reconnectRunnable)
        mainHandler.removeCallbacks(heartbeatPingRunnable)
        inboxSocket?.close(1000, "Destroyed")
        inboxSocket = null
        okHttpClient?.dispatcher?.executorService?.shutdown()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
