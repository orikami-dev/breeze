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

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToLong

/*
 * Breeze 2.3: what the home screen widgets decide without Android: which
 * layout fits a size, what the time row shows, how large the texts may get.
 * No android.* import here, so scripts/test_widget_logic.sh runs
 * WidgetLogicTest.kt on a plain JVM.
 */

/** The layouts of the widget family (one XML file each). */
enum class WidgetLayout {
    /** Lecteur compact: the pill (also Lecteur on one row). */
    PILL,

    /** Lecteur 2 x 2: artwork with the title and play over it. */
    SQUARE,

    /** Lecteur on one tall row: artwork at the start, song and buttons. */
    LOW,

    /** Lecteur 4 x 2: artwork and song, position, buttons. */
    WIDE,

    /** Lecteur 3 rows and more: large artwork on top. */
    TALL,

    /** Raccourcis: chips in a row. */
    SHORTCUTS_ROW,

    /** Raccourcis: 2 x 2 tiles. */
    SHORTCUTS_GRID,
}

/**
 * One way to draw a widget, for sizes of at least [minWidth] x [minHeight]
 * (dp). The flags hide what does not fit.
 */
data class WidgetVariant(
    val minWidth: Int,
    val minHeight: Int,
    val layout: WidgetLayout,
    val texts: Boolean = true,
    val previous: Boolean = true,
    val next: Boolean = true,
    val like: Boolean = true,
    val times: Boolean = false,
    /** Raccourcis: how many chips (2 or 4), and their labels. */
    val chips: Int = 4,
    val labels: Boolean = true,
    /** Raccourcis: short labels, « Mix » and « Lecture ». */
    val brief: Boolean = false,
)

/** What the row under the artist shows. */
enum class TimesMode {
    /** Nothing: no song, or a position nobody knows. */
    HIDDEN,

    /** A radio: « EN DIRECT ». */
    LIVE,

    /** Playing at normal speed: the elapsed time counts by itself. */
    TICKING,

    /** Paused: the elapsed time and the bar, both exact. */
    STILL,

    /** Playing faster or slower: only the length (a clock would lie). */
    DURATION_ONLY,
}

object WidgetLogic {
    /** Large system fonts grow the widgets' texts up to this much. */
    const val MAX_FONT_SCALE = 1.3f

    /** The position bar's range. */
    const val PROGRESS_MAX = 1000

    /**
     * Lecteur compact, by width: artwork and play; then next; the song's
     * title and artist from 190dp; previous when there is room.
     */
    val compact: List<WidgetVariant> = listOf(
        WidgetVariant(110, 40, WidgetLayout.PILL, texts = false, previous = false, next = false),
        WidgetVariant(152, 40, WidgetLayout.PILL, texts = false, previous = false),
        WidgetVariant(190, 40, WidgetLayout.PILL, previous = false, next = false),
        WidgetVariant(220, 40, WidgetLayout.PILL, previous = false),
        WidgetVariant(304, 40, WidgetLayout.PILL),
    )

    /**
     * Lecteur: the pill on one row, the artwork square at 2 x 2, then the
     * cards: artwork beside the song when wider than tall, above it when
     * taller. Each kind of card is listed at several widths: Android picks
     * the closest size among those that fit, and without them a very wide
     * widget would get the pill, closer in width. 16 at most: the limit of
     * Android's size map.
     */
    val player: List<WidgetVariant> = compact + listOf(
        WidgetVariant(110, 110, WidgetLayout.SQUARE, previous = false, next = false, like = false),
        WidgetVariant(190, 110, WidgetLayout.LOW, previous = false, like = false),
        WidgetVariant(250, 110, WidgetLayout.LOW, previous = false),
        WidgetVariant(190, 192, WidgetLayout.TALL, previous = false),
        WidgetVariant(250, 176, WidgetLayout.WIDE, times = true),
        WidgetVariant(304, 176, WidgetLayout.WIDE, times = true),
        WidgetVariant(190, 290, WidgetLayout.TALL, previous = false, times = true),
        WidgetVariant(250, 290, WidgetLayout.TALL, times = true),
        WidgetVariant(304, 290, WidgetLayout.TALL, times = true),
        WidgetVariant(400, 290, WidgetLayout.WIDE, times = true),
        WidgetVariant(400, 420, WidgetLayout.TALL, times = true),
    )

    /**
     * Raccourcis: a row of chips, or 2 x 2 tiles from two rows up. Four
     * labels in full need 264dp; narrower, the short ones.
     */
    val shortcuts: List<WidgetVariant> = listOf(
        WidgetVariant(110, 40, WidgetLayout.SHORTCUTS_ROW, chips = 2, labels = false),
        WidgetVariant(196, 40, WidgetLayout.SHORTCUTS_ROW, labels = false),
        WidgetVariant(110, 80, WidgetLayout.SHORTCUTS_ROW, chips = 2, brief = true),
        WidgetVariant(196, 80, WidgetLayout.SHORTCUTS_ROW, brief = true),
        WidgetVariant(264, 80, WidgetLayout.SHORTCUTS_ROW),
        WidgetVariant(110, 150, WidgetLayout.SHORTCUTS_GRID, brief = true),
        WidgetVariant(196, 150, WidgetLayout.SHORTCUTS_GRID),
        WidgetVariant(264, 150, WidgetLayout.SHORTCUTS_GRID),
    )

    /**
     * The small « b » of the cards: with an artwork only (the idle state
     * shows a large one), and not on the narrow 4 x 2 card, where the
     * title needs the room.
     */
    fun showsBrand(variant: WidgetVariant, artwork: Boolean): Boolean = artwork && when (variant.layout) {
        WidgetLayout.TALL -> true
        WidgetLayout.WIDE -> variant.minWidth >= 304
        else -> false
    }

    /**
     * The variant for a widget of [width] x [height] dp: Android 12's own
     * rule (RemoteViews.findBestFitLayout), so the launcher picks the same
     * one from the size map as this does before Android 12. Among the
     * variants that fit, the closest to the size; the smallest when none
     * fits.
     */
    fun pick(variants: List<WidgetVariant>, width: Float, height: Float): WidgetVariant {
        var best: WidgetVariant? = null
        var bestDistance = Float.MAX_VALUE
        for (variant in variants) {
            val fits = ceil(width) + 1 > variant.minWidth && ceil(height) + 1 > variant.minHeight
            if (!fits) continue
            val dx = width - variant.minWidth
            val dy = height - variant.minHeight
            val distance = dx * dx + dy * dy
            if (best == null || distance < bestDistance) {
                best = variant
                bestDistance = distance
            }
        }
        return best ?: variants.minByOrNull { it.minWidth * it.minHeight }!!
    }

    /**
     * Size of a text of [baseSp] in dp, with the system's [fontScale]
     * followed up to [MAX_FONT_SCALE]: readable for large fonts, and the
     * pill keeps its shape.
     */
    fun cappedTextDp(baseSp: Float, fontScale: Float): Float {
        val scale = if (fontScale.isNaN() || fontScale <= 0f) 1f else fontScale
        return baseSp * min(scale, MAX_FONT_SCALE)
    }

    /**
     * Where the song is at [nowMs] (wall clock), from the position sent at
     * [sentAtMs]: it goes on while [playing], at [speed], up to the length.
     */
    fun positionNow(
        positionMs: Long,
        sentAtMs: Long,
        nowMs: Long,
        playing: Boolean,
        speed: Float,
        durationMs: Long,
    ): Long {
        var position = max(0L, positionMs)
        if (playing && sentAtMs > 0L && nowMs > sentAtMs) {
            position += ((nowMs - sentAtMs) * speed.toDouble()).roundToLong()
        }
        return if (durationMs > 0L) min(position, durationMs) else position
    }

    /** The bar's fill, 0 to [PROGRESS_MAX]. */
    fun progress(positionMs: Long, durationMs: Long): Int {
        if (durationMs <= 0L) return 0
        val ratio = positionMs.toDouble() / durationMs.toDouble()
        return (ratio * PROGRESS_MAX).roundToLong().toInt().coerceIn(0, PROGRESS_MAX)
    }

    /**
     * What the time row may show without lying. [positionKnown]: false
     * when the app was closed while playing (nobody saw where it stopped).
     */
    fun timesMode(
        hasItem: Boolean,
        live: Boolean,
        playing: Boolean,
        speed: Float,
        durationMs: Long,
        positionKnown: Boolean,
    ): TimesMode = when {
        !hasItem -> TimesMode.HIDDEN
        live -> TimesMode.LIVE
        !positionKnown -> TimesMode.HIDDEN
        !playing -> TimesMode.STILL
        speed > 0.99f && speed < 1.01f -> TimesMode.TICKING
        durationMs > 0L -> TimesMode.DURATION_ONLY
        else -> TimesMode.HIDDEN
    }

    /** [color] (0xAARRGGBB or 0xRRGGBB) with the opacity [alpha], 0 to 255. */
    fun withAlpha(color: Int, alpha: Int): Int =
        (color and 0x00FFFFFF) or (alpha.coerceIn(0, 255) shl 24)

    /** Whether the widgets are drawn for the night: the app's choice, or
     *  the phone's with « Système ». */
    fun isNight(mode: String, systemNight: Boolean): Boolean = when (mode) {
        "light" -> false
        "dark" -> true
        else -> systemNight
    }
}
