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

import android.annotation.SuppressLint
import android.content.Context
import android.net.wifi.WifiManager
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Breeze 3.0 « Diffuser » (lib/ongaku/cast/), on its own channel
 * `ongaku_android/diffuser`. Two locks, no new permission (WAKE_LOCK and
 * CHANGE_WIFI_MULTICAST_STATE are already in the app's manifest, both
 * granted at install):
 *
 * - `multicast`: Android drops multicast packets for apps by default; the
 *   search for TVs and speakers (mDNS, SSDP) holds this lock only while
 *   the output list is open;
 * - `casting`: while a TV or speaker plays, the phone is the remote and
 *   the relay of the songs. A partial wake lock (and a Wi-Fi lock, which
 *   only helps before Android 14) keeps them going with the screen off.
 *   Released as soon as the casting ends, at the latest after 6 hours.
 */
object BreezeCastLocks : MethodChannel.MethodCallHandler {
    private const val CHANNEL = "ongaku_android/diffuser"
    private const val MAX_HOLD_MS = 6L * 60 * 60 * 1000

    private var app: Context? = null
    private var channel: MethodChannel? = null
    private var multicast: WifiManager.MulticastLock? = null
    private var wake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    fun attach(context: Context, messenger: BinaryMessenger) {
        app = context.applicationContext
        channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
        setMulticast(false)
        setCasting(false)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val on = call.argument<Boolean>("on") == true
        try {
            when (call.method) {
                "multicast" -> result.success(setMulticast(on))
                "casting" -> result.success(setCasting(on))
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("diffuser", e.message, null)
        }
    }

    private fun wifiManager(): WifiManager? =
        app?.applicationContext?.getSystemService(Context.WIFI_SERVICE) as? WifiManager

    @Synchronized
    private fun setMulticast(on: Boolean): Boolean {
        if (on) {
            if (multicast?.isHeld == true) return true
            val lock = wifiManager()?.createMulticastLock("breeze:cast-search") ?: return false
            lock.setReferenceCounted(false)
            lock.acquire()
            multicast = lock
            return true
        }
        multicast?.let { if (it.isHeld) it.release() }
        multicast = null
        return false
    }

    @SuppressLint("WakelockTimeout")
    @Suppress("DEPRECATION")
    @Synchronized
    private fun setCasting(on: Boolean): Boolean {
        if (on) {
            val context = app ?: return false
            if (wake?.isHeld != true) {
                val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                wake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "breeze:casting").also {
                    it.setReferenceCounted(false)
                    it.acquire(MAX_HOLD_MS)
                }
            }
            if (wifi?.isHeld != true) {
                wifi = wifiManager()
                    ?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "breeze:casting")
                    ?.also {
                        it.setReferenceCounted(false)
                        it.acquire()
                    }
            }
            return true
        }
        wake?.let { if (it.isHeld) it.release() }
        wake = null
        wifi?.let { if (it.isHeld) it.release() }
        wifi = null
        return false
    }
}
