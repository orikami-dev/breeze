/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

package com.orikami.ongaku.voice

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
import android.speech.RecognizerIntent
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Voice search for the Search tab: Android's own speech recognition screen
 * (RecognizerIntent.ACTION_RECOGNIZE_SPEECH), so the app needs no
 * microphone permission and no speech library.
 *
 * Channel "ondea/voice_search":
 *  - isAvailable() -> Boolean: an app on the phone handles the intent.
 *  - listen({language, prompt}) -> String?: what was said, null if cancelled.
 */
class OndeaVoiceSearchPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pending: MethodChannel.Result? = null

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
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        finish(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> {
                val pm = (activityBinding?.activity ?: context)?.packageManager
                result.success(pm != null && intent(null, null).resolveActivity(pm) != null)
            }
            "listen" -> listen(call, result)
            else -> result.notImplemented()
        }
    }

    private fun listen(call: MethodCall, result: MethodChannel.Result) {
        val activity = activityBinding?.activity
        if (activity == null) {
            result.success(null)
            return
        }
        if (pending != null) {
            result.error("busy", "Voice search already running", null)
            return
        }
        val intent = intent(call.argument<String>("language"), call.argument<String>("prompt"))
        if (intent.resolveActivity(activity.packageManager) == null) {
            result.success(null)
            return
        }
        pending = result
        try {
            activity.startActivityForResult(intent, REQUEST_CODE)
        } catch (e: ActivityNotFoundException) {
            finish(null)
        } catch (e: SecurityException) {
            finish(null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val text = if (resultCode == Activity.RESULT_OK) {
            data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        } else {
            null
        }
        finish(text)
        return true
    }

    private fun finish(text: String?) {
        val result = pending ?: return
        pending = null
        result.success(text?.take(MAX_LENGTH))
    }

    private fun intent(language: String?, prompt: String?) =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_WEB_SEARCH,
            )
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            if (!language.isNullOrBlank() && language.length <= 35) {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            }
            if (!prompt.isNullOrBlank()) {
                putExtra(RecognizerIntent.EXTRA_PROMPT, prompt.take(MAX_LENGTH))
            }
        }

    companion object {
        const val CHANNEL = "ondea/voice_search"
        private const val REQUEST_CODE = 0x0DEA
        private const val MAX_LENGTH = 200
    }
}

/**
 * Registers [OndeaVoiceSearchPlugin] with the app's Flutter engine.
 *
 * The app's screen is audio_service's own AudioServiceActivity (declared in
 * the manifest, its launcher aliases point at it), so there is no activity of
 * ours to register a channel in. This provider runs once when the process
 * starts and adds the plugin to the engine audio_service keeps in
 * FlutterEngineCache as soon as an activity has created it. Not exported,
 * holds no data.
 */
class OndeaVoiceSearchInit : ContentProvider() {
    override fun onCreate(): Boolean {
        val app = context?.applicationContext as? Application ?: return true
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
        if (!engine.plugins.has(OndeaVoiceSearchPlugin::class.java)) {
            engine.plugins.add(OndeaVoiceSearchPlugin())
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
