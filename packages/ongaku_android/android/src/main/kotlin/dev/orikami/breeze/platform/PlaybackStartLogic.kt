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

/**
 * Breeze 3.1: what to do when playback is asked from outside the app (a
 * widget, the Quick Settings tile, a routine link, a Bluetooth connection).
 * No Android in here: tested on a plain JVM
 * (scripts/test_playback_start_logic.sh).
 *
 * The two platform rules behind it (developer.android.com, read on
 * 2026-12-19):
 *  - Android 12+ (API 31): an app in the background may not start a
 *    foreground service, except in listed cases (« Restrictions on starting
 *    a foreground service from the background »). Listed: the app is
 *    visible, the user acts on a widget or a notification of the app, the
 *    user turned battery optimisation off for the app. NOT listed: a
 *    Bluetooth connection broadcast, a Quick Settings tile.
 *  - Android 15+ (API 35, apps targeting 35+): audio focus is refused
 *    unless the app is the top app or runs a foreground service; the
 *    player then stays paused, silently.
 *
 * So the media playback service goes to the foreground first, then the
 * player plays. Where Android refuses the service, the user is told: the
 * app is opened when the entry point may do it, otherwise a notification
 * « Touchez pour lancer la lecture » opens it.
 */
object PlaybackStartLogic {
    /** Where the request to play comes from. */
    enum class Entry {
        /** A button of a home screen widget (a broadcast). */
        WIDGET,

        /** The Quick Settings tile. */
        TILE,

        /** A `breeze://control/play` link (an activity with no window). */
        LINK,

        /** A Bluetooth audio connection, app closed or in the background. */
        BLUETOOTH,
    }

    enum class Action {
        /** Play as before: nothing stands in the way. */
        PLAY,

        /** Start the media playback service in the foreground, then play. */
        SERVICE_THEN_PLAY,

        /** Bring Breeze to the front and play there. */
        OPEN_APP,

        /** Show « Touchez pour lancer la lecture ». */
        NOTIFY,
    }

    /**
     * [first] is tried; [ifRefused] is what happens when Android refuses
     * the foreground service ([Action.PLAY] has no refusal). [listed]:
     * Android's documentation lists this start as allowed; false means the
     * start is an attempt that phones may refuse.
     */
    data class Plan(val first: Action, val ifRefused: Action, val listed: Boolean)

    /**
     * [sdk]: the phone's API level. [visible]: Breeze is the app on screen.
     * [serviceForeground]: the playback service already runs in the
     * foreground (a song plays, or is paused with its notification).
     * [batteryUnrestricted]: the user chose « Non restreinte » for Breeze.
     */
    fun plan(
        entry: Entry,
        sdk: Int,
        visible: Boolean,
        serviceForeground: Boolean,
        batteryUnrestricted: Boolean,
    ): Plan {
        // The top app, or a foreground service already there: both rules
        // are met. Before Android 12 neither rule exists.
        if (visible || serviceForeground || sdk < API_FGS_RULE) {
            return Plan(Action.PLAY, Action.PLAY, listed = true)
        }
        val fallback = when (entry) {
            // The tile and the link may open the app themselves.
            Entry.TILE, Entry.LINK -> Action.OPEN_APP
            // A broadcast may not open an activity (Android 10+).
            Entry.WIDGET, Entry.BLUETOOTH -> Action.NOTIFY
        }
        val listed = batteryUnrestricted || when (entry) {
            // « The user performs an action on a UI element related to
            // your app […] a bubble, notification, widget, or activity. »
            Entry.WIDGET, Entry.LINK -> true
            Entry.TILE, Entry.BLUETOOTH -> false
        }
        return Plan(Action.SERVICE_THEN_PLAY, fallback, listed)
    }

    /**
     * What to do once the service was asked: [started] is whether Android
     * accepted it.
     */
    fun outcome(plan: Plan, started: Boolean): Action = when {
        plan.first == Action.PLAY -> Action.PLAY
        started -> Action.PLAY
        else -> plan.ifRefused
    }

    /**
     * Whether the page of « Lecture à la connexion » shows the hint
     * « Batterie non restreinte »: the option is on, the phone has the
     * rule, and the user has not done it yet.
     */
    fun batteryHint(sdk: Int, backgroundConnect: Boolean, batteryUnrestricted: Boolean): Boolean =
        backgroundConnect && sdk >= API_FGS_RULE && !batteryUnrestricted

    /** Android 12: foreground services may not start from the background. */
    const val API_FGS_RULE = 31

    /** Android 15: audio focus needs the top app or a foreground service. */
    const val API_FOCUS_RULE = 35
}
