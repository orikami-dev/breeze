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
 * Breeze 2.4: tests of BubbleLogic.kt (the floating lyrics bubble), run on
 * a plain JVM by scripts/test_bubble_logic.sh.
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

fun main() {
    // A phone in portrait: status bar 100 px, navigation bar 60 px.
    val phone = BubbleArea(0, 100, 1080, 2340)
    val margin = 30

    // Inside the screen, whatever the finger did.
    equal("clamp left/top", BubbleLogic.clamp(-500, -500, 400, 120, phone, margin), BubblePoint(30, 130))
    equal("clamp right/bottom", BubbleLogic.clamp(5000, 5000, 400, 120, phone, margin), BubblePoint(650, 2190))
    equal("clamp keeps a place inside", BubbleLogic.clamp(300, 900, 400, 120, phone, margin), BubblePoint(300, 900))
    // Larger than the area: its top left corner.
    equal("clamp too large", BubbleLogic.clamp(200, 200, 2000, 3000, phone, margin), BubblePoint(30, 130))

    // A cutout on the left (landscape): never under it.
    val landscape = BubbleArea(110, 0, 2340, 1020)
    equal("cutout respected", BubbleLogic.clamp(0, 400, 400, 120, landscape, margin).x, 140)

    // The pill keeps its width under the max, and never wider than the room.
    equal("pill max width", BubbleLogic.pillWidth(1080, 945, margin), 945)
    equal("pill on the cover screen", BubbleLogic.pillWidth(800, 945, margin), 740)
    equal("pill never zero", BubbleLogic.pillWidth(10, 945, margin), 1)

    // Snap: the open pill stays where it is let go; the dot goes to a side.
    equal("snap open", BubbleLogic.snap(300, 900, 400, 120, phone, margin, collapsed = false), BubblePoint(300, 900))
    equal("snap dot left", BubbleLogic.snap(300, 900, 120, 120, phone, margin, collapsed = true), BubblePoint(30, 900))
    equal("snap dot right", BubbleLogic.snap(700, 900, 120, 120, phone, margin, collapsed = true), BubblePoint(930, 900))
    equal("snap dot inside", BubbleLogic.snap(700, -50, 120, 120, phone, margin, collapsed = true), BubblePoint(930, 130))

    // A place survives a rotation / the other screen of the Fold.
    val place = BubbleLogic.toFractions(650, 2190, 400, 120, phone, margin)
    equal("fractions bottom right", place, BubbleFractions(1f, 1f))
    val inner = BubbleArea(0, 80, 1812, 2176)
    equal("bottom right on the inner screen", BubbleLogic.fromFractions(place, 400, 120, inner, margin), BubblePoint(1382, 2026))
    val middle = BubbleLogic.toFractions(340, 1160, 400, 120, phone, margin)
    val back = BubbleLogic.fromFractions(middle, 400, 120, phone, margin)
    check("round trip within a pixel", kotlin.math.abs(back.x - 340) <= 1 && kotlin.math.abs(back.y - 1160) <= 1)
    equal("NaN place", BubbleLogic.fromFractions(BubbleFractions(Float.NaN, Float.NaN), 400, 120, phone, margin),
        BubbleLogic.fromFractions(BubbleLogic.DEFAULT_PLACE, 400, 120, phone, margin))
    // No room: the middle, not a division by zero.
    equal("no room", BubbleLogic.toFractions(30, 130, 1020, 2180, phone, margin), BubbleFractions(0.5f, BubbleLogic.DEFAULT_PLACE.y))

    // One place per screen and orientation.
    check("cover and inner differ", BubbleLogic.placeKey(360, false) != BubbleLogic.placeKey(673, false))
    check("portrait and landscape differ", BubbleLogic.placeKey(360, false) != BubbleLogic.placeKey(360, true))
    equal("same screen, same key", BubbleLogic.placeKey(360, false), BubbleLogic.placeKey(360, false))

    // Touches.
    check("small move is a tap", !BubbleLogic.isDrag(3f, 4f, 8f))
    check("long move is a drag", !BubbleLogic.isDrag(5f, 6f, 8f) && BubbleLogic.isDrag(6f, 8f, 8f))
    check("over close", BubbleLogic.overClose(540f, 2200f, 540f, 2250f, 64f))
    check("not over close", !BubbleLogic.overClose(540f, 1800f, 540f, 2250f, 64f))

    // Text.
    equal("sizes", listOf("small", "medium", "large", "odd").map(BubbleLogic::lineSp), listOf(14f, 16f, 19f, 16f))
    check("next line smaller", BubbleLogic.nextSp("large") < BubbleLogic.lineSp("large"))
    equal("trim spaces", BubbleLogic.trimLine("  a \n  b  "), "a b")
    val long = BubbleLogic.trimLine("x".repeat(500))
    check("long line cut", long.length == 200 && long.endsWith("…"))

    println("BubbleLogic: $checks checks, $failures failed")
    if (failures > 0) exitProcess(1)
}
