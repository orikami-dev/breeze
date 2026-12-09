// Breeze 2.1 « Créer un mix »: the mix of one song (seed first, no
// duplicates, a few songs per artist and never two in a row, songs set
// aside and blocked artists left out), the fallback for phone files and
// songs of other sources (searched by artist and title, never sent to
// YouTube by id), and network trouble. Made-up songs, no network.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show artistKey;

String _id(String key) => key.padRight(11, '0').substring(0, 11);

Map<String, dynamic> _song(String key, String artist, [String? title]) => {
  'ytid': _id(key),
  'title': title ?? 'Song $key',
  'artist': artist,
  'duration': 200,
  'image': 'https://i.ytimg.com/vi/${_id(key)}/sddefault.jpg',
};

/// YouTube, made up: related songs by video id, answers by query. Keeps
/// every id and query it was asked.
class _FakeSource extends SongMixSource {
  _FakeSource({
    this.relatedOf = const {},
    this.answers = const {},
    this.fail = false,
    this.hang = false,
  });

  final Map<String, List<Map<String, dynamic>>> relatedOf;
  final Map<String, List<Map<String, dynamic>>> answers;
  final bool fail;
  final bool hang;
  final relatedAsked = <String>[];
  final searched = <String>[];

  @override
  Future<List<Map<String, dynamic>>> related(String videoId) async {
    relatedAsked.add(videoId);
    if (hang) return Completer<List<Map<String, dynamic>>>().future;
    if (fail) throw Exception('offline');
    return relatedOf[videoId] ?? const [];
  }

  @override
  Future<List<Map<String, dynamic>>> search(String query) async {
    searched.add(query);
    if (hang) return Completer<List<Map<String, dynamic>>>().future;
    if (fail) throw Exception('offline');
    return answers[query] ?? const [];
  }
}

/// [count] songs by [artists] in turn, keys starting with [prefix].
List<Map<String, dynamic>> _songs(
  String prefix,
  int count,
  List<String> artists,
) => [
  for (var i = 0; i < count; i++)
    _song(
      '$prefix${i.toString().padLeft(3, '0')}',
      artists[i % artists.length],
    ),
];

void _expectDiverse(List<Map> songs, {int perArtist = songMixPerArtist}) {
  final counts = <String, int>{};
  for (final (i, song) in songs.indexed) {
    final artist = artistKey(song['artist'] as String);
    counts[artist] = (counts[artist] ?? 0) + 1;
    if (i > 0) {
      expect(
        artistKey(songs[i - 1]['artist'] as String),
        isNot(artist),
        reason: 'two songs of $artist in a row at $i',
      );
    }
  }
  for (final entry in counts.entries) {
    expect(entry.value, lessThanOrEqualTo(perArtist), reason: entry.key);
  }
  final ids = [for (final song in songs) song['ytid']];
  expect(ids.toSet().length, ids.length, reason: 'duplicates');
}

void main() {
  final now = DateTime(2026, 12, 9, 20);
  final empty = TasteProfile.empty(now: now);

  group('YouTube seed', () {
    final seed = _song('seed', 'Nami', 'Lumière');
    // Related songs: many by Nami (the seed's artist) and a few others.
    final first = [
      _song('nami1', 'Nami'),
      _song('kazu1', 'Kazu'),
      _song('nami2', 'Nami'),
      _song('rio01', 'Rio'),
      _song('nami3', 'Nami'),
      _song('nami4', 'Nami'),
      _song('nami5', 'Nami'),
      _song('nami6', 'Nami'),
      // The seed again, and another upload of it.
      seed,
      _song('seedcopy', 'Nami', 'Lumière (Official Video)'),
      ..._songs('a', 20, ['Sol', 'Luna', 'Mika', 'Taro', 'Yuki']),
    ];
    final source = _FakeSource(
      relatedOf: {
        _id('seed'): first,
        _id('kazu1'): [
          _song('kazu1', 'Kazu'),
          ..._songs('b', 20, ['Ame', 'Hana', 'Kai', 'Sora']),
        ],
        _id('nami1'): _songs('c', 20, ['Emi', 'Jun', 'Ken', 'Mei']),
        _id('rio01'): _songs('d', 20, ['Rin', 'Sai', 'Tomo', 'Uta']),
      },
    );

    test('seed first, 25 to 40 songs, no duplicates, diverse', () async {
      final mix = await buildSongMix(seed, source: source, profile: empty);
      expect(mix.songs.first, same(seed));
      expect(mix.songs.length, inInclusiveRange(25, songMixSize));
      expect(mix.isEmpty, isFalse);
      _expectDiverse(mix.songs);
      final ids = [for (final song in mix.songs) song['ytid']];
      // Neither the seed again nor its other upload.
      expect(ids.where((id) => id == _id('seed')).length, 1);
      expect(ids, isNot(contains(_id('seedcopy'))));
      expect(mix.title, 'Lumière');
      expect(mix.artists(), isNotEmpty);
      expect(mix.artists(), isNot(contains('Nami')));
      // Related songs of the seed, then of the first ones by other artists.
      expect(source.relatedAsked.first, _id('seed'));
      expect(
        source.relatedAsked.skip(1),
        containsAll([_id('kazu1'), _id('rio01')]),
      );
      expect(source.searched, isEmpty);
    });

    test('songs set aside and blocked artists stay out', () async {
      final profile = TasteProfile.empty(
        now: now,
        lessLiked: {_id('kazu1'), _id('a000')},
        blockedArtists: {artistKey('Sol')},
      );
      final mix = await buildSongMix(seed, source: source, profile: profile);
      final ids = [for (final song in mix.songs) song['ytid']];
      expect(ids, isNot(contains(_id('kazu1'))));
      expect(ids, isNot(contains(_id('a000'))));
      expect(mix.songs.where((song) => song['artist'] == 'Sol'), isEmpty);
      expect(mix.songs.first, same(seed));
    });

    test('a smaller limit is kept', () async {
      final mix = await buildSongMix(
        seed,
        source: source,
        profile: empty,
        limit: 10,
      );
      expect(mix.songs.length, 10);
      expect(mix.songs.first, same(seed));
    });
  });

  group('phone files and other sources', () {
    final match = _song('ytmatch', 'Nami', 'Lumière');
    final related = _songs('e', 30, ['Ame', 'Hana', 'Kai', 'Sora', 'Rin']);

    for (final seed in [
      {
        'ytid': 'local_12345',
        'title': 'Lumière',
        'artist': 'Nami',
        'isLocal': true,
        'audioPath': '/storage/emulated/0/Music/lumiere.mp3',
      },
      {
        'ytid': 'src:audius:abc123',
        'title': 'Lumière',
        'artist': 'Nami',
        'source': 'audius',
      },
    ]) {
      test('${seed['ytid']}: searched by artist and title', () async {
        final source = _FakeSource(
          answers: {
            'Nami Lumière': [_song('other', 'Somebody', 'Else'), match],
          },
          relatedOf: {_id('ytmatch'): related},
        );
        final mix = await buildSongMix(seed, source: source, profile: empty);
        expect(source.searched.first, 'Nami Lumière');
        // Never the file's or the source's id.
        for (final id in source.relatedAsked) {
          expect(isYoutubeVideoId(id), isTrue, reason: id);
        }
        expect(source.relatedAsked.first, _id('ytmatch'));
        expect(mix.songs.first, same(seed));
        // The YouTube copy of the seed is not a second song.
        expect(
          mix.songs.map((song) => song['ytid']),
          isNot(contains(_id('ytmatch'))),
        );
        expect(mix.songs.length, greaterThan(20));
        _expectDiverse(mix.songs);
      });
    }

    test('nothing found for the title: songs of the same artist', () async {
      final seed = {
        'ytid': 'local_99999',
        'title': 'Démo maison',
        'artist': 'Nami',
        'isLocal': true,
      };
      final source = _FakeSource(
        answers: {
          'Nami': [
            for (var i = 0; i < 6; i++) _song('namiOnly$i', 'Nami'),
            _song('guest', 'Kazu'),
          ],
        },
      );
      final mix = await buildSongMix(seed, source: source, profile: empty);
      expect(source.searched, ['Nami Démo maison', 'Nami']);
      expect(source.relatedAsked, isEmpty);
      expect(mix.songs.first, same(seed));
      expect(mix.isEmpty, isFalse);
      _expectDiverse(mix.songs);
    });

    test('isYoutubeVideoId refuses files and other sources', () {
      expect(isYoutubeVideoId('dQw4w9WgXcQ'), isTrue);
      expect(isYoutubeVideoId('local_abcde'), isFalse);
      expect(isYoutubeVideoId('src:audius:1'), isFalse);
      expect(isYoutubeVideoId('short'), isFalse);
      expect(isYoutubeVideoId(null), isFalse);
    });
  });

  group('network trouble', () {
    final seed = _song('seed', 'Nami', 'Lumière');

    test('errors give the seed alone, no exception', () async {
      final mix = await buildSongMix(
        seed,
        source: _FakeSource(fail: true),
        profile: empty,
      );
      expect(mix.songs, [seed]);
      expect(mix.isEmpty, isTrue);
    });

    test('a request that never answers is given up', () async {
      final mix = await buildSongMix(
        seed,
        source: _FakeSource(hang: true),
        profile: empty,
        timeout: const Duration(milliseconds: 20),
      );
      expect(mix.isEmpty, isTrue);
    });

    test('bad answers are dropped', () {
      expect(songMixSong({'ytid': 'local_abcde', 'title': 'x'}), isNull);
      expect(songMixSong({'ytid': _id('ok'), 'title': ''}), isNull);
      expect(
        songMixSong({'ytid': _id('live'), 'title': 'x', 'isLive': true}),
        isNull,
      );
      expect(
        songMixSong({'ytid': _id('long'), 'title': 'x', 'duration': 3 * 3600}),
        isNull,
      );
      final kept = songMixSong({
        'ytid': _id('ok'),
        'title': 'x',
        'image': 'http://example.com/a.jpg',
        'duration': 180,
      });
      expect(kept, isNotNull);
      expect(kept!.containsKey('image'), isFalse);
    });
  });
}
