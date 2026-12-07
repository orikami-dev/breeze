// Ondéa 2.0 recommendations: listening signals, the taste profile (decay,
// skips, likes, moments), the mixes, the weekly discoveries, the endless
// radio and the switches. Made-up songs only, no network.

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/reco/taste_store.dart';

Map<String, dynamic> _song(String id, String artist, {String? title}) => {
  'ytid': id,
  'title': title ?? 'Song $id',
  'artist': artist,
  'image': 'https://i.ytimg.com/vi/$id/hq.jpg',
};

/// A Monday in the week, 21 h (evening).
final _now = DateTime(2026, 12, 7, 21);

TasteEvent _play(
  Map song, {
  required DateTime at,
  int listened = 200,
  int duration = 200,
  PlayEnd end = PlayEnd.natural,
  bool repeat = false,
}) => TasteEvent.play(
  song,
  at: at,
  listened: Duration(seconds: listened),
  duration: Duration(seconds: duration),
  end: end,
  repeat: repeat,
);

TasteEvent _skip(Map song, {required DateTime at, int listened = 8}) =>
    _play(song, at: at, listened: listened, end: PlayEnd.manual);

/// [count] full plays of [song] at [hour], one a day before [_now].
List<TasteEvent> _daily(Map song, int count, {int hour = 21, int from = 1}) => [
  for (var d = from; d < from + count; d++)
    _play(song, at: DateTime(_now.year, _now.month, _now.day - d, hour)),
];

class _Clock {
  _Clock(this.now);

  DateTime now;

  void advance(Duration d) => now = now.add(d);
}

void main() {
  group('Signals', () {
    test('a skip: ended by hand before 30 s or 40 %', () {
      Duration s(int seconds) => Duration(seconds: seconds);
      expect(
        isSkip(listened: s(20), duration: s(200), end: PlayEnd.manual),
        isTrue,
      );
      expect(
        isSkip(listened: s(70), duration: s(200), end: PlayEnd.manual),
        isTrue,
      );
      expect(
        isSkip(listened: s(90), duration: s(200), end: PlayEnd.manual),
        isFalse,
      );
      // Not by hand: never a skip.
      expect(
        isSkip(listened: s(10), duration: s(12), end: PlayEnd.natural),
        isFalse,
      );
      expect(
        isSkip(listened: s(5), duration: s(200), end: PlayEnd.stopped),
        isFalse,
      );
      // Length unknown: only the 30 s rule.
      expect(
        isSkip(listened: s(45), duration: null, end: PlayEnd.manual),
        isFalse,
      );
      expect(
        isSkip(listened: s(25), duration: null, end: PlayEnd.manual),
        isTrue,
      );
    });

    test('the end of a song includes the smooth mode\'s early switch', () {
      Duration s(int seconds) => Duration(seconds: seconds);
      expect(reachedEnd(s(190), s(200)), isTrue);
      expect(reachedEnd(s(150), s(200)), isFalse);
      // Mode doux leaves up to 20 s early on a 3:30 song.
      expect(reachedEnd(s(190), s(210)), isTrue);
      // A long song: at most the last 25 s.
      expect(reachedEnd(s(560), s(600)), isFalse);
      expect(reachedEnd(s(580), s(600)), isTrue);
      expect(reachedEnd(s(10), null), isFalse);
    });

    test('parts of the day and weekend', () {
      expect(dayPartOfHour(5), DayPart.morning);
      expect(dayPartOfHour(11), DayPart.morning);
      expect(dayPartOfHour(12), DayPart.afternoon);
      expect(dayPartOfHour(18), DayPart.evening);
      expect(dayPartOfHour(22), DayPart.evening);
      expect(dayPartOfHour(23), DayPart.night);
      expect(dayPartOfHour(3), DayPart.night);
      expect(isWeekendDay(DateTime.saturday), isTrue);
      expect(isWeekendDay(DateTime.sunday), isTrue);
      expect(isWeekendDay(DateTime.friday), isFalse);
    });

    test('artists: main one, guests, channel names folded', () {
      expect(
        songArtists({
          'artist': 'Daft Punk',
          'title': 'Get Lucky (feat. Pharrell Williams)',
        }),
        ['Daft Punk', 'Pharrell Williams'],
      );
      expect(songArtists({'artist': 'AdeleVEVO', 'title': 'Hello'}), ['Adele']);
      expect(artistKey('Adèle - Topic'), artistKey('adele'));
      expect(songArtistKeys({'artist': '', 'title': 'x'}), isEmpty);
      expect(songSource({'ytid': 'local_1'}), 'local');
      expect(songSource({'ytid': 'abc', 'isLive': true}), 'radio');
      expect(songSource({'ytid': 'abc'}, downloaded: true), 'download');
      expect(songSource({'ytid': 'abc'}), 'youtube');
    });

    test('an event keeps what was heard, and garbage is refused', () {
      final event = _play(
        _song('aaaaaaaaaa1', 'Nami'),
        at: DateTime(2026, 12, 5, 8, 30),
        listened: 50,
        end: PlayEnd.manual,
      );
      expect(event.skip, isTrue);
      expect(event.fraction, closeTo(0.25, 0.001));
      expect(event.hour, 8);
      expect(event.weekday, DateTime.saturday);
      expect(event.weekend, isTrue);
      expect(event.dayPart, DayPart.morning);
      final back = TasteEvent.fromJson(event.toJson())!;
      expect(back.id, 'aaaaaaaaaa1');
      expect(back.kind, TasteKind.play);
      expect(back.skip, isTrue);
      expect(back.end, PlayEnd.manual);
      expect(back.artists, ['Nami']);
      expect(back.listenedSeconds, 50);
      expect(back.at, event.at);

      expect(TasteEvent.fromJson(null), isNull);
      expect(TasteEvent.fromJson({'k': 'p', 'id': 'ok', 'ts': 'x'}), isNull);
      expect(TasteEvent.fromJson({'k': 'z', 'id': 'ok', 'ts': 1}), isNull);
      expect(TasteEvent.fromJson({'k': 'p', 'id': '../x', 'ts': 1}), isNull);
      final odd = TasteEvent.fromJson({
        'k': 'p',
        'id': 'ok',
        'ts': 1,
        'h': 99,
        'f': 7,
        'ar': [1, 'A'],
      })!;
      expect(odd.fraction, 1);
      expect(odd.artists, ['A']);
    });
  });

  group('Play sessions', () {
    late _Clock clock;
    late PlaySessionTracker tracker;
    final a = _song('aaaaaaaaaa1', 'Nami');
    final b = _song('bbbbbbbbbb1', 'Kazu');

    setUp(() {
      clock = _Clock(DateTime(2026, 12, 7, 9));
      tracker = PlaySessionTracker(clock: () => clock.now);
    });

    void listen(int seconds, {Duration? position}) {
      tracker.onPlaying(true);
      clock.advance(Duration(seconds: seconds));
      tracker.onPlaying(false);
      if (position != null) tracker.onPosition(position);
    }

    test('moving on after 20 s is a skip', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 200));
      listen(20, position: const Duration(seconds: 20));
      final record = tracker.onSong(b, key: 'q2')!;
      expect(record.song['ytid'], 'aaaaaaaaaa1');
      expect(record.end, PlayEnd.manual);
      expect(record.listened, const Duration(seconds: 20));
      expect(record.skip, isTrue);
      expect(record.startedAt, DateTime(2026, 12, 7, 9));
    });

    test('a song that ends is natural, and nothing is made up after it', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 120));
      listen(120);
      final record = tracker.onCompleted()!;
      expect(record.end, PlayEnd.natural);
      expect(record.skip, isFalse);
      // Musify moves to the next song: the entry followed again is dropped.
      expect(tracker.onSong(b, key: 'q2'), isNull);
    });

    test('the same entry after its end is a repeat', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 120));
      listen(120);
      tracker.onCompleted();
      listen(120);
      final again = tracker.onCompleted()!;
      expect(again.repeat, isTrue);
      expect(again.end, PlayEnd.natural);
    });

    test('the smooth mode switching early is still a natural end', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 210));
      listen(60, position: const Duration(seconds: 60));
      // Skipped forward near the end, then Mode doux moves on.
      tracker.onPosition(const Duration(seconds: 192));
      final record = tracker.onSong(b, key: 'q2')!;
      expect(record.end, PlayEnd.natural);
      expect(record.skip, isFalse);
    });

    test('pauses do not count, speed does', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 200));
      listen(30);
      clock.advance(const Duration(minutes: 10)); // paused
      tracker.onPlaying(true, speed: 2);
      clock.advance(const Duration(seconds: 30));
      final record = tracker.onSong(b, key: 'q2')!;
      expect(record.listened, const Duration(seconds: 90));
      expect(record.skip, isFalse);
    });

    test('a stop is not a skip; nothing heard is no signal', () {
      tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 200));
      listen(5);
      final stopped = tracker.onStopped()!;
      expect(stopped.end, PlayEnd.stopped);
      expect(stopped.skip, isFalse);

      tracker.onSong(a, key: 'q3');
      // Passed over while loading (or failed to play).
      expect(tracker.onSong(b, key: 'q4'), isNull);
    });

    test('a length update keeps the same play', () {
      tracker.onSong(a, key: 'q1');
      listen(10);
      expect(
        tracker.onSong(a, key: 'q1', duration: const Duration(seconds: 300)),
        isNull,
      );
      listen(200);
      final record = tracker.onSong(b, key: 'q2')!;
      expect(record.duration, const Duration(seconds: 300));
      expect(record.listened, const Duration(seconds: 210));
      expect(record.end, PlayEnd.manual);
      expect(record.skip, isFalse);
    });
  });

  group('Store', () {
    test('signals are bounded, oldest first out', () {
      final store = TasteStore(maxEvents: 100);
      for (var i = 0; i < 400; i++) {
        store.add(
          _play(
            _song('song${i.toString().padLeft(7, '0')}', 'A'),
            at: _now.add(Duration(minutes: i)),
          ),
        );
      }
      expect(store.events.length, lessThanOrEqualTo(150));
      expect(store.events.last.id, 'song0000399');
      expect(store.events.first.at.isAfter(_now), isTrue);
    });

    test('set aside and blocked, with their own limits', () {
      final store = TasteStore();
      store.addLess(_song('aaaaaaaaaa1', 'Nami'), at: _now);
      store.block('Kazu - Topic');
      expect(store.lessLiked.keys, ['aaaaaaaaaa1']);
      expect(store.lessLiked['aaaaaaaaaa1']!.artist, 'Nami');
      expect(store.blockedArtists, {'kazu': 'Kazu - Topic'});
      store
        ..removeLess('aaaaaaaaaa1')
        ..unblock('kazu');
      expect(store.lessLiked, isEmpty);
      expect(store.blockedArtists, isEmpty);
      for (var i = 0; i < maxBlockedArtists + 20; i++) {
        store.block('Artist $i');
      }
      expect(store.blockedArtists.length, maxBlockedArtists);
    });

    test('kept in Hive, read back, cleared', () async {
      final directory = await Directory.systemTemp.createTemp('ondea_reco');
      Hive.init(directory.path);
      try {
        final memory = TasteStore()
          ..add(_play(_song('aaaaaaaaaa1', 'Nami'), at: _now));
        final box = await Hive.openBox(tasteBoxName);
        // Signals recorded while the box was opening are written to it.
        memory
          ..attach(box)
          ..add(_skip(_song('bbbbbbbbbb1', 'Kazu'), at: _now))
          ..addLess(_song('cccccccccc1', 'Sora'), at: _now)
          ..block('Hikari');
        await box.flush();

        final reread = TasteStore(box: box);
        expect(reread.events.map((e) => e.id), ['aaaaaaaaaa1', 'bbbbbbbbbb1']);
        expect(reread.events.last.skip, isTrue);
        expect(reread.lessLiked.keys, ['cccccccccc1']);
        expect(reread.blockedArtists.keys, ['hikari']);

        // A foreign entry is skipped, not trusted.
        await box.put(999, {'k': 'p', 'id': 'bad id!', 'ts': 1});
        expect(TasteStore(box: box).events.length, 2);

        await reread.clear();
        expect(TasteStore(box: box).events, isEmpty);
        expect(box.isEmpty, isTrue);
      } finally {
        await Hive.close();
        await directory.delete(recursive: true);
      }
    });
  });

  group('Profile', () {
    final nami = _song('aaaaaaaaaa1', 'Nami');
    final kazu = _song('bbbbbbbbbb1', 'Kazu');

    test('decay: half after 30 days', () {
      expect(decayWeight(Duration.zero), 1);
      expect(decayWeight(const Duration(days: 30)), closeTo(0.5, 1e-9));
      expect(decayWeight(const Duration(days: 60)), closeTo(0.25, 1e-9));
      expect(decayWeight(const Duration(days: -3)), 1);
    });

    test('recent plays weigh more than old ones', () {
      final profile = TasteProfile.build([
        _play(nami, at: _now),
        _play(kazu, at: _now.subtract(const Duration(days: 60))),
      ], now: _now);
      expect(
        profile.songScore('aaaaaaaaaa1') / profile.songScore('bbbbbbbbbb1'),
        closeTo(4, 0.01),
      );
      expect(
        profile.artistScore('nami'),
        greaterThan(profile.artistScore('kazu')),
      );
    });

    test('skips cost, full listens, likes and playlists pay', () {
      final skipped = _song('cccccccccc1', 'Sora');
      final profile = TasteProfile.build([
        _skip(skipped, at: _now.subtract(const Duration(days: 2))),
        _skip(skipped, at: _now.subtract(const Duration(days: 1))),
        _skip(skipped, at: _now),
        _play(nami, at: _now),
        TasteEvent.about(TasteKind.like, kazu, at: _now),
        TasteEvent.about(TasteKind.playlistAdd, kazu, at: _now),
      ], now: _now);
      expect(profile.songScore('cccccccccc1'), lessThan(0));
      expect(profile.isFrequentlySkipped('cccccccccc1'), isTrue);
      expect(profile.isExcluded(skipped), isTrue);
      expect(profile.songScore('aaaaaaaaaa1'), closeTo(1, 0.01));
      expect(profile.songScore('bbbbbbbbbb1'), closeTo(3.5, 0.01));
      expect(profile.affinity(kazu), greaterThan(profile.affinity(nami)));
    });

    test('one skip among many listens is not "skipped often"', () {
      final profile = TasteProfile.build([
        ..._daily(nami, 6),
        _skip(nami, at: _now),
      ], now: _now);
      expect(profile.isFrequentlySkipped('aaaaaaaaaa1'), isFalse);
      expect(profile.songScore('aaaaaaaaaa1'), greaterThan(3));
    });

    test('unlike cancels a like; "Moins comme ça" pushes hard', () {
      final profile = TasteProfile.build([
        TasteEvent.about(TasteKind.like, nami, at: _now),
        TasteEvent.about(TasteKind.unlike, nami, at: _now),
        TasteEvent.about(TasteKind.less, kazu, at: _now),
      ], now: _now);
      expect(profile.songScore('aaaaaaaaaa1'), closeTo(0, 1e-9));
      expect(profile.songScore('bbbbbbbbbb1'), -3);
      // The artist only a third of it.
      expect(profile.artistScore('kazu'), -1);
    });

    test('repeats and partial listens', () {
      final profile = TasteProfile.build([
        _play(nami, at: _now, repeat: true),
        _play(kazu, at: _now, listened: 120, end: PlayEnd.manual),
      ], now: _now);
      expect(profile.songScore('aaaaaaaaaa1'), closeTo(1.6, 0.01));
      expect(profile.songScore('bbbbbbbbbb1'), closeTo(0.6, 0.01));
    });

    test('favourites and statistics start the profile', () {
      final profile = TasteProfile.build(
        [_play(nami, at: _now)],
        now: _now,
        priors: TastePriors(
          liked: [kazu],
          topSongs: [
            {...nami, 'playCount': 40},
            {..._song('dddddddddd1', 'Hikari'), 'playCount': 3},
          ],
        ),
      );
      expect(profile.songScore('bbbbbbbbbb1'), closeTo(1.5, 0.01));
      expect(profile.artistScore('kazu'), greaterThan(1));
      // Already in the signals: the statistics do not count it again.
      expect(profile.songScore('aaaaaaaaaa1'), closeTo(1, 0.01));
      expect(profile.songScore('dddddddddd1'), closeTo(1.2, 0.01));
      expect(profile.isFamiliar(kazu), isTrue);
      expect(profile.isFamiliar(_song('eeeeeeeeee1', 'New')), isFalse);
    });

    test('moments: evening and morning artists', () {
      final evening = _song('eveeveeve01', 'Luna');
      final morning = _song('mormormor01', 'Sol');
      final profile = TasteProfile.build([
        ..._daily(evening, 8),
        ..._daily(morning, 8, hour: 8),
      ], now: _now);
      final night = DateTime(2026, 12, 8, 21);
      final breakfast = DateTime(2026, 12, 8, 8);
      expect(profile.artistMoment('luna', night), greaterThan(1.2));
      expect(profile.artistMoment('sol', night), lessThan(0.8));
      expect(profile.artistMoment('sol', breakfast), greaterThan(1.2));
      expect(
        profile.affinity(evening, at: night),
        greaterThan(profile.affinity(morning, at: night)),
      );
      expect(
        profile.affinity(morning, at: breakfast),
        greaterThan(profile.affinity(evening, at: breakfast)),
      );
      final favorites = profile.favoriteArtists();
      expect(favorites.map((f) => f.key).toSet(), {'luna', 'sol'});
      expect(
        favorites.firstWhere((f) => f.key == 'luna').part,
        DayPart.evening,
      );
      expect(favorites.firstWhere((f) => f.key == 'sol').part, DayPart.morning);
    });

    test('moments: weekend artists', () {
      final weekend = _song('wkdwkdwkd01', 'Fête');
      final week = _song('wkswkswks01', 'Bureau');
      final saturday = DateTime(2026, 12, 5, 15);
      final tuesday = DateTime(2026, 12, 1, 15);
      final profile = TasteProfile.build([
        for (var w = 0; w < 6; w++) ...[
          _play(weekend, at: saturday.subtract(Duration(days: 7 * w))),
          _play(week, at: tuesday.subtract(Duration(days: 7 * w))),
          _play(week, at: tuesday.subtract(Duration(days: 7 * w - 1))),
        ],
      ], now: _now);
      final nextSaturday = DateTime(2026, 12, 12, 15);
      expect(
        profile.affinity(weekend, at: nextSaturday) /
            profile.affinity(weekend, at: _now),
        greaterThan(1.5),
      );
      expect(
        profile.favoriteArtists().firstWhere((f) => f.key == 'fete').weekend,
        isTrue,
      );
    });

    test('blocked artists, guests included, and songs set aside', () {
      final profile = TasteProfile.build(
        _daily(nami, 3),
        now: _now,
        lessLiked: {'bbbbbbbbbb1'},
        blockedArtists: {'pharrell williams'},
      );
      expect(profile.isExcluded(kazu), isTrue);
      expect(
        profile.isExcluded({
          'ytid': 'getluckyx01',
          'artist': 'Daft Punk',
          'title': 'Get Lucky (feat. Pharrell Williams)',
        }),
        isTrue,
      );
      expect(profile.isExcluded(nami), isFalse);
      expect(
        TasteProfile.build(
          _daily(_song('pppppppppp1', 'Pharrell Williams'), 3),
          now: _now,
          blockedArtists: {'pharrell williams'},
        ).favoriteArtists(),
        isEmpty,
      );
    });

    test('an empty profile is neutral', () {
      final profile = TasteProfile.empty(now: _now);
      expect(profile.isEmpty, isTrue);
      expect(profile.affinity(nami), 0);
      expect(profile.songMoment(nami, _now), 1);
      expect(profile.favoriteArtists(), isEmpty);
      expect(profile.knowsMoment(_now), isFalse);
    });
  });

  group('Diversity and blend', () {
    String artistOf(String s) => s.substring(0, 1);

    test('never more than two of an artist in a row', () {
      expect(spreadArtists(['A1', 'A2', 'A3', 'B1', 'C1'], artistOf), [
        'A1',
        'A2',
        'B1',
        'A3',
        'C1',
      ]);
      // Only one artist left: the rest cannot be placed.
      expect(spreadArtists(['A1', 'A2', 'A3', 'A4'], artistOf), ['A1', 'A2']);
      expect(spreadArtists(['A1', 'A2', 'A3'], artistOf, maxRun: 1), ['A1']);
      final random = Random(7);
      for (var round = 0; round < 50; round++) {
        final items = [
          for (var i = 0; i < 40; i++)
            '${'ABCD'[random.nextInt(random.nextBool() ? 1 : 4)]}$i',
        ];
        final spread = spreadArtists(items, artistOf);
        for (var i = 2; i < spread.length; i++) {
          final run = {for (var j = i - 2; j <= i; j++) artistOf(spread[j])};
          expect(run.length, greaterThan(1), reason: spread.join(' '));
        }
        // Nothing invented, nothing repeated.
        expect(spread.toSet().length, spread.length);
        expect(items.toSet().containsAll(spread), isTrue);
      }
    });

    test('70 % familiar, 30 % discovery, evenly and adjustable', () {
      final familiar = [for (var i = 0; i < 40; i++) 'F$i'];
      final discovery = [for (var i = 0; i < 40; i++) 'D$i'];
      final mix = blendFamiliar(familiar, discovery, limit: 30);
      expect(mix.length, 30);
      expect(mix.where((s) => s.startsWith('D')).length, 9);
      expect(mix.first, startsWith('F'));
      for (var i = 1; i < mix.length; i++) {
        expect(mix[i].startsWith('D') && mix[i - 1].startsWith('D'), isFalse);
      }
      // Familiar songs keep their order.
      expect(mix.where((s) => s.startsWith('F')).take(3), ['F0', 'F1', 'F2']);
      expect(
        blendFamiliar(
          familiar,
          discovery,
          limit: 30,
          discoveryShare: 0,
        ).where((s) => s.startsWith('D')),
        isEmpty,
      );
      expect(
        blendFamiliar(
          familiar,
          discovery,
          limit: 30,
          discoveryShare: 0.6,
        ).where((s) => s.startsWith('D')).length,
        18,
      );
      // One side short: the other fills.
      expect(blendFamiliar(['F0'], discovery, limit: 5), [
        'F0',
        'D0',
        'D1',
        'D2',
        'D3',
      ]);
    });

    test('weeks start on Monday', () {
      expect(weekKey(DateTime(2026, 12, 7, 0, 1)), '2026-12-07');
      expect(weekKey(DateTime(2026, 12, 13, 23, 59)), '2026-12-07');
      expect(weekKey(DateTime(2026, 12, 14)), '2026-12-14');
      expect(weekKey(DateTime(2027, 1, 2)), '2026-12-28');
    });
  });

  group('Mixes', () {
    final evening = [for (var i = 0; i < 4; i++) _song('evening000$i', 'Luna')];
    final morning = [for (var i = 0; i < 4; i++) _song('morning000$i', 'Sol')];

    TasteProfile profileWith(List<TasteEvent> extra) => TasteProfile.build([
      for (final song in evening) ..._daily(song, 6),
      for (final song in morning) ..._daily(song, 6, hour: 8),
      ...extra,
    ], now: _now);

    test('seeds follow the moment of the day', () {
      final profile = profileWith(const []);
      final candidates = [...morning, ...evening];
      final atNight = personalSeeds(
        candidates: candidates,
        profile: profile,
        now: DateTime(2026, 12, 8, 21),
      );
      expect(atNight.first['artist'], 'Luna');
      final atBreakfast = personalSeeds(
        candidates: candidates,
        profile: profile,
        now: DateTime(2026, 12, 8, 8),
      );
      expect(atBreakfast.first['artist'], 'Sol');
      // No profile: the order given (most played first).
      expect(
        personalSeeds(
          candidates: candidates,
          profile: TasteProfile.empty(now: _now),
          now: _now,
        ).first['ytid'],
        'morning0000',
      );
    });

    test('a mix leaves out recent, skipped, set aside and blocked songs', () {
      final skipped = _song('skipped0001', 'Nuage');
      final recent = _song('recent00001', 'Luna');
      final setAside = _song('setaside001', 'Vent');
      final blocked = _song('blocked0001', 'Orage');
      final profile = TasteProfile.build(
        [
          for (final song in evening) ..._daily(song, 6),
          for (var i = 0; i < 3; i++)
            _skip(skipped, at: _now.subtract(Duration(days: i))),
          ..._daily(recent, 3),
          _play(recent, at: _now.subtract(const Duration(hours: 1))),
        ],
        now: _now,
        lessLiked: {'setaside001'},
        blockedArtists: {'orage'},
      );
      final related = [
        skipped,
        recent,
        setAside,
        blocked,
        for (var i = 0; i < 20; i++)
          _song('related${i.toString().padLeft(4, '0')}', 'Other $i'),
      ];
      final mix = buildPersonalMix(
        seeds: evening.take(2).toList(),
        familiarPool: evening,
        related: related,
        profile: profile,
        now: _now,
      );
      final ids = mix.map((s) => s['ytid']).toSet();
      expect(
        ids.intersection({
          'skipped0001',
          'recent00001',
          'setaside001',
          'blocked0001',
        }),
        isEmpty,
      );
      expect(ids.containsAll(evening.map((s) => s['ytid'])), isTrue);
      // Never three Luna songs in a row.
      for (var i = 2; i < mix.length; i++) {
        expect(
          {mix[i]['artist'], mix[i - 1]['artist'], mix[i - 2]['artist']}.length,
          greaterThan(1),
        );
      }
      // Familiar first, and the seeds' artist's best songs in it.
      expect(profile.isFamiliar(mix.first), isTrue);
    });

    test('a short familiar side is filled with other known songs', () {
      final profile = TasteProfile.build([
        for (final song in [...evening, ...morning]) ..._daily(song, 3),
      ], now: _now);
      final mix = buildPersonalMix(
        seeds: [evening.first],
        familiarPool: [...evening, ...morning],
        related: [
          for (var i = 0; i < 20; i++)
            _song('related${i.toString().padLeft(4, '0')}', 'Other $i'),
        ],
        profile: profile,
        now: _now,
        limit: 10,
      );
      expect(mix.length, 10);
      expect(mix.where(profile.isFamiliar).length, 7);
      expect(mix.where((s) => s['artist'] == 'Sol'), isNotEmpty);
    });

    test('the share of discoveries follows the setting', () {
      final familiar = [
        for (var i = 0; i < 20; i++)
          _song('known${i.toString().padLeft(6, '0')}', 'A$i'),
      ];
      final profile = TasteProfile.build([
        for (final song in familiar) ..._daily(song, 2),
      ], now: _now);
      final related = [
        ...familiar,
        for (var i = 0; i < 30; i++)
          _song('new${i.toString().padLeft(8, '0')}', 'N$i'),
      ];
      int discoveries(double share) => buildPersonalMix(
        seeds: familiar.take(3).toList(),
        related: related,
        profile: profile,
        now: _now,
        discoveryShare: share,
        limit: 20,
      ).where((s) => s['ytid'].toString().startsWith('new')).length;
      expect(discoveries(0), 0);
      expect(discoveries(0.3), 6);
      expect(discoveries(0.5), 10);
    });
  });

  group('Weekly discoveries', () {
    test('new artists near the favourites, two at most each', () {
      final favorite = _song('favorite001', 'Luna');
      final known = _song('knownknown1', 'Sol');
      final profile = TasteProfile.build([
        ..._daily(favorite, 10),
        ..._daily(known, 10),
      ], now: _now);
      final groups = discoverySeedGroups(
        pool: [favorite, known],
        profile: profile,
        now: _now,
      );
      expect(groups.expand((g) => g).map((s) => s['ytid']).toSet(), {
        'favorite001',
        'knownknown1',
      });
      final answers = [
        [
          _song('twice000001', 'Étoile'),
          _song('solsong0002', 'Sol'), // a known artist
          favorite, // already heard
          for (var i = 0; i < 4; i++) _song('nova0000$i', 'Nova'),
        ],
        [_song('other000001', 'Comète'), _song('twice000001', 'Étoile')],
      ];
      final picks = pickDiscoveries(answers: answers, profile: profile);
      final ids = picks.map((s) => s['ytid']).toList();
      // Suggested twice: first.
      expect(ids.first, 'twice000001');
      expect(ids, isNot(contains('solsong0002')));
      expect(ids, isNot(contains('favorite001')));
      expect(picks.where((s) => s['artist'] == 'Nova').length, 2);
      expect(ids.toSet().length, ids.length);
      expect(
        pickDiscoveries(
          answers: answers,
          profile: profile,
          known: {'other000001'},
        ).map((s) => s['ytid']),
        isNot(contains('other000001')),
      );
    });

    test('at most thirty', () {
      final answers = [
        [
          for (var i = 0; i < 80; i++)
            _song('d${i.toString().padLeft(10, '0')}', 'Artist $i'),
        ],
      ];
      expect(
        pickDiscoveries(
          answers: answers,
          profile: TasteProfile.empty(now: _now),
        ).length,
        discoveriesSize,
      );
    });
  });

  group('Endless radio and Reprendre', () {
    test('related songs ranked by taste, skips and repeats avoided', () {
      final loved = _song('loved000001', 'Luna');
      final skipped = _song('skipped0001', 'Nuage');
      final justHeard = _song('justheard01', 'Pluie');
      final profile = TasteProfile.build([
        ..._daily(_song('lunaother01', 'Luna'), 8),
        for (var i = 0; i < 3; i++)
          _skip(skipped, at: _now.subtract(Duration(days: i))),
        _play(justHeard, at: _now.subtract(const Duration(hours: 1))),
      ], now: _now);
      final related = [
        justHeard,
        skipped,
        _song('neutral0001', 'Vent'),
        loved,
        _song('neutral0002', 'Brume'),
      ];
      final ranked = rankRelated(
        related,
        (Map s) => s,
        profile: profile,
        now: _now,
      ).map((s) => s['ytid']).toList();
      expect(ranked, isNot(contains('skipped0001')));
      expect(ranked.first, 'loved000001');
      expect(ranked.last, 'justheard01');
      // No profile: YouTube's order, minus what the user excluded.
      expect(
        rankRelated(
          related,
          (Map s) => s,
          profile: TasteProfile.empty(now: _now, blockedArtists: {'nuage'}),
        ).map((s) => s['ytid']),
        ['justheard01', 'neutral0001', 'loved000001', 'neutral0002'],
      );
    });

    test('Reprendre follows the moment', () {
      final evening = _song('evening0001', 'Luna');
      final morning = _song('morning0001', 'Sol');
      final profile = TasteProfile.build([
        ..._daily(evening, 8),
        ..._daily(morning, 8, hour: 8),
      ], now: _now);
      final items = ['morning playlist', 'evening playlist', 'other'];
      final songs = {
        'morning playlist': [morning],
        'evening playlist': [evening],
        'other': <Map>[],
      };
      List<String> at(DateTime time) => rankForMoment(
        items,
        (item) => songsMoment(profile, songs[item]!, time),
      );
      expect(at(DateTime(2026, 12, 8, 21)).first, 'evening playlist');
      expect(at(DateTime(2026, 12, 8, 8)).first, 'morning playlist');
      expect(rankForMoment(items, (_) => 1.0), items);
    });
  });

  group('Switches', () {
    setUp(OndeaReco.resetForTests);
    tearDown(OndeaReco.resetForTests);

    final song = _song('aaaaaaaaaa1', 'Nami');

    test('signals recorded only when personalisation and stats are on', () {
      OndeaReco.statsEnabled = () => true;
      OndeaReco.priors = (_) => TastePriors.empty;
      OndeaReco.record(_play(song, at: _now));
      expect(OndeaReco.store.events.length, 1);

      recoPersonalize.value = false;
      OndeaReco.record(_play(song, at: _now));
      expect(OndeaReco.store.events.length, 1);
      expect(OndeaReco.recording, isFalse);

      recoPersonalize.value = true;
      OndeaReco.statsEnabled = () => false;
      OndeaReco.record(_play(song, at: _now));
      expect(OndeaReco.store.events.length, 1);
    });

    test('off: no taste in the ranking, but the user\'s choices stay', () {
      OndeaReco.statsEnabled = () => true;
      OndeaReco.priors = (_) => TastePriors.empty;
      OndeaReco.clock = () => _now;
      OndeaReco.record(_play(song, at: _now));
      OndeaReco.blockArtist('Kazu');
      expect(OndeaReco.profile().songScore('aaaaaaaaaa1'), 1);

      recoPersonalize.value = false;
      final off = OndeaReco.profile();
      expect(off.isEmpty, isTrue);
      expect(off.isExcluded(_song('bbbbbbbbbb1', 'Kazu')), isTrue);
      expect(OndeaReco.visible([song, _song('bbbbbbbbbb1', 'Kazu')]).length, 1);
    });

    test('"Moins comme ça", block, restore and reset', () async {
      OndeaReco.statsEnabled = () => true;
      OndeaReco.priors = (_) => TastePriors.empty;
      OndeaReco.lessLikeThis(song);
      expect(OndeaReco.profile().isExcluded(song), isTrue);
      expect(OndeaReco.store.events.single.kind, TasteKind.less);
      OndeaReco.restoreSong('aaaaaaaaaa1');
      expect(OndeaReco.profile().lessLiked, isEmpty);

      OndeaReco.blockArtist('Nami');
      expect(OndeaReco.visible([song]), isEmpty);
      OndeaReco.unblockArtist('nami');
      expect(OndeaReco.visible([song]), [song]);

      OndeaReco.record(_play(song, at: _now));
      OndeaReco.blockArtist('Kazu');
      await OndeaReco.reset();
      expect(OndeaReco.store.events, isEmpty);
      expect(OndeaReco.store.blockedArtists, isEmpty);
      expect(OndeaReco.profile().isEmpty, isTrue);
    });

    test('the radio hook never breaks Musify\'s list', () {
      OndeaReco.priors = (_) => throw StateError('no library');
      final items = [song, _song('bbbbbbbbbb1', 'Kazu')];
      expect(ondeaRankSimilar(items, (Map s) => s), items);
    });
  });
}
