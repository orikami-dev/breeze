/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package dev.orikami.breeze.transfer

import android.app.Activity
import android.app.Application
import android.content.ActivityNotFoundException
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The music transfer assistant (lib/ongaku/transfert/): which music apps
 * are installed, and opening one of them so the listener can share a
 * playlist back to Ondéa.
 *
 * Android does not let an app read another app's data, and Ondéa does not
 * try: it only asks whether an app of [MUSIC_APPS] can be opened, and opens
 * it on its home screen. The packages are declared in the manifest's
 * <queries> (no QUERY_ALL_PACKAGES); any other package is refused here.
 *
 * Channel "ondea/transfer":
 *  - installed({packages}) -> List<String>: those of the list that can be
 *    opened.
 *  - open({package}) -> Boolean: the app was opened.
 */
class OndeaTransferPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "installed" -> {
                val asked = call.argument<List<String>>("packages").orEmpty()
                result.success(asked.filter { it in ALLOWED && launchIntent(it) != null })
            }
            "open" -> result.success(open(call.argument<String>("package")))
            else -> result.notImplemented()
        }
    }

    private fun launchIntent(packageName: String): Intent? {
        val pm = (activity ?: context)?.packageManager ?: return null
        return try {
            pm.getLaunchIntentForPackage(packageName)
        } catch (e: SecurityException) {
            null
        }
    }

    private fun open(packageName: String?): Boolean {
        if (packageName == null || packageName !in ALLOWED) return false
        val intent = launchIntent(packageName) ?: return false
        val starter = activity ?: context ?: return false
        // Their own task: started inside Ondéa's task, the other app sat
        // above Ondéa's screen, which Android 15 forbids to start activities
        // (allowCrossUidActivitySwitchFromBelow="false"), and sharing back to
        // Ondéa (singleTask) cleared it away: both looked closed.
        intent.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED,
        )
        return try {
            starter.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    companion object {
        const val CHANNEL = "ondea/transfer"

        /**
         * The previous apps (Breeze 2.0–2.2, then Ongaku), opened by
         * « Importer depuis l'ancienne app » (lib/ongaku/bibliotheque/ongaku_import.dart).
         * Deliberately the old ids.
         */
        val FORMER_APPS = setOf("com.orikami.breeze", "com.orikami.ongaku")

        /** Same list as `musicApps` in lib/ongaku/transfert/transfer_apps.dart. */
        val MUSIC_APPS = setOf(
            "com.spotify.music",
            "deezer.android.app",
            "com.google.android.apps.youtube.music",
            "com.apple.android.music",
            "com.amazon.mp3",
            "com.aspiro.tidal",
            "com.soundcloud.android",
            "com.qobuz.music",
        )

        val ALLOWED = MUSIC_APPS + FORMER_APPS
    }
}

/**
 * Registers [OndeaTransferPlugin] with the app's Flutter engine, the way
 * OndeaVoiceSearchInit does for voice search: the app's screen is
 * audio_service's AudioServiceActivity, so there is no activity of ours to
 * register a channel in. Not exported, holds no data.
 */
class OndeaTransferInit : ContentProvider() {
    override fun onCreate(): Boolean {
        val app = context?.applicationContext as? Application ?: return true
        OndeaShareShortcut.publish(app)
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = attach()
            override fun onActivityPostCreated(activity: Activity, savedInstanceState: Bundle?) = attach()
            override fun onActivityStarted(activity: Activity) = attach()
            override fun onActivityResumed(activity: Activity) = attach()
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {}
        })
        return true
    }

    private fun attach() {
        val engine = FlutterEngineCache.getInstance().get(AudioServicePlugin.getFlutterEngineId())
            ?: return
        if (!engine.plugins.has(OndeaTransferPlugin::class.java)) {
            engine.plugins.add(OndeaTransferPlugin())
        }
    }

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun getType(uri: Uri): String? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0
}
