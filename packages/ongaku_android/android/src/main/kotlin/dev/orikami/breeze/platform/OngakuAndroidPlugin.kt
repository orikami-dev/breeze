/*
 *     Ondéa — an Apple Music style edition of Musify.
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
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware // Breeze 2.5: Réveil
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding // Breeze 2.5: Réveil
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Channel between Ondéa's player (Dart) and its Android surfaces: the home
 * screen widgets and the Quick Settings tile get the current song from
 * here, the car connection goes the other way.
 *
 * A plugin rather than code in the activity: when Android Auto starts the
 * app, the audio service creates the Flutter engine without any activity,
 * and plugins are the only code attached to every engine.
 */
class OngakuAndroidPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    companion object {
        /** The plugin of the running engine, if any (the player's). It only
         *  holds the application context. */
        @SuppressLint("StaticFieldLeak")
        @Volatile
        private var attached: OngakuAndroidPlugin? = null

        /**
         * Tells a running player that a launch action waits (the tile opened
         * the app, which may already be on screen and not resume).
         */
        fun notifyLaunchAction() {
            val plugin = attached ?: return
            NowPlayingStore.main.post {
                try {
                    plugin.methods.invokeMethod("launchAction", null)
                } catch (_: Exception) {
                }
            }
        }
    }

    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var car: EventChannel
    private var carWatcher: CarConnectionWatcher? = null
    private lateinit var bubble: MethodChannel // Breeze 2.4: LyricsBubble
    private lateinit var reveil: MethodChannel // Breeze 2.5: ReveilChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "ongaku_android")
        methods.setMethodCallHandler(this)
        attached = this
        bubble = MethodChannel(binding.binaryMessenger, "ongaku_android/bulle")
        LyricsBubble.attach(context, bubble)
        reveil = MethodChannel(binding.binaryMessenger, "ongaku_android/reveil") // Breeze 2.5
        ReveilChannel.attach(context, reveil)
        CasqueBridge.attach(context, binding.binaryMessenger) // Breeze 2.5
        car = EventChannel(binding.binaryMessenger, "ongaku_android/car")
        car.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                carWatcher?.stop()
                carWatcher = CarConnectionWatcher(context) { connected ->
                    events.success(connected)
                }.also { it.start() }
            }

            override fun onCancel(arguments: Any?) {
                carWatcher?.stop()
                carWatcher = null
            }
        })
        BackupFolderChannel.attach(context, binding.binaryMessenger) // Breeze 2.5: Sauvegarde automatique
        BreezeTagsPlugin.register(binding) // Breeze 2.5: « Modifier les infos » (BreezeTags.kt)
        BreezeRoutines.attach(binding) // Breeze 2.5: shortcuts of the playlists (BreezeLinks.kt)
        TvChannel.attach(context, binding.binaryMessenger) // Breeze 3.0: TV mode (TvChannel.kt)
        BreezeCastLocks.attach(context, binding.binaryMessenger) // Breeze 3.0: « Diffuser »
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        if (attached === this) attached = null
        methods.setMethodCallHandler(null)
        LyricsBubble.detach(bubble)
        ReveilChannel.detach(reveil) // Breeze 2.5
        CasqueBridge.detach() // Breeze 2.5
        car.setStreamHandler(null)
        carWatcher?.stop()
        carWatcher = null
        BackupFolderChannel.detach() // Breeze 2.5: Sauvegarde automatique
        TvChannel.detach() // Breeze 3.0
        BreezeCastLocks.detach() // Breeze 3.0: « Diffuser »
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "packageName" -> result.success(context.packageName)
                "artAuthority" -> result.success(CarArtProvider.authority(context))
                "updateNowPlaying" -> {
                    val state = NowPlayingState.fromArguments(call.arguments)
                    NowPlayingStore.save(context, state)
                    NowPlayingWidgets.updateAll(context)
                    NowPlayingTileService.requestUpdate(context)
                    result.success(null)
                }
                "takeLaunchAction" -> result.success(NowPlayingStore.takeLaunchAction(context))
                // Breeze 3.1: Android 13+'s per-app language (AppLanguage.kt).
                "appLanguage" -> result.success(AppLanguage.get(context))
                "setAppLanguage" ->
                    result.success(AppLanguage.set(context, call.argument<String>("tag") ?: ""))
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("ongaku_android", error.message, null)
        }
    }

    // Breeze 2.5: « Réveil » shows the ringing screen over the lock screen
    // (ReveilChannel), which needs the activity.
    override fun onAttachedToActivity(binding: ActivityPluginBinding) =
        ReveilChannel.setActivity(binding.activity)

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        ReveilChannel.setActivity(binding.activity)

    override fun onDetachedFromActivityForConfigChanges() = ReveilChannel.setActivity(null)

    override fun onDetachedFromActivity() = ReveilChannel.setActivity(null)
}
