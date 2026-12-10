import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/recap/year_recap.dart' show OndeaPartOfDay;
import 'package:musify/ongaku/stats/monthly_store.dart';
import 'package:musify/ongaku/stats/stats_aggregates.dart';

Map<String, dynamic> _song(
  String id,
  String title,
  String artist, {
  String? album,
}) => {
  'ytid': id,
  'title': title,
  'artist': artist,
  'image': 'https://example.com/$id.jpg',
  'album': ?album,
  'duration': 200,
};

/// [plays] plays of [song] at [at], 200 s each, with the time.
void _listen(MonthlyStats stats, Map song, DateTime at, {int plays = 1}) {
  for (var i = 0; i < plays; i++) {
    final when = at.add(Duration(minutes: 4 * i));
    stats
      ..addTime(200, when)
      ..addSong(song, 200, when, play: true);
  }
}

void main() {
  group('month keys', () {
    test('local time decides the month', () {
      expect(monthKeyOf(DateTime(2026, 11, 30, 23, 59)), '2026-11');
      expect(monthKeyOf(DateTime(2026, 12)), '2026-12');
      final utc = DateTime.utc(2026, 11, 30, 23, 30);
      expect(monthKeyOf(utc), monthKeyOf(utc.toLocal()));
    });

    test('previous month across a year', () {
      expect(previousMonthKey('2026-01'), '2025-12');
      expect(previousMonthKey('2026-03'), '2026-02');
      expect(daysInMonthKey('2028-02'), 29);
      expect(monthOfKey('2026-13'), isNull);
      expect(monthOfKey('nope'), isNull);
    });
  });

  group('store', () {
    test('a listen on the last minute of a month stays in that month', () {
      final stats = MonthlyStats();
      final a = _song('aaaaaaaaaaa', 'A', 'Artist');
      stats
        ..addTime(30, DateTime(2026, 11, 30, 23, 59, 30))
        ..addSong(a, 30, DateTime(2026, 11, 30, 23, 59, 30), play: true)
        ..addTime(60, DateTime(2026, 12, 1, 0, 0, 30))
        ..addSong(a, 60, DateTime(2026, 12, 1, 0, 0, 30), play: false);
      expect(stats.months['2026-11']!.seconds, 30);
      expect(stats.months['2026-11']!.songs['aaaaaaaaaaa']!.plays, 1);
      expect(stats.months['2026-11']!.days[29], 30);
      expect(stats.months['2026-11']!.hours[23], 30);
      expect(stats.months['2026-12']!.songs['aaaaaaaaaaa']!.plays, 0);
      expect(stats.months['2026-12']!.songs['aaaaaaaaaaa']!.seconds, 60);
      expect(stats.months['2026-12']!.hours[0], 60);
    });

    test('round trip through JSON, bad entries left out', () {
      final stats = MonthlyStats();
      _listen(
        stats,
        _song('bbbbbbbbbbb', 'B', 'Adele feat. Drake', album: 'X'),
        DateTime(2026, 10, 3, 20),
        plays: 2,
      );
      final json = stats.toJson();
      (json['months']! as Map)['garbage'] = {'s': 3};
      (json['songs']! as Map)['bad id!'] = {'t': 'x'};
      final back = MonthlyStats.fromJson(json);
      expect(back.months.keys, ['2026-10']);
      expect(back.months['2026-10']!.songs['bbbbbbbbbbb']!.plays, 2);
      expect(back.songs['bbbbbbbbbbb']!.album, 'X');
      expect(back.songs['bbbbbbbbbbb']!.artistKeys.length, 2);
      expect(back.artists.length, 2);
      expect(back.since, DateTime(2026, 10, 3, 20));
      expect(MonthlyStats.fromJson('nonsense').isEmpty, isTrue);
    });

    test('keeps 24 months and the songs they name', () {
      final stats = MonthlyStats();
      _listen(stats, _song('old00000000', 'Old', 'X'), DateTime(2024, 1, 5));
      _listen(stats, _song('new00000000', 'New', 'Y'), DateTime(2026, 12, 5));
      stats.prune(DateTime(2026, 12, 10));
      expect(stats.months.keys, ['2026-12']);
      expect(stats.songs.keys, ['new00000000']);
      _listen(stats, _song('jan00000000', 'J', 'Z'), DateTime(2025, 1, 5));
      stats.prune(DateTime(2026, 12, 10));
      expect(stats.months.containsKey('2025-01'), isTrue);
      stats.prune(DateTime(2027, 1, 10));
      expect(stats.months.containsKey('2025-01'), isFalse);
    });

    test('ignores ids that are not song ids', () {
      final stats = MonthlyStats()
        ..addSong(
          {'ytid': '../../x y', 'title': 't'},
          10,
          DateTime(2026),
          play: true,
        );
      expect(stats.songs, isEmpty);
    });
  });

  group('month recap', () {
    test('empty month', () {
      final recap = OndeaMonthRecap.of(
        MonthlyStats(),
        '2026-11',
        now: DateTime(2026, 12, 2),
      );
      expect(recap.isEmpty, isTrue);
      expect(monthRecapCards(recap), [MonthRecapCard.notEnough]);
      expect(recap.changePercent, isNull);
    });

    test('tops, ties, comparison, discoveries and moment', () {
      final stats = MonthlyStats();
      final a = _song('aaaaaaaaaaa', 'Alpha', 'Adele', album: '25');
      final b = _song('bbbbbbbbbbb', 'Beta', 'Bjork');
      final c = _song('ccccccccccc', 'Gamma', 'Adele', album: '25');
      final d = _song('ddddddddddd', 'Delta', 'Cher');
      // October from its 1st: the first month recorded, in full.
      _listen(stats, a, DateTime(2026, 10, 1, 9), plays: 5);
      // November: b and d tie (same seconds and plays): by title.
      _listen(stats, d, DateTime(2026, 11, 14, 21), plays: 3);
      _listen(stats, b, DateTime(2026, 11, 14, 22), plays: 3);
      _listen(stats, a, DateTime(2026, 11, 2, 21), plays: 1);
      _listen(stats, c, DateTime(2026, 11, 3, 20), plays: 1);

      final recap = OndeaMonthRecap.of(
        stats,
        '2026-11',
        now: DateTime(2026, 12, 1),
      );
      expect(recap.partialSince, isNull);
      expect(recap.running, isFalse);
      expect(recap.plays, 8);
      expect(recap.minutes, (8 * 200 / 60).round());
      expect(
        [for (final s in recap.topSongs) s.song['title']],
        ['Beta', 'Delta', 'Alpha', 'Gamma'],
      );
      // Adele: Alpha + Gamma = 400 s; Bjork and Cher 600 s each.
      expect(
        [for (final a in recap.topArtists) a.name],
        ['Bjork', 'Cher', 'Adele'],
      );
      expect(recap.topAlbum!.name, '25');
      expect(recap.topAlbum!.seconds, 400);
      // October had 1000 s, November 1600 s: +60 %.
      expect(recap.changePercent, 60);
      // b, c, d new in November; a was heard in October.
      expect(recap.newSongs, 3);
      expect(recap.newArtists, 2);
      expect(recap.busiestDay, DateTime(2026, 11, 14));
      expect(recap.partOfDay, OndeaPartOfDay.evening);
      expect(monthRecapCards(recap), contains(MonthRecapCard.discoveries));
      expect(monthRecapCards(recap), contains(MonthRecapCard.topAlbum));

      final october = OndeaMonthRecap.of(
        stats,
        '2026-10',
        now: DateTime(2026, 12, 1),
      );
      // First month recorded: no discovery count, no comparison.
      expect(october.newSongs, isNull);
      expect(october.changePercent, isNull);
      expect(october.partialSince, isNull);
    });

    test('a month begun after its 1st is partial and not compared', () {
      final stats = MonthlyStats();
      _listen(stats, _song('aaaaaaaaaaa', 'A', 'X'), DateTime(2026, 10, 12, 8));
      _listen(stats, _song('bbbbbbbbbbb', 'B', 'Y'), DateTime(2026, 11, 2, 8));
      final october = OndeaMonthRecap.of(
        stats,
        '2026-10',
        now: DateTime(2026, 11, 3),
      );
      expect(october.partialSince, DateTime(2026, 10, 12, 8));
      final november = OndeaMonthRecap.of(
        stats,
        '2026-11',
        now: DateTime(2026, 11, 3),
      );
      expect(november.running, isTrue);
      expect(november.changePercent, isNull);
      expect(november.newSongs, 1);
    });

    test('home card: first week of a month, about the month before', () {
      final stats = MonthlyStats();
      _listen(
        stats,
        _song('aaaaaaaaaaa', 'A', 'X'),
        DateTime(2026, 11, 5),
        plays: 4,
      );
      expect(monthToAnnounce(stats, DateTime(2026, 12, 1)), '2026-11');
      expect(monthToAnnounce(stats, DateTime(2026, 12, 7, 23)), '2026-11');
      expect(monthToAnnounce(stats, DateTime(2026, 12, 8)), isNull);
      expect(monthToAnnounce(stats, DateTime(2027, 1, 2)), isNull);
      expect(recordedMonthKeys(stats), ['2026-11']);
    });
  });

  group('artist listening', () {
    MonthlyStats data() {
      final stats = MonthlyStats();
      _listen(
        stats,
        _song('aaaaaaaaaaa', 'Hello', 'Adele'),
        DateTime(2026, 9, 3),
        plays: 2,
      );
      _listen(
        stats,
        _song('bbbbbbbbbbb', 'Skyfall', 'Adele - Topic'),
        DateTime(2026, 11, 3),
        plays: 4,
      );
      _listen(
        stats,
        _song('ccccccccccc', 'Song', 'Drake feat. Adele'),
        DateTime(2026, 11, 4),
      );
      _listen(
        stats,
        _song('src:jellyfin:42', 'Big', 'Cher'),
        DateTime(2026, 11, 4),
        plays: 10,
      );
      return stats;
    }

    test('matches names however they are written, any source', () {
      final stats = data();
      final adele = artistListening(
        stats,
        'ADELE',
        now: DateTime(2026, 12, 10),
      )!;
      expect(adele.plays, 7);
      expect(adele.seconds, 7 * 200);
      expect(adele.topSongs.first.song['title'], 'Skyfall');
      expect(adele.topSongs.length, 3);
      expect(adele.rank, 2);
      expect(adele.firstHeard, DateTime(2026, 9, 3));
      expect(adele.playsByMonth.length, artistSparkMonths);
      expect(adele.playsByMonth.last, 0);
      expect(adele.playsByMonth[artistSparkMonths - 2], 5);
      expect(adele.playsByMonth[artistSparkMonths - 4], 2);

      final cher = artistListening(stats, 'Cher', now: DateTime(2026, 12, 10))!;
      expect(cher.rank, 1);
      expect(cher.topSongs.single.id, 'src:jellyfin:42');
    });

    test('null when never heard', () {
      expect(
        artistListening(data(), 'Nobody', now: DateTime(2026, 12)),
        isNull,
      );
      expect(artistListening(data(), '', now: DateTime(2026, 12)), isNull);
    });
  });
}
