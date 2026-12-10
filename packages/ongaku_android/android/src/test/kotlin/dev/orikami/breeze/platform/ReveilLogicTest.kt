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
import kotlin.system.exitProcess

/*
 * Breeze 2.5: tests of ReveilLogic.kt (the music alarm and the focus
 * chime), run on a plain JVM by scripts/test_reveil_logic.sh.
 */

private var failures = 0
private var checks = 0

private fun check(name: String, condition: Boolean) {
    checks++
    if (!condition) {
        failures++
        println("FAIL  $name")
    }
}

private fun <T> equal(name: String, actual: T, expected: T) {
    check("$name: expected $expected, got $actual", actual == expected)
}

private val paris: TimeZone = TimeZone.getTimeZone("Europe/Paris")
private val newYork: TimeZone = TimeZone.getTimeZone("America/New_York")
private val tokyo: TimeZone = TimeZone.getTimeZone("Asia/Tokyo")

/** A wall-clock time of [zone] as ms since the epoch. */
private fun at(zone: TimeZone, year: Int, month: Int, day: Int, hour: Int, minute: Int): Long {
    val c = Calendar.getInstance(zone)
    c.clear()
    c.set(year, month - 1, day, hour, minute, 0)
    return c.timeInMillis
}

private fun wall(zone: TimeZone, ms: Long): String {
    val c = Calendar.getInstance(zone)
    c.timeInMillis = ms
    return String.format(
        java.util.Locale.ROOT,
        "%04d-%02d-%02d %02d:%02d",
        c.get(Calendar.YEAR), c.get(Calendar.MONTH) + 1, c.get(Calendar.DAY_OF_MONTH),
        c.get(Calendar.HOUR_OF_DAY), c.get(Calendar.MINUTE),
    )
}

private fun alarm(
    hour: Int,
    minute: Int,
    days: Int = 0,
    armedAt: Long = 0L,
    enabled: Boolean = true,
) = ReveilAlarm(1, enabled, hour, minute, days, armedAt, 60, 70, 5, "Favoris", false, emptyList())

private const val MON = 1
private const val TUE = 2
private const val FRI = 16
private const val SAT = 32
private const val SUN = 64
private const val WEEKDAYS = 31
private const val EVERY = 127

fun main() {
    // ------------------------------------------------ next ring: days
    // Wednesday 9 December 2026, 22:00 in Paris.
    val wed = at(paris, 2026, 12, 9, 22, 0)
    equal("later today", wall(paris, ReveilLogic.nextOccurrence(23, 30, 0, wed, paris)), "2026-12-09 23:30")
    equal("tomorrow", wall(paris, ReveilLogic.nextOccurrence(7, 0, 0, wed, paris)), "2026-12-10 07:00")
    equal("same minute is tomorrow", wall(paris, ReveilLogic.nextOccurrence(22, 0, 0, wed, paris)), "2026-12-10 22:00")
    equal("weekdays", wall(paris, ReveilLogic.nextOccurrence(7, 0, WEEKDAYS, wed, paris)), "2026-12-10 07:00")
    val fri = at(paris, 2026, 12, 11, 8, 0)
    equal("weekdays skip the weekend", wall(paris, ReveilLogic.nextOccurrence(7, 0, WEEKDAYS, fri, paris)), "2026-12-14 07:00")
    equal("weekend", wall(paris, ReveilLogic.nextOccurrence(9, 0, SAT or SUN, wed, paris)), "2026-12-12 09:00")
    equal("one day a week, a week later", wall(paris, ReveilLogic.nextOccurrence(21, 0, 4, wed, paris)), "2026-12-16 21:00")
    equal("monday across the year", wall(paris, ReveilLogic.nextOccurrence(6, 0, MON, at(paris, 2026, 12, 29, 12, 0), paris)), "2027-01-04 06:00")
    equal("monday index", ReveilLogic.mondayIndex(Calendar.MONDAY), 0)
    equal("sunday index", ReveilLogic.mondayIndex(Calendar.SUNDAY), 6)

    // --------------------------------------- next ring: summer time
    // Paris, 28 March 2027: 02:00 becomes 03:00.
    val beforeSpring = at(paris, 2027, 3, 27, 12, 0)
    val spring = ReveilLogic.nextOccurrence(2, 30, EVERY, beforeSpring, paris)
    equal("skipped hour rings when the clock jumps", wall(paris, spring), "2027-03-28 03:30")
    equal("and the day after at the real time", wall(paris, ReveilLogic.nextOccurrence(2, 30, EVERY, spring, paris)), "2027-03-29 02:30")
    val seven = ReveilLogic.nextOccurrence(7, 0, EVERY, beforeSpring, paris)
    equal("07:00 stays 07:00 across the change", wall(paris, seven), "2027-03-28 07:00")
    equal("the night is 23 hours long", seven - at(paris, 2027, 3, 27, 7, 0), 23 * 3_600_000L)
    // Paris, 31 October 2027: 03:00 becomes 02:00 (02:30 twice).
    val beforeAutumn = at(paris, 2027, 10, 30, 12, 0)
    val autumn = ReveilLogic.nextOccurrence(2, 30, EVERY, beforeAutumn, paris)
    equal("doubled hour rings", wall(paris, autumn), "2027-10-31 02:30")
    val afterAutumn = ReveilLogic.nextOccurrence(2, 30, EVERY, autumn, paris)
    equal("and only once", wall(paris, afterAutumn), "2027-11-01 02:30")
    check("a day at least between both", afterAutumn - autumn >= 24 * 3_600_000L)
    equal("07:00 after the longer night", ReveilLogic.nextOccurrence(7, 0, EVERY, beforeAutumn, paris) - at(paris, 2027, 10, 30, 7, 0), 25 * 3_600_000L)

    // ------------------------------------------- next ring: time zones
    // Set in Paris for 07:00; the phone lands in New York.
    val landing = at(paris, 2026, 12, 9, 22, 0)
    equal("07:00 of the new zone", wall(newYork, ReveilLogic.nextOccurrence(7, 0, EVERY, landing, newYork)), "2026-12-10 07:00")
    check("not the old zone's instant", ReveilLogic.nextOccurrence(7, 0, EVERY, landing, newYork) != ReveilLogic.nextOccurrence(7, 0, EVERY, landing, paris))
    // The weekday is the new zone's: Thursday 08:00 in Tokyo is still Wednesday in New York.
    val thuTokyo = at(tokyo, 2026, 12, 10, 8, 0)
    equal("weekday of the zone (Tokyo)", wall(tokyo, ReveilLogic.nextOccurrence(9, 0, 8, thuTokyo, tokyo)), "2026-12-10 09:00")
    equal("weekday of the zone (New York)", wall(newYork, ReveilLogic.nextOccurrence(9, 0, 8, thuTokyo, newYork)), "2026-12-10 09:00")

    // ------------------------------------------------------------ plan
    val now = at(paris, 2026, 12, 9, 22, 0)
    equal("off", ReveilLogic.plan(alarm(7, 0, EVERY, enabled = false), null, now, paris), ReveilPlan(null, false, false))
    equal("repeating", ReveilLogic.plan(alarm(7, 0, EVERY), null, now, paris).trigger, at(paris, 2026, 12, 10, 7, 0))
    // Once: counted from the moment it was turned on.
    val armed = at(paris, 2026, 12, 9, 21, 0)
    equal("once", ReveilLogic.plan(alarm(7, 0, armedAt = armed), null, now, paris), ReveilPlan(at(paris, 2026, 12, 10, 7, 0), false, false))
    // The phone was off at 07:00 and comes back at 07:04: it rings.
    val soon = at(paris, 2026, 12, 10, 7, 4)
    val due = at(paris, 2026, 12, 10, 7, 0)
    equal("a little late still rings", ReveilLogic.plan(alarm(7, 0, EVERY), due, soon, paris), ReveilPlan(due, false, false))
    equal("once, a little late", ReveilLogic.plan(alarm(7, 0, armedAt = armed), null, soon, paris), ReveilPlan(due, false, false))
    // … and at 09:00: missed.
    val late = at(paris, 2026, 12, 10, 9, 0)
    equal("missed, next day", ReveilLogic.plan(alarm(7, 0, EVERY), due, late, paris), ReveilPlan(at(paris, 2026, 12, 11, 7, 0), true, false))
    equal("once missed is over", ReveilLogic.plan(alarm(7, 0, armedAt = armed), due, late, paris), ReveilPlan(null, true, true))
    equal("once missed with no trigger kept", ReveilLogic.plan(alarm(7, 0, armedAt = armed), null, late, paris), ReveilPlan(null, true, true))
    // A trigger still ahead is computed again (the zone may have changed).
    equal("zone change moves the trigger", ReveilLogic.plan(alarm(7, 0, EVERY), due, now, newYork).trigger, at(newYork, 2026, 12, 10, 7, 0))
    check("too late", ReveilLogic.tooLate(due, late))
    check("not too late", !ReveilLogic.tooLate(due, soon))
    check("signature follows the time", alarm(7, 0, EVERY).signature != alarm(7, 5, EVERY).signature)
    check("signature follows the days", alarm(7, 0, EVERY).signature != alarm(7, 0, WEEKDAYS).signature)

    // ------------------------------------------------------- the rise
    equal("starts near silence", ReveilLogic.rampGain(0, 60_000), ReveilLogic.START_GAIN)
    equal("ends full", ReveilLogic.rampGain(60_000, 60_000), 1f)
    equal("stays full", ReveilLogic.rampGain(600_000, 60_000), 1f)
    equal("no rise", ReveilLogic.rampGain(0, 0), 1f)
    var previous = 0f
    var rising = true
    for (t in 0..60_000 step 500) {
        val g = ReveilLogic.rampGain(t.toLong(), 60_000)
        if (g < previous) rising = false
        previous = g
    }
    check("never goes down", rising)
    check("quiet at half time", ReveilLogic.rampGain(30_000, 60_000) < 0.3f)
    check("negative time is the start", ReveilLogic.rampGain(-5, 60_000) == ReveilLogic.START_GAIN)

    equal("70 % of 7 steps", ReveilLogic.streamIndex(70, 7), 5)
    equal("never silent", ReveilLogic.streamIndex(0, 7), 1)
    equal("full", ReveilLogic.streamIndex(100, 15), 15)
    equal("no steps", ReveilLogic.streamIndex(50, 0), 0)
    check("start index inside", ReveilLogic.startIndex(now, 3) in 0..2)
    equal("start index, nothing", ReveilLogic.startIndex(now, 0), 0)
    check("another song the day after", ReveilLogic.startIndex(now, 5) != ReveilLogic.startIndex(now + 86_400_000L, 5))

    // -------------------------------------------- who makes the sound
    check("the app gets its time", !ReveilLogic.mustTakeOver(ReveilPhase.WAIT, 1_000, 16_000, 0))
    check("then the alarm rings alone", ReveilLogic.mustTakeOver(ReveilPhase.WAIT, 16_000, 16_000, 0))
    check("the app plays", !ReveilLogic.mustTakeOver(ReveilPhase.DART, 20_000, 0, 10_000))
    check("the app went quiet", ReveilLogic.mustTakeOver(ReveilPhase.DART, 30_000, 0, 10_000))
    check("a call holds", !ReveilLogic.mustTakeOver(ReveilPhase.HELD, 99_000, 0, 0))
    check("already ringing", !ReveilLogic.mustTakeOver(ReveilPhase.NATIVE, 99_000, 0, 0))

    // ------------------------------------------------------- the chime
    for (kind in listOf("work", "break", "done")) {
        val samples = ReveilLogic.chime(kind)
        check("$kind: about a second and a half", samples.size in 44_100..(44_100 * 2))
        var peak = 0
        for (s in samples) peak = maxOf(peak, kotlin.math.abs(s.toInt()))
        check("$kind: soft, not clipped", peak in 8_000..17_000)
        check("$kind: ends in silence", kotlin.math.abs(samples.last().toInt()) < 50)
        check("$kind: starts in silence", kotlin.math.abs(samples.first().toInt()) < 50)
    }
    check("done is longer", ReveilLogic.chime("done").size > ReveilLogic.chime("work").size)

    equal("next focus point", ReveilLogic.nextFocusPoint(longArrayOf(10, 20, 30), 15), 1)
    equal("focus over", ReveilLogic.nextFocusPoint(longArrayOf(10, 20, 30), 30), -1)
    equal("no focus", ReveilLogic.nextFocusPoint(LongArray(0), 5), -1)

    println("ReveilLogic: $checks checks, $failures failed")
    if (failures > 0) exitProcess(1)
}
