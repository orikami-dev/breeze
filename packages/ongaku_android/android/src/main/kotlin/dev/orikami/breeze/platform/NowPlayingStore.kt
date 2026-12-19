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
import android.content.SharedPreferences
import android.os.Handler
import android.os.Looper
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/** Colours of the widgets' glass for the day or the night (ARGB). */
data class GlassColors(
    /** The glass colour, opaque. */
    val surface: Int,
    /** Its opacity over the wallpaper, 0 to 255. */
    val surfaceAlpha: Int,
    val text: Int,
    val textSecondary: Int,
    /** The play button and its glyph. */
    val accent: Int,
    val onAccent: Int,
) {
    companion object {
        fun fromMap(value: Any?): GlassColors? {
            val map = value as? Map<*, *> ?: return null
            fun color(key: String): Int? = (map[key] as? Number)?.toInt()
            return GlassColors(
                surface = color("surface") ?: return null,
                surfaceAlpha = (color("surfaceAlpha") ?: return null).coerceIn(0, 255),
                text = color("text") ?: return null,
                textSecondary = color("textSecondary") ?: return null,
                accent = color("accent") ?: return null,
                onAccent = color("onAccent") ?: return null,
            )
        }
    }
}

/**
 * The widgets' look, computed by the app (lib/ongaku/android/widget_glass.dart,
 * where the contrast rule lives): « Clair ou sombre » and the colours of
 * both, so « Système » follows the phone while the app is closed.
 */
data class WidgetStyle(
    /** "system", "light" or "dark". */
    val mode: String,
    val day: GlassColors,
    val night: GlassColors,
) {
    companion object {
        private val MODES = setOf("system", "light", "dark")

        fun fromMap(value: Any?): WidgetStyle? {
            val map = value as? Map<*, *> ?: return null
            val mode = map["mode"] as? String ?: return null
            if (mode !in MODES) return null
            return WidgetStyle(
                mode = mode,
                day = GlassColors.fromMap(map["day"]) ?: return null,
                night = GlassColors.fromMap(map["night"]) ?: return null,
            )
        }
    }
}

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
    /** Nothing is loaded, but a play would start something (« Reprendre »). */
    val resumable: Boolean = false,
    /** Position at [sentAtMs] (wall clock) and length, in milliseconds. */
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val speed: Float = 1f,
    val sentAtMs: Long = 0L,
    /** False when the app closed while playing: nobody saw where it stopped. */
    val positionKnown: Boolean = true,
    /** Null: the colours the widgets already have. */
    val style: WidgetStyle? = null,
) {
    companion object {
        private const val MAX_TEXT = 300
        private const val MAX_DURATION_MS = 48L * 3600L * 1000L

        /** Reads the map sent by Dart, ignoring anything malformed. */
        fun fromArguments(arguments: Any?): NowPlayingState {
            val map = arguments as? Map<*, *> ?: return NowPlayingState()
            fun text(key: String) = (map[key] as? String)?.take(MAX_TEXT) ?: ""
            fun flag(key: String) = map[key] as? Boolean ?: false
            fun time(key: String) = ((map[key] as? Number)?.toLong() ?: 0L).coerceIn(0L, MAX_DURATION_MS)
            val speed = (map["speed"] as? Number)?.toFloat() ?: 1f
            return NowPlayingState(
                hasItem = flag("hasItem"),
                title = text("title"),
                artist = text("artist"),
                artPath = text("artPath").take(1024),
                playing = flag("playing"),
                liked = flag("liked"),
                live = flag("live"),
                active = flag("active"),
                resumable = flag("resumable"),
                positionMs = time("positionMs"),
                durationMs = time("durationMs"),
                speed = if (speed.isNaN() || speed < 0.1f || speed > 8f) 1f else speed,
                sentAtMs = (map["sentAtMs"] as? Number)?.toLong() ?: 0L,
                style = WidgetStyle.fromMap(map["style"]),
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
        // Breeze 3.1: a song plays, « Touchez pour lancer la lecture » is over.
        if (state.playing) PlaybackStart.cancelTapToPlay(context)
        val editor = prefs(context).edit()
            .putBoolean("hasItem", state.hasItem)
            .putString("title", state.title)
            .putString("artist", state.artist)
            .putString("artPath", state.artPath)
            .putBoolean("playing", state.playing)
            .putBoolean("liked", state.liked)
            .putBoolean("live", state.live)
            .putBoolean("active", state.active)
            .putBoolean("resumable", state.resumable)
            .putLong("positionMs", state.positionMs)
            .putLong("durationMs", state.durationMs)
            .putFloat("speed", state.speed)
            .putLong("sentAtMs", state.sentAtMs)
        state.style?.let { style ->
            editor.putString("style.mode", style.mode)
            putGlass(editor, "style.day.", style.day)
            putGlass(editor, "style.night.", style.night)
        }
        editor.apply()
    }

    private fun putGlass(editor: SharedPreferences.Editor, prefix: String, glass: GlassColors) {
        editor
            .putInt(prefix + "surface", glass.surface)
            .putInt(prefix + "surfaceAlpha", glass.surfaceAlpha)
            .putInt(prefix + "text", glass.text)
            .putInt(prefix + "textSecondary", glass.textSecondary)
            .putInt(prefix + "accent", glass.accent)
            .putInt(prefix + "onAccent", glass.onAccent)
    }

    private fun glass(prefs: SharedPreferences, prefix: String): GlassColors? {
        if (!prefs.contains(prefix + "surface")) return null
        return GlassColors(
            surface = prefs.getInt(prefix + "surface", 0),
            surfaceAlpha = prefs.getInt(prefix + "surfaceAlpha", 255).coerceIn(0, 255),
            text = prefs.getInt(prefix + "text", 0),
            textSecondary = prefs.getInt(prefix + "textSecondary", 0),
            accent = prefs.getInt(prefix + "accent", 0),
            onAccent = prefs.getInt(prefix + "onAccent", 0),
        )
    }

    fun load(context: Context): NowPlayingState {
        val prefs = prefs(context)
        val mode = prefs.getString("style.mode", null)
        val day = glass(prefs, "style.day.")
        val night = glass(prefs, "style.night.")
        val state = NowPlayingState(
            hasItem = prefs.getBoolean("hasItem", false),
            title = prefs.getString("title", "") ?: "",
            artist = prefs.getString("artist", "") ?: "",
            artPath = prefs.getString("artPath", "") ?: "",
            playing = prefs.getBoolean("playing", false),
            liked = prefs.getBoolean("liked", false),
            live = prefs.getBoolean("live", false),
            active = prefs.getBoolean("active", false),
            resumable = prefs.getBoolean("resumable", false),
            positionMs = prefs.getLong("positionMs", 0L),
            durationMs = prefs.getLong("durationMs", 0L),
            speed = prefs.getFloat("speed", 1f),
            sentAtMs = prefs.getLong("sentAtMs", 0L),
            style = if (mode != null && day != null && night != null) {
                WidgetStyle(mode, day, night)
            } else {
                null
            },
        )
        if (playerAlive) return state
        // A new process: nothing plays, whatever was saved before; and when
        // it was playing, the position saved is no longer the song's.
        return state.copy(playing = false, active = false, positionKnown = !state.playing)
    }

    /** A request older than this is dropped rather than played late. */
    private const val LAUNCH_ACTION_TTL_MS = 60_000L

    /** Asks the app for something once it is open: "play" (the tile), or a
     *  chip of the Raccourcis widget. */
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
