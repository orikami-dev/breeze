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

import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Breeze 3.0 « Écrans »: tells the app it runs on a TV (Android TV,
 * Google TV), on its own channel `ongaku_android/tv` (lib/ongaku/tv/).
 * The UI mode is the TV one, or the device has the leanback feature.
 * No permission.
 */
object TvChannel {
    private var channel: MethodChannel? = null

    fun attach(context: Context, messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "ongaku_android/tv").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTv" -> result.success(isTv(context))
                    "capabilities" -> result.success(capabilities(context))
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /**
     * Breeze 3.1.1: what this device can open, so a TV hides the settings
     * rows that would lead nowhere (no file picker, no browser...). Only
     * asks Android whether an app answers each intent (the <queries> of
     * this plugin's manifest); nothing is opened.
     */
    fun capabilities(context: Context): Map<String, Boolean> {
        val pm = context.packageManager
        fun answers(intent: Intent): Boolean = try {
            intent.resolveActivity(pm) != null
        } catch (e: Exception) {
            false
        }
        val open = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        val create = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/octet-stream")
        val tree = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        val browser = Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com"))
            .addCategory(Intent.CATEGORY_BROWSABLE)
        val share = Intent(Intent.ACTION_SEND).setType("application/octet-stream")
        return mapOf(
            "documents" to (answers(open) && answers(create)),
            "folders" to answers(tree),
            "browser" to answers(browser),
            "share" to answers(share),
        )
    }

    fun isTv(context: Context): Boolean {
        val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        if (uiMode?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION) return true
        return context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }
}
