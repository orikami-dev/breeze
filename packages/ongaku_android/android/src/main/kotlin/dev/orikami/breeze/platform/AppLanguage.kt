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

import android.app.LocaleManager
import android.content.Context
import android.os.Build
import android.os.LocaleList

/**
 * Breeze 3.1: Android 13+'s « Langue des applis » (Settings > Apps > Breeze >
 * Language). The languages offered there are res/xml/locales_config.xml (the
 * app's own list); this reads and writes the choice through the platform's
 * LocaleManager (no AppCompat in the app since 3.0.3). The rule that keeps
 * it and the app's own setting together is in Dart
 * (lib/ongaku/android/app_language.dart).
 */
object AppLanguage {
    /**
     * The language chosen for Breeze in the system as a BCP 47 tag, "" when
     * it follows the phone's language, null before Android 13.
     */
    fun get(context: Context): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return null
        return try {
            val manager = context.getSystemService(LocaleManager::class.java) ?: return null
            manager.applicationLocales.toLanguageTags()
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Sets it ([tag] "" goes back to the phone's language). False before
     * Android 13 or when the system refuses.
     */
    fun set(context: Context, tag: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return false
        return try {
            val manager = context.getSystemService(LocaleManager::class.java) ?: return false
            manager.applicationLocales =
                if (tag.isBlank()) LocaleList.getEmptyLocaleList() else LocaleList.forLanguageTags(tag)
            true
        } catch (_: Exception) {
            false
        }
    }
}
