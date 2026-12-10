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

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * Breeze 2.4: what the floating lyrics bubble decides without Android:
 * where it may go, where it snaps, when a touch is a drag, when it is over
 * « Fermer ». No android.* import here, so scripts/test_widget_logic.sh
 * runs BubbleLogicTest.kt on a plain JVM.
 */

/** The part of the screen the bubble may use (pixels): the display minus
 *  the status and navigation bars and the camera cutout. */
data class BubbleArea(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    val width: Int get() = max(0, right - left)
    val height: Int get() = max(0, bottom - top)
}

data class BubblePoint(val x: Int, val y: Int)

/** A place kept as fractions of the free room, so it survives a rotation
 *  and the Fold's other screen. */
data class BubbleFractions(val x: Float, val y: Float)

object BubbleLogic {
    /** Under the middle of the screen, like subtitles. */
    val DEFAULT_PLACE = BubbleFractions(0.5f, 0.72f)

    /** The pill's widest, and the gap to the screen's edges (dp). */
    const val MAX_WIDTH_DP = 360f
    const val MARGIN_DP = 12f

    /** The collapsed dot (dp). */
    const val DOT_DP = 44f

    /** The finger is over « Fermer » within this distance of its centre (dp). */
    const val CLOSE_RADIUS_DP = 64f

    /** Text sizes (sp) of the line for « Petite », « Moyenne », « Grande ». */
    fun lineSp(size: String): Float = when (size) {
        "small" -> 14f
        "large" -> 19f
        else -> 16f
    }

    /** The next line, smaller. */
    fun nextSp(size: String): Float = (lineSp(size) * 0.8f * 10f).roundToInt() / 10f

    /** The pill's width in an area [areaWidth] wide. */
    fun pillWidth(areaWidth: Int, maxWidth: Int, margin: Int): Int =
        max(1, min(areaWidth - 2 * margin, maxWidth))

    /** Keeps a [w] x [h] window inside [area], [margin] from its edges (the
     *  top left corner when it is larger than the area). */
    fun clamp(x: Int, y: Int, w: Int, h: Int, area: BubbleArea, margin: Int): BubblePoint {
        val minX = area.left + margin
        val minY = area.top + margin
        val maxX = max(minX, area.right - margin - w)
        val maxY = max(minY, area.bottom - margin - h)
        return BubblePoint(x.coerceIn(minX, maxX), y.coerceIn(minY, maxY))
    }

    /** Where a stored place puts a [w] x [h] window in [area]. */
    fun fromFractions(place: BubbleFractions, w: Int, h: Int, area: BubbleArea, margin: Int): BubblePoint {
        val roomX = max(0, area.width - 2 * margin - w)
        val roomY = max(0, area.height - 2 * margin - h)
        val fx = place.x.coerceIn(0f, 1f).let { if (it.isNaN()) 0.5f else it }
        val fy = place.y.coerceIn(0f, 1f).let { if (it.isNaN()) DEFAULT_PLACE.y else it }
        return clamp(
            area.left + margin + (fx * roomX).roundToInt(),
            area.top + margin + (fy * roomY).roundToInt(),
            w, h, area, margin,
        )
    }

    /** The place to remember for a window at [x], [y]. */
    fun toFractions(x: Int, y: Int, w: Int, h: Int, area: BubbleArea, margin: Int): BubbleFractions {
        val roomX = area.width - 2 * margin - w
        val roomY = area.height - 2 * margin - h
        val fx = if (roomX > 0) (x - area.left - margin).toFloat() / roomX else 0.5f
        val fy = if (roomY > 0) (y - area.top - margin).toFloat() / roomY else DEFAULT_PLACE.y
        return BubbleFractions(fx.coerceIn(0f, 1f), fy.coerceIn(0f, 1f))
    }

    /**
     * Where the bubble settles when let go: inside the area; the collapsed
     * dot also goes to the nearer side, like a chat head, so it never sits
     * over the middle of an app.
     */
    fun snap(x: Int, y: Int, w: Int, h: Int, area: BubbleArea, margin: Int, collapsed: Boolean): BubblePoint {
        val inside = clamp(x, y, w, h, area, margin)
        if (!collapsed) return inside
        val centre = inside.x + w / 2
        val middle = area.left + area.width / 2
        val side = if (centre < middle) area.left + margin else area.right - margin - w
        return clamp(side, inside.y, w, h, area, margin)
    }

    /** A touch that moved farther than [slop] is a drag, not a tap. */
    fun isDrag(dx: Float, dy: Float, slop: Float): Boolean = dx * dx + dy * dy > slop * slop

    /** Whether the bubble's centre ([cx], [cy]) is over the « Fermer »
     *  target centred on [tx], [ty]. */
    fun overClose(cx: Float, cy: Float, tx: Float, ty: Float, radius: Float): Boolean {
        val dx = cx - tx
        val dy = cy - ty
        return dx * dx + dy * dy <= radius * radius
    }

    /** The key a place is kept under: one per screen size and orientation
     *  (the Fold's cover and inner screens, portrait and landscape). */
    fun placeKey(widthDp: Int, heightDp: Int): String {
        // Rounded, so a bar showing or hiding does not lose the place.
        fun round(v: Int) = (v + 24) / 48 * 48
        return "place.${round(widthDp)}x${round(heightDp)}"
    }

    /** Lines too long for a pill are cut (the app sends whole lines). */
    fun trimLine(text: String, max: Int = 200): String {
        val clean = text.replace(Regex("\\s+"), " ").trim()
        return if (clean.length <= max) clean else clean.take(max - 1).trimEnd() + "…"
    }
}
