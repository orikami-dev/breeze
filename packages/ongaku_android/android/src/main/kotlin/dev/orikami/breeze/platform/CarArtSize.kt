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
 * Breeze 3.1: the small covers of the car's lists ([CarArtProvider], `?s=`).
 *
 * The rows of the car's lists (browse, search, queue) carried the cover at
 * full resolution: a 1280 px picture decoded by the car for a 64 dp square,
 * dozens per list. The app now asks for about 300 px ([parse]); the
 * provider shrinks the picture once and keeps the small copy on disk
 * ([thumbName], a bounded cache). The song playing still gets its picture
 * at full size (no `s`).
 *
 * No android.* import: tested on a plain JVM (scripts/test_car_art_trust.sh).
 */
object CarArtSize {
    /** Sizes the provider makes; anything else is served at full size. */
    const val MIN = 64
    const val MAX = 1024

    /** The size asked in `?s=`, or null (full size, or a bad value). */
    fun parse(value: String?): Int? {
        if (value.isNullOrEmpty() || value.length > 4 || !value.all { it in '0'..'9' }) return null
        val size = value.toInt()
        return if (size in MIN..MAX) size else null
    }

    /**
     * Whether a picture of [width] x [height] is worth shrinking to
     * [target]: its short side is clearly bigger (a quarter more).
     */
    fun needsShrink(width: Int, height: Int, target: Int): Boolean {
        if (width <= 0 || height <= 0 || target <= 0) return false
        return minOf(width, height).toLong() * 4 > target.toLong() * 5
    }

    /**
     * The decoder's `inSampleSize`: the largest power of two that keeps the
     * short side at [target] pixels or more (decoding at a lower size costs
     * less memory than decoding all of it).
     */
    fun sampleSize(width: Int, height: Int, target: Int): Int {
        if (width <= 0 || height <= 0 || target <= 0) return 1
        val short = minOf(width, height)
        var sample = 1
        while (sample < 64 && short / (sample * 2) >= target) sample *= 2
        return sample
    }

    /**
     * Width and height with the short side at [target], the ratio kept;
     * the same size when it is not bigger.
     */
    fun scaled(width: Int, height: Int, target: Int): Pair<Int, Int> {
        val short = minOf(width, height)
        if (short <= target || target <= 0) return width to height
        val w = maxOf(1, Math.round(width.toDouble() * target / short).toInt())
        val h = maxOf(1, Math.round(height.toDouble() * target / short).toInt())
        return w to h
    }

    /**
     * Name of the small copy of the picture [key] (a hex digest of what the
     * picture is: an address, or a file with its date and length).
     */
    fun thumbName(key: String, size: Int): String = "$key-$size.img"

    /** Requests slower than this are noted in the log. */
    const val SLOW_MS = 400L

    /** At most one note per [NOTE_EVERY_MS]: a scroll does not flood it. */
    const val NOTE_EVERY_MS = 5_000L

    /** Whether a note may be written at [now], the last one at [last]. */
    fun mayNote(now: Long, last: Long): Boolean = last == 0L || now - last >= NOTE_EVERY_MS
}
