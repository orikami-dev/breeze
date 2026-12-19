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
 * Breeze 3.0.3: who the artwork provider ([CarArtProvider]) serves files
 * outside the app's own storage and downloads to.
 *
 * A package name alone proves nothing: on a phone where the real app is not
 * installed (no Android Automotive media app on a phone, no Wear OS app
 * without a watch), any app can be installed under that name. So a media
 * client is trusted when its name is known AND it is the real one: part of
 * the system image, or signed with the key its maker publishes (the
 * release keys of Android's own list of media browser callers,
 * `allowed_media_browser_callers.xml` of the Universal Android Music
 * Player sample, read 2026-12).
 *
 * Breeze 3.1: one rule with the media browser service. The same table is in
 * packages/audio_service/.../OndeaCallerCheck.java (PINNED), which also
 * trusts these clients by their key (and, as before, any system app and
 * apps signed like Google Play services): every caller trusted here is
 * trusted there. test/breeze_caller_trust_test.dart fails when the two
 * tables differ: change both.
 *
 * No android.* import: tested on a plain JVM (scripts/test_car_art_trust.sh).
 */
object CarArtTrust {
    /** SHA-256 of the signing certificates, lower-case hex, by package. */
    private val RELEASE_KEYS: Map<String, Set<String>> = mapOf(
        // Android Auto (and its rotated key)
        "com.google.android.projection.gearhead" to setOf(
            "fdb00c43dbde8b51cb312aa81d3b5fa17713adb94b28f598d77f8eb89daceedf",
            "1ca8dcc0bed3cbd872d2cb791200c0292ca9975768a82d676b8b424fb65b5295",
        ),
        // Android Automotive OS: only ever part of the system
        "com.android.car.media" to emptySet(),
        "com.google.android.carassistant" to setOf(
            "74b6fbf710e8d90d44d340125889b42306a62c4379d0e5a66220e3a68abf90e2",
        ),
        // Media controls, media resumption: only ever part of the system
        "com.android.systemui" to emptySet(),
        // Assistant
        "com.google.android.googlequicksearchbox" to setOf(
            "f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83",
        ),
        // Wear OS companion
        "com.google.android.wearable.app" to setOf(
            "85cd5973541be6f477d847a0bcc6aa2527684b819cd5968529664cb07157b6fe",
        ),
    )

    fun isKnownClient(packageName: String?): Boolean =
        packageName != null && RELEASE_KEYS.containsKey(packageName)

    /**
     * Whether [packageName] is a media client to serve. [system]: the
     * package is part of the system image (or an update of one that is).
     * [certificates]: the SHA-256 of its signing certificates, as hex
     * (any case, with or without `:`).
     */
    fun trusted(packageName: String?, system: Boolean, certificates: Collection<String>): Boolean {
        val keys = RELEASE_KEYS[packageName ?: return false] ?: return false
        if (system) return true
        return certificates.any { normalize(it) in keys }
    }

    fun normalize(digest: String): String =
        digest.filter { it != ':' && !it.isWhitespace() }.lowercase()

    fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it) }
}
