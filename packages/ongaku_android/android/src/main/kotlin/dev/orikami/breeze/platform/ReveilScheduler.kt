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

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import java.util.TimeZone

/**
 * Breeze 2.5 « Réveil »: the alarms as Android knows them.
 *
 * Each alarm that is on has one `AlarmManager.setAlarmClock` trigger: the
 * only kind that rings on time in Doze, shows the alarm icon in the status
 * bar, and may start a foreground service from the background. It needs
 * the exact alarm access (USE_EXACT_ALARM from Android 13, granted at
 * install; SCHEDULE_EXACT_ALARM on Android 12, which the user can take
 * back): without it the trigger is `setAndAllowWhileIdle`, which may ring
 * some minutes late, and the app says so.
 *
 * Triggers do not survive a reboot, and their times are wrong after a
 * time-zone change: [rescheduleAll] sets them again (ReveilReceiver).
 */
object ReveilScheduler {
    const val ACTION_FIRE = "dev.orikami.breeze.reveil.FIRE"
    const val ACTION_STOP = "dev.orikami.breeze.reveil.STOP"
    const val ACTION_SNOOZE = "dev.orikami.breeze.reveil.SNOOZE"
    const val ACTION_FOCUS = "dev.orikami.breeze.reveil.FOCUS"
    const val EXTRA_ID = "id"
    const val EXTRA_TRIGGER = "trigger"
    const val EXTRA_SNOOZED = "snoozed"
    const val EXTRA_PREVIEW = "preview"
    const val EXTRA_INDEX = "index"

    /** Sent with the full-screen intent and the notification's tap. */
    const val EXTRA_OPEN_RING = "breeze_reveil_ring"

    private const val FOCUS_REQUEST = 7_251_000

    private fun manager(context: Context): AlarmManager? =
        context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager

    private val immutable: Int
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

    /** True when alarms ring at the exact minute. */
    fun canExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return try {
            manager(context)?.canScheduleExactAlarms() ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun fireIntent(context: Context, id: Int, trigger: Long, snoozed: Boolean): PendingIntent {
        val intent = Intent(context, ReveilReceiver::class.java)
            .setAction(ACTION_FIRE)
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_TRIGGER, trigger)
            .putExtra(EXTRA_SNOOZED, snoozed)
        return PendingIntent.getBroadcast(
            context,
            id * 2 + (if (snoozed) 1 else 0),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or immutable,
        )
    }

    /** Opens the app (the alarm icon of the status bar, the notification,
     *  the full-screen intent). */
    fun openApp(context: Context, ring: Boolean, request: Int): PendingIntent? {
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
        launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (ring) launch.putExtra(EXTRA_OPEN_RING, true)
        return PendingIntent.getActivity(
            context,
            request,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or immutable,
        )
    }

    private fun set(context: Context, trigger: Long, operation: PendingIntent) {
        val alarms = manager(context) ?: return
        try {
            if (canExact(context)) {
                val show = openApp(context, ring = false, request = 7_250_001)
                alarms.setAlarmClock(AlarmManager.AlarmClockInfo(trigger, show), operation)
                return
            }
        } catch (_: SecurityException) {
            // The access was taken back between the check and the call.
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, trigger, operation)
        } else {
            alarms.set(AlarmManager.RTC_WAKEUP, trigger, operation)
        }
    }

    private fun cancel(context: Context, id: Int, snoozed: Boolean) {
        val operation = fireIntent(context, id, 0L, snoozed)
        try {
            manager(context)?.cancel(operation)
        } catch (_: Exception) {
        }
    }

    /**
     * Sets every trigger again from the alarms kept, and returns the next
     * ring time of each alarm that is on. Says « Réveil manqué » for the
     * ones whose time went by with the phone off.
     */
    fun rescheduleAll(context: Context, now: Long = System.currentTimeMillis()): Map<Int, Long> {
        val zone = TimeZone.getDefault()
        val alarms = ReveilStore.alarms(context)
        val next = HashMap<Int, Long>()
        val kept = HashSet<Int>()
        val spent = ReveilStore.spent(context)
        for (alarm in alarms) {
            kept.add(alarm.id)
            // « Répéter » asked before a reboot still rings (the app
            // forgets it when the user turns the alarm off).
            val snooze = ReveilStore.snooze(context, alarm.id)
            if (snooze > 0) {
                if (ReveilLogic.tooLate(snooze, now)) {
                    ReveilStore.setSnooze(context, alarm.id, 0)
                    cancel(context, alarm.id, snoozed = true)
                } else {
                    set(context, snooze, fireIntent(context, alarm.id, snooze, snoozed = true))
                    next[alarm.id] = snooze
                }
            }
            if (alarm.id in spent) {
                cancel(context, alarm.id, snoozed = false)
                continue
            }
            val plan = ReveilLogic.plan(alarm, ReveilStore.pending(context, alarm), now, zone)
            if (plan.missed) {
                ReveilStore.addMissed(context, alarm.id)
                ReveilNotifications.missed(context, alarm)
            }
            if (plan.spent) ReveilStore.addSpent(context, alarm.id)
            val trigger = plan.trigger
            if (trigger == null) {
                ReveilStore.setPending(context, alarm, null)
                cancel(context, alarm.id, snoozed = false)
                continue
            }
            ReveilStore.setPending(context, alarm, trigger)
            set(context, trigger, fireIntent(context, alarm.id, trigger, snoozed = false))
            val before = next[alarm.id]
            if (before == null || trigger < before) next[alarm.id] = trigger
        }
        // Alarms deleted since.
        for (id in ReveilStore.knownIds(context)) {
            if (id in kept) continue
            cancel(context, id, snoozed = false)
            cancel(context, id, snoozed = true)
            ReveilStore.clearPending(context, id)
            ReveilStore.setSnooze(context, id, 0)
        }
        return next
    }

    /** Forgets a « Répéter » that waits (the alarm was turned off). */
    fun cancelSnooze(context: Context, id: Int) {
        ReveilStore.setSnooze(context, id, 0)
        cancel(context, id, snoozed = true)
    }

    /** « Répéter »: rings again at [at]. */
    fun scheduleSnooze(context: Context, id: Int, at: Long) {
        ReveilStore.setSnooze(context, id, at)
        set(context, at, fireIntent(context, id, at, snoozed = true))
    }

    // -------------------------------------------------------------- focus

    private fun focusIntent(context: Context, index: Int): PendingIntent {
        val intent = Intent(context, ReveilReceiver::class.java)
            .setAction(ACTION_FOCUS)
            .putExtra(EXTRA_INDEX, index)
        return PendingIntent.getBroadcast(
            context,
            FOCUS_REQUEST,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or immutable,
        )
    }

    /**
     * The focus timer's next change of period: one exact trigger at a
     * time (not an alarm clock: no icon in the status bar), so the chime
     * is on time with the screen off and the music paused.
     */
    fun scheduleFocus(context: Context, now: Long = System.currentTimeMillis()) {
        val alarms = manager(context) ?: return
        val (times, _) = ReveilStore.focus(context)
        val index = ReveilLogic.nextFocusPoint(times, now)
        val operation = focusIntent(context, index.coerceAtLeast(0))
        if (index < 0) {
            try {
                alarms.cancel(operation)
            } catch (_: Exception) {
            }
            return
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                if (canExact(context)) {
                    alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, times[index], operation)
                } else {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, times[index], operation)
                }
            } else {
                alarms.setExact(AlarmManager.RTC_WAKEUP, times[index], operation)
            }
        } catch (_: SecurityException) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, times[index], operation)
            }
        }
    }
}
