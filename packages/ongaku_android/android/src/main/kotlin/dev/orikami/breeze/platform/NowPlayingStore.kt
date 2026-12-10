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

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** The song shown by the widgets and the tile, as sent by the player. */
data class NowPlayingState(
    val hasItem: Boolean = false,
    val title: String = "",
    val artist: String = "",
    val artPath: String = "",
    val playing: Boolean = false,
    val liked: Boolean = false,
    val live: Boolean = false,
    /** The player has a song loaded (its service runs in the foreground). */
    val active: Boolean = false,
) {
    companion object {
        private const val MAX_TEXT = 300

        /** Reads the map sent by Dart, ignoring anything malformed. */
        fun fromArguments(arguments: Any?): NowPlayingState {
            val map = arguments as? Map<*, *> ?: return NowPlayingState()
            fun text(key: String) = (map[key] as? String)?.take(MAX_TEXT) ?: ""
            fun flag(key: String) = map[key] as? Boolean ?: false
            return NowPlayingState(
                hasItem = flag("hasItem"),
                title = text("title"),
                artist = text("artist"),
                artPath = text("artPath").take(1024),
                playing = flag("playing"),
                liked = flag("liked"),
                live = flag("live"),
                active = flag("active"),
            )
        }
    }
}

/** Keeps the last state, so widgets can redraw after the app is gone. */
object NowPlayingStore {
    private const val PREFS = "ongaku_android_now_playing"
    private const val LAUNCH_ACTION = "launchAction"
    private const val LAUNCH_ACTION_AT = "launchActionAt"

    /**
     * True once the player sent a state in this process: the Flutter
     * engine and the audio handler are running.
     */
    @Volatile
    var playerAlive = false
        private set

    /** Bitmap decoding and other slow work, off the main thread. */
    val worker: ExecutorService = Executors.newSingleThreadExecutor()
    val main = Handler(Looper.getMainLooper())

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun save(context: Context, state: NowPlayingState) {
        playerAlive = true
        prefs(context).edit()
            .putBoolean("hasItem", state.hasItem)
            .putString("title", state.title)
            .putString("artist", state.artist)
            .putString("artPath", state.artPath)
            .putBoolean("playing", state.playing)
            .putBoolean("liked", state.liked)
            .putBoolean("live", state.live)
            .putBoolean("active", state.active)
            .apply()
    }

    fun load(context: Context): NowPlayingState {
        val prefs = prefs(context)
        val state = NowPlayingState(
            hasItem = prefs.getBoolean("hasItem", false),
            title = prefs.getString("title", "") ?: "",
            artist = prefs.getString("artist", "") ?: "",
            artPath = prefs.getString("artPath", "") ?: "",
            playing = prefs.getBoolean("playing", false),
            liked = prefs.getBoolean("liked", false),
            live = prefs.getBoolean("live", false),
            active = prefs.getBoolean("active", false),
        )
        // A new process: nothing plays, whatever was saved before.
        return if (playerAlive) state else state.copy(playing = false, active = false)
    }

    /** A request older than this is dropped rather than played late. */
    private const val LAUNCH_ACTION_TTL_MS = 60_000L

    /** Asks the app to start playing once it is open (from the tile). */
    fun setLaunchAction(context: Context, action: String) {
        prefs(context).edit()
            .putString(LAUNCH_ACTION, action)
            .putLong(LAUNCH_ACTION_AT, System.currentTimeMillis())
            .apply()
    }

    fun takeLaunchAction(context: Context): String? {
        val prefs = prefs(context)
        val action = prefs.getString(LAUNCH_ACTION, null) ?: return null
        val age = System.currentTimeMillis() - prefs.getLong(LAUNCH_ACTION_AT, 0L)
        prefs.edit().remove(LAUNCH_ACTION).remove(LAUNCH_ACTION_AT).apply()
        return if (age in 0..LAUNCH_ACTION_TTL_MS) action else null
    }
}
