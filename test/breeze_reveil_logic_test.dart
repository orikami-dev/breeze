// Breeze 2.5 « Réveil »: the alarm's rules (next ring across days, weeks,
// summer time and time zones; once-only; several alarms; what plays with
// no network; what the app answers while music plays).

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';

/// A place with summer time like Paris (UTC+1, UTC+2 from the last Sunday
/// of March to the last Sunday of October, changes at 01:00 UTC), or a
/// fixed offset. A skipped time is moved forward by the gap and a time
/// shown twice gives the first one, as Android's Calendar does.
class _Zone extends ReveilZone {
  const _Zone.paris() : fixed = null;
  const _Zone.fixed(int hours) : fixed = hours;

  final int? fixed;

  static DateTime _lastSunday(int year, int month) {
    var day = DateTime.utc(year, month + 1, 0);
    while (day.weekday != DateTime.sunday) {
      day = day.subtract(const Duration(days: 1));
    }
    return DateTime.utc(day.year, day.month, day.day, 1);
  }

  Duration offsetAt(DateTime moment) {
    if (fixed != null) return Duration(hours: fixed!);
    final utc = moment.toUtc();
    final summer =
        !utc.isBefore(_lastSunday(utc.year, 3)) &&
        utc.isBefore(_lastSunday(utc.year, 10));
    return Duration(hours: summer ? 2 : 1);
  }

  @override
  DateTime instant(int year, int month, int day, int hour, int minute) {
    final civil = DateTime.utc(year, month, day, hour, minute);
    if (fixed != null) return civil.subtract(Duration(hours: fixed!));
    for (final hours in const [2, 1]) {
      final moment = civil.subtract(Duration(hours: hours));
      if (offsetAt(moment) == Duration(hours: hours)) return moment;
    }
    return civil.subtract(const Duration(hours: 1));
  }

  @override
  DateTime civilDate(DateTime moment) {
    final local = moment.toUtc().add(offsetAt(moment));
    return DateTime.utc(local.year, local.month, local.day);
  }

  /// The clock of this place at [moment], « 2026-03-29 07:00 ».
  String wall(DateTime moment) {
    final l = moment.toUtc().add(offsetAt(moment));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} '
        '${two(l.hour)}:${two(l.minute)}';
  }
}

const _paris = _Zone.paris();

DateTime _at(
  _Zone zone,
  int year,
  int month,
  int day,
  int hour, [
  int minute = 0,
]) => zone.instant(year, month, day, hour, minute);

void main() {
  group('next ring', () {
    test('later today, else the next chosen day', () {
      // Friday 4 December 2026, 06:00 in Paris.
      final friday6 = _at(_paris, 2026, 12, 4, 6);
      final weekdays = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.weekdays,
        after: friday6,
        zone: _paris,
      );
      expect(_paris.wall(weekdays), '2026-12-04 07:00');

      final friday8 = _at(_paris, 2026, 12, 4, 8);
      final next = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.weekdays,
        after: friday8,
        zone: _paris,
      );
      expect(_paris.wall(next), '2026-12-07 07:00', reason: 'Monday');
    });

    test('one day a week: a full week later once it rang', () {
      // Wednesday 9 December 2026, one minute after 07:00.
      final after = _at(_paris, 2026, 12, 9, 7, 1);
      final next = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: 1 << 2,
        after: after,
        zone: _paris,
      );
      expect(_paris.wall(next), '2026-12-16 07:00');
    });

    test('the exact minute is never « now » again', () {
      final at7 = _at(_paris, 2026, 12, 9, 7);
      final next = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.every,
        after: at7,
        zone: _paris,
      );
      expect(_paris.wall(next), '2026-12-10 07:00');
    });

    test('across the end of the year', () {
      final after = _at(_paris, 2026, 12, 31, 23, 30);
      final next = reveilNextOccurrence(
        hour: 6,
        minute: 45,
        days: 0,
        after: after,
        zone: _paris,
      );
      expect(_paris.wall(next), '2027-01-01 06:45');
    });

    test('summer time starts: 07:00 stays 07:00 on the clock', () {
      // Sunday 29 March 2026: 02:00 becomes 03:00.
      final saturday8 = _at(_paris, 2026, 3, 28, 8);
      final next = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.every,
        after: saturday8,
        zone: _paris,
      );
      expect(_paris.wall(next), '2026-03-29 07:00');
      expect(next.toUtc().hour, 5);
      expect(next.difference(saturday8), const Duration(hours: 22));
    });

    test('summer time starts: a skipped time rings when the clock jumps', () {
      final saturday = _at(_paris, 2026, 3, 28, 12);
      final next = reveilNextOccurrence(
        hour: 2,
        minute: 30,
        days: ReveilDays.every,
        after: saturday,
        zone: _paris,
      );
      // 02:30 does not exist that night: it rings at 03:30, never a day
      // later and never twice.
      expect(_paris.wall(next), '2026-03-29 03:30');
    });

    test('summer time ends: 07:00 stays 07:00 on the clock', () {
      // Sunday 25 October 2026: 03:00 becomes 02:00.
      final saturday8 = _at(_paris, 2026, 10, 24, 8);
      final next = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.every,
        after: saturday8,
        zone: _paris,
      );
      expect(_paris.wall(next), '2026-10-25 07:00');
      expect(next.toUtc().hour, 6);
      expect(next.difference(saturday8), const Duration(hours: 24));
    });

    test('summer time ends: a time shown twice rings once', () {
      final saturday = _at(_paris, 2026, 10, 24, 12);
      final first = reveilNextOccurrence(
        hour: 2,
        minute: 30,
        days: ReveilDays.every,
        after: saturday,
        zone: _paris,
      );
      expect(_paris.wall(first), '2026-10-25 02:30');
      final second = reveilNextOccurrence(
        hour: 2,
        minute: 30,
        days: ReveilDays.every,
        after: first,
        zone: _paris,
      );
      expect(_paris.wall(second), '2026-10-26 02:30');
    });

    test('another time zone: 07:00 on the new clock', () {
      // A trip: the phone moves from Paris (UTC+1) to Tokyo (UTC+9).
      const tokyo = _Zone.fixed(9);
      final now = _at(_paris, 2026, 12, 9, 20);
      final inParis = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.every,
        after: now,
        zone: _paris,
      );
      final inTokyo = reveilNextOccurrence(
        hour: 7,
        minute: 0,
        days: ReveilDays.every,
        after: now,
        zone: tokyo,
      );
      expect(_paris.wall(inParis), '2026-12-10 07:00');
      // 20:00 in Paris is 04:00 the next morning in Tokyo.
      expect(tokyo.wall(inTokyo), '2026-12-10 07:00');
      expect(inTokyo.difference(now), const Duration(hours: 3));
    });
  });

  group('alarms', () {
    test('a once-only alarm rings at the first time after it was set', () {
      final armed = _at(_paris, 2026, 12, 8, 22);
      final alarm = ReveilAlarm(
        id: 1,
        hour: 7,
        minute: 0,
        armedAt: armed.millisecondsSinceEpoch,
      );
      expect(alarm.once, isTrue);
      final at = reveilNextRing(alarm, armed, zone: _paris);
      expect(_paris.wall(at!), '2026-12-09 07:00');
      // Seen after it rang: over, never the next day.
      final later = _at(_paris, 2026, 12, 9, 7, 1);
      expect(reveilNextRing(alarm, later, zone: _paris), isNull);
    });

    test('off: no ring', () {
      const alarm = ReveilAlarm(
        id: 1,
        hour: 7,
        minute: 0,
        enabled: false,
        days: ReveilDays.every,
      );
      expect(reveilNextRing(alarm, DateTime(2026, 12, 9)), isNull);
    });

    test('several alarms: the soonest, Android’s own time first', () {
      final now = _at(_paris, 2026, 12, 9, 6);
      const early = ReveilAlarm(
        id: 1,
        hour: 6,
        minute: 30,
        days: ReveilDays.weekend,
      );
      const late = ReveilAlarm(
        id: 2,
        hour: 8,
        minute: 0,
        days: ReveilDays.every,
      );
      const off = ReveilAlarm(
        id: 3,
        hour: 6,
        minute: 15,
        enabled: false,
        days: ReveilDays.every,
      );
      final soonest = reveilSoonest([early, late, off], now, zone: _paris);
      expect(soonest!.$1.id, 2);
      expect(_paris.wall(soonest.$2), '2026-12-09 08:00');

      // A snoozed alarm: Android says when it rings.
      final snoozed = now.add(const Duration(minutes: 5));
      final known = reveilSoonest(
        [early, late],
        now,
        zone: _paris,
        known: {1: snoozed},
      );
      expect(known!.$1.id, 1);
      expect(known.$2, snoozed);
    });

    test('new ids never repeat', () {
      expect(reveilNewId(const []), 1);
      expect(
        reveilNewId(const [
          ReveilAlarm(id: 4, hour: 7, minute: 0),
          ReveilAlarm(id: 2, hour: 8, minute: 0),
        ]),
        5,
      );
    });

    test('kept as JSON; broken data never crashes', () {
      const alarm = ReveilAlarm(
        id: 7,
        hour: 6,
        minute: 45,
        days: ReveilDays.weekdays,
        source: ReveilSource(
          ReveilSourceKind.playlist,
          id: 'p1',
          name: 'Matin',
        ),
        rampSeconds: 120,
        volume: 55,
        snoozeMinutes: 10,
      );
      final back = ReveilAlarm.listFromJson([
        alarm.toJson(),
        'nonsense',
        {'id': -3},
        {'id': 7, 'hour': 1},
        {'id': 9, 'hour': 99, 'minute': 'x', 'volume': 1000},
      ]);
      expect(back.length, 2);
      expect(back.first, alarm);
      expect(back[1].hour, 23);
      expect(back[1].minute, 0);
      expect(back[1].volume, 100);
      expect(ReveilAlarm.listFromJson('nope'), isEmpty);
    });

    test('days', () {
      expect(ReveilDays.count(ReveilDays.weekdays), 5);
      expect(ReveilDays.has(ReveilDays.weekend, 6), isTrue);
      expect(ReveilDays.toggled(ReveilDays.weekdays, 0), 30);
    });

    test('« Répéter » stays between 1 and 30 minutes', () {
      final now = DateTime(2026, 12, 9, 7);
      expect(reveilSnoozeTime(now, 5), DateTime(2026, 12, 9, 7, 5));
      expect(reveilSnoozeTime(now, 0), DateTime(2026, 12, 9, 7, 1));
      expect(reveilSnoozeTime(now, 99), DateTime(2026, 12, 9, 7, 30));
    });
  });

  group('the rise', () {
    test('from near silence to full, slowly first', () {
      const ramp = Duration(minutes: 1);
      expect(reveilRampGain(Duration.zero, ramp), reveilStartGain);
      final quarter = reveilRampGain(const Duration(seconds: 15), ramp);
      final half = reveilRampGain(const Duration(seconds: 30), ramp);
      expect(quarter < 0.1, isTrue);
      expect(half > quarter, isTrue);
      expect(half < 0.5, isTrue);
      expect(reveilRampGain(ramp, ramp), 1);
      expect(reveilRampGain(const Duration(hours: 1), ramp), 1);
      expect(reveilRampGain(Duration.zero, Duration.zero), 1);
      var last = 0.0;
      for (var s = 0; s <= 60; s++) {
        final gain = reveilRampGain(Duration(seconds: s), ramp);
        expect(gain >= last, isTrue);
        last = gain;
      }
    });
  });

  group('with no network', () {
    Map song(String id, [String? path]) => {
      'ytid': id,
      'title': 'T$id',
      'artist': 'A$id',
      'audioPath': ?path,
    };

    test('downloaded songs of the chosen music first, then others', () {
      final plan = reveilFallback(
        chosen: [song('a'), song('b'), song('c')],
        downloads: [song('c', '/d/c.m4a'), song('x', '/d/x.m4a')],
      );
      expect([for (final t in plan.tracks) t.path], ['/d/c.m4a', '/d/x.m4a']);
      expect(plan.tracks.first.title, 'Tc');
      expect(plan.needsApp, isTrue, reason: 'a and b need the network');
    });

    test('all downloaded: the alarm needs no app at all', () {
      final plan = reveilFallback(
        chosen: [song('a')],
        downloads: [song('a', '/d/a.m4a')],
      );
      expect(plan.needsApp, isFalse);
      expect(plan.tracks.single.path, '/d/a.m4a');
    });

    test('no download: empty, the phone’s alarm sound rings', () {
      final plan = reveilFallback(chosen: [song('a')], downloads: const []);
      expect(plan.tracks, isEmpty);
      expect(plan.needsApp, isTrue);
    });

    test('a radio always needs the app; missing files are skipped', () {
      final plan = reveilFallback(
        chosen: const [],
        downloads: [song('a', '/d/a.m4a'), song('b', '/d/gone.m4a')],
        stream: true,
        exists: (path) => path != '/d/gone.m4a',
      );
      expect(plan.needsApp, isTrue);
      expect([for (final t in plan.tracks) t.path], ['/d/a.m4a']);
    });

    test('relative or odd paths are refused, sizes are capped', () {
      final plan = reveilFallback(
        chosen: const [],
        downloads: [
          song('a', 'relative.m4a'),
          for (var i = 0; i < 40; i++) song('s$i', '/d/$i.m4a'),
        ],
      );
      expect(plan.tracks.length, 10);
      expect(plan.tracks.every((t) => t.path.startsWith('/')), isTrue);
    });

    test('the app plays nothing offline: the alarm’s own player rings', () {
      expect(
        reveilQueue(chosen: [song('a')], online: false, now: DateTime(2026)),
        isEmpty,
      );
      final queue = reveilQueue(
        chosen: [song('a'), song('b'), song('c')],
        online: true,
        now: DateTime.utc(2026, 12, 10),
      );
      expect(queue.length, 3);
      expect({for (final s in queue) s['ytid']}, {'a', 'b', 'c'});
    });
  });

  group('what the app answers', () {
    test('music already plays: it becomes the alarm', () {
      expect(
        reveilAnswer(alreadyPlaying: true, needsApp: false, online: false),
        ReveilAnswer.playing,
      );
    });

    test('streamed music with a network: the app tries', () {
      expect(
        reveilAnswer(alreadyPlaying: false, needsApp: true, online: true),
        ReveilAnswer.trying,
      );
    });

    test('offline or all downloaded: the alarm plays by itself', () {
      expect(
        reveilAnswer(alreadyPlaying: false, needsApp: true, online: false),
        ReveilAnswer.no,
      );
      expect(
        reveilAnswer(alreadyPlaying: false, needsApp: false, online: true),
        ReveilAnswer.no,
      );
    });

    test('Android’s messages are read safely', () {
      final ring = ReveilRing.fromMap({
        'id': 3,
        'hour': 31,
        'minute': 7,
        'phase': 'held',
        'snooze': 5,
        'title': 42,
      })!;
      expect(ring.hour, 23);
      expect(ring.phase, 'held');
      expect(ring.snoozable, isTrue);
      expect(ring.title, '');
      expect(ReveilRing.fromMap('x'), isNull);

      final status = ReveilStatus.fromMap({
        'exact': false,
        'next': {'3': 1000, 'x': 5, '4': 'no'},
        'spent': [1, 'a'],
      })!;
      expect(status.exact, isFalse);
      expect(status.next.keys, [3]);
      expect(status.spent, [1]);
    });

    test('the plan sent to Android', () {
      const alarm = ReveilAlarm(id: 2, hour: 6, minute: 30);
      final json = reveilNativeJson(
        [alarm],
        (_) => const ReveilFallback(
          tracks: [ReveilTrack(path: '/d/a.m4a', title: 'A')],
          needsApp: true,
        ),
        (_) => 'Favoris',
      );
      expect(json, contains('"label":"Favoris"'));
      expect(json, contains('"needsApp":true'));
      expect(json, contains('/d/a.m4a'));
    });
  });
}
