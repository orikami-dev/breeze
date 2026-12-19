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

/*
 * Breeze 3.1: tests of CarArtSize.kt (the small covers of the car's
 * lists), run on a plain JVM by scripts/test_car_art_trust.sh.
 */

fun carArtSizeChecks(check: (String, Boolean) -> Unit) {
    // What the app asks.
    check("300 asked", CarArtSize.parse("300") == 300)
    check("no size: full", CarArtSize.parse(null) == null)
    check("empty: full", CarArtSize.parse("") == null)
    check("too small: full", CarArtSize.parse("8") == null)
    check("too big: full", CarArtSize.parse("4096") == null)
    check("not a number: full", CarArtSize.parse("3e2") == null)
    check("negative: full", CarArtSize.parse("-300") == null)
    check("huge number: full", CarArtSize.parse("99999999999999") == null)

    // When a copy is made.
    check("1280 x 720 to 300", CarArtSize.needsShrink(1280, 720, 300))
    check("544 x 544 to 300", CarArtSize.needsShrink(544, 544, 300))
    check("320 x 180 kept", !CarArtSize.needsShrink(320, 180, 300))
    check("360 x 360 kept (close enough)", !CarArtSize.needsShrink(360, 360, 300))
    check("unreadable kept", !CarArtSize.needsShrink(-1, -1, 300))

    // Decoding at a lower size, never under the size asked.
    check("sample of 1280 x 720", CarArtSize.sampleSize(1280, 720, 300) == 2)
    check("sample of 3000 x 3000", CarArtSize.sampleSize(3000, 3000, 300) == 8)
    check("sample of 500 x 500", CarArtSize.sampleSize(500, 500, 300) == 1)
    check("sample of nothing", CarArtSize.sampleSize(0, 0, 300) == 1)
    for ((w, h) in listOf(1280 to 720, 3000 to 3000, 4000 to 3000, 640 to 480, 301 to 2000)) {
        val sample = CarArtSize.sampleSize(w, h, 300)
        check("$w x $h sampled keeps 300", minOf(w, h) / sample >= 300)
    }

    // The final size: short side at the size asked, ratio kept.
    check("640 x 360 to 533 x 300", CarArtSize.scaled(640, 360, 300) == (533 to 300))
    check("750 x 750 to 300 x 300", CarArtSize.scaled(750, 750, 300) == (300 to 300))
    check("smaller stays", CarArtSize.scaled(200, 100, 300) == (200 to 100))

    // One copy per picture and size.
    check("names differ by size", CarArtSize.thumbName("ab", 300) != CarArtSize.thumbName("ab", 200))
    check("names end like the cache's", CarArtSize.thumbName("ab", 300).endsWith(".img"))

    // Slow notes: one per few seconds.
    check("first note", CarArtSize.mayNote(10_000, 0))
    check("too soon", !CarArtSize.mayNote(11_000, 10_000))
    check("later", CarArtSize.mayNote(15_000, 10_000))
}
