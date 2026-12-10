// Breeze 2.3 « filtres »: « Ne plus proposer » (one pure filter and every
// place that proposes songs), the explicit flag read from YouTube Music and
// « Radio hors ligne » (pure, seedable picker).

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show ondeaBackupBoxes;
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_parser.dart';
import 'package:musify/ongaku/explore/explore_widgets.dart'
    show ondeaVisibleExploreItems;
import 'package:musify/ongaku/filtres/filtres_hooks.dart';
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/filtres_store.dart';
import 'package:musify/ongaku/filtres/offline_radio.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/ongaku/filtres/song_filter.dart';
import 'package:musify/ongaku/mix/song_mix.dart' show arrangeSongMix;
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show mainArtistKey;
import 'package:musify/services/common_services.dart' show userOfflineSongs;
import 'package:musify/services/settings_manager.dart' show offlineMode;

Map<String, dynamic> _song(
  String id,
  String artist, {
  String? album,
  bool explicit = false,
  String? title,
}) => {
  'ytid': id,
  'title': title ?? 'Song $id',
  'artist': artist,
  'album': ?album,
  if (explicit) 'explicit': true,
};

Map<String, dynamic> _runs(String text) => {
  'runs': [
    {'text': text},
  ],
};

const _explicitBadge = {
  'musicInlineBadgeRenderer': {
    'icon': {'iconType': 'MUSIC_EXPLICIT_BADGE'},
    'accessibilityData': {
      'accessibilityData': {'label': 'Explicite'},
    },
  },
};

// Same shape as the list rows of test/ondea_feed_test.dart.
Map<String, dynamic> _songRow(String title, String videoId, {List? badges}) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': videoId},
    'badges': ?badges,
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {'text': _runs(title)},
      },
      {
        'musicResponsiveListItemFlexColumnRenderer': {'text': _runs('Kazu')},
      },
    ],
  },
};

Map<String, dynamic> _songCard(String title, String videoId, {List? badges}) =>
    {
      'musicTwoRowItemRenderer': {
        'title': _runs(title),
        'subtitle': _runs('Song • Nami'),
        'subtitleBadges': ?badges,
        'navigationEndpoint': {
          'watchEndpoint': {'videoId': videoId},
        },
      },
    };

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_filtres');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    OndeaFiltres.resetForTests();
    await OndeaReco.resetForTests();
    OndeaReco.priors = (_) => TastePriors.empty;
    OndeaReco.statsEnabled = () => false;
    offlineMode.value = false;
    userOfflineSongs.value = [];
  });

  group('SongFilter', () {
    test('by song id and by MAIN artist only', () {
      final filter = SongFilter(
        songIds: const {'aaaaaaaaaa1'},
        artistKeys: {mainArtistKey(_song('x', 'Nami'))},
      );
      expect(filter.isBlocked(_song('aaaaaaaaaa1', 'Someone')), isTrue);
      expect(filter.isBlocked(_song('bbbbbbbbbb1', 'Nami')), isTrue);
      // Main artist of a multi-artist string.
      expect(filter.isBlocked(_song('c1', 'Nami feat. Kazu')), isTrue);
      expect(filter.isBlocked(_song('c2', 'Nami, Kazu')), isTrue);
      expect(filter.isBlocked(_song('c3', 'Nami & Kazu')), isTrue);
      // A guest appearance does not hide someone else's song.
      expect(filter.isBlocked(_song('c4', 'Kazu feat. Nami')), isFalse);
      expect(filter.isBlocked(_song('c5', 'Kazu, Nami')), isFalse);
      expect(
        filter.isBlocked(_song('c6', 'Kazu', title: 'Rain (feat. Nami)')),
        isFalse,
      );
      // Same artist written another way.
      expect(filter.isBlocked(_song('c7', 'Nami - Topic')), isTrue);
      expect(filter.isBlocked(_song('c8', 'NAMI')), isTrue);
      expect(filter.isBlocked(_song('c9', '')), isFalse);
      expect(filter.isBlocked({'title': 'no id'}), isFalse);
    });

    test('explicit: only when flagged and the switch is on', () {
      final explicit = _song('e1', 'Kazu', explicit: true);
      final unknown = _song('e2', 'Kazu'); // phone file, server, old data
      expect(SongFilter.none.hidesFromProposals(explicit), isFalse);
      const on = SongFilter(hideExplicit: true);
      expect(on.isLockedExplicit(explicit), isTrue);
      expect(on.isLockedExplicit(unknown), isFalse);
      expect(on.proposals([explicit, unknown]), [unknown]);
      expect(isExplicitSong({'explicit': 'true'}), isFalse);
    });

    test('nothing filtered: the same list comes back', () {
      final songs = [_song('a', 'A')];
      expect(identical(SongFilter.none.proposals(songs), songs), isTrue);
    });
  });

  group('OndeaFiltres state', () {
    test('songs from the store, artists from « Vos goûts »', () {
      final song = _song('aaaaaaaaaa1', 'Nami');
      OndeaFiltres.hideSong(song);
      expect(OndeaFiltres.hides(song), isTrue);
      expect(OndeaFiltres.store.songs['aaaaaaaaaa1']!.artist, 'Nami');
      OndeaFiltres.showSong('aaaaaaaaaa1');
      expect(OndeaFiltres.hides(song), isFalse);

      OndeaFiltres.hideArtist('Nami');
      expect(OndeaReco.store.blockedArtists.keys, ['nami']);
      expect(OndeaFiltres.hides(_song('zzzzzzzzzz1', 'Nami feat. X')), isTrue);
      expect(OndeaFiltres.hiddenArtists(), [('nami', 'Nami')]);
      OndeaFiltres.showArtist('nami');
      expect(OndeaFiltres.hides(song), isFalse);
    });

    test('kept in Hive, in the backups, read again after a restore', () async {
      final box = await Hive.openBox(filtresBoxName);
      final store = FiltresStore()
        ..hide(_song('aaaaaaaaaa1', 'Nami'), at: DateTime(2026))
        ..attach(box)
        ..hide(_song('bbbbbbbbbb1', 'Kazu'), at: DateTime(2026, 2))
        ..hideExplicit = true;
      await box.flush();
      final reread = FiltresStore(box: box);
      expect(reread.songs.keys, ['aaaaaaaaaa1', 'bbbbbbbbbb1']);
      expect(reread.hideExplicit, isTrue);
      // A foreign entry is skipped.
      await box.put('songs', {
        'bad id!': {'ts': 1},
        'cccccccccc1': {'ts': 5, 't': 'Ok'},
      });
      reread.reload();
      expect(reread.songs.keys, ['cccccccccc1']);
      store.resetForTests();
      await box.deleteFromDisk();

      await OndeaFiltres.open();
      expect(ondeaBackupBoxes, contains(filtresBoxName));
    });
  });

  group('choke points', () {
    final hidden = _song('hhhhhhhhhh1', 'Nami');
    final ok = _song('kkkkkkkkkk1', 'Kazu');
    final explicit = _song('eeeeeeeeee1', 'Sora', explicit: true);

    setUp(() {
      OndeaFiltres.hideSong(hidden);
      OndeaFiltres.hideExplicit = true;
    });

    test('taste profile, related songs (autoplay), Home lists', () {
      final profile = TasteProfile.empty();
      expect(profile.isExcluded(hidden), isTrue);
      expect(profile.isExcluded(explicit), isTrue);
      expect(profile.isExcluded(ok), isFalse);
      // Autoplay's ranking (getSimilarSong → ondeaRankSimilar).
      expect(ondeaRankSimilar([hidden, ok, explicit], (s) => s), [ok]);
      // Home mixes, discoveries and « Parce que vous… ».
      expect(OndeaReco.visible([hidden, ok, explicit]), [ok]);
    });

    test('mixes (« Créer un mix », Home mixes)', () {
      final seed = _song('ssssssssss1', 'Luna');
      final mix = arrangeSongMix(
        seed: seed,
        lists: [
          ([hidden, ok, explicit], 1.0),
        ],
        profile: TasteProfile.empty(),
      );
      expect(mix.map((s) => s['ytid']), ['ssssssssss1', 'kkkkkkkkkk1']);
      final personal = buildPersonalMix(
        seeds: [ok],
        related: [hidden, explicit, _song('rrrrrrrrrr1', 'Rin')],
        profile: TasteProfile.empty(),
        now: DateTime(2026, 12, 7),
      );
      expect(personal.map((s) => s['ytid']), isNot(contains('hhhhhhhhhh1')));
      expect(personal.map((s) => s['ytid']), isNot(contains('eeeeeeeeee1')));
    });

    test("Musify's recommendations and the queue", () {
      expect(ondeaProposals([hidden, ok, explicit, 'odd']), [ok, 'odd']);
      // Only explicit songs leave a list put in the queue: a hidden song
      // inside a playlist played in order still plays.
      expect(ondeaSkipInQueue(explicit), isTrue);
      expect(ondeaSkipInQueue(hidden), isFalse);
      OndeaFiltres.hideExplicit = false;
      expect(ondeaSkipInQueue(explicit), isFalse);
    });

    test('Explore hides explicit songs only while the switch is on', () {
      const song = ExploreItem(
        kind: ExploreKind.song,
        id: 'eeeeeeeeee1',
        title: 'E',
        explicit: true,
      );
      const album = ExploreItem(
        kind: ExploreKind.album,
        id: 'MPREb_abc123',
        title: 'A',
        explicit: true,
      );
      expect(ondeaVisibleExploreItems([song, album]), [album]);
      OndeaFiltres.hideExplicit = false;
      expect(ondeaVisibleExploreItems([song, album]), [song, album]);
    });
  });

  group('explicit flag from YouTube Music', () {
    test('list rows (badges) and cards (subtitleBadges)', () {
      final row = parseExploreItem(
        _songRow('Loud', 'abcdefghijk', badges: [_explicitBadge]),
      )!;
      expect(row.explicit, isTrue);
      expect(row.toSongMap()['explicit'], isTrue);
      final clean = parseExploreItem(_songRow('Soft', 'abcdefghijl'))!;
      expect(clean.explicit, isFalse);
      expect(clean.toSongMap().containsKey('explicit'), isFalse);
      final card = parseExploreItem(
        _songCard('Card', 'abcdefghijm', badges: [_explicitBadge]),
      )!;
      expect(card.kind, ExploreKind.song);
      expect(card.explicit, isTrue);
    });

    test('other badges, odd shapes and the label alone do not count', () {
      expect(hasExplicitBadge(null), isFalse);
      expect(hasExplicitBadge({'badges': 'E'}), isFalse);
      expect(
        hasExplicitBadge({
          'badges': [
            {
              'musicInlineBadgeRenderer': {
                'icon': {'iconType': 'OFFICIAL_ARTIST_BADGE'},
              },
            },
            42,
            {
              'musicInlineBadgeRenderer': {
                'accessibilityData': {
                  'accessibilityData': {'label': 'Explicit'},
                },
              },
            },
          ],
        }),
        isFalse,
      );
    });

    test('kept in the Explore cache', () {
      final item = parseExploreItem(
        _songRow('Loud', 'abcdefghijk', badges: [_explicitBadge]),
      )!;
      final back = ExploreItem.fromJson(item.toJson())!;
      expect(back.explicit, isTrue);
      expect(
        ExploreItem.fromJson({...item.toJson(), 'explicit': 'yes'})!.explicit,
        isFalse,
      );
    });
  });

  group('offline radio picker', () {
    List<Map> library(int artists, int perArtist) => [
      for (var a = 0; a < artists; a++)
        for (var s = 0; s < perArtist; s++)
          _song('a${a}s$s', 'Artist $a', album: 'Album $a-${s % 2}'),
    ];

    test('never the same artist twice in a row, no immediate repeat', () {
      final picker = OfflineRadioPicker(songs: library(5, 6), randomSeed: 1);
      final picks = picker.next(400);
      expect(picks.length, 400);
      for (var i = 1; i < picks.length; i++) {
        expect(picks[i]['ytid'], isNot(picks[i - 1]['ytid']));
        expect(picks[i]['artist'], isNot(picks[i - 1]['artist']));
      }
      // A song comes back only once most of the library played.
      final window = picks.take(21).map((s) => s['ytid']).toList();
      expect(window.toSet().length, window.length);
    });

    test('endless and varied: every song comes, no song dominates', () {
      final songs = library(4, 5);
      final picker = OfflineRadioPicker(songs: songs, randomSeed: 7);
      final counts = <Object?, int>{};
      for (final song in picker.next(2000)) {
        counts[song['ytid']] = (counts[song['ytid']] ?? 0) + 1;
      }
      expect(counts.length, songs.length);
      expect(counts.values.reduce(max), lessThan(200));
    });

    test('small libraries: 0, 1, 2 and 3 songs', () {
      expect(OfflineRadioPicker(songs: const []).pick(), isNull);
      final one = OfflineRadioPicker(songs: [_song('only', 'A')]);
      expect(one.next(3).map((s) => s['ytid']), ['only', 'only', 'only']);
      final two = OfflineRadioPicker(
        songs: [_song('x', 'A'), _song('y', 'A')],
        randomSeed: 3,
      );
      final ids = two.next(10).map((s) => s['ytid']).toList();
      for (var i = 1; i < ids.length; i++) {
        expect(ids[i], isNot(ids[i - 1]));
      }
      final three = OfflineRadioPicker(
        songs: [_song('p', 'A'), _song('q', 'B'), _song('r', 'A')],
        randomSeed: 4,
      );
      final picks = three.next(30);
      for (var i = 1; i < picks.length; i++) {
        expect(picks[i]['ytid'], isNot(picks[i - 1]['ytid']));
      }
      expect(picks.map((s) => s['ytid']).toSet(), {'p', 'q', 'r'});
    });

    test('same seed, same radio', () {
      List<Object?> run(int seed) => [
        for (final song in OfflineRadioPicker(
          songs: library(4, 4),
          randomSeed: seed,
        ).next(30))
          song['ytid'],
      ];
      expect(run(11), run(11));
      expect(run(11), isNot(run(12)));
    });

    test('hidden songs and artists never come; duplicates count once', () {
      final picker = OfflineRadioPicker(
        songs: [...library(3, 3), _song('a0s0', 'Artist 0')],
        hidden: (song) =>
            song['artist'] == 'Artist 1' || song['ytid'] == 'a0s0',
        randomSeed: 2,
      );
      expect(picker.pool.length, 5);
      final picks = picker.next(100);
      expect(picks.where((s) => s['artist'] == 'Artist 1'), isEmpty);
      expect(picks.where((s) => s['ytid'] == 'a0s0'), isEmpty);
    });

    test('favourites and taste come more, songs just heard come late', () {
      final songs = library(6, 4);
      final now = DateTime(2026, 12, 7, 21);
      final picker = OfflineRadioPicker(
        songs: songs,
        randomSeed: 5,
        taste: OfflineRadioTaste(
          liked: const {'a0s0', 'a0s1'},
          lastPlayed: (id) => id.startsWith('a5')
              ? now.subtract(const Duration(hours: 1))
              : null,
          now: now,
        ),
      );
      final first = picker.next(12).map((s) => s['ytid'] as String).toList();
      expect(first.where((id) => id.startsWith('a5')).length, lessThan(2));
      final counts = <String, int>{};
      for (final song in picker.next(1200)) {
        counts[song['ytid'] as String] =
            (counts[song['ytid'] as String] ?? 0) + 1;
      }
      expect(counts['a0s0']!, greaterThan(counts['a2s0']!));
    });

    test('from a seed: its artist, album or genre first', () {
      final songs = [
        ...library(6, 3),
        {..._song('g1', 'Other', album: 'X'), 'genre': 'Jazz'},
        {..._song('g2', 'Else', album: 'Y'), 'genre': 'jazz'},
      ];
      final seed = {..._song('a3s0', 'Artist 3'), 'genre': 'Jazz'};
      var near = 0;
      for (var run = 0; run < 20; run++) {
        final picker = OfflineRadioPicker(
          songs: songs,
          seed: seed,
          randomSeed: run,
        )..remember([seed]);
        for (final song in picker.next(6)) {
          if (song['artist'] == 'Artist 3' || song['genre'] != null) near++;
        }
      }
      // 4 songs of 19 are near the seed (about 0.2 by chance), and the
      // seed's artist can't come right after it.
      expect(near / 120, greaterThan(0.35));
    });
  });

  group('offline autoplay', () {
    test('offline: the next song comes from downloads, never one queued', () {
      final queue = [_song('q1', 'A')];
      userOfflineSongs.value = [
        _song('q1', 'A'),
        _song('d1', 'B'),
        _song('d2', 'C'),
        _song('hhhhhhhhhh2', 'D'),
      ];
      OndeaFiltres.hideSong(_song('hhhhhhhhhh2', 'D'));
      for (var i = 0; i < 20; i++) {
        final next = ondeaOfflineNextSong(queue, const []);
        expect(next, isNotNull);
        expect(['d1', 'd2'], contains(next!['ytid']));
      }
      userOfflineSongs.value = [];
      expect(ondeaOfflineNextSong(queue, const []), isNull);
    });

    test('offline means offline mode or no network', () {
      expect(ondeaIsOffline(), isFalse);
      offlineMode.value = true;
      expect(ondeaIsOffline(), isTrue);
    });

    test('songs that play offline', () {
      userOfflineSongs.value = [_song('d1', 'B')];
      expect(playsOffline(_song('d1', 'B')), isTrue);
      expect(playsOffline({'ytid': 'local_1', 'isLocal': true}), isTrue);
      expect(playsOffline(_song('n1', 'B')), isFalse);
    });
  });
}
