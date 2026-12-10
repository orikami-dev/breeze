/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.platform

import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.browse.MediaBrowser
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.UserManager

/**
 * Breeze 2.5 « Réveil »: the alarm while it rings. A foreground service
 * (media playback) started by the alarm's broadcast, which Android allows
 * from the background for alarm clocks.
 *
 * It owns the ring from start to end: the notification, the alarm volume,
 * the 10 minutes after which an alarm nobody stops is over, « Arrêter »
 * and « Répéter ». Who makes the sound:
 *
 *  - the app (Dart, through Musify's player) when the chosen music needs
 *    it (streaming, a radio) or when music already plays: the service
 *    asks, starts the app's engine when it is not running (the same way
 *    Android Auto does, with no screen), and gives it 15 seconds;
 *  - else, or as soon as the app fails or goes quiet, the alarm's own
 *    player (ReveilRinger): downloads, then Android's alarm sound.
 *
 * So the alarm always rings: the app is only ever asked for better music.
 */
class ReveilRingService : Service() {
    companion object {
        @Volatile
        var instance: ReveilRingService? = null
            private set

        /** The alarm that rings, as the app's pages read it. */
        fun state(): Map<String, Any?>? = instance?.stateMap()

        fun start(context: Context, id: Int, snoozed: Boolean, preview: Boolean) {
            val intent = Intent(context, ReveilRingService::class.java)
                .setAction(ReveilScheduler.ACTION_FIRE)
                .putExtra(ReveilScheduler.EXTRA_ID, id)
                .putExtra(ReveilScheduler.EXTRA_SNOOZED, snoozed)
                .putExtra(ReveilScheduler.EXTRA_PREVIEW, preview)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var alarm: ReveilAlarm? = null
    private var preview = false
    private var startedAt = 0L
    private var phase = ReveilPhase.WAIT
    private var deadline = 0L
    private var lastBeat = 0L
    private var title = ""
    private var artist = ""
    private var ringer: ReveilRinger? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var browser: MediaBrowser? = null

    private val tick = object : Runnable {
        override fun run() {
            onTick()
            handler.postDelayed(this, 2000)
        }
    }

    private val timeout = Runnable { stop("timeout") }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        // Killed while ringing: nothing stays raised.
        if (alarm != null) {
            ringer?.stop()
            ReveilRinger.restoreStream(this)
            ReveilChannel.ringEnded(alarm?.id ?: 0, "stop")
            alarm = null
        }
        handler.removeCallbacksAndMessages(null)
        releaseWakeLock()
        disconnectApp()
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getIntExtra(ReveilScheduler.EXTRA_ID, 0) ?: 0
        val current = alarm
        if (current != null) {
            // Already ringing: a second alarm joins the first.
            foreground(current)
            return START_NOT_STICKY
        }
        val spec = ReveilStore.alarm(this, id)
        if (spec == null) {
            // Deleted since: nothing to ring, but the promise made to
            // Android (a notification within seconds) is kept.
            foreground(
                ReveilAlarm(id, false, 0, 0, 0, 0L, 0, 50, 0, "", false, emptyList()),
            )
            finish()
            return START_NOT_STICKY
        }
        preview = intent?.getBooleanExtra(ReveilScheduler.EXTRA_PREVIEW, false) ?: false
        begin(spec)
        return START_NOT_STICKY
    }

    private fun foreground(spec: ReveilAlarm) {
        val notification = ReveilNotifications.ringing(this, spec, songLine())
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    ReveilNotifications.RING_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(ReveilNotifications.RING_ID, notification)
            }
        } catch (_: Exception) {
            // Not allowed as a foreground service (no exact alarm access):
            // the service still rings for as long as Android lets it.
            ReveilNotifications.update(this, spec, songLine())
        }
    }

    private fun songLine(): String = when {
        title.isEmpty() -> ""
        artist.isEmpty() -> title
        else -> "$title · $artist"
    }

    private fun begin(spec: ReveilAlarm) {
        alarm = spec
        startedAt = System.currentTimeMillis()
        title = ""
        artist = ""
        foreground(spec)
        acquireWakeLock()
        ReveilRinger.raiseStream(this, spec.volume)
        ReveilChannel.ringStarted()
        handler.postDelayed(timeout, ReveilLogic.RING_LIMIT_MS)
        if (ReveilRinger.inCall(this)) {
            phase = ReveilPhase.HELD
        } else {
            startMusic(spec)
        }
        handler.postDelayed(tick, 2000)
    }

    private fun unlocked(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return true
        return try {
            (getSystemService(Context.USER_SERVICE) as? UserManager)?.isUserUnlocked ?: true
        } catch (_: Exception) {
            true
        }
    }

    private fun startMusic(spec: ReveilAlarm) {
        val now = System.currentTimeMillis()
        // Before the first unlock after a reboot the app's data is closed.
        if (!unlocked()) {
            startNative()
            return
        }
        phase = ReveilPhase.WAIT
        if (ReveilChannel.attached) {
            deadline = now + 2500
            ReveilChannel.askDart(stateMap()) { answer ->
                if (alarm?.id != spec.id) return@askDart
                when {
                    phase == ReveilPhase.NATIVE -> {
                        if (answer == "playing" || answer == "trying") ReveilChannel.tellDart("ringYield", null)
                    }
                    answer == "playing" -> {
                        phase = ReveilPhase.DART
                        lastBeat = System.currentTimeMillis()
                    }
                    answer == "trying" || (answer == null && spec.needsApp) -> {
                        phase = ReveilPhase.WAIT
                        deadline = System.currentTimeMillis() + ReveilLogic.DART_GRACE_MS
                    }
                    else -> startNative()
                }
            }
        } else if (spec.needsApp) {
            deadline = now + ReveilLogic.DART_GRACE_MS
            connectApp()
        } else {
            startNative()
        }
    }

    private fun onTick() {
        val spec = alarm ?: return
        val now = System.currentTimeMillis()
        if (phase == ReveilPhase.HELD) {
            if (!ReveilRinger.inCall(this)) startMusic(spec)
            return
        }
        if (ReveilLogic.mustTakeOver(phase, now, deadline, lastBeat)) {
            ReveilChannel.tellDart("ringYield", null)
            startNative()
        }
    }

    private fun startNative() {
        val spec = alarm ?: return
        if (phase == ReveilPhase.NATIVE && ringer != null) return
        phase = ReveilPhase.NATIVE
        val created = ReveilRinger(this, spec) { song, by ->
            title = song
            artist = by
            ReveilNotifications.update(this, spec, songLine())
            ReveilChannel.tellDart("ringUpdate", stateMap())
        }
        ringer = created
        created.start()
        ReveilChannel.tellDart("ringUpdate", stateMap())
    }

    /** The app says it plays [song]; the answer tells it to go on or not. */
    fun dartBeat(song: String, by: String): String {
        val spec = alarm ?: return "none"
        return when (phase) {
            ReveilPhase.NATIVE -> "yield"
            ReveilPhase.HELD -> "hold"
            ReveilPhase.WAIT, ReveilPhase.DART -> {
                phase = ReveilPhase.DART
                lastBeat = System.currentTimeMillis()
                if (song != title || by != artist) {
                    title = song
                    artist = by
                    ReveilNotifications.update(this, spec, songLine())
                }
                "ok"
            }
        }
    }

    /** The app cannot play: the alarm's own player rings at once. */
    fun dartFailed() {
        if (alarm == null) return
        if (phase == ReveilPhase.WAIT || phase == ReveilPhase.DART) startNative()
    }

    fun stateMap(): Map<String, Any?>? {
        val spec = alarm ?: return null
        return mapOf(
            "id" to spec.id,
            "hour" to spec.hour,
            "minute" to spec.minute,
            "label" to spec.label,
            "startedAt" to startedAt,
            "rampMs" to spec.rampSeconds * 1000,
            "snooze" to spec.snoozeMinutes,
            "needsApp" to spec.needsApp,
            "phase" to phase.name.lowercase(),
            "title" to title,
            "artist" to artist,
            "preview" to preview,
        )
    }

    /** [reason]: `stop`, `snooze` or `timeout`. */
    fun stop(reason: String) {
        val spec = alarm ?: return
        alarm = null
        handler.removeCallbacksAndMessages(null)
        ringer?.stop()
        ringer = null
        ReveilRinger.restoreStream(this)
        ReveilChannel.ringEnded(spec.id, reason)
        if (reason == "snooze" && spec.snoozeMinutes > 0) {
            ReveilScheduler.scheduleSnooze(
                this,
                spec.id,
                System.currentTimeMillis() + spec.snoozeMinutes * 60_000L,
            )
        }
        if (reason == "timeout" && !preview) {
            ReveilStore.addMissed(this, spec.id)
            ReveilNotifications.missed(this, spec)
        }
        finish()
    }

    private fun finish() {
        disconnectApp()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        ReveilNotifications.cancelRing(this)
        releaseWakeLock()
        stopSelf()
    }

    private fun acquireWakeLock() {
        try {
            val power = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return
            val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "breeze:reveil")
            lock.setReferenceCounted(false)
            lock.acquire(ReveilLogic.RING_LIMIT_MS + 60_000L)
            wakeLock = lock
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            wakeLock?.takeIf { it.isHeld }?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    /**
     * Starts the app's Dart side with no screen: connecting to Musify's
     * media service creates its engine and runs the app (what Android
     * Auto does). The app then asks which alarm rings and plays.
     */
    private fun connectApp() {
        try {
            val component = ComponentName(this, "com.ryanheise.audioservice.AudioService")
            val created = MediaBrowser(
                this,
                component,
                object : MediaBrowser.ConnectionCallback() {},
                null,
            )
            browser = created
            created.connect()
        } catch (_: Exception) {
            // No engine: the wait ends and the alarm's own player rings.
            deadline = System.currentTimeMillis()
        }
    }

    private fun disconnectApp() {
        try {
            browser?.disconnect()
        } catch (_: Exception) {
        }
        browser = null
    }
}
