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

import kotlin.system.exitProcess

/*
 * Tests of WidgetLogic.kt, run on a plain JVM by scripts/test_widget_logic.sh
 * (the plugin has no JUnit setup: no test library is fetched for it).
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

private fun pick(kind: List<WidgetVariant>, width: Int, height: Int) =
    WidgetLogic.pick(kind, width.toFloat(), height.toFloat())

/** Sizes of n x m cells: Android's reference table (portrait). */
private fun cells(columns: Int, rows: Int) = Pair(73 * columns - 16, 118 * rows - 16)

fun main() {
    // ---------------------------------------------------- Lecteur compact
    run {
        val compact = WidgetLogic.compact
        // The 2.0 small widget (2 x 1) keeps working: artwork and play.
        var v = pick(compact, 130, 102)
        equal("compact 2x1 layout", v.layout, WidgetLayout.PILL)
        check("compact 2x1: no texts, no next", !v.texts && !v.next && !v.previous)
        // One UI's wider 2 cells: next fits.
        v = pick(compact, 165, 100)
        check("compact 165dp: next, no texts", !v.texts && v.next && !v.previous)
        // 3 cells: the song's name comes before next.
        v = pick(compact, 203, 102)
        check("compact 3x1: texts, play only", v.texts && !v.next && !v.previous)
        // 4 cells, the size it is added with.
        v = pick(compact, 276, 102)
        check("compact 4x1: texts and next", v.texts && v.next && !v.previous)
        // 5 cells, and 4 of One UI's: previous too.
        v = pick(compact, 349, 102)
        check("compact 5x1: previous", v.texts && v.next && v.previous)
        v = pick(compact, 340, 100)
        check("compact One UI 4x1: previous", v.previous)
        // A phone on its side (rows of 51dp), and a very wide tablet row.
        v = pick(compact, 269, 51)
        check("compact landscape row: texts and next", v.texts && v.next)
        v = pick(compact, 900, 60)
        check("compact very wide: everything", v.texts && v.next && v.previous)
        // Smaller than anything: the smallest variant, never a crash.
        v = pick(compact, 60, 20)
        equal("compact too small", v, compact.first())
        // What shows only grows with the width.
        var shown = 0
        for (width in 110..500) {
            val variant = pick(compact, width, 64)
            val count = listOf(variant.previous, variant.next).count { it }
            check("compact $width: buttons never shrink once texts show", !variant.texts || count >= shown)
            if (variant.texts) shown = count
        }
        // Every variant has room for what it shows (dp): padding 8 + art
        // 48 + gaps, buttons of 44, at least 56 of text.
        for (variant in compact) {
            val buttons = 1 + listOf(variant.previous, variant.next).count { it }
            val fixed = 8 + 48 + 4 + buttons * 44 + (if (variant.texts) 12 + 56 else 0)
            check("compact ${variant.minWidth}: fits ($fixed)", fixed <= variant.minWidth)
        }
    }

    // ------------------------------------------------------------ Lecteur
    run {
        val player = WidgetLogic.player
        check("player: at most 16 sizes (Android's limit)", player.size <= 16)
        check("compact: at most 16 sizes", WidgetLogic.compact.size <= 16)
        check("shortcuts: at most 16 sizes", WidgetLogic.shortcuts.size <= 16)

        val expected = mapOf(
            cells(2, 2) to WidgetLayout.SQUARE,
            cells(2, 3) to WidgetLayout.SQUARE,
            cells(3, 2) to WidgetLayout.TALL,
            cells(4, 2) to WidgetLayout.WIDE,
            cells(5, 2) to WidgetLayout.WIDE,
            cells(3, 3) to WidgetLayout.TALL,
            cells(4, 3) to WidgetLayout.TALL,
            cells(5, 3) to WidgetLayout.TALL,
            cells(4, 4) to WidgetLayout.TALL,
            // One row: the pill (a 2.0 large widget shrunk to one row).
            cells(4, 1) to WidgetLayout.PILL,
            cells(5, 1) to WidgetLayout.PILL,
            cells(2, 1) to WidgetLayout.PILL,
            // One UI on a Fold: cover screen (about 85 x 108dp cells) and
            // inner screen.
            Pair(340, 100) to WidgetLayout.PILL,
            Pair(340, 215) to WidgetLayout.WIDE,
            Pair(340, 330) to WidgetLayout.TALL,
            Pair(165, 215) to WidgetLayout.SQUARE,
            Pair(440, 220) to WidgetLayout.WIDE,
            // The Fold's inner screen, wider than tall on three rows: the
            // artwork beside the song, not a column with an empty half.
            Pair(440, 330) to WidgetLayout.WIDE,
            Pair(440, 500) to WidgetLayout.TALL,
            Pair(215, 330) to WidgetLayout.TALL,
            // Between one and two rows.
            Pair(276, 150) to WidgetLayout.LOW,
            Pair(203, 150) to WidgetLayout.LOW,
            Pair(300, 180) to WidgetLayout.WIDE,
            // Very wide: the card of its height, not the pill (but for the
            // row and a half, where the pill does as well: 16 sizes only).
            Pair(700, 220) to WidgetLayout.WIDE,
            Pair(700, 120) to WidgetLayout.PILL,
            Pair(700, 400) to WidgetLayout.WIDE,
            Pair(700, 600) to WidgetLayout.TALL,
        )
        for ((size, layout) in expected) {
            equal("player ${size.first}x${size.second}", pick(player, size.first, size.second).layout, layout)
        }
        // The 4 x 2 card and the tall ones show the position; a narrow
        // card has no room for previous.
        check("player 4x2: times, previous, like", pick(player, 276, 220).let { it.times && it.previous && it.like })
        check("player 3x2: no previous", !pick(player, 203, 220).previous)
        check("player 3x3: times, no previous", pick(player, 203, 337).let { it.times && !it.previous && it.like })
        check("player 2x2: play only", pick(player, 130, 220).let { !it.next && !it.previous && !it.like })
        // Beside an 86dp artwork, 276dp hold play, next and the star.
        check("player 4x1.5: no previous", pick(player, 276, 150).let { !it.previous && it.next && it.like })
        check("player 3x1.5: play and next", pick(player, 203, 150).let { !it.previous && it.next && !it.like })
        check("player Fold 4x3: all buttons, times", pick(player, 440, 330).let { it.previous && it.like && it.times })
        // The small « b »: with an artwork, where the title keeps its room.
        check("brand: 4x2 One UI", WidgetLogic.showsBrand(pick(player, 340, 215), true))
        check("brand: not on the narrow 4x2", !WidgetLogic.showsBrand(pick(player, 276, 220), true))
        check("brand: tall cards", WidgetLogic.showsBrand(pick(player, 203, 337), true))
        check("brand: not beside the idle logo", !WidgetLogic.showsBrand(pick(player, 340, 215), false))
        check("brand: not on the pill", !WidgetLogic.showsBrand(pick(player, 340, 100), true))
        // No size is left without a layout, and the height a layout needs
        // is there (dp): pill 40, artwork row 86 + 24, wide card 104 and
        // an artwork of 72 at least, tall card 192.
        for (width in 60..760 step 7) {
            for (height in 30..620 step 7) {
                val variant = pick(player, width, height)
                val needed = when (variant.layout) {
                    WidgetLayout.PILL -> 40
                    WidgetLayout.SQUARE -> 110
                    WidgetLayout.LOW -> 110
                    WidgetLayout.WIDE -> 176
                    WidgetLayout.TALL -> 192
                    else -> 9999
                }
                val fits = height + 1 >= needed || height < 40
                check("player ${width}x$height -> ${variant.layout} needs $needed", fits)
                if (variant.layout == WidgetLayout.WIDE) {
                    check("player ${width}x$height: wide card needs 250dp", width + 1 >= 250)
                }
            }
        }
    }

    // --------------------------------------------------------- Raccourcis
    run {
        val shortcuts = WidgetLogic.shortcuts
        var v = pick(shortcuts, 276, 102)
        check(
            "shortcuts 4x1: row of 4, full labels",
            v.layout == WidgetLayout.SHORTCUTS_ROW && v.chips == 4 && v.labels && !v.brief,
        )
        v = pick(shortcuts, 215, 105)
        check(
            "shortcuts Fold 2x1: row of 4, short labels",
            v.layout == WidgetLayout.SHORTCUTS_ROW && v.chips == 4 && v.labels && v.brief,
        )
        v = pick(shortcuts, 130, 220)
        check("shortcuts 2x2: grid, short labels", v.layout == WidgetLayout.SHORTCUTS_GRID && v.chips == 4 && v.brief)
        v = pick(shortcuts, 165, 215)
        check("shortcuts One UI 2x2: grid", v.layout == WidgetLayout.SHORTCUTS_GRID)
        v = pick(shortcuts, 215, 220)
        check("shortcuts Fold 2x2: grid, full labels", v.layout == WidgetLayout.SHORTCUTS_GRID && !v.brief)
        v = pick(shortcuts, 276, 220)
        check("shortcuts 4x2: grid", v.layout == WidgetLayout.SHORTCUTS_GRID && !v.brief)
        v = pick(shortcuts, 349, 215)
        check("shortcuts 5x2: grid", v.layout == WidgetLayout.SHORTCUTS_GRID)
        v = pick(shortcuts, 130, 102)
        check(
            "shortcuts 2x1: two chips, short labels",
            v.layout == WidgetLayout.SHORTCUTS_ROW && v.chips == 2 && v.labels && v.brief,
        )
        v = pick(shortcuts, 269, 51)
        check("shortcuts landscape row: no labels", v.chips == 4 && !v.labels)
        v = pick(shortcuts, 700, 220)
        check("shortcuts very wide: grid", v.layout == WidgetLayout.SHORTCUTS_GRID)
        v = pick(shortcuts, 700, 100)
        check("shortcuts very wide row: full labels", v.layout == WidgetLayout.SHORTCUTS_ROW && v.labels && !v.brief)
        // Every size: labels need two lines of room, four full ones 264dp.
        for (width in 60..760 step 7) {
            for (height in 30..420 step 7) {
                val variant = pick(shortcuts, width, height)
                if (variant.labels && variant.layout == WidgetLayout.SHORTCUTS_ROW && height >= 40) {
                    check("shortcuts ${width}x$height: labelled row needs 80dp", height + 1 >= 80)
                    if (variant.chips == 4 && !variant.brief) {
                        check("shortcuts ${width}x$height: full labels need 264dp", width + 1 >= 264)
                    }
                }
            }
        }
    }

    // ----------------------------------------------- the launcher's rule
    run {
        // The same choice as RemoteViews.findBestFitLayout: a size one dp
        // under a variant still gets it (ceil + 1), a tie keeps the first.
        val two = listOf(
            WidgetVariant(100, 100, WidgetLayout.SQUARE),
            WidgetVariant(200, 100, WidgetLayout.LOW),
        )
        equal("fits at one dp under", WidgetLogic.pick(two, 199.2f, 100f).layout, WidgetLayout.LOW)
        equal("does not fit two dp under", WidgetLogic.pick(two, 198f, 100f).layout, WidgetLayout.SQUARE)
        val tie = listOf(
            WidgetVariant(100, 100, WidgetLayout.SQUARE),
            WidgetVariant(100, 100, WidgetLayout.LOW),
        )
        equal("tie keeps the first", WidgetLogic.pick(tie, 150f, 150f).layout, WidgetLayout.SQUARE)
    }

    // ------------------------------------------------------- text sizes
    run {
        equal("text at scale 1", WidgetLogic.cappedTextDp(14f, 1f), 14f)
        equal("text at scale 1.15", WidgetLogic.cappedTextDp(14f, 1.15f), 14f * 1.15f)
        equal("text capped at 1.3", WidgetLogic.cappedTextDp(14f, 2f), 14f * 1.3f)
        equal("small fonts are followed", WidgetLogic.cappedTextDp(14f, 0.85f), 14f * 0.85f)
        equal("bad scale", WidgetLogic.cappedTextDp(14f, Float.NaN), 14f)
        equal("zero scale", WidgetLogic.cappedTextDp(14f, 0f), 14f)
        // The pill (48dp of content) holds its two lines at the cap:
        // line heights about 1.2 x the text size, 2dp between them.
        val lines = (WidgetLogic.cappedTextDp(14f, 3f) + WidgetLogic.cappedTextDp(12f, 3f)) * 1.2f + 2f
        check("pill texts fit at the largest font ($lines)", lines <= 48f)
    }

    // --------------------------------------------------------- position
    run {
        equal("paused: stays", WidgetLogic.positionNow(42_000, 1_000, 61_000, false, 1f, 200_000), 42_000L)
        equal("playing: goes on", WidgetLogic.positionNow(42_000, 1_000, 61_000, true, 1f, 200_000), 102_000L)
        equal("playing faster", WidgetLogic.positionNow(0, 1_000, 11_000, true, 1.5f, 200_000), 15_000L)
        equal("never past the end", WidgetLogic.positionNow(190_000, 1_000, 61_000, true, 1f, 200_000), 200_000L)
        equal("clock went back", WidgetLogic.positionNow(42_000, 61_000, 1_000, true, 1f, 200_000), 42_000L)
        equal("no length", WidgetLogic.positionNow(42_000, 1_000, 2_000, true, 1f, 0), 43_000L)
        equal("negative position", WidgetLogic.positionNow(-5, 0, 0, false, 1f, 0), 0L)

        equal("bar at a quarter", WidgetLogic.progress(50_000, 200_000), 250)
        equal("bar without a length", WidgetLogic.progress(50_000, 0), 0)
        equal("bar past the end", WidgetLogic.progress(300_000, 200_000), 1000)
        equal("bar at the start", WidgetLogic.progress(0, 200_000), 0)
    }

    // -------------------------------------------------- honest time row
    run {
        fun mode(
            hasItem: Boolean = true,
            live: Boolean = false,
            playing: Boolean = false,
            speed: Float = 1f,
            duration: Long = 200_000,
            known: Boolean = true,
        ) = WidgetLogic.timesMode(hasItem, live, playing, speed, duration, known)
        equal("no song", mode(hasItem = false), TimesMode.HIDDEN)
        equal("radio", mode(live = true, playing = true), TimesMode.LIVE)
        equal("radio after the app closed", mode(live = true, known = false), TimesMode.LIVE)
        equal("paused", mode(), TimesMode.STILL)
        equal("playing", mode(playing = true), TimesMode.TICKING)
        equal("playing at 1.25x: no clock", mode(playing = true, speed = 1.25f), TimesMode.DURATION_ONLY)
        equal("playing slower, no length", mode(playing = true, speed = 0.8f, duration = 0), TimesMode.HIDDEN)
        equal("closed while playing: unknown", mode(known = false), TimesMode.HIDDEN)
    }

    // ----------------------------------------------------------- colours
    run {
        equal("alpha set", WidgetLogic.withAlpha(0xFF112233.toInt(), 0x80), 0x80112233.toInt())
        equal("alpha clamped", WidgetLogic.withAlpha(0x00112233, 999), 0xFF112233.toInt())
        equal("alpha zero", WidgetLogic.withAlpha(0xFF112233.toInt(), -4), 0x00112233)
        check("light", !WidgetLogic.isNight("light", true))
        check("dark", WidgetLogic.isNight("dark", false))
        check("system by night", WidgetLogic.isNight("system", true))
        check("system by day", !WidgetLogic.isNight("system", false))
        check("unknown mode follows the phone", WidgetLogic.isNight("?", true))
    }

    println(if (failures == 0) "OK  $checks checks" else "$failures of $checks checks failed")
    if (failures != 0) exitProcess(1)
}
