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

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import java.util.Calendar
import java.util.Date

/**
 * Breeze 2.5 « Réveil »: the alarm's notifications. The ringing one opens
 * the ringing screen over the lock screen (full-screen intent) and carries
 * « Arrêter » and « Répéter »; when Android does not allow the full
 * screen it shows as a heads-up notification with the same two buttons.
 */
object ReveilNotifications {
    const val RING_ID = 7250
    private const val MISSED_BASE = 7300
    private const val BACKUP_ID = 7249
    private const val RING_CHANNEL = "breeze_reveil"
    private const val INFO_CHANNEL = "breeze_reveil_info"
    private const val BACKUP_CHANNEL = "breeze_reveil_backup"

    private fun manager(context: Context): NotificationManager? =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private val immutable: Int
        get() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0

    private fun channels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = manager(context) ?: return
        val name = ReveilStore.label(context, "title", "Alarm")
        // The music is the sound: the channel itself is silent.
        val ring = NotificationChannel(RING_CHANNEL, name, NotificationManager.IMPORTANCE_HIGH)
        ring.setSound(null, null)
        ring.enableVibration(false)
        ring.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        manager.createNotificationChannel(ring)
        val info = NotificationChannel(
            INFO_CHANNEL,
            ReveilStore.label(context, "missed", "Missed alarm"),
            NotificationManager.IMPORTANCE_DEFAULT,
        )
        manager.createNotificationChannel(info)
        // Only when the service could not start: Android's own alarm
        // sound, played by the notification.
        val backup = NotificationChannel(
            BACKUP_CHANNEL,
            ReveilStore.label(context, "backup", "Alarm (backup)"),
            NotificationManager.IMPORTANCE_HIGH,
        )
        backup.setSound(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        backup.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        manager.createNotificationChannel(backup)
    }

    private fun builder(context: Context, channel: String): Notification.Builder {
        channels(context)
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            Notification.Builder(context).setPriority(Notification.PRIORITY_MAX)
        }
        return builder
            .setSmallIcon(R.drawable.breeze_reveil_ic)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setShowWhen(false)
    }

    /** « 07:00 » as the phone writes times. */
    fun clock(context: Context, hour: Int, minute: Int): String {
        val calendar = Calendar.getInstance()
        calendar.set(Calendar.HOUR_OF_DAY, hour)
        calendar.set(Calendar.MINUTE, minute)
        return try {
            android.text.format.DateFormat.getTimeFormat(context).format(Date(calendar.timeInMillis))
        } catch (_: Exception) {
            String.format(java.util.Locale.ROOT, "%02d:%02d", hour, minute)
        }
    }

    private fun action(context: Context, action: String, id: Int, request: Int): PendingIntent {
        val intent = Intent(context, ReveilReceiver::class.java)
            .setAction(action)
            .putExtra(ReveilScheduler.EXTRA_ID, id)
        return PendingIntent.getBroadcast(
            context,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or immutable,
        )
    }

    private fun withActions(
        context: Context,
        builder: Notification.Builder,
        alarm: ReveilAlarm,
    ): Notification.Builder {
        @Suppress("DEPRECATION")
        builder.addAction(
            Notification.Action.Builder(
                0,
                ReveilStore.label(context, "stop", "Stop"),
                action(context, ReveilScheduler.ACTION_STOP, alarm.id, 7_250_010),
            ).build(),
        )
        if (alarm.snoozeMinutes > 0) {
            @Suppress("DEPRECATION")
            builder.addAction(
                Notification.Action.Builder(
                    0,
                    ReveilStore.label(context, "snooze", "Snooze"),
                    action(context, ReveilScheduler.ACTION_SNOOZE, alarm.id, 7_250_011),
                ).build(),
            )
        }
        return builder
    }

    /** The notification of the alarm that rings. [song] is what plays. */
    fun ringing(context: Context, alarm: ReveilAlarm, song: String): Notification {
        val title = ReveilStore.label(context, "title", "Alarm") + " · " +
            clock(context, alarm.hour, alarm.minute)
        val open = ReveilScheduler.openApp(context, ring = true, request = 7_250_002)
        val builder = builder(context, RING_CHANNEL)
            .setContentTitle(title)
            .setContentText(song.ifEmpty { alarm.label })
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
        if (open != null) {
            builder.setContentIntent(open)
            // Over the lock screen when Android allows it; else a
            // heads-up notification.
            builder.setFullScreenIntent(open, true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return withActions(context, builder, alarm).build()
    }

    fun update(context: Context, alarm: ReveilAlarm, song: String) {
        try {
            manager(context)?.notify(RING_ID, ringing(context, alarm, song))
        } catch (_: Exception) {
        }
    }

    /** « Réveil manqué »: the phone was off, or nobody stopped it. */
    fun missed(context: Context, alarm: ReveilAlarm) {
        try {
            val builder = builder(context, INFO_CHANNEL)
                .setContentTitle(ReveilStore.label(context, "missed", "Missed alarm"))
                .setContentText(clock(context, alarm.hour, alarm.minute))
                .setAutoCancel(true)
            ReveilScheduler.openApp(context, ring = false, request = 7_250_003)
                ?.let { builder.setContentIntent(it) }
            manager(context)?.notify(MISSED_BASE + alarm.id % 100, builder.build())
        } catch (_: Exception) {
        }
    }

    /**
     * The ring service could not start (it happens only without the exact
     * alarm access): the notification itself rings, with Android's alarm
     * sound, and « Arrêter » removes it.
     */
    fun backupRing(context: Context, alarm: ReveilAlarm) {
        try {
            val title = ReveilStore.label(context, "title", "Alarm") + " · " +
                clock(context, alarm.hour, alarm.minute)
            val builder = builder(context, BACKUP_CHANNEL)
                .setContentTitle(title)
                .setContentText(alarm.label)
                .setAutoCancel(true)
            val open = ReveilScheduler.openApp(context, ring = false, request = 7_250_004)
            if (open != null) {
                builder.setContentIntent(open)
                builder.setFullScreenIntent(open, true)
            }
            @Suppress("DEPRECATION")
            builder.addAction(
                Notification.Action.Builder(
                    0,
                    ReveilStore.label(context, "stop", "Stop"),
                    action(context, ReveilScheduler.ACTION_STOP, alarm.id, 7_250_012),
                ).build(),
            )
            val notification = builder.build()
            notification.flags = notification.flags or Notification.FLAG_INSISTENT
            manager(context)?.notify(BACKUP_ID, notification)
        } catch (_: Exception) {
        }
    }

    fun cancelRing(context: Context) {
        try {
            manager(context)?.cancel(RING_ID)
            manager(context)?.cancel(BACKUP_ID)
        } catch (_: Exception) {
        }
    }

    fun enabled(context: Context): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            manager(context)?.areNotificationsEnabled() ?: false
        } else {
            true
        }
    } catch (_: Exception) {
        false
    }

    fun fullScreenAllowed(context: Context): Boolean = try {
        if (Build.VERSION.SDK_INT >= 34) manager(context)?.canUseFullScreenIntent() ?: false else true
    } catch (_: Exception) {
        false
    }
}
