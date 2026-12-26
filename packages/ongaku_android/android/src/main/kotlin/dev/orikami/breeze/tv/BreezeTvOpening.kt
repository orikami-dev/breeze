/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

@file:Suppress("ClassName")

package dev.orikami.breeze.tv

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Breeze 3.3 (Orikami, 2026-12-26: « accorder le logo Breeze au démarrage
 * avec le thème »): what a TV's launcher card opens.
 *
 * Android draws the opening screen before the app runs, with the theme the
 * manifest gives to the entry that was opened. An activity-alias takes its
 * target's: the logo kept Breeze's own colours. So each theme has a small
 * activity with its own opening screen (values/breeze_tv_launch.xml). It
 * shows the app and ends at once, before drawing anything itself: Android
 * hands its opening screen over to the app, until the app's first picture.
 *
 * One of them is enabled, the theme's (OngakuSoundPlugin.TV_ALIAS); their
 * names are the ones of the aliases of the 3303 build.
 */
abstract class BreezeTvOpening : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(Intent.ACTION_MAIN)
                .setClassName(this, "com.ryanheise.audioservice.AudioServiceActivity"),
        )
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(0, 0)
    }
}

class ongaku : BreezeTvOpening()

class washi : BreezeTvOpening()

class sumi : BreezeTvOpening()

class ai : BreezeTvOpening()

class matcha : BreezeTvOpening()

class sakura : BreezeTvOpening()

class kin : BreezeTvOpening()
