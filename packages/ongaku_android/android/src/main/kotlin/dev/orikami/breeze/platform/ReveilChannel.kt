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
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Breeze 2.5 « Réveil » and « Concentration »: the channel
 * `ongaku_android/reveil` between the app's pages (Dart) and the alarm.
 *
 * The app sends its alarms each time they change ("sync"); from then on
 * the alarm needs no Dart code to ring. While it rings, the app shows the
 * ringing screen (over the lock screen: the activity gets that right only
 * for as long as the alarm rings) and may be asked to play the music.
 */
@SuppressLint("StaticFieldLeak") // Application context only.
object ReveilChannel : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private var app: Context? = null
    private var channel: MethodChannel? = null
    private var activity: WeakReference<Activity>? = null

    val attached: Boolean get() = channel != null

    fun attach(context: Context, methods: MethodChannel) {
        app = context.applicationContext
        channel = methods
        methods.setMethodCallHandler(this)
    }

    fun detach(methods: MethodChannel) {
        if (channel === methods) {
            methods.setMethodCallHandler(null)
            channel = null
        }
    }

    /** The app's screen came or went (null). */
    fun setActivity(value: Activity?) {
        activity = value?.let { WeakReference(it) }
        if (value != null && ReveilRingService.instance?.stateMap() != null) overLockScreen(true)
    }

    fun ringStarted() = overLockScreen(true)

    fun ringEnded(id: Int, reason: String) {
        overLockScreen(false)
        tellDart("ringEnd", mapOf("id" to id, "reason" to reason))
    }

    /**
     * The app's screen shows over the lock screen and lights it, only
     * while an alarm rings (the ringing screen then covers the app and
     * cannot be left without stopping the alarm).
     */
    private fun overLockScreen(on: Boolean) {
        val screen = activity?.get() ?: return
        main.post {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                    screen.setShowWhenLocked(on)
                    screen.setTurnScreenOn(on)
                } else {
                    @Suppress("DEPRECATION")
                    val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                    if (on) screen.window.addFlags(flags) else screen.window.clearFlags(flags)
                }
                val keep = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (on) screen.window.addFlags(keep) else screen.window.clearFlags(keep)
            } catch (_: Exception) {
            }
        }
    }

    fun tellDart(method: String, arguments: Any?) {
        val methods = channel ?: return
        main.post {
            try {
                methods.invokeMethod(method, arguments)
            } catch (_: Exception) {
            }
        }
    }

    /**
     * Asks the app to play the alarm's music. [answer] gets `playing`
     * (music already plays: it becomes the alarm), `trying`, `no`, or
     * null when the app did not answer (still starting).
     */
    fun askDart(state: Map<String, Any?>?, answer: (String?) -> Unit) {
        val methods = channel
        if (methods == null) {
            answer(null)
            return
        }
        var done = false
        fun once(value: String?) {
            if (done) return
            done = true
            answer(value)
        }
        main.postDelayed({ once(null) }, 2500)
        main.post {
            try {
                methods.invokeMethod(
                    "ringStart",
                    state,
                    object : MethodChannel.Result {
                        override fun success(result: Any?) = once(result as? String ?: "no")

                        override fun error(code: String, message: String?, details: Any?) = once("no")

                        override fun notImplemented() = once(null)
                    },
                )
            } catch (_: Exception) {
                once(null)
            }
        }
    }

    private fun status(context: Context, next: Map<Int, Long>): Map<String, Any?> {
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val unrestricted = try {
            Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                power?.isIgnoringBatteryOptimizations(context.packageName) ?: false
        } catch (_: Exception) {
            false
        }
        return mapOf(
            "exact" to ReveilScheduler.canExact(context),
            "fullScreen" to ReveilNotifications.fullScreenAllowed(context),
            "notifications" to ReveilNotifications.enabled(context),
            "battery" to unrestricted,
            "sdk" to Build.VERSION.SDK_INT,
            "next" to next.mapKeys { it.key.toString() },
            "spent" to ReveilStore.spent(context).toList(),
            "missed" to ReveilStore.missed(context).toList(),
        )
    }

    private fun open(context: Context, which: String): Boolean {
        val pack = Uri.parse("package:${context.packageName}")
        val intent = when (which) {
            "exact" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, pack)
            } else {
                null
            }
            "fullScreen" -> if (Build.VERSION.SDK_INT >= 34) {
                Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, pack)
            } else {
                null
            }
            "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            } else {
                null
            }
            else -> null
        } ?: Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pack)
        return try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Exception) {
            try {
                context.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pack)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val context = app ?: return result.error("reveil", "detached", null)
        try {
            val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            when (call.method) {
                "sync" -> {
                    (args["labels"] as? Map<*, *>)?.let { ReveilStore.saveLabels(context, it) }
                    ReveilStore.saveAlarms(context, args["alarms"] as? String ?: "[]")
                    // The app has read which once-only alarms are over.
                    (args["clearSpent"] as? List<*>)?.let { ids ->
                        ReveilStore.removeSpent(context, ids.mapNotNull { (it as? Number)?.toInt() })
                    }
                    result.success(status(context, ReveilScheduler.rescheduleAll(context)))
                }
                "status" -> result.success(status(context, ReveilScheduler.rescheduleAll(context)))
                "clearMissed" -> {
                    ReveilStore.clearMissed(context)
                    result.success(null)
                }
                "cancelSnooze" -> {
                    ReveilScheduler.cancelSnooze(context, (args["id"] as? Number)?.toInt() ?: 0)
                    result.success(null)
                }
                "openSettings" -> result.success(open(context, args["which"] as? String ?: ""))
                "ringState" -> result.success(ReveilRingService.state())
                "stop" -> {
                    ReveilRingService.instance?.stop("stop") ?: ReveilNotifications.cancelRing(context)
                    result.success(null)
                }
                "snooze" -> {
                    ReveilRingService.instance?.stop("snooze")
                    result.success(null)
                }
                "dartPlaying" -> result.success(
                    ReveilRingService.instance?.dartBeat(
                        (args["title"] as? String)?.take(200) ?: "",
                        (args["artist"] as? String)?.take(200) ?: "",
                    ) ?: "none",
                )
                "dartFailed" -> {
                    ReveilRingService.instance?.dartFailed()
                    result.success(null)
                }
                "preview" -> {
                    val id = (args["id"] as? Number)?.toInt() ?: 0
                    if (ReveilRingService.instance?.stateMap() == null) {
                        ReveilRingService.start(context, id, snoozed = false, preview = true)
                    }
                    result.success(null)
                }
                "focusSchedule" -> {
                    val times = (args["times"] as? List<*>)?.mapNotNull { (it as? Number)?.toLong() }
                        ?: emptyList()
                    val kinds = (args["kinds"] as? List<*>)?.map { it as? String ?: "work" }
                        ?: emptyList()
                    ReveilStore.saveFocus(context, times.take(64).toLongArray(), kinds)
                    ReveilScheduler.scheduleFocus(context)
                    result.success(null)
                }
                "focusChime" -> {
                    FocusChime.play(args["kind"] as? String ?: "work")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("reveil", error.message, null)
        }
    }
}
