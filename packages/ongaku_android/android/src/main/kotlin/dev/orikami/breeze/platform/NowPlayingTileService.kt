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

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Quick Settings tile: play / pause, with the current song as subtitle.
 *
 * When nothing is loaded the tile opens the app and asks it to play, since
 * starting the player's foreground service from a tile in the background is
 * not allowed on recent Android versions.
 */
class NowPlayingTileService : TileService() {
    companion object {
        const val LAUNCH_PLAY = "play"

        /** Asks the system to redraw the tile (after a new song or play state). */
        fun requestUpdate(context: Context) {
            try {
                requestListeningState(
                    context,
                    ComponentName(context, NowPlayingTileService::class.java),
                )
            } catch (_: Exception) {
                // No Quick Settings on this device, or the tile is not added.
            }
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        refresh()
    }

    override fun onClick() {
        super.onClick()
        val state = NowPlayingStore.load(this)
        // Breeze 3.1: before a play, the playback service goes to the
        // foreground (PlaybackStart); refused, the app is opened instead.
        fun mayPlay() = state.playing || PlaybackStart.before(
            this,
            PlaybackStartLogic.Entry.TILE,
            LAUNCH_PLAY,
        ) == PlaybackStartLogic.Action.PLAY
        if (state.active && NowPlayingStore.playerAlive && mayPlay()) {
            MediaCommands.send(this, MediaCommand.PLAY_PAUSE)
            // Optimistic: the player sends the real state right after.
            refresh(state.copy(playing = !state.playing))
            return
        }
        if (isLocked) {
            unlockAndRun { openAppAndPlay() }
        } else {
            openAppAndPlay()
        }
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun openAppAndPlay() {
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        NowPlayingStore.setLaunchAction(this, LAUNCH_PLAY)
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                val pending = PendingIntent.getActivity(
                    this,
                    0,
                    intent,
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                startActivityAndCollapse(pending)
            } else {
                @Suppress("DEPRECATION")
                startActivityAndCollapse(intent)
            }
            // Once the app is in front (allowed to start playback), a running
            // player takes the request at once.
            NowPlayingStore.main.postDelayed({ OngakuAndroidPlugin.notifyLaunchAction() }, 700)
        } catch (_: Exception) {
            NowPlayingStore.takeLaunchAction(this)
        }
    }

    private fun refresh(state: NowPlayingState = NowPlayingStore.load(this)) {
        val tile = qsTile ?: return
        tile.label = getString(R.string.ongaku_widget_name)
        tile.state = if (state.playing) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.icon = Icon.createWithResource(
            this,
            if (state.playing) R.drawable.ongaku_tile_pause else R.drawable.ongaku_tile_play,
        )
        val subtitle = if (state.hasItem && state.title.isNotBlank()) {
            state.title
        } else {
            getString(R.string.ongaku_widget_nothing)
        }
        if (Build.VERSION.SDK_INT >= 29) tile.subtitle = subtitle
        tile.contentDescription = "${getString(R.string.ongaku_widget_name)}, $subtitle"
        if (Build.VERSION.SDK_INT >= 30) {
            tile.stateDescription = getString(
                if (state.playing) R.string.ongaku_widget_playing else R.string.ongaku_widget_paused,
            )
        }
        tile.updateTile()
    }
}
