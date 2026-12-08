/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package com.orikami.breeze.platform

import android.annotation.SuppressLint
import android.app.UiModeManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.net.Uri
import android.os.Build

/**
 * Tells whether the phone is connected to a car: Android Auto's connection
 * state (the provider the androidx car library reads, without the library)
 * or the system car mode. Reports the current state first, then changes.
 */
class CarConnectionWatcher(
    private val context: Context,
    private val onChange: (Boolean) -> Unit,
) {
    companion object {
        private const val CONNECTION_AUTHORITY = "androidx.car.app.connection"
        private const val CONNECTION_STATE = "CarConnectionState"
        private const val CONNECTION_UPDATED =
            "androidx.car.app.connection.action.CAR_CONNECTION_UPDATED"
    }

    private var last: Boolean? = null
    private var registered = false
    private var stopped = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = check()
    }

    // Before Android 13 a runtime receiver takes no export flag (the car
    // connection and car mode broadcasts come from other apps / the system).
    @SuppressLint("UnspecifiedRegisterReceiverFlag")
    fun start() {
        val filter = IntentFilter().apply {
            addAction(UiModeManager.ACTION_ENTER_CAR_MODE)
            addAction(UiModeManager.ACTION_EXIT_CAR_MODE)
            addAction(CONNECTION_UPDATED)
        }
        try {
            if (Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                context.registerReceiver(receiver, filter)
            }
            registered = true
        } catch (_: Exception) {
        }
        check()
    }

    fun stop() {
        stopped = true
        if (registered) {
            try {
                context.unregisterReceiver(receiver)
            } catch (_: Exception) {
            }
            registered = false
        }
    }

    private fun check() {
        NowPlayingStore.worker.execute {
            val connected = carMode() || projectionState() > 0
            NowPlayingStore.main.post {
                if (stopped || connected == last) return@post
                last = connected
                onChange(connected)
            }
        }
    }

    private fun carMode(): Boolean {
        val uiMode = context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        return uiMode?.currentModeType == Configuration.UI_MODE_TYPE_CAR
    }

    /** 0 not connected, 1 Android Automotive, 2 Android Auto. */
    private fun projectionState(): Int = try {
        val uri = Uri.Builder().scheme("content").authority(CONNECTION_AUTHORITY).build()
        context.contentResolver.query(uri, arrayOf(CONNECTION_STATE), null, null, null)
            ?.use { cursor ->
                val column = cursor.getColumnIndex(CONNECTION_STATE)
                if (column >= 0 && cursor.moveToNext()) cursor.getInt(column) else 0
            } ?: 0
    } catch (_: Exception) {
        0
    }
}
