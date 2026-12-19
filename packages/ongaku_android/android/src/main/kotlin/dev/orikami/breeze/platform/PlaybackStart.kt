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

import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import dev.orikami.breeze.platform.PlaybackStartLogic.Action
import dev.orikami.breeze.platform.PlaybackStartLogic.Entry

/**
 * Breeze 3.1: playback asked from outside the app (see
 * [PlaybackStartLogic] for the rules). Before the player is told to play,
 * the media playback service is put in the foreground; when Android
 * refuses, nothing crashes and the user is told.
 *
 * The service is audio_service's (our fork): `BreezeEarlyStart.java` there
 * knows the two actions below and sends [ACTION_REFUSED] when Android
 * refuses the foreground at the moment a song starts.
 */
object PlaybackStart {
    /** audio_service's MediaBrowserService, declared in the app manifest. */
    private const val AUDIO_SERVICE = "com.ryanheise.audioservice.AudioService"

    // The same three strings as in BreezeEarlyStart.java (audio_service),
    // which also reads this plugin's string `breeze_start_preparing` by
    // its name for the line of the early notification.
    private const val ACTION_FOREGROUND = "dev.orikami.breeze.playback.FOREGROUND"
    private const val ACTION_RELEASE = "dev.orikami.breeze.playback.RELEASE"
    const val ACTION_REFUSED = "dev.orikami.breeze.playback.REFUSED"

    /** Launch action of the notification after a Bluetooth connection:
     *  the app plays what the connected device's rule says. */
    const val LAUNCH_CONNECT = "connect"

    private const val CHANNEL = "breeze_playback_start"
    private const val NOTIFICATION_ID = 7310

    /** The notification goes away by itself: the moment has passed. */
    private const val NOTIFICATION_LIFE_MS = 15 * 60 * 1000L

    /** Breeze is the app on screen. */
    fun visible(context: Context): Boolean = try {
        val info = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(info)
        info.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    } catch (_: Exception) {
        false
    }

    /** The playback service already runs in the foreground. */
    fun serviceForeground(context: Context): Boolean = try {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        // Deprecated for other apps' services; still answers for our own.
        @Suppress("DEPRECATION")
        manager.getRunningServices(Int.MAX_VALUE).any {
            it.foreground && it.service.className == AUDIO_SERVICE &&
                it.service.packageName == context.packageName
        }
    } catch (_: Exception) {
        false
    }

    /** « Batterie : Non restreinte » is chosen for Breeze. */
    fun batteryUnrestricted(context: Context): Boolean = try {
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            power?.isIgnoringBatteryOptimizations(context.packageName) ?: false
    } catch (_: Exception) {
        false
    }

    private fun plan(context: Context, entry: Entry) = PlaybackStartLogic.plan(
        entry = entry,
        sdk = Build.VERSION.SDK_INT,
        visible = visible(context),
        serviceForeground = serviceForeground(context),
        batteryUnrestricted = batteryUnrestricted(context),
    )

    /**
     * To call before telling the player to play. [Action.PLAY]: go on.
     * [Action.OPEN_APP]: Android refused, the caller opens the app.
     * [Action.NOTIFY]: Android refused and « Touchez pour lancer la
     * lecture » is shown (opening the app with [launchAction]); the caller
     * does not play.
     */
    fun before(context: Context, entry: Entry, launchAction: String): Action {
        val app = context.applicationContext
        val plan = plan(app, entry)
        val started = plan.first != Action.SERVICE_THEN_PLAY || foreground(app)
        val outcome = PlaybackStartLogic.outcome(plan, started)
        if (outcome == Action.NOTIFY) showTapToPlay(app, launchAction)
        return outcome
    }

    /**
     * The same attempt with no fallback: for the moment a Bluetooth
     * connection arrives, when nobody knows yet whether anything will
     * play. The service leaves the foreground by itself when nothing does.
     */
    fun early(context: Context, entry: Entry): Boolean {
        val app = context.applicationContext
        return plan(app, entry).first != Action.SERVICE_THEN_PLAY || foreground(app)
    }

    /**
     * Asks the service to go to the foreground now. False when Android
     * refuses (ForegroundServiceStartNotAllowedException, an
     * IllegalStateException, on Android 12+; SecurityException): never
     * thrown further.
     */
    private fun foreground(context: Context): Boolean = try {
        val intent = Intent(ACTION_FOREGROUND)
            .setComponent(ComponentName(context.packageName, AUDIO_SERVICE))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
        true
    } catch (_: IllegalStateException) {
        false
    } catch (_: SecurityException) {
        false
    } catch (_: Exception) {
        false
    }

    /**
     * Nothing will play after all: the service leaves the foreground it
     * took early (it does by itself after half a minute otherwise).
     */
    fun release(context: Context) {
        val app = context.applicationContext
        try {
            // Only a service in the foreground has anything to give back,
            // and only then may a background app reach its service.
            if (!serviceForeground(app)) return
            app.startService(
                Intent(ACTION_RELEASE).setComponent(ComponentName(app.packageName, AUDIO_SERVICE)),
            )
        } catch (_: Exception) {
        }
    }

    /** The invitation was shown by this process and not taken back yet. */
    @Volatile
    private var shown = false

    private fun manager(context: Context): NotificationManager? =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    /** « Touchez pour lancer la lecture »: opens Breeze, which plays. */
    fun showTapToPlay(context: Context, launchAction: String) {
        try {
            val manager = manager(context) ?: return
            @Suppress("DEPRECATION")
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL,
                    context.getString(R.string.breeze_start_channel),
                    NotificationManager.IMPORTANCE_DEFAULT,
                )
                channel.setSound(null, null)
                channel.enableVibration(false)
                channel.setShowBadge(false)
                manager.createNotificationChannel(channel)
                Notification.Builder(context, CHANNEL)
            } else {
                Notification.Builder(context).setPriority(Notification.PRIORITY_DEFAULT)
            }
            builder
                .setSmallIcon(R.drawable.ongaku_tile_play)
                .setContentTitle(context.getString(R.string.breeze_start_tap_title))
                .setContentText(context.getString(R.string.breeze_start_tap_text))
                .setContentIntent(WidgetLaunchActivity.pendingIntent(context, launchAction))
                .setAutoCancel(true)
                .setShowWhen(false)
                .setCategory(Notification.CATEGORY_TRANSPORT)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                builder.setTimeoutAfter(NOTIFICATION_LIFE_MS)
            }
            // Without the notification permission nothing shows: Android
            // drops it silently.
            manager.notify(NOTIFICATION_ID, builder.build())
            shown = true
        } catch (_: Exception) {
        }
    }

    /** A song plays, or the app is in front: the invitation is over. */
    fun cancelTapToPlay(context: Context) {
        if (!shown) return
        shown = false
        try {
            manager(context)?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }
}

/**
 * The playback service could not go to the foreground when a song started
 * (it paused the player instead of crashing): tell the user, unless the
 * app is on screen. Not exported: only our own service sends this.
 */
class PlaybackRefusedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != PlaybackStart.ACTION_REFUSED) return
        if (PlaybackStart.visible(context)) return
        PlaybackStart.showTapToPlay(context.applicationContext, NowPlayingTileService.LAUNCH_PLAY)
    }
}
