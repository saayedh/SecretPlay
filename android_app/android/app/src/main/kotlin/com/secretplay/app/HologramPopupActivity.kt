package com.secretplay.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import java.io.File
import java.util.UUID

/**
 * Zero-Permission Translucent Hologram Pop-Up & Lock-Screen Activity.
 *
 * Displays live animated Ghost Touch stickers, holographic cards, drawings,
 * heartbeats, and reaction bursts directly over the Lock Screen (via setShowWhenLocked /
 * setTurnScreenOn / Full-Screen Intent) or as a translucent floating dialog when
 * tapped from a Heads-Up notification — WITHOUT requiring blanket SYSTEM_ALERT_WINDOW
 * ("Display over all apps") permission!
 */
class HologramPopupActivity : Activity() {

    companion object {
        const val EXTRA_MODE = "holo_mode" // "hologram" | "heartbeat" | "reaction"
        const val EXTRA_REACTION_TYPE = "holo_reaction_type"
        const val EXTRA_EMOJI = "holo_emoji"
        const val EXTRA_TITLE = "holo_title"
        const val EXTRA_BODY = "holo_body"
        const val EXTRA_PAYLOAD_KEY = "holo_payload_key"
        const val EXTRA_COLOR_HEX = "holo_color_hex"
        const val EXTRA_VANISH_SEC = "holo_vanish_sec"
        const val EXTRA_STYLE = "holo_style"
        const val EXTRA_SENDER_ID = "holo_sender_id"
        const val EXTRA_CARD_JSON = "holo_card_json"

        private val memoryMediaCache = object : LinkedHashMap<String, String>(12, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, String>?): Boolean {
                return size > 10
            }
        }

        /**
         * Stores large Base64 artwork in RAM + short-lived cache file so Intent/PendingIntent
         * extras remain tiny (<2 KB) and NEVER trigger TransactionTooLargeException.
         */
        fun stashMediaPayload(context: Context, pngBase64: String): String {
            if (pngBase64.isEmpty()) return ""
            val key = UUID.randomUUID().toString().replace("-", "").take(16)
            synchronized(memoryMediaCache) {
                memoryMediaCache[key] = pngBase64
            }
            try {
                pruneStalePayloadFiles(context)
                File(context.cacheDir, "sp_holo_$key.dat").writeText(pngBase64, Charsets.UTF_8)
            } catch (_: Exception) {}
            return key
        }

        fun consumeMediaPayload(context: Context, key: String): String {
            if (key.isEmpty()) return ""
            val fromRam = synchronized(memoryMediaCache) {
                memoryMediaCache[key]
            }
            if (!fromRam.isNullOrEmpty()) {
                return fromRam
            }
            return try {
                val f = File(context.cacheDir, "sp_holo_$key.dat")
                if (f.exists()) f.readText(Charsets.UTF_8) else ""
            } catch (_: Exception) {
                ""
            }
        }

        fun deleteMediaPayload(context: Context, key: String) {
            if (key.isEmpty()) return
            synchronized(memoryMediaCache) {
                memoryMediaCache.remove(key)
            }
            try {
                val f = File(context.cacheDir, "sp_holo_$key.dat")
                if (f.exists()) f.delete()
            } catch (_: Exception) {}
        }

        private fun pruneStalePayloadFiles(context: Context) {
            try {
                val cutoff = System.currentTimeMillis() - 15 * 60 * 1000L
                context.cacheDir.listFiles()?.forEach { f ->
                    if (f.name.startsWith("sp_holo_") && f.lastModified() < cutoff) {
                        f.delete()
                    }
                }
            } catch (_: Exception) {}
        }

        fun buildHologramIntent(
            context: Context,
            emoji: String,
            title: String,
            body: String,
            pngBase64: String,
            colorHex: String,
            vanishSec: Int,
            hologramStyle: String,
            senderDeviceId: String,
            cardDataJson: String
        ): Intent {
            val payloadKey = stashMediaPayload(context, pngBase64)
            return Intent(context, HologramPopupActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_NO_USER_ACTION
                putExtra(EXTRA_MODE, "hologram")
                putExtra(EXTRA_EMOJI, emoji)
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_BODY, body)
                putExtra(EXTRA_PAYLOAD_KEY, payloadKey)
                putExtra(EXTRA_COLOR_HEX, colorHex)
                putExtra(EXTRA_VANISH_SEC, vanishSec)
                putExtra(EXTRA_STYLE, hologramStyle)
                putExtra(EXTRA_SENDER_ID, senderDeviceId)
                putExtra(EXTRA_CARD_JSON, cardDataJson)
            }
        }

        fun buildHeartbeatIntent(context: Context): Intent {
            return Intent(context, HologramPopupActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_NO_USER_ACTION
                putExtra(EXTRA_MODE, "heartbeat")
            }
        }

        fun buildReactionIntent(context: Context, reactionType: String): Intent {
            return Intent(context, HologramPopupActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_NO_USER_ACTION
                putExtra(EXTRA_MODE, "reaction")
                putExtra(EXTRA_REACTION_TYPE, reactionType)
            }
        }
    }

    private var activePayloadKey: String = ""

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyLockScreenAndSecurityFlags()
        renderFromIntent(intent)
    }

    override fun onNewIntent(newIntent: Intent?) {
        super.onNewIntent(newIntent)
        if (newIntent != null) {
            setIntent(newIntent)
            renderFromIntent(newIntent)
        }
    }

    private fun applyLockScreenAndSecurityFlags() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        window.addFlags(
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_SECURE
        )
    }

    private fun closeGracefully() {
        if (activePayloadKey.isNotEmpty()) {
            deleteMediaPayload(this, activePayloadKey)
            activePayloadKey = ""
        }
        if (!isFinishing) {
            finish()
            @Suppress("DEPRECATION")
            overridePendingTransition(0, 0)
        }
    }

    private fun renderFromIntent(srcIntent: Intent?) {
        val i = srcIntent ?: run {
            closeGracefully()
            return
        }

        if (activePayloadKey.isNotEmpty()) {
            deleteMediaPayload(this, activePayloadKey)
            activePayloadKey = ""
        }

        val rootBackdrop = FrameLayout(this).apply {
            setBackgroundColor(Color.parseColor("#38060812"))
            isClickable = true
            isFocusable = true
            setOnClickListener {
                closeGracefully()
            }
        }

        val mode = i.getStringExtra(EXTRA_MODE) ?: "hologram"
        val builtPair: Pair<View, Pair<Int, Int>> = when (mode) {
            "heartbeat" -> {
                NativeOverlayRenderer.buildHeartbeatContentView(this) {
                    closeGracefully()
                }
            }
            "reaction" -> {
                val rType = i.getStringExtra(EXTRA_REACTION_TYPE) ?: "heart"
                if (rType == "heart" || rType == "mega_heart") {
                    NativeOverlayRenderer.buildHeartbeatContentView(this) {
                        closeGracefully()
                    }
                } else {
                    NativeOverlayRenderer.buildReactionBurstContentView(this, rType) {
                        closeGracefully()
                    }
                }
            }
            else -> {
                val payloadKey = i.getStringExtra(EXTRA_PAYLOAD_KEY) ?: ""
                activePayloadKey = payloadKey
                val pngBase64 = consumeMediaPayload(this, payloadKey)
                val senderId = i.getStringExtra(EXTRA_SENDER_ID) ?: ""
                NativeOverlayRenderer.buildHologramContentView(
                    context = this,
                    emoji = i.getStringExtra(EXTRA_EMOJI) ?: "",
                    title = i.getStringExtra(EXTRA_TITLE) ?: "",
                    body = i.getStringExtra(EXTRA_BODY) ?: "",
                    pngBase64 = pngBase64,
                    colorHex = i.getStringExtra(EXTRA_COLOR_HEX) ?: "#FF3D9A",
                    vanishSec = i.getIntExtra(EXTRA_VANISH_SEC, 7),
                    hologramStyle = i.getStringExtra(EXTRA_STYLE) ?: "holographicCard",
                    senderDeviceId = senderId,
                    cardDataJson = i.getStringExtra(EXTRA_CARD_JSON) ?: "",
                    onSendReaction = { key ->
                        if (senderId.isNotEmpty()) {
                            StealthStandbyService.sendReactionToPeerStatic(this, senderId, key)
                        }
                    },
                    onDismissRequest = {
                        closeGracefully()
                    }
                )
            }
        }

        val (cardView, gravAndOffset) = builtPair
        val (gravity, yOffset) = gravAndOffset
        val lp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            this.gravity = gravity
            val padH = (20 * resources.displayMetrics.density).toInt()
            leftMargin = padH
            rightMargin = padH
            if ((gravity and Gravity.TOP) == Gravity.TOP) {
                topMargin = yOffset
            } else if ((gravity and Gravity.BOTTOM) == Gravity.BOTTOM) {
                bottomMargin = yOffset
            }
        }
        // Prevent clicks inside card from propagating to rootBackdrop dismiss listener
        if (!cardView.hasOnClickListeners()) {
            cardView.setOnClickListener {}
        }
        rootBackdrop.addView(cardView, lp)
        setContentView(rootBackdrop)
    }

    override fun onDestroy() {
        if (activePayloadKey.isNotEmpty()) {
            deleteMediaPayload(this, activePayloadKey)
            activePayloadKey = ""
        }
        super.onDestroy()
    }
}
