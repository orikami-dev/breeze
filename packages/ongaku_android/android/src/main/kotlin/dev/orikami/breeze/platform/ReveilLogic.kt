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

import java.util.Calendar
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Breeze 2.5 « Réveil »: everything the music alarm decides without
 * Android (no android.* import: `scripts/test_reveil_logic.sh` runs
 * `ReveilLogicTest.kt` on a plain JVM).
 *
 * The same rules live in Dart (`lib/ongaku/reveil/reveil_logic.dart`) for
 * what the pages show; this copy is the one that schedules, because it
 * must work with the app killed, after a reboot and after a time-zone
 * change, when no Dart code runs.
 */

/** A downloaded song the alarm can play with no network. */
data class ReveilTrack(val path: String, val title: String, val artist: String)

data class ReveilAlarm(
    val id: Int,
    val enabled: Boolean,
    val hour: Int,
    val minute: Int,
    /** Bit 0 Monday … bit 6 Sunday; 0: rings once. */
    val days: Int,
    /** When a once-only alarm was turned on (ms since the epoch). */
    val armedAt: Long,
    val rampSeconds: Int,
    /** End volume, percent of the alarm volume. */
    val volume: Int,
    /** 0: no « Répéter ». */
    val snoozeMinutes: Int,
    /** What plays, for the notification (« Favoris »). */
    val label: String,
    /** The chosen music needs the app (streaming, a radio). */
    val needsApp: Boolean,
    val tracks: List<ReveilTrack>,
) {
    /** Changes when the ring time does: a trigger kept for another
     *  signature is forgotten. */
    val signature: String get() = "$hour:$minute:$days:$armedAt"
}

/** What to do with one alarm now. */
data class ReveilPlan(
    /** When to ring (may be a little in the past: ring at once). */
    val trigger: Long?,
    /** A ring time went by with the phone off. */
    val missed: Boolean,
    /** A once-only alarm that is over (rang or missed). */
    val spent: Boolean,
)

enum class ReveilPhase {
    /** A phone call is on: nothing plays until it ends. */
    HELD,

    /** The app (Dart) was asked to play the chosen music. */
    WAIT,

    /** The app plays; it says so every few seconds. */
    DART,

    /** The alarm's own player rings (downloads, the system sound). */
    NATIVE,
}

object ReveilLogic {
    /** An alarm due less than this ago still rings (reboot at 6:59). */
    const val LATE_LIMIT_MS = 10 * 60_000L

    /** A ringing alarm nobody stops is over after this. */
    const val RING_LIMIT_MS = 10 * 60_000L

    /** How long the app gets to start the chosen music. */
    const val DART_GRACE_MS = 15_000L

    /** The app plays as long as it says so this often. */
    const val BEAT_LIMIT_MS = 15_000L

    /** Where the rise starts: close to silence. */
    const val START_GAIN = 0.02f

    private const val MINUTE = 60_000L

    /**
     * The first time strictly after [afterMs] when the clock of [zone]
     * shows [hour]:[minute] on one of [days] (any day when 0).
     *
     * A time the clock skips (02:30 when summer time starts) rings at the
     * moment the clock jumps to; a time it shows twice rings once.
     */
    fun nextOccurrence(hour: Int, minute: Int, days: Int, afterMs: Long, zone: TimeZone): Long {
        val start = Calendar.getInstance(zone)
        start.timeInMillis = afterMs
        val year = start.get(Calendar.YEAR)
        val month = start.get(Calendar.MONTH)
        val day = start.get(Calendar.DAY_OF_MONTH)
        for (offset in 0..8) {
            val candidate = Calendar.getInstance(zone)
            candidate.clear()
            candidate.isLenient = true
            candidate.set(year, month, day + offset, hour, minute, 0)
            val at = candidate.timeInMillis
            if (at <= afterMs) continue
            if (days != 0) {
                // The weekday of the civil day asked for (noon: far from
                // any clock change).
                val noon = Calendar.getInstance(zone)
                noon.clear()
                noon.set(year, month, day + offset, 12, 0, 0)
                if (days and (1 shl mondayIndex(noon.get(Calendar.DAY_OF_WEEK))) == 0) continue
            }
            return at
        }
        // Never reached: 9 days hold every weekday.
        return afterMs + 24 * 60 * MINUTE
    }

    /** 0 Monday … 6 Sunday from Calendar's 1 Sunday … 7 Saturday. */
    fun mondayIndex(calendarDay: Int): Int = (calendarDay + 5) % 7

    /**
     * What [alarm] needs at [now]. [pending] is the trigger registered
     * before that has not rung (null: none, or the alarm changed since).
     */
    fun plan(alarm: ReveilAlarm, pending: Long?, now: Long, zone: TimeZone): ReveilPlan {
        if (!alarm.enabled) return ReveilPlan(null, missed = false, spent = false)
        if (pending != null && pending <= now) {
            if (now - pending <= LATE_LIMIT_MS) return ReveilPlan(pending, missed = false, spent = false)
            return if (alarm.days == 0) {
                ReveilPlan(null, missed = true, spent = true)
            } else {
                ReveilPlan(
                    nextOccurrence(alarm.hour, alarm.minute, alarm.days, now, zone),
                    missed = true,
                    spent = false,
                )
            }
        }
        if (alarm.days == 0) {
            val at = nextOccurrence(alarm.hour, alarm.minute, 0, alarm.armedAt, zone)
            if (at > now || now - at <= LATE_LIMIT_MS) return ReveilPlan(at, missed = false, spent = false)
            return ReveilPlan(null, missed = true, spent = true)
        }
        return ReveilPlan(
            nextOccurrence(alarm.hour, alarm.minute, alarm.days, now, zone),
            missed = false,
            spent = false,
        )
    }

    /** True when a trigger delivered at [now] is too old to ring. */
    fun tooLate(trigger: Long, now: Long): Boolean = trigger > 0 && now - trigger > LATE_LIMIT_MS

    /**
     * The player's gain [elapsedMs] into a rise of [rampMs]: from
     * [START_GAIN] to 1, slow at first (the ear hears a straight line of
     * amplitude as a jump, then nothing).
     */
    fun rampGain(elapsedMs: Long, rampMs: Long): Float {
        if (rampMs <= 0 || elapsedMs >= rampMs) return 1f
        val x = (elapsedMs.coerceAtLeast(0).toFloat() / rampMs.toFloat()).coerceIn(0f, 1f)
        return START_GAIN + (1f - START_GAIN) * x * x
    }

    /** The alarm stream's step for [percent] of [max]: never silent. */
    fun streamIndex(percent: Int, max: Int): Int {
        if (max <= 0) return 0
        return (max * percent.coerceIn(0, 100) / 100f).roundToInt().coerceIn(1, max)
    }

    /** Where the list of downloads starts today: not the same song every
     *  morning. */
    fun startIndex(now: Long, count: Int): Int {
        if (count <= 0) return 0
        return ((now / (24 * 60 * MINUTE)) % count).toInt()
    }

    /** True when the alarm's own player must take over at [now]. */
    fun mustTakeOver(phase: ReveilPhase, now: Long, deadline: Long, lastBeat: Long): Boolean =
        when (phase) {
            ReveilPhase.WAIT -> now >= deadline
            ReveilPhase.DART -> now - lastBeat > BEAT_LIMIT_MS
            ReveilPhase.HELD, ReveilPhase.NATIVE -> false
        }

    /**
     * The focus timer's chime, made here (no audio file in the app):
     * two or three soft bell notes, 16-bit mono at [rate] Hz.
     * [kind]: `work` (rising), `break` (falling), `done` (three notes).
     */
    fun chime(kind: String, rate: Int = 44_100): ShortArray {
        val notes = when (kind) {
            "break" -> doubleArrayOf(880.0, 659.25)
            "done" -> doubleArrayOf(659.25, 880.0, 1318.5)
            else -> doubleArrayOf(659.25, 880.0)
        }
        val gap = 0.22
        val tail = 1.1
        val total = ((gap * (notes.size - 1) + tail) * rate).toInt()
        val out = DoubleArray(total)
        for ((n, freq) in notes.withIndex()) {
            val first = (n * gap * rate).toInt()
            for (i in first until total) {
                val t = (i - first).toDouble() / rate
                val attack = (t / 0.008).coerceAtMost(1.0)
                val body = sin(2 * PI * freq * t) * exp(-t * 4.2) +
                    0.35 * sin(2 * PI * freq * 2.0 * t) * exp(-t * 7.0)
                out[i] += attack * body
            }
        }
        // Fade the very end: no click.
        val fade = (0.03 * rate).toInt()
        for (i in 0 until fade) out[total - 1 - i] *= i.toDouble() / fade
        var peak = 0.0
        for (v in out) peak = maxOf(peak, kotlin.math.abs(v))
        val scale = if (peak > 0) 0.5 * Short.MAX_VALUE / peak else 0.0
        return ShortArray(total) { (out[it] * scale).roundToInt().toShort() }
    }

    /** The next point of a focus session after [now], or -1. */
    fun nextFocusPoint(points: LongArray, now: Long): Int {
        for (i in points.indices) if (points[i] > now) return i
        return -1
    }
}
