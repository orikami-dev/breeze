/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package com.orikami.breeze.transfer

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import java.util.Locale

/**
 * "Importer dans Ondéa" in the top row of the share sheet (Direct Share):
 * a sharing shortcut matching the share-target of res/xml/shortcuts.xml.
 * Choosing it sends the shared link to Ondéa's screen like the app icon of
 * the share sheet does.
 */
object OndeaShareShortcut {
    private const val ID = "ondea_import"
    private const val CATEGORY = "com.orikami.breeze.category.IMPORT_PLAYLIST"

    fun publish(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        try {
            val manager = context.getSystemService(ShortcutManager::class.java) ?: return
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: return
            val french = Locale.getDefault().language == "fr"
            val label = if (french) "Importer dans Breeze" else "Import to Breeze"
            val iconId = context.resources.getIdentifier(
                "ic_launcher", "mipmap", context.packageName,
            )
            val builder = ShortcutInfo.Builder(context, ID)
                .setShortLabel(label)
                .setLongLabel(label)
                .setCategories(setOf(CATEGORY))
                .setIntent(Intent(Intent.ACTION_VIEW).setComponent(launch.component))
            if (iconId != 0) builder.setIcon(Icon.createWithResource(context, iconId))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) builder.setLongLived(true)
            val shortcut = builder.build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                manager.pushDynamicShortcut(shortcut)
            } else {
                manager.addDynamicShortcuts(listOf(shortcut))
            }
        } catch (e: Exception) {
            // Only a shortcut: the share sheet still lists the app.
        }
    }
}
