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

import dev.orikami.breeze.platform.PlaybackStartLogic.Action
import dev.orikami.breeze.platform.PlaybackStartLogic.Entry
import dev.orikami.breeze.platform.PlaybackStartLogic.Plan
import kotlin.system.exitProcess

/*
 * Breeze 3.1: tests of PlaybackStartLogic.kt (playback asked from outside
 * the app: entry point x Android version x state of the app -> what to
 * do), run on a plain JVM by scripts/test_playback_start_logic.sh.
 */

private var failures = 0
private var checks = 0

private fun check(name: String, condition: Boolean) {
    checks++
    if (!condition) {
        failures++
        println("FAIL  $name")
    }
}

private fun <T> equal(name: String, actual: T, expected: T) {
    check("$name: expected $expected, got $actual", actual == expected)
}

private fun plan(
    entry: Entry,
    sdk: Int,
    visible: Boolean = false,
    service: Boolean = false,
    battery: Boolean = false,
) = PlaybackStartLogic.plan(entry, sdk, visible, service, battery)

fun main() {
    val direct = Plan(Action.PLAY, Action.PLAY, listed = true)
    // Android 7 to 11 (API 24 to 30): no rule, every entry point plays as
    // before, whatever the state of the app.
    for (sdk in listOf(24, 26, 29, 30)) {
        for (entry in Entry.values()) {
            equal("$entry on API $sdk", plan(entry, sdk), direct)
        }
    }

    // Android 12 to 16 (API 31 to 36): the same answers on each, since the
    // foreground service comes first and satisfies Android 15's focus rule.
    for (sdk in listOf(31, 33, 34, 35, 36)) {
        for (entry in Entry.values()) {
            // On screen, or a song already there with its notification.
            equal("$entry, visible, API $sdk", plan(entry, sdk, visible = true), direct)
            equal("$entry, service running, API $sdk", plan(entry, sdk, service = true), direct)
            // Otherwise the service first, always.
            equal(
                "$entry in the background starts the service first, API $sdk",
                plan(entry, sdk).first,
                Action.SERVICE_THEN_PLAY,
            )
            // « Batterie non restreinte »: a listed exemption for all.
            check("$entry, battery unrestricted, API $sdk", plan(entry, sdk, battery = true).listed)
        }
        // What Android's list says without the battery setting.
        check("a widget tap is listed, API $sdk", plan(Entry.WIDGET, sdk).listed)
        check("a link is an activity: listed, API $sdk", plan(Entry.LINK, sdk).listed)
        check("the tile is not listed, API $sdk", !plan(Entry.TILE, sdk).listed)
        check("a Bluetooth connection is not listed, API $sdk", !plan(Entry.BLUETOOTH, sdk).listed)
        // Refused: never silence. Who may open the app does; the others
        // show « Touchez pour lancer la lecture ».
        equal("widget refused, API $sdk", plan(Entry.WIDGET, sdk).ifRefused, Action.NOTIFY)
        equal("Bluetooth refused, API $sdk", plan(Entry.BLUETOOTH, sdk).ifRefused, Action.NOTIFY)
        equal("tile refused, API $sdk", plan(Entry.TILE, sdk).ifRefused, Action.OPEN_APP)
        equal("link refused, API $sdk", plan(Entry.LINK, sdk).ifRefused, Action.OPEN_APP)
    }

    // What happens once the service was asked.
    val bluetooth = plan(Entry.BLUETOOTH, 35)
    equal("accepted: play", PlaybackStartLogic.outcome(bluetooth, started = true), Action.PLAY)
    equal("refused: notify", PlaybackStartLogic.outcome(bluetooth, started = false), Action.NOTIFY)
    equal(
        "tile refused: open the app",
        PlaybackStartLogic.outcome(plan(Entry.TILE, 35), started = false),
        Action.OPEN_APP,
    )
    // Nothing was asked of Android: « refused » cannot happen.
    equal("direct play", PlaybackStartLogic.outcome(direct, started = false), Action.PLAY)
    // No outcome ever starts the service again or stays undecided.
    for (entry in Entry.values()) {
        for (started in listOf(true, false)) {
            check(
                "$entry, started $started: a final action",
                PlaybackStartLogic.outcome(plan(entry, 36), started) != Action.SERVICE_THEN_PLAY,
            )
        }
    }

    // The hint « Batterie non restreinte ».
    check("hint: option on, Android 12+, not done", PlaybackStartLogic.batteryHint(31, true, false))
    check("hint: Android 16", PlaybackStartLogic.batteryHint(36, true, false))
    check("no hint: option off", !PlaybackStartLogic.batteryHint(35, false, false))
    check("no hint: already unrestricted", !PlaybackStartLogic.batteryHint(35, true, true))
    check("no hint before Android 12", !PlaybackStartLogic.batteryHint(30, true, false))

    equal("the rules' API levels", PlaybackStartLogic.API_FGS_RULE to PlaybackStartLogic.API_FOCUS_RULE, 31 to 35)

    println("PlaybackStartLogic: $checks checks, $failures failed")
    if (failures > 0) exitProcess(1)
}
