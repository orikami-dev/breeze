import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/recap/year_recap.dart';
import 'package:musify/services/listening_stats_service.dart';

Map<String, dynamic> _song(
  String id,
  String artist,
  int seconds,
  int plays,
  String lastPlayed, {
  String? genre,
}) => {
  'ytid': id,
  'title': 'Song $id',
  'artist': artist,
  'image': '',
  'seconds': seconds,
  'playCount': plays,
  'lastPlayed': lastPlayed,
  'duration': 200,
  if (genre != null) 'genre': genre,
};

Map<String, dynamic> _month(int totalSeconds, List<Map<String, dynamic>> s) => {
  'totalSeconds': totalSeconds,
  'songs': {for (final song in s) song['ytid']: song},
};

/// Two months of 2026 (14 March and 18 April 2026 are Saturdays, 2 April a
/// Thursday) and one month of 2025 that must be left out.
Map<String, dynamic> _fakeYear() => {
  '2026-03': _month(5 * 3600, [
    _song('a', 'Artist X', 4000, 20, '2026-03-14T21:10:00'),
    _song('b', 'Artist Y', 2000, 8, '2026-03-14T20:30:00'),
  ]),
  '2026-04': _month(2 * 3600, [
    _song('a', 'Artist X', 1500, 6, '2026-04-18T22:00:00'),
    _song('c', 'Artist X', 1000, 4, '2026-04-02T08:00:00'),
  ]),
  '2025-12': _month(50 * 3600, [
    _song('old', 'Artist Z', 90000, 300, '2025-12-24T10:00:00'),
  ]),
};

void main() {
  group('OndeaYearRecap.fromMonths', () {
    test('sums the year and ranks songs and artists', () {
      final recap = OndeaYearRecap.fromMonths(
        2026,
        _fakeYear(),
        now: DateTime(2026, 12, 7),
      );

      expect(recap.year, 2026);
      expect(recap.yearRunning, isTrue);
      expect(recap.totalSeconds, 7 * 3600);
      expect(recap.minutes, 420);
      expect(recap.hours, 7);
      expect(recap.days, 0);
      expect(recap.plays, 38);
      expect(recap.topSong?['ytid'], 'a');
      expect(recap.topSong?['seconds'], 5500);
      expect(recap.topSong?['playCount'], 26);
      expect(recap.topSongs.map((s) => s['ytid']), ['a', 'b', 'c']);
      expect(recap.topArtists.map((a) => a.name), ['Artist X', 'Artist Y']);
      expect(recap.topArtists.first.seconds, 6500);
      expect(recap.distinctSongs, 3);
      expect(recap.distinctArtists, 2);
      expect(recap.minutesByMonth, {'2026-03': 300, '2026-04': 120});
      expect(recap.topMonthKey, '2026-03');
      expect(recap.isEmpty, isFalse);
      expect(recap.isThin, isFalse);
    });

    test('finds the favourite moment, weighted by listening time', () {
      final recap = OndeaYearRecap.fromMonths(2026, _fakeYear());
      expect(recap.favoriteWeekday, DateTime.saturday);
      expect(recap.favoriteHour, 21);
      expect(recap.partOfDay, OndeaPartOfDay.evening);
    });

    test('keeps the top lists to five', () {
      final months = {
        '2026-06': _month(20000, [
          for (var i = 0; i < 9; i++)
            _song('s$i', 'Artist $i', 1000 + i * 100, 3, '2026-06-0${i + 1}'),
        ]),
      };
      final recap = OndeaYearRecap.fromMonths(2026, months);
      expect(recap.topSongs, hasLength(OndeaYearRecap.topCount));
      expect(recap.topSongs.first['ytid'], 's8');
      expect(recap.topArtists, hasLength(OndeaYearRecap.topCount));
      expect(recap.distinctSongs, 9);
      expect(recap.distinctArtists, 9);
      // A single month: no "top month" to brag about.
      expect(recap.topMonthKey, isNull);
    });

    test('shows a genre only when enough songs carry one', () {
      Map<String, dynamic> months(int tagged) => {
        '2026-05': _month(9000, [
          for (var i = 0; i < 4; i++)
            _song(
              'g$i',
              'Artist',
              1000 + i,
              2,
              '2026-05-10T10:00:00',
              genre: i < tagged ? (i == 0 ? 'Jazz' : 'jazz ') : null,
            ),
        ]),
      };
      expect(OndeaYearRecap.fromMonths(2026, months(0)).topGenre, isNull);
      expect(OndeaYearRecap.fromMonths(2026, months(2)).topGenre, isNull);
      expect(OndeaYearRecap.fromMonths(2026, months(3)).topGenre, 'Jazz');
    });

    test('tolerates broken data', () {
      final recap = OndeaYearRecap.fromMonths(2026, {
        'nonsense': _month(1000, []),
        '2026-13': _month(1000, []),
        '2026-02': 'not a month',
        '2026-07': {
          'totalSeconds': '600',
          'songs': {
            'x': {
              'title': 'No artist',
              'seconds': 'abc',
              'lastPlayed': 'never',
            },
            'y': 42,
          },
        },
      });
      expect(recap.totalSeconds, 600);
      expect(recap.minutes, 10);
      expect(recap.favoriteWeekday, isNull);
      expect(recap.topArtists, isEmpty);
    });
  });

  group('little or no data', () {
    test('no listening at all gives the "not enough" card alone', () {
      final recap = OndeaYearRecap.fromMonths(2026, const {});
      expect(recap.isEmpty, isTrue);
      expect(recap.minutes, 0);
      expect(recap.topSong, isNull);
      expect(ondeaRecapCards(recap), [OndeaRecapCard.notEnough]);
    });

    test('a few seconds are not a recap', () {
      final recap = OndeaYearRecap.fromMonths(2026, {
        '2026-11': _month(40, []),
      });
      expect(recap.isEmpty, isTrue);
      expect(ondeaRecapCards(recap), [OndeaRecapCard.notEnough]);
    });

    test('one song gives a short recap that says it will grow', () {
      final recap = OndeaYearRecap.fromMonths(2026, {
        '2026-11': _month(600, [
          _song('only', 'Solo', 600, 3, '2026-11-02T09:00:00'),
        ]),
      });
      expect(recap.isEmpty, isFalse);
      expect(recap.isThin, isTrue);
      expect(recap.favoriteHour, isNull, reason: 'one sample is too few');
      expect(ondeaRecapCards(recap), [
        OndeaRecapCard.intro,
        OndeaRecapCard.minutes,
        OndeaRecapCard.topSong,
        OndeaRecapCard.outro,
      ]);
    });

    test('a full year shows every card it can fill', () {
      final recap = OndeaYearRecap.fromMonths(2026, _fakeYear());
      expect(ondeaRecapCards(recap), [
        OndeaRecapCard.intro,
        OndeaRecapCard.minutes,
        OndeaRecapCard.topSong,
        OndeaRecapCard.topSongs,
        OndeaRecapCard.topArtists,
        OndeaRecapCard.moment,
        OndeaRecapCard.discoveries,
        OndeaRecapCard.outro,
      ]);
    });
  });

  group('calendar', () {
    test('January looks back at the year that ended', () {
      expect(OndeaYearRecap.yearFor(DateTime(2027, 1, 10)), 2026);
      expect(OndeaYearRecap.yearFor(DateTime(2026, 12, 7)), 2026);
      expect(OndeaYearRecap.yearFor(DateTime(2026, 6, 1)), 2026);
    });

    test('the home banner is due in December and January only', () {
      expect(ondeaRecapSeason(DateTime(2026, 12, 1)), isTrue);
      expect(ondeaRecapSeason(DateTime(2027, 1, 31)), isTrue);
      expect(ondeaRecapSeason(DateTime(2026, 11, 30)), isFalse);
      expect(ondeaRecapSeason(DateTime(2027, 2, 1)), isFalse);
    });

    test('a past year is no longer running', () {
      final recap = OndeaYearRecap.fromMonths(
        2026,
        _fakeYear(),
        now: DateTime(2027, 1, 5),
      );
      expect(recap.yearRunning, isFalse);
    });
  });

  group('load', () {
    late Directory root;
    setUp(() async {
      root = await Directory.systemTemp.createTemp('ondea_recap_test');
      Hive.init(root.path);
      await Hive.openBox('user');
    });
    tearDown(() async {
      await Hive.close();
      await root.delete(recursive: true);
    });

    test('reads the current month and the history of the stats', () async {
      final year = _fakeYear();
      await Hive.box('user').put(ListeningStatsService.storageKey, {
        'currentMonthKey': '2026-12',
        'currentMonth': _month(1200, [
          _song('d', 'Artist Y', 1200, 5, '2026-12-05T18:00:00'),
        ]),
        'history': {
          '2026-03': year['2026-03'],
          '2026-04': year['2026-04'],
          '2025-12': year['2025-12'],
        },
      });
      final now = DateTime(2026, 12, 7);
      final recap = OndeaYearRecap.load(
        now: now,
        service: ListeningStatsService(now: () => now),
      );
      expect(recap.year, 2026);
      expect(recap.totalSeconds, 7 * 3600 + 1200);
      expect(recap.distinctSongs, 4);
      expect(recap.minutesByMonth.keys, containsAll(['2026-03', '2026-12']));
      expect(recap.topSong?['ytid'], 'a');
    });
  });
}
