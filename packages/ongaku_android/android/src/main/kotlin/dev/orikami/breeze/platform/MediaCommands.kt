/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.platform

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.media.session.PlaybackState

/** Buttons of the widgets and the tile. */
enum class MediaCommand(val action: String, val requestCode: Int) {
    PLAY_PAUSE("dev.orikami.breeze.platform.PLAY_PAUSE", 7101),
    NEXT("dev.orikami.breeze.platform.NEXT", 7102),
    PREVIOUS("dev.orikami.breeze.platform.PREVIOUS", 7103),
    LIKE("dev.orikami.breeze.platform.LIKE", 7104),
    ;

    companion object {
        fun from(action: String?): MediaCommand? = entries.firstOrNull { it.action == action }
    }
}

/** Receives the widget buttons (not exported: only our own PendingIntents). */
class MediaCommandReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val command = MediaCommand.from(intent.action) ?: return
        // Breeze 2.3: the app was closed (the widgets may still show the
        // song as playing): draw what is true now; the player sends the
        // rest once it runs.
        if (!NowPlayingStore.playerAlive) NowPlayingWidgets.updateAll(context)
        // Breeze 3.1: a command that may start a song puts the playback
        // service in the foreground first (PlaybackStart); now, while the
        // tap on the widget still allows it.
        val plays = NowPlayingStore.playerAlive && NowPlayingStore.load(context).playing
        if (command != MediaCommand.LIKE && !plays) {
            val outcome = PlaybackStart.before(
                context,
                PlaybackStartLogic.Entry.WIDGET,
                NowPlayingTileService.LAUNCH_PLAY,
            )
            // Refused: « Touchez pour lancer la lecture » is shown instead
            // of a play that Android would mute.
            if (outcome != PlaybackStartLogic.Action.PLAY && command == MediaCommand.PLAY_PAUSE) return
        }
        MediaCommands.send(context.applicationContext, command)
    }
}

/**
 * Sends a command to the player's media session (audio_service), as a
 * media controller connected through the session's browser service, like
 * Bluetooth buttons and the car do. Works whether the app is open or not:
 * connecting starts the service, which starts the player.
 */
object MediaCommands {
    /** audio_service's MediaBrowserService, declared in the app manifest. */
    private const val AUDIO_SERVICE = "com.ryanheise.audioservice.AudioService"

    /** The like button of the notification and the car (ongaku_notification.dart). */
    const val LIKE_ACTION = "ongakuStar"

    /** Longest wait for playback to start before letting the service go. */
    private const val KEEP_BOUND_MS = 20_000L
    private const val AFTER_COMMAND_MS = 2_500L

    fun pendingIntent(context: Context, command: MediaCommand): PendingIntent {
        val intent = Intent(context, MediaCommandReceiver::class.java).setAction(command.action)
        return PendingIntent.getBroadcast(
            context,
            command.requestCode,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    fun send(context: Context, command: MediaCommand) {
        val app = context.applicationContext
        NowPlayingStore.main.post { Connection(app, command).connect() }
    }

    private class Connection(
        private val context: Context,
        private val command: MediaCommand,
    ) : MediaBrowser.ConnectionCallback() {
        private val main = NowPlayingStore.main
        private var browser: MediaBrowser? = null
        private var controller: MediaController? = null
        private var done = false

        private val stateCallback = object : MediaController.Callback() {
            override fun onPlaybackStateChanged(state: PlaybackState?) {
                // Playing: the service is in the foreground and stays without us.
                if (state?.state == PlaybackState.STATE_PLAYING) finishLater(AFTER_COMMAND_MS)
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
                val session = MediaController(context, connected.sessionToken)
                controller = session
                if (apply(session)) {
                    // Stay bound while the song loads, or the idle service
                    // would be destroyed before it reaches the foreground.
                    session.registerCallback(stateCallback, main)
                } else {
                    finishLater(AFTER_COMMAND_MS)
                }
            } catch (_: Exception) {
                finish()
            }
        }

        override fun onConnectionFailed() = finish()

        override fun onConnectionSuspended() = finish()

        /** Sends the command; true when it starts playback. */
        private fun apply(session: MediaController): Boolean {
            val controls = session.transportControls
            when (command) {
                MediaCommand.PLAY_PAUSE -> {
                    val state = session.playbackState?.state
                    val busy = state == PlaybackState.STATE_PLAYING ||
                        state == PlaybackState.STATE_BUFFERING ||
                        state == PlaybackState.STATE_CONNECTING
                    if (busy) {
                        controls.pause()
                    } else {
                        controls.play()
                        return true
                    }
                }
                MediaCommand.NEXT -> controls.skipToNext()
                MediaCommand.PREVIOUS -> controls.skipToPrevious()
                MediaCommand.LIKE -> controls.sendCustomAction(LIKE_ACTION, null)
            }
            return false
        }

        private fun finishLater(delayMs: Long) {
            main.postDelayed({ finish() }, delayMs)
        }

        private fun finish() {
            if (done) return
            done = true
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
