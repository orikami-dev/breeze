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

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper

/**
 * Breeze 2.5 « Réveil »: everything Android tells the alarm.
 *
 *  - an alarm's time has come (its AlarmManager trigger): the ring service
 *    starts;
 *  - « Arrêter » / « Répéter » of the notification;
 *  - the phone restarted, the app was updated, the clock or the time zone
 *    changed, the exact alarm access came back: every trigger is set
 *    again (they do not survive a reboot; their times are wrong in a new
 *    time zone). No service is started then, only AlarmManager calls;
 *  - the focus timer's next change of period: the chime.
 *
 * Not exported: only Android itself and the app's own PendingIntents
 * reach it. Direct-boot aware: alarms are set again, and ring, before the
 * first unlock after a reboot.
 */
class ReveilReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val app = context.applicationContext ?: context
        try {
            when (intent?.action) {
                ReveilScheduler.ACTION_FIRE -> fire(app, intent)
                ReveilScheduler.ACTION_STOP -> end(app, "stop")
                ReveilScheduler.ACTION_SNOOZE -> end(app, "snooze")
                ReveilScheduler.ACTION_FOCUS -> focus(app, intent)
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_LOCKED_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
                "android.intent.action.QUICKBOOT_POWERON",
                "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED",
                -> {
                    // An alarm volume left raised by a kill comes back.
                    if (ReveilRingService.instance == null) ReveilRinger.restoreStream(app)
                    ReveilScheduler.rescheduleAll(app)
                    ReveilScheduler.scheduleFocus(app)
                    ReveilChannel.tellDart("changed", null)
                }
            }
        } catch (_: Exception) {
            // Never crash the app's process from a broadcast.
        }
    }

    private fun fire(context: Context, intent: Intent) {
        val id = intent.getIntExtra(ReveilScheduler.EXTRA_ID, 0)
        val trigger = intent.getLongExtra(ReveilScheduler.EXTRA_TRIGGER, 0L)
        val snoozed = intent.getBooleanExtra(ReveilScheduler.EXTRA_SNOOZED, false)
        val alarm = ReveilStore.alarm(context, id)
        if (snoozed) {
            ReveilStore.setSnooze(context, id, 0)
        } else {
            ReveilStore.clearPending(context, id)
            if (alarm != null && alarm.days == 0) ReveilStore.addSpent(context, id)
        }
        val now = System.currentTimeMillis()
        if (alarm != null && (alarm.enabled || snoozed)) {
            if (ReveilLogic.tooLate(trigger, now)) {
                ReveilStore.addMissed(context, id)
                ReveilNotifications.missed(context, alarm)
            } else {
                try {
                    ReveilRingService.start(context, id, snoozed, preview = false)
                } catch (_: Exception) {
                    // Android refused the service (alarms not exact): its
                    // own alarm sound, through the notification.
                    ReveilNotifications.backupRing(context, alarm)
                }
            }
        }
        // The next ring of a repeating alarm.
        ReveilScheduler.rescheduleAll(context, now)
        ReveilChannel.tellDart("changed", null)
    }

    private fun end(context: Context, reason: String) {
        val service = ReveilRingService.instance
        if (service != null) {
            service.stop(reason)
        } else {
            ReveilNotifications.cancelRing(context)
        }
    }

    private fun focus(context: Context, intent: Intent) {
        val index = intent.getIntExtra(ReveilScheduler.EXTRA_INDEX, 0)
        val (times, kinds) = ReveilStore.focus(context)
        if (index !in times.indices) return
        val pending = goAsync()
        FocusChime.play(kinds.getOrElse(index) { "work" })
        ReveilChannel.tellDart("focusPoint", index)
        ReveilScheduler.scheduleFocus(context)
        // Long enough for the notes and for the app to follow.
        Handler(Looper.getMainLooper()).postDelayed({
            try {
                pending.finish()
            } catch (_: Exception) {
            }
        }, 2500)
    }
}
