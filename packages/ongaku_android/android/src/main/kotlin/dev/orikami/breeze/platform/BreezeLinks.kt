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

import android.app.Activity
import android.app.SearchManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.media.browse.MediaBrowser
import android.media.session.MediaController
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Breeze 2.5: « Commandes vocales et routines ».
 *
 * Opens the `breeze://` links (app shortcuts, Samsung « Modes et
 * routines », automation apps) and Google Assistant's « play from search ».
 * Exported, since others must reach it, so it only ever does harmless
 * playback actions, and checks every link before anything else:
 *
 * - `breeze://control/play|pause|next|previous`: sent to the player's
 *   media session, without showing the app (« play » opens the app and
 *   plays when no player runs, like the Quick Settings tile).
 * - `breeze://sleep/<minutes>`: left for the running player (nothing when
 *   none runs).
 * - `breeze://play/...` and « play from search »: left for the app
 *   (NowPlayingStore launch action, as the « Raccourcis » widget does),
 *   which is shown. The Dart side reads them again with its own, tested
 *   rules (lib/ongaku/routines/routine_links.dart).
 *
 * Never on screen itself (Theme.NoDisplay), finished at once.
 */
class BreezeLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            BreezeLinks.handle(this, intent)
        } catch (_: Exception) {
            // A malformed request does nothing.
        }
        finish()
    }
}

object BreezeLinks {
    const val SCHEME = "breeze"
    private const val MAX_LINK = 300
    private const val MAX_TEXT = 200
    private const val LINK_PREFIX = "link:"
    private const val SEARCH_PREFIX = "search:"
    private const val AUDIO_SERVICE = "com.ryanheise.audioservice.AudioService"
    private val CONTROLS = setOf("play", "pause", "next", "previous")

    /** The extras of « play from search » kept for the voice search. */
    private val SEARCH_EXTRAS = listOf(
        MediaStore.EXTRA_MEDIA_FOCUS,
        MediaStore.EXTRA_MEDIA_ARTIST,
        MediaStore.EXTRA_MEDIA_ALBUM,
        MediaStore.EXTRA_MEDIA_TITLE,
        MediaStore.EXTRA_MEDIA_PLAYLIST,
        MediaStore.EXTRA_MEDIA_GENRE,
    )

    fun handle(activity: Activity, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_VIEW -> view(activity, intent.data)
            MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH -> search(activity, intent)
        }
    }

    private fun view(activity: Activity, uri: Uri?) {
        val text = uri?.toString() ?: return
        if (text.length > MAX_LINK || uri.scheme != SCHEME) return
        if (uri.userInfo != null || uri.port != -1) return
        val segments = uri.pathSegments ?: return
        when (uri.host) {
            "control" -> {
                val command = segments.singleOrNull() ?: return
                if (command !in CONTROLS) return
                // Breeze 3.1: before a play, the playback service goes to
                // the foreground (PlaybackStart); refused, the app is
                // opened instead.
                val mayPlay = command == "pause" || !NowPlayingStore.playerAlive ||
                    PlaybackStart.before(
                        activity,
                        PlaybackStartLogic.Entry.LINK,
                        NowPlayingTileService.LAUNCH_PLAY,
                    ) == PlaybackStartLogic.Action.PLAY
                if (NowPlayingStore.playerAlive && (mayPlay || command != "play")) {
                    Transport(activity.applicationContext, command).connect()
                } else if (command == "play") {
                    openApp(activity, NowPlayingTileService.LAUNCH_PLAY)
                }
            }
            "sleep" -> {
                // Only for a player that runs: the app is not opened for it.
                if (segments.size != 1 || !NowPlayingStore.playerAlive) return
                NowPlayingStore.setLaunchAction(activity, LINK_PREFIX + text)
                OngakuAndroidPlugin.notifyLaunchAction()
            }
            "play" -> {
                if (segments.isEmpty() || segments.size > 2) return
                openApp(activity, LINK_PREFIX + text)
            }
        }
    }

    private fun search(activity: Activity, intent: Intent) {
        val json = JSONObject()
        json.put("query", clip(intent.getStringExtra(SearchManager.QUERY)) ?: "")
        val extras = JSONObject()
        for (key in SEARCH_EXTRAS) {
            val value = try {
                clip(intent.getStringExtra(key))
            } catch (_: Exception) {
                null
            }
            if (value != null) extras.put(key, value)
        }
        json.put("extras", extras)
        openApp(activity, SEARCH_PREFIX + json.toString())
    }

    private fun clip(value: String?): String? {
        val text = value?.trim() ?: return null
        if (text.isEmpty()) return null
        return if (text.length > MAX_TEXT) text.substring(0, MAX_TEXT) else text
    }

    /** Leaves [action] for the app, then shows it (as WidgetLaunchActivity). */
    private fun openApp(activity: Activity, action: String) {
        val launch = activity.packageManager.getLaunchIntentForPackage(activity.packageName)
            ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        try {
            NowPlayingStore.setLaunchAction(activity, action)
            activity.startActivity(launch)
            NowPlayingStore.main.postDelayed({ OngakuAndroidPlugin.notifyLaunchAction() }, 700)
        } catch (_: Exception) {
            NowPlayingStore.takeLaunchAction(activity)
        }
    }

    /** One command to the running player's session, then let go. */
    private class Transport(
        private val context: Context,
        private val command: String,
    ) : MediaBrowser.ConnectionCallback() {
        private var browser: MediaBrowser? = null
        private var done = false

        fun connect() {
            try {
                val component = ComponentName(context.packageName, AUDIO_SERVICE)
                browser = MediaBrowser(context, component, this, null).also { it.connect() }
                NowPlayingStore.main.postDelayed({ finish() }, 10_000L)
            } catch (_: Exception) {
                finish()
            }
        }

        override fun onConnected() {
            try {
                val token = browser?.sessionToken ?: return finish()
                val controls = MediaController(context, token).transportControls
                when (command) {
                    "play" -> controls.play()
                    "pause" -> controls.pause()
                    "next" -> controls.skipToNext()
                    "previous" -> controls.skipToPrevious()
                }
            } catch (_: Exception) {
            }
            NowPlayingStore.main.postDelayed({ finish() }, 2_500L)
        }

        override fun onConnectionFailed() = finish()

        override fun onConnectionSuspended() = finish()

        private fun finish() {
            if (done) return
            done = true
            try {
                browser?.disconnect()
            } catch (_: Exception) {
            }
        }
    }
}

/**
 * The playlist app shortcuts (channel "breeze/routines"): the Dart side
 * sends the playlists heard most (lib/ongaku/routines/routine_shortcuts.dart)
 * only when they change. Only this app's own `breeze_pl_` shortcuts are
 * replaced; the share sheet's one (OndeaShareShortcut) stays.
 */
object BreezeRoutines {
    private const val PREFIX = "breeze_pl_"
    private const val MAX = 4

    fun attach(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        MethodChannel(binding.binaryMessenger, "breeze/routines").setMethodCallHandler { call, result ->
            when (call.method) {
                "setPlaylistShortcuts" -> {
                    val items = (call.arguments as? List<*>).orEmpty()
                    try {
                        setPlaylists(context, items)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("shortcuts", e.javaClass.simpleName, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setPlaylists(context: Context, items: List<*>) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val shortcuts = mutableListOf<ShortcutInfo>()
        for (item in items) {
            if (shortcuts.size >= MAX) break
            val map = item as? Map<*, *> ?: continue
            val id = map["id"] as? String ?: continue
            val label = (map["label"] as? String)?.trim() ?: continue
            val link = map["uri"] as? String ?: continue
            if (!id.startsWith(PREFIX) || id.length > 40) continue
            if (label.isEmpty() || label.length > 25) continue
            if (link.length > 300 || !link.startsWith("${BreezeLinks.SCHEME}://play/playlist/")) continue
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(link))
                .setClass(context, BreezeLinkActivity::class.java)
            shortcuts.add(
                ShortcutInfo.Builder(context, id)
                    .setShortLabel(label)
                    .setLongLabel(label)
                    .setIcon(Icon.createWithResource(context, R.drawable.breeze_sc_playlist))
                    .setIntent(intent)
                    .setRank(shortcuts.size)
                    .build(),
            )
        }
        val keep = shortcuts.map { it.id }.toSet()
        val stale = manager.dynamicShortcuts
            .map { it.id }
            .filter { it.startsWith(PREFIX) && it !in keep }
        if (stale.isNotEmpty()) manager.removeDynamicShortcuts(stale)
        if (shortcuts.isEmpty()) return
        // Room for them next to the share sheet's shortcut.
        val room = manager.maxShortcutCountPerActivity - manager.manifestShortcuts.size -
            manager.dynamicShortcuts.count { !it.id.startsWith(PREFIX) }
        if (room <= 0) return
        val fitting = shortcuts.take(room)
        val existing = manager.dynamicShortcuts.map { it.id }.toSet()
        val (update, add) = fitting.partition { it.id in existing }
        if (update.isNotEmpty()) manager.updateShortcuts(update)
        if (add.isNotEmpty()) manager.addDynamicShortcuts(add)
    }
}
