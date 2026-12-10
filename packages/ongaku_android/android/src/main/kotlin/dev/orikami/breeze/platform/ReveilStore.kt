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

import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Breeze 2.5 « Réveil »: what the alarm keeps on the Android side, so it
 * rings with no Dart code running: the alarms (sent by the app each time
 * they change), the triggers registered with AlarmManager, the words of
 * the notification in the app's language.
 *
 * Kept in device-protected storage: readable after a reboot before the
 * first unlock (the receiver and the service are direct-boot aware). It
 * holds no personal data beyond titles of downloaded songs.
 */
object ReveilStore {
    private const val PREFS = "breeze_reveil"
    private const val ALARMS = "alarms"
    private const val LABELS = "labels"
    private const val SPENT = "spent"
    private const val MISSED = "missed"
    private const val STREAM = "streamBefore"
    private const val FOCUS = "focus"

    fun prefs(context: Context): SharedPreferences {
        val app = context.applicationContext ?: context
        val safe = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            app.createDeviceProtectedStorageContext()
        } else {
            app
        }
        return safe.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    }

    // ------------------------------------------------------------- alarms

    fun saveAlarms(context: Context, json: String) {
        // Parsed once before it is kept: a broken list never replaces a
        // good one.
        parse(json)
        prefs(context).edit().putString(ALARMS, json).apply()
    }

    fun alarms(context: Context): List<ReveilAlarm> = try {
        parse(prefs(context).getString(ALARMS, null) ?: "[]")
    } catch (_: Exception) {
        emptyList()
    }

    fun alarm(context: Context, id: Int): ReveilAlarm? = alarms(context).firstOrNull { it.id == id }

    private fun parse(json: String): List<ReveilAlarm> {
        val array = JSONArray(json)
        val list = ArrayList<ReveilAlarm>()
        for (i in 0 until minOf(array.length(), 50)) {
            val o = array.optJSONObject(i) ?: continue
            val id = o.optInt("id", 0)
            if (id <= 0) continue
            val tracks = ArrayList<ReveilTrack>()
            val rawTracks = o.optJSONArray("tracks")
            if (rawTracks != null) {
                for (t in 0 until minOf(rawTracks.length(), 40)) {
                    val track = rawTracks.optJSONObject(t) ?: continue
                    val path = track.optString("path")
                    if (path.isEmpty() || !path.startsWith("/")) continue
                    tracks.add(
                        ReveilTrack(
                            path,
                            track.optString("title").take(200),
                            track.optString("artist").take(200),
                        ),
                    )
                }
            }
            list.add(
                ReveilAlarm(
                    id = id,
                    enabled = o.optBoolean("enabled", false),
                    hour = o.optInt("hour", 7).coerceIn(0, 23),
                    minute = o.optInt("minute", 0).coerceIn(0, 59),
                    days = o.optInt("days", 0) and 0x7F,
                    armedAt = o.optLong("armedAt", 0L),
                    rampSeconds = o.optInt("ramp", 60).coerceIn(0, 600),
                    volume = o.optInt("volume", 70).coerceIn(10, 100),
                    snoozeMinutes = o.optInt("snooze", 0).coerceIn(0, 30),
                    label = o.optString("label").take(120),
                    needsApp = o.optBoolean("needsApp", false),
                    tracks = tracks,
                ),
            )
        }
        return list
    }

    // ----------------------------------------------------------- triggers

    /** The trigger registered for [alarm] that has not rung, if it was
     *  made for the same time and days. */
    fun pending(context: Context, alarm: ReveilAlarm): Long? {
        val raw = prefs(context).getString("pending_${alarm.id}", null) ?: return null
        val cut = raw.indexOf('|')
        if (cut <= 0 || raw.substring(cut + 1) != alarm.signature) return null
        return raw.substring(0, cut).toLongOrNull()
    }

    fun setPending(context: Context, alarm: ReveilAlarm, trigger: Long?) {
        val edit = prefs(context).edit()
        if (trigger == null) {
            edit.remove("pending_${alarm.id}")
        } else {
            edit.putString("pending_${alarm.id}", "$trigger|${alarm.signature}")
        }
        edit.apply()
    }

    fun clearPending(context: Context, id: Int) {
        prefs(context).edit().remove("pending_$id").apply()
    }

    fun snooze(context: Context, id: Int): Long = prefs(context).getLong("snooze_$id", 0L)

    fun setSnooze(context: Context, id: Int, trigger: Long) {
        val edit = prefs(context).edit()
        if (trigger <= 0) edit.remove("snooze_$id") else edit.putLong("snooze_$id", trigger)
        edit.apply()
    }

    /** Ids kept by this store (alarms deleted since still have triggers
     *  to cancel). */
    fun knownIds(context: Context): Set<Int> {
        val ids = HashSet<Int>()
        for (key in prefs(context).all.keys) {
            val id = when {
                key.startsWith("pending_") -> key.substring(8).toIntOrNull()
                key.startsWith("snooze_") -> key.substring(7).toIntOrNull()
                else -> null
            }
            if (id != null) ids.add(id)
        }
        return ids
    }

    // ------------------------------------------- once-only alarms, missed

    fun spent(context: Context): Set<Int> = ints(context, SPENT)

    fun addSpent(context: Context, id: Int) = putInts(context, SPENT, spent(context) + id)

    fun removeSpent(context: Context, ids: List<Int>) = putInts(context, SPENT, spent(context) - ids.toSet())

    fun missed(context: Context): Set<Int> = ints(context, MISSED)

    fun addMissed(context: Context, id: Int) = putInts(context, MISSED, missed(context) + id)

    fun clearMissed(context: Context) = prefs(context).edit().remove(MISSED).apply()

    private fun ints(context: Context, key: String): Set<Int> =
        (prefs(context).getString(key, "") ?: "")
            .split(',').mapNotNull { it.toIntOrNull() }.toSet()

    private fun putInts(context: Context, key: String, values: Set<Int>) {
        prefs(context).edit().putString(key, values.joinToString(",")).apply()
    }

    // -------------------------------------------------------------- words

    fun saveLabels(context: Context, labels: Map<*, *>) {
        val json = JSONObject()
        for ((key, value) in labels) {
            if (key is String && value is String) json.put(key, value.take(200))
        }
        prefs(context).edit().putString(LABELS, json.toString()).apply()
    }

    /** A word of the notification, in the app's language when the app
     *  gave it, else [fallback]. */
    fun label(context: Context, key: String, fallback: String): String = try {
        val json = JSONObject(prefs(context).getString(LABELS, null) ?: "{}")
        json.optString(key).ifEmpty { fallback }
    } catch (_: Exception) {
        fallback
    }

    // ------------------------------------------------- alarm volume, kept

    /** The alarm volume before the ring (-1: not changed), so a crash
     *  never leaves it raised. */
    fun streamBefore(context: Context): Int = prefs(context).getInt(STREAM, -1)

    fun setStreamBefore(context: Context, index: Int) {
        val edit = prefs(context).edit()
        if (index < 0) edit.remove(STREAM) else edit.putInt(STREAM, index)
        edit.apply()
    }

    // -------------------------------------------------------------- focus

    /** The focus session's points: times (ms) and kinds, in order. */
    fun saveFocus(context: Context, times: LongArray, kinds: List<String>) {
        val edit = prefs(context).edit()
        if (times.isEmpty()) {
            edit.remove(FOCUS)
        } else {
            val array = JSONArray()
            for (i in times.indices) {
                array.put(JSONObject().put("at", times[i]).put("kind", kinds.getOrElse(i) { "work" }))
            }
            edit.putString(FOCUS, array.toString())
        }
        edit.apply()
    }

    fun focus(context: Context): Pair<LongArray, List<String>> = try {
        val array = JSONArray(prefs(context).getString(FOCUS, null) ?: "[]")
        val times = LongArray(array.length())
        val kinds = ArrayList<String>()
        for (i in 0 until array.length()) {
            val o = array.getJSONObject(i)
            times[i] = o.getLong("at")
            kinds.add(o.optString("kind", "work"))
        }
        Pair(times, kinds)
    } catch (_: Exception) {
        Pair(LongArray(0), emptyList())
    }
}
