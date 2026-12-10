/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.storage

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Two small things Dart cannot ask Android by itself:
 * - the network in use (Wi-Fi, mobile data, metered or not), and its
 *   changes, so the listening cache and smart downloads wait for Wi-Fi and
 *   the data saver only acts on mobile data;
 * - the free and total space of the volume holding a path.
 */
class OndeaStoragePlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler {

    private lateinit var context: Context
    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var sink: EventChannel.EventSink? = null
    private var callback: ConnectivityManager.NetworkCallback? = null
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "ondea/storage").also {
            it.setMethodCallHandler(this)
        }
        events = EventChannel(binding.binaryMessenger, "ondea/storage/network").also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopWatching()
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        methods = null
        events = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "network" -> result.success(networkState())
            "space" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty()) {
                    result.error("bad_path", "path is required", null)
                    return
                }
                try {
                    val stat = StatFs(path)
                    result.success(
                        mapOf("free" to stat.availableBytes, "total" to stat.totalBytes),
                    )
                } catch (e: IllegalArgumentException) {
                    result.success(null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun manager(): ConnectivityManager? =
        context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private fun networkState(caps: NetworkCapabilities? = null): Map<String, Any> {
        val cm = manager() ?: return mapOf("type" to "unknown", "metered" to false)
        val capabilities = caps ?: cm.getNetworkCapabilities(cm.activeNetwork)
            ?: return mapOf("type" to "none", "metered" to false)
        val type = when {
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
            else -> "other"
        }
        val metered = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        return mapOf("type" to type, "metered" to metered)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        sink?.success(networkState())
        val cm = manager() ?: return
        val watcher = object : ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                post(networkState(caps))
            }

            override fun onLost(network: Network) {
                post(networkState())
            }
        }
        try {
            cm.registerDefaultNetworkCallback(watcher)
            callback = watcher
        } catch (e: SecurityException) {
            callback = null
        } catch (e: RuntimeException) {
            callback = null
        }
    }

    override fun onCancel(arguments: Any?) {
        stopWatching()
    }

    private fun post(state: Map<String, Any>) {
        main.post { sink?.success(state) }
    }

    private fun stopWatching() {
        val watcher = callback
        callback = null
        sink = null
        if (watcher != null) {
            try {
                manager()?.unregisterNetworkCallback(watcher)
            } catch (e: RuntimeException) {
                // Already unregistered.
            }
        }
    }
}
