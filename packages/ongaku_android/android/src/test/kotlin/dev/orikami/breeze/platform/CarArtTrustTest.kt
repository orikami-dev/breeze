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
 * Breeze 3.0.3: tests of CarArtTrust.kt (who the artwork provider serves),
 * run on a plain JVM by scripts/test_car_art_trust.sh.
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

fun main() {
    val auto = "com.google.android.projection.gearhead"
    val autoKey = "fd:b0:0c:43:db:de:8b:51:cb:31:2a:a8:1d:3b:5f:a1:77:13:ad:b9:4b:28:f5:98:d7:7f:8e:b8:9d:ac:ee:df"
    val someKey = "00:11:22:33:44:55:66:77:88:99:aa:bb:cc:dd:ee:ff:00:11:22:33:44:55:66:77:88:99:aa:bb:cc:dd:ee:ff"

    // The real clients: part of the system, or signed by their maker.
    check("Android Auto in the system image", CarArtTrust.trusted(auto, true, emptyList()))
    check("Android Auto from the store, Google's key", CarArtTrust.trusted(auto, false, listOf(autoKey)))
    check("the key in capitals", CarArtTrust.trusted(auto, false, listOf(autoKey.uppercase())))
    check("the key without colons", CarArtTrust.trusted(auto, false, listOf(autoKey.replace(":", ""))))
    check(
        "the rotated key, old one first",
        CarArtTrust.trusted(
            auto,
            false,
            listOf(someKey, "1ca8dcc0bed3cbd872d2cb791200c0292ca9975768a82d676b8b424fb65b5295"),
        ),
    )
    check("system UI", CarArtTrust.trusted("com.android.systemui", true, emptyList()))
    check(
        "Wear OS app, Google's key",
        CarArtTrust.trusted(
            "com.google.android.wearable.app",
            false,
            listOf("85cd5973541be6f477d847a0bcc6aa2527684b819cd5968529664cb07157b6fe"),
        ),
    )

    // An app that only took a trusted name.
    check("a look-alike of Android Auto", !CarArtTrust.trusted(auto, false, listOf(someKey)))
    check("a look-alike with no certificate read", !CarArtTrust.trusted(auto, false, emptyList()))
    check(
        "the car media app's name on a phone",
        !CarArtTrust.trusted("com.android.car.media", false, listOf(someKey)),
    )
    check(
        "system UI's name outside the system",
        !CarArtTrust.trusted("com.android.systemui", false, listOf(autoKey)),
    )
    check(
        "the Wear OS name with Android Auto's key",
        !CarArtTrust.trusted("com.google.android.wearable.app", false, listOf(autoKey)),
    )

    // Anyone else, even part of the system or with a known key.
    check("another app", !CarArtTrust.trusted("com.example.player", false, listOf(autoKey)))
    check("another system app", !CarArtTrust.trusted("com.example.player", true, emptyList()))
    check("no package name", !CarArtTrust.trusted(null, true, listOf(autoKey)))
    check("an empty name", !CarArtTrust.trusted("", true, listOf(autoKey)))

    check("known client", CarArtTrust.isKnownClient(auto))
    check("unknown client", !CarArtTrust.isKnownClient("com.example.player"))
    check("no client", !CarArtTrust.isKnownClient(null))
    check("hex", CarArtTrust.hex(byteArrayOf(0, 15, -1)) == "000fff")

    // Breeze 3.1: the small covers (CarArtSizeTest.kt).
    carArtSizeChecks(::check)

    println("$checks checks, $failures failures")
    if (failures > 0) exitProcess(1)
}
