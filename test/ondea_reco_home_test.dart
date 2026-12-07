// Ondéa 2.0 recommendations on Home: personal mixes by moment of the day,
// weekly discoveries renewed on Mondays, "Reprendre" in the order of the
// moment. A fake source stands for YouTube Music: no network.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_resume.dart';
import 'package:musify/ongaku/reco/reco_home.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';

Map<String, dynamic> _song(String id, String artist) => {
  'ytid': id,
  'title': 'Song $id',
  'artist': artist,
  'image': 'https://i.ytimg.com/vi/$id/hq.jpg',
};

String _id(String prefix, int i) =>
    '$prefix${i.toString().padLeft(11 - prefix.length, '0')}';

/// Suggests new songs for any seeds: a few per seed artist, and always the
/// same "shared" song, plus one by a blocked artist.
class _Source implements HomeFeedSource {
  final asked = <String>[];

  @override
  Future<Map?> artistProfile(String id, String name) async => null;

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) async {
    asked.add(key);
    return [
      _song('shared00001', 'Étoile'),
      _song('blocked0001', 'Orage'),
      for (final seed in seeds)
        for (var i = 0; i < 4; i++)
          _song(
            _id('n${seed['ytid'].toString().substring(0, 3)}', i),
            'New ${seed['artist']} $i',
          ),
    ];
  }
}

TasteEvent _play(Map song, DateTime at) => TasteEvent.play(
  song,
  at: at,
  listened: const Duration(seconds: 200),
  duration: const Duration(seconds: 200),
  end: PlayEnd.natural,
);

void main() {
  // Monday 7 December 2026, evening.
  final monday = DateTime(2026, 12, 7, 20);
  final artists = ['Luna', 'Sol', 'Nuage', 'Vent', 'Pluie'];
  final heard = [
    for (final (a, artist) in artists.indexed)
      for (var i = 0; i < 3; i++)
        _song(_id('${artist.substring(0, 3).toLowerCase()}$a', i), artist),
  ];

  TasteProfile profile({DateTime? now}) => TasteProfile.build(
    [
      for (var d = 1; d < 15; d++)
        for (final song in heard)
          _play(song, monday.subtract(Duration(days: d))),
    ],
    now: now ?? monday,
    blockedArtists: {'orage'},
  );

  HomeReco reco({DateTime? now, bool personal = true}) => HomeReco(
    profile: personal
        ? profile(now: now)
        : TasteProfile.empty(now: now ?? monday, blockedArtists: {'orage'}),
    liked: heard.take(4).toList(),
    personal: personal,
  );

  group('Home with the taste profile', () {
    test(
      'mixes are personal, by part of the day, without blocked artists',
      () async {
        final source = _Source();
        final result = await buildHomeFeed(
          source: source,
          topSongs: heard,
          recent: heard.reversed.toList(),
          now: monday,
          reco: reco(),
        );
        final feed = result.feed;
        expect(result.answered, isTrue);
        expect(feed.mixSlot, 'evening');
        expect(feed.mixes, isNotEmpty);
        expect(feed.mixes.first.id, 'mix-2026-12-07-evening-1');
        for (final mix in feed.mixes) {
          final ids = mix.songs.map((s) => s['ytid']);
          expect(ids, isNot(contains('blocked0001')));
          // Never three of an artist in a row.
          for (var i = 2; i < mix.songs.length; i++) {
            expect(
              {for (var j = i - 2; j <= i; j++) mix.songs[j]['artist']}.length,
              greaterThan(1),
            );
          }
        }
        // Same part of the day: kept; evening becomes night: made again.
        final later = await buildHomeFeed(
          source: source,
          topSongs: heard,
          recent: heard,
          now: monday.add(const Duration(hours: 1)),
          previous: feed,
          reco: reco(now: monday.add(const Duration(hours: 1))),
        );
        expect(later.feed.mixes.first.id, feed.mixes.first.id);
        final night = monday.add(const Duration(hours: 3, minutes: 30));
        final atNight = await buildHomeFeed(
          source: source,
          topSongs: heard,
          recent: heard,
          now: night,
          previous: feed,
          reco: reco(now: night),
        );
        expect(atNight.feed.mixSlot, 'night');
        expect(atNight.feed.mixes.first.id, contains('night'));
      },
    );

    test('discoveries: new artists, made on Monday, kept all week', () async {
      final source = _Source();
      final first = await buildHomeFeed(
        source: source,
        topSongs: heard,
        recent: heard,
        now: monday,
        reco: reco(),
      );
      final discoveries = first.feed.discoveries!;
      expect(discoveries.week, '2026-12-07');
      expect(discoveries.songs.length, lessThanOrEqualTo(30));
      expect(discoveries.songs.length, greaterThanOrEqualTo(8));
      final ids = discoveries.songs.map((s) => s['ytid']).toList();
      // Suggested for every group: first.
      expect(ids.first, 'shared00001');
      expect(ids, isNot(contains('blocked0001')));
      for (final song in discoveries.songs) {
        expect(artists, isNot(contains(song['artist'])));
      }
      expect(
        source.asked.where((k) => k.startsWith('ondea-discover-2026-12-07')),
        isNotEmpty,
      );

      // Thursday: the same discoveries, no new request for them.
      source.asked.clear();
      final thursday = monday.add(const Duration(days: 3));
      final midweek = await buildHomeFeed(
        source: source,
        topSongs: heard,
        recent: heard,
        now: thursday,
        previous: first.feed,
        rebuildMixes: true,
        reco: reco(now: thursday),
      );
      expect(midweek.feed.discoveries!.songs.map((s) => s['ytid']), ids);
      expect(source.asked.where((k) => k.contains('discover')), isEmpty);

      // Next Monday: new ones.
      final next = monday.add(const Duration(days: 7));
      final nextWeek = await buildHomeFeed(
        source: source,
        topSongs: heard,
        recent: heard,
        now: next,
        previous: midweek.feed,
        reco: reco(now: next),
      );
      expect(nextWeek.feed.discoveries!.week, '2026-12-14');
    });

    test('personalisation off: plain mixes, no discoveries', () async {
      final source = _Source();
      final result = await buildHomeFeed(
        source: source,
        topSongs: heard,
        recent: heard,
        now: monday,
        reco: reco(personal: false),
      );
      expect(result.feed.mixSlot, '');
      expect(result.feed.mixes.first.id, 'mix-2026-12-07-1');
      expect(result.feed.discoveries, isNull);
      // Blocked artists stay out all the same.
      for (final mix in result.feed.mixes) {
        expect(mix.songs.map((s) => s['ytid']), isNot(contains('blocked0001')));
      }
      expect(source.asked.where((k) => k.contains('discover')), isEmpty);
    });

    test('the saved feed keeps the slot and the discoveries', () {
      final feed = HomeFeed(
        mixDay: '2026-12-07',
        mixSlot: 'evening',
        discoveries: HomeDiscoveries(
          week: '2026-12-07',
          songs: [
            _song('aaaaaaaaaa1', 'Nami'),
            {'ytid': 'local_1', 'title': 'Local'},
          ],
        ),
      );
      final back = HomeFeed.fromJson(feed.toJson())!;
      expect(back.mixSlot, 'evening');
      expect(back.discoveries!.week, '2026-12-07');
      expect(back.discoveries!.songs.single['ytid'], 'aaaaaaaaaa1');
      expect(back.isEmpty, isFalse);
      expect(
        HomeFeed.fromJson({
          'v': 1,
          'mixSlot': 'Evening!',
          'discoveries': {'week': '../x', 'songs': []},
        }),
        isA<HomeFeed>()
            .having((f) => f.mixSlot, 'slot', '')
            .having((f) => f.discoveries, 'discoveries', isNull),
      );
    });
  });

  group('Reprendre and the saved lists', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('ondea_reco_home');
      Hive.init(directory.path);
      for (final name in ['settings', 'user']) {
        await Hive.openBox(name);
      }
    });

    tearDownAll(() async {
      await OndeaReco.resetForTests();
      await Hive.close();
      await directory.delete(recursive: true);
    });

    setUp(() async {
      await OndeaReco.resetForTests();
      OndeaReco.statsEnabled = () => true;
      OndeaReco.priors = (_) => TastePriors.empty;
    });

    test('Reprendre puts what fits the moment first', () {
      final evening = _song('evening0001', 'Luna');
      final morning = _song('morning0001', 'Sol');
      for (var d = 1; d < 8; d++) {
        OndeaReco.record(_play(evening, DateTime(2026, 12, d, 21)));
        OndeaReco.record(_play(morning, DateTime(2026, 12, d, 8)));
      }
      final shortcuts = [
        ResumeShortcut(ResumeKind.song, 'morning0001', 'M', data: morning),
        ResumeShortcut(ResumeKind.song, 'evening0001', 'E', data: evening),
      ];
      OndeaReco.clock = () => DateTime(2026, 12, 8, 21);
      expect(ondeaRankResume(shortcuts).first.id, 'evening0001');
      OndeaReco.clock = () => DateTime(2026, 12, 8, 8);
      expect(ondeaRankResume(shortcuts).first.id, 'morning0001');
      // Personalisation off: as built.
      recoPersonalize.value = false;
      OndeaReco.clock = () => DateTime(2026, 12, 8, 21);
      expect(ondeaRankResume(shortcuts).first.id, 'morning0001');
    });

    test('saved mixes lose the songs set aside since', () {
      final mixes = [
        HomeMix(
          id: 'mix-1',
          number: 1,
          artists: const ['Luna'],
          songs: [_song('aaaaaaaaaa1', 'Luna'), _song('bbbbbbbbbb1', 'Orage')],
        ),
      ];
      expect(ondeaVisibleMixes(mixes).single.songs.length, 2);
      OndeaReco.blockArtist('Orage');
      expect(ondeaVisibleMixes(mixes).single.songs.map((s) => s['ytid']), [
        'aaaaaaaaaa1',
      ]);
    });
  });
}
