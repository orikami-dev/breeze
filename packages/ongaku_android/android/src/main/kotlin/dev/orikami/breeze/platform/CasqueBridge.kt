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

import android.Manifest
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.media.session.PlaybackState
import android.os.Build
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Breeze 2.5 « Appareils audio » (lib/ongaku/casque/), on its own channel
 * `ongaku_android/casque`:
 *
 * - what the phone's audio does now (a call, another app's music), asked
 *   before anything starts by itself. No permission needed;
 * - « Même si Breeze est fermé »: [CasqueConnectReceiver] is off in the
 *   manifest and turned on only while the user wants it. A Bluetooth audio
 *   connection then starts the player in the background, and the Dart side
 *   decides what to play from the output it sees.
 */
object CasqueBridge : MethodChannel.MethodCallHandler {
    private const val CHANNEL = "ongaku_android/casque"

    /** A connection older than this no longer explains the app's start. */
    private const val WAKE_MAX_AGE_MS = 30_000L

    @Volatile
    private var app: Context? = null

    @Volatile
    private var channel: MethodChannel? = null

    /** When a Bluetooth connection started the player (elapsed realtime). */
    @Volatile
    private var wakeAt = 0L

    /** The app's Dart side runs: it sees a new output by itself. */
    val engineAttached: Boolean get() = channel != null

    fun attach(context: Context, messenger: BinaryMessenger) {
        app = context.applicationContext
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    fun noteWake() {
        wakeAt = SystemClock.elapsedRealtime()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = app ?: return result.error("casque", "detached", null)
        try {
            when (call.method) {
                "audioStatus" -> {
                    val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
                    result.success(
                        mapOf("mode" to audio.mode, "musicActive" to audio.isMusicActive),
                    )
                }
                "takeWake" -> {
                    val at = wakeAt
                    wakeAt = 0L
                    result.success(
                        CasqueLogic.wakeIsFresh(at, SystemClock.elapsedRealtime(), WAKE_MAX_AGE_MS),
                    )
                }
                "setBackgroundConnect" -> result.success(
                    setReceiver(context, call.argument<Boolean>("enabled") == true),
                )
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("casque", error.message, null)
        }
    }

    /** Android 12 and later: « Appareils à proximité » is granted. */
    private fun bluetoothAllowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < 31 ||
            context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    /** Turns the receiver on or off; returns whether it is on. */
    private fun setReceiver(context: Context, wanted: Boolean): Boolean {
        val enabled = wanted && bluetoothAllowed(context)
        context.packageManager.setComponentEnabledSetting(
            ComponentName(context, CasqueConnectReceiver::class.java),
            if (enabled) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                // The manifest's own state: off.
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
            },
            PackageManager.DONT_KILL_APP,
        )
        return enabled
    }
}

/** The parts with no Android in them. */
object CasqueLogic {
    /** `BluetoothProfile.STATE_CONNECTED`. */
    fun isConnected(state: Int): Boolean = state == 2

    fun wakeIsFresh(at: Long, now: Long, maxAgeMs: Long): Boolean =
        at != 0L && now >= at && now - at <= maxAgeMs
}

/**
 * A Bluetooth audio device (A2DP) connected. Android delivers this
 * broadcast to manifest receivers (one of the documented exceptions to the
 * implicit broadcast limits), only from the system (protected broadcast),
 * and since Android 12 only to apps holding BLUETOOTH_CONNECT. Receiving
 * it is also one of the documented cases where an app in the background
 * may start its foreground service for a few seconds, which the player
 * needs to play.
 *
 * Off in the manifest; [CasqueBridge] turns it on when the user turns
 * « Même si Breeze est fermé » on. It reads nothing about the device: it
 * only wakes the player, which looks at its audio output as it always does.
 */
class CasqueConnectReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ACTION) return
        if (!CasqueLogic.isConnected(intent.getIntExtra(BluetoothProfile.EXTRA_STATE, -1))) return
        // The app runs: it sees the new output itself.
        if (CasqueBridge.engineAttached) return
        CasqueBridge.noteWake()
        CasqueWake.start(context.applicationContext)
    }

    companion object {
        const val ACTION = "android.bluetooth.a2dp.profile.action.CONNECTION_STATE_CHANGED"
    }
}

/**
 * Starts the player without showing the app, by connecting to its media
 * session's browser service like the widgets do ([MediaCommands]); stays
 * connected while a song may be loading, so the idle service is not
 * destroyed before it plays.
 */
object CasqueWake {
    private const val AUDIO_SERVICE = "com.ryanheise.audioservice.AudioService"
    private const val KEEP_BOUND_MS = 30_000L
    private const val AFTER_PLAYING_MS = 2_500L

    private var running: Connection? = null

    fun start(context: Context) {
        NowPlayingStore.main.post {
            if (running != null) return@post
            running = Connection(context).also { it.connect() }
        }
    }

    private class Connection(private val context: Context) : MediaBrowser.ConnectionCallback() {
        private val main = NowPlayingStore.main
        private var browser: MediaBrowser? = null
        private var controller: MediaController? = null
        private var done = false

        private val stateCallback = object : MediaController.Callback() {
            override fun onPlaybackStateChanged(state: PlaybackState?) {
                // Playing: the service is in the foreground and stays without us.
                if (state?.state == PlaybackState.STATE_PLAYING) {
                    main.postDelayed({ finish() }, AFTER_PLAYING_MS)
                }
            }
        }

        fun connect() {
            try {
                val component = ComponentName(context.packageName, AUDIO_SERVICE)
                browser = MediaBrowser(context, component, this, null).also { it.connect() }
                main.postDelayed({ finish() }, KEEP_BOUND_MS)
            } catch (_: Exception) {
                finish()
            }
        }

        override fun onConnected() {
            val connected = browser ?: return finish()
            try {
                controller = MediaController(context, connected.sessionToken).also {
                    it.registerCallback(stateCallback, main)
                }
            } catch (_: Exception) {
                finish()
            }
        }

        override fun onConnectionFailed() = finish()

        override fun onConnectionSuspended() = finish()

        private fun finish() {
            if (done) return
            done = true
            if (running === this) running = null
            try {
                controller?.unregisterCallback(stateCallback)
            } catch (_: Exception) {
            }
            try {
                browser?.disconnect()
            } catch (_: Exception) {
            }
        }
    }
}
