// Breeze 2.3 « Playlist par phrase »: the phrase parser (FR and EN,
// accents, numbers, nothing recognised), the search queries made from it,
// and the playlist built from a fake search (merge, duplicates, live and
// covers, length, « comme X », « ma bibliothèque »). No network.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/phrase_builder.dart';
import 'package:musify/ongaku/playlists/phrase_parser.dart';

PhraseRequest p(String phrase) => parsePlaylistPhrase(phrase);

String _id(String key) => key.padRight(11, '0').substring(0, 11);

Map<String, dynamic> _song(
  String key,
  String artist, {
  String? title,
  int duration = 200,
}) => {
  'ytid': _id(key),
  'title': title ?? 'Song $key',
  'artist': artist,
  'duration': duration,
};

class _FakeSearch extends SongMixSource {
  _FakeSearch(this.answers, {this.relatedSongs = const []});

  final Map<String, List<Map<String, dynamic>>> answers;
  final List<Map<String, dynamic>> relatedSongs;
  final asked = <String>[];
  final relatedAsked = <String>[];

  @override
  Future<List<Map<String, dynamic>>> search(String query) async {
    asked.add(query);
    for (final MapEntry(:key, :value) in answers.entries) {
      if (query.contains(key)) return [for (final s in value) Map.of(s)];
    }
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> related(String videoId) async {
    relatedAsked.add(videoId);
    return [for (final s in relatedSongs) Map.of(s)];
  }
}

class _FailingSearch extends SongMixSource {
  @override
  Future<List<Map<String, dynamic>>> search(String query) =>
      Future.error(Exception('offline'));

  @override
  Future<List<Map<String, dynamic>>> related(String videoId) =>
      Future.error(Exception('offline'));
}

void main() {
  group('parser: French', () {
    test('« rock des années 80 pour courir, 1 heure »', () {
      final r = p('rock des années 80 pour courir, 1 heure');
      expect(r.genres, ['rock']);
      expect(r.decade, 1980);
      expect(r.moods, ['running']);
      expect(r.minutes, 60);
      expect(r.songCount, isNull);
      expect(r.rest, isEmpty);
      expect(r.understood, isTrue);
      expect(r.targetSongs, 18);
    });

    test('« chill japonais pour travailler »', () {
      final r = p('chill japonais pour travailler');
      expect(r.moods, ['chill', 'focus']);
      expect(r.language, 'japanese');
      expect(r.rest, isEmpty);
      expect(r.targetSongs, phraseDefaultSongs);
    });

    test('accents and capitals do not matter', () {
      final a = p('Musique ÉNERGIQUE pour la Soirée');
      final b = p('musique energique pour la soiree');
      expect(a.moods, ['energetic', 'party']);
      expect(b.moods, a.moods);
    });

    test('numbers of songs, in digits and in words', () {
      expect(p('20 titres de jazz').songCount, 20);
      expect(p('vingt chansons tristes').songCount, 20);
      expect(p('dix morceaux pop').songCount, 10);
      expect(p('500 titres').songCount, phraseMaxSongs);
    });

    test('lengths: heures, minutes, 1h30, demi-heure', () {
      expect(p('2 heures de rap').minutes, 120);
      expect(p('une heure de lo-fi').minutes, 60);
      expect(p('45 min de piano').minutes, 45);
      expect(p('90 minutes de house').minutes, 90);
      expect(p('1h30 de techno').minutes, 90);
      expect(p('1h de techno').minutes, 60);
      expect(p('1 heure 30 de techno').minutes, 90);
      expect(p('2 h et demie de jazz').minutes, 150);
      expect(p('une demi-heure de jazz').minutes, 30);
      expect(p('30mn de calme').minutes, 30);
    });

    test('eras: années 80, années 1990, années 2000, 2010s', () {
      expect(p('pop des années 80').decade, 1980);
      expect(p('les années 1990').decade, 1990);
      expect(p('rap des années 2000').decade, 2000);
      expect(p('années 10').decade, 2010);
      expect(p('électro 2010s').decade, 2010);
      expect(p("rock 90's").decade, 1990);
      expect(p('rock de 2015').year, 2015);
      expect(p('rock de 2015').decade, isNull);
    });

    test('« comme X »: songs close to an artist', () {
      final r = p('chansons tristes comme Adele');
      expect(r.moods, ['sad']);
      expect(r.similarTo, ['Adele']);
      expect(r.byArtists, isEmpty);
    });

    test('« comme Daft Punk pour danser »: the capital keeps « Punk »', () {
      final r = p('comme Daft Punk pour danser');
      expect(r.similarTo, ['Daft Punk']);
      expect(r.genres, isEmpty);
      expect(r.moods, ['dance']);
    });

    test('« du X »: songs of an artist; « du rock » is a genre', () {
      final r = p('du Stromae pour la soirée');
      expect(r.byArtists, ['Stromae']);
      expect(r.moods, ['party']);
      final g = p('du rock pour courir');
      expect(g.byArtists, isEmpty);
      expect(g.genres, ['rock']);
    });

    test('« d’Angèle », « dans le style de Nujabes »', () {
      expect(p('des chansons d’Angèle').byArtists, ['Angèle']);
      expect(p('dans le style de Nujabes').similarTo, ['Nujabes']);
    });

    test('« de » before a lower-case word is not an artist', () {
      final r = p('de quoi bouger');
      expect(r.byArtists, isEmpty);
      expect(r.similarTo, isEmpty);
    });

    test('« Simon et Garfunkel » stays one name', () {
      expect(p('comme Simon et Garfunkel').similarTo, ['Simon et Garfunkel']);
      expect(p('comme Adele et du rock').similarTo, ['Adele']);
    });

    test('« mes titres », « ma bibliothèque »: the library only', () {
      final r = p('20 titres de ma bibliothèque pour dormir');
      expect(r.libraryOnly, isTrue);
      expect(r.songCount, 20);
      expect(r.moods, ['sleep']);
      expect(p('mes titres pour courir').libraryOnly, isTrue);
      expect(p('rock pour courir').libraryOnly, isFalse);
    });

    test('genres of several words', () {
      expect(p('hip hop français').genres, ['hip hop']);
      expect(p('hip hop français').language, 'french');
      expect(p('musique classique douce').genres, ['classical']);
      expect(p('chanson française').genres, ['chanson française']);
      expect(p('deep house').genres, ['deep house']);
      expect(p('lo-fi pour réviser').genres, ['lofi']);
      expect(p('lo-fi pour réviser').moods, ['study']);
      expect(p('k-pop').genres, ['k-pop']);
      expect(p('r&b').genres, ['r&b']);
    });

    test('live and covers asked', () {
      expect(p('rock en concert').live, isTrue);
      expect(p('reprises acoustiques').covers, isTrue);
      expect(p('rock').live, isFalse);
    });
  });

  group('parser: English', () {
    test('"80s rock for running, 1 hour"', () {
      final r = p('80s rock for running, 1 hour');
      expect(r.decade, 1980);
      expect(r.genres, ['rock']);
      expect(r.moods, ['running']);
      expect(r.minutes, 60);
    });

    test('"chill japanese music for work"', () {
      final r = p('chill japanese music for work');
      expect(r.moods, ['chill', 'focus']);
      expect(r.language, 'japanese');
      expect(r.rest, isEmpty);
    });

    test('"20 songs like The Weeknd", "songs by Queen"', () {
      final a = p('20 songs like The Weeknd');
      expect(a.songCount, 20);
      expect(a.similarTo, ['The Weeknd']);
      final b = p('songs by Queen');
      expect(b.byArtists, ['Queen']);
    });

    test('"half an hour of sleep music", "an hour and a half"', () {
      expect(p('half an hour of sleep music').minutes, 30);
      expect(p('half an hour of sleep music').moods, ['sleep']);
      expect(p('an hour and a half of jazz').minutes, 90);
      expect(p('two hours of house').minutes, 120);
    });

    test('"the eighties", "90\'s hip-hop"', () {
      expect(p('the eighties').decade, 1980);
      expect(p("90's hip-hop").decade, 1990);
      expect(p("90's hip-hop").genres, ['hip hop']);
    });

    test('"my library" only', () {
      expect(p('sad songs from my library').libraryOnly, isTrue);
      expect(p('sad songs from my library').byArtists, isEmpty);
    });
  });

  group('parser: nothing recognised', () {
    test('falls back to a plain search of the phrase', () {
      final r = p('bohemian rhapsody');
      expect(r.understood, isFalse);
      expect(r.searchQueries(), ['bohemian rhapsody']);
      expect(r.rest, ['bohemian', 'rhapsody']);
    });

    test('empty or blank phrase', () {
      expect(p('').understood, isFalse);
      expect(p('   ').searchQueries(), isEmpty);
      expect(p(',,, ...').searchQueries(), [',,, ...']);
    });

    test('a length alone searches the phrase', () {
      final r = p('1 heure de bohemian rhapsody');
      expect(r.minutes, 60);
      expect(r.searchQueries(), contains('1 heure de bohemian rhapsody'));
    });

    test('never throws on odd input', () {
      for (final odd in [
        "''",
        'comme',
        'du',
        'de de de',
        '1h99',
        'années',
        '99999 titres',
        'x' * 1000,
        '😀 rock 😀',
        'comme , rock',
      ]) {
        expect(() => p(odd).searchQueries(), returnsNormally, reason: odd);
      }
      expect(p('😀 rock 😀').genres, ['rock']);
    });
  });

  group('queries', () {
    test('several queries from the parts, in English words', () {
      final q = p('rock des années 80 pour courir, 1 heure').searchQueries();
      expect(q.first, 'rock 80s running');
      expect(q, contains('best 80s rock hits'));
      expect(q, contains('running rock'));
      expect(q.length, lessThanOrEqualTo(5));
      expect(q.toSet().length, q.length);
    });

    test('language and mood', () {
      final q = p('chill japonais pour travailler').searchQueries();
      expect(q.first, 'japanese chill focus music');
      expect(q, contains('chill japanese music'));
      expect(q, contains('focus japanese music'));
    });

    test('an artist named with « du »', () {
      final q = p('du Stromae').searchQueries();
      expect(q, ['Stromae', 'Stromae best songs']);
    });

    test('live asked: the word goes in the query', () {
      expect(p('rock en concert').searchQueries().first, 'rock live');
    });
  });

  group('building', () {
    test('merges queries in turn, without duplicates nor live/cover', () async {
      final source = _FakeSearch({
        '80s': [
          _song('a1', 'Toto', title: 'Africa'),
          _song('a2', 'Europe', title: 'The Final Countdown (Live)'),
          _song('a3', 'Queen', title: 'Under Pressure'),
        ],
        'rock': [
          _song('b1', 'Toto', title: 'Africa (Official Video)'),
          _song('b2', 'Bon Jovi', title: 'Livin on a Prayer'),
          _song('b3', 'Nirvana', title: 'Smells Like Teen Spirit cover'),
          _song('b4', 'Queen', title: 'Bohemian Rhapsody', duration: 20),
        ],
      });
      final songs = await buildPhrasePlaylist(
        p('rock des années 80'),
        source: source,
      );
      final titles = songs.map((s) => s['title']).toList();
      expect(source.asked, isNotEmpty);
      expect(titles, contains('Africa'));
      expect(titles, isNot(contains('Africa (Official Video)')));
      expect(titles.where((t) => '$t'.contains('Live')), isEmpty);
      expect(titles.where((t) => '$t'.contains('cover')), isEmpty);
      // Too short to be a song.
      expect(titles, isNot(contains('Bohemian Rhapsody')));
      expect(songs.map((s) => s['ytid']).toSet().length, songs.length);
    });

    test('live versions kept when asked', () async {
      final source = _FakeSearch({
        'rock': [_song('a1', 'Europe', title: 'Countdown (Live)')],
      });
      final songs = await buildPhrasePlaylist(
        p('rock en concert'),
        source: source,
      );
      expect(songs, hasLength(1));
    });

    test('cut at the number of songs or the minutes asked', () async {
      final many = [
        for (var i = 0; i < 40; i++) _song('s$i', 'Artist $i', duration: 300),
      ];
      final source = _FakeSearch({'jazz': many});
      expect(
        await buildPhrasePlaylist(p('10 titres de jazz'), source: source),
        hasLength(10),
      );
      // 30 minutes of 5 minute songs.
      expect(
        await buildPhrasePlaylist(p('30 min de jazz'), source: source),
        hasLength(6),
      );
    });

    test('at most 3 songs per artist, not two in a row', () async {
      final source = _FakeSearch({
        'pop': [
          for (var i = 0; i < 6; i++) _song('x$i', 'Same'),
          _song('o1', 'Other'),
          _song('o2', 'Another'),
        ],
      });
      final songs = await buildPhrasePlaylist(p('pop'), source: source);
      expect(songs.where((s) => s['artist'] == 'Same'), hasLength(3));
      for (var i = 1; i < 4; i++) {
        expect(
          songs[i]['artist'] == 'Same' && songs[i - 1]['artist'] == 'Same',
          isFalse,
        );
      }
    });

    test('« comme X » grows a mix from X\'s song', () async {
      final source = _FakeSearch(
        {
          'Adele': [_song('hello', 'Adele', title: 'Hello')],
        },
        relatedSongs: [_song('r1', 'Sam Smith'), _song('r2', 'Lewis Capaldi')],
      );
      final songs = await buildPhrasePlaylist(p('comme Adele'), source: source);
      expect(source.relatedAsked.first, _id('hello'));
      expect(songs.map((s) => s['artist']), containsAll(['Sam Smith']));
    });

    test('network errors give an empty list, never an exception', () async {
      final songs = await buildPhrasePlaylist(
        p('rock'),
        source: _FailingSearch(),
      );
      expect(songs, isEmpty);
      expect(
        await buildPhrasePlaylist(
          p('rock'),
          source: _FakeSearch({}),
          online: false,
        ),
        isEmpty,
      );
    });

    test('« Régénérer » puts the previous songs last', () async {
      final source = _FakeSearch({
        'jazz': [for (var i = 0; i < 20; i++) _song('j$i', 'A$i')],
      });
      final first = await buildPhrasePlaylist(
        p('5 titres de jazz'),
        source: source,
      );
      final again = await buildPhrasePlaylist(
        p('5 titres de jazz'),
        source: source,
        random: Random(3),
        avoid: {for (final s in first) s['ytid'] as String},
      );
      expect(again, hasLength(5));
      expect(
        again
            .map((s) => s['ytid'])
            .toSet()
            .intersection(first.map((s) => s['ytid']).toSet()),
        isEmpty,
      );
    });

    test(
      '« ma bibliothèque »: the listener\'s songs, matching first',
      () async {
        final library = buildLibraryPool(
          liked: [
            _song('l1', 'Miles Davis', title: 'So What'),
            _song('l2', 'Daft Punk', title: 'One More Time'),
            _song('l3', 'Chet Baker', title: 'Jazz at night'),
          ],
        );
        final songs = await buildPhrasePlaylist(
          p('jazz de ma bibliothèque'),
          library: library,
          online: false,
        );
        expect(songs.map((s) => s['ytid']), [_id('l3')]);
        // Nothing fits: every song of the library.
        final all = await buildPhrasePlaylist(
          p('ma bibliothèque pour dormir'),
          library: library,
          online: false,
        );
        expect(all, hasLength(3));
        // Songs the searches found count too.
        final found = await buildPhrasePlaylist(
          p('électro de ma bibliothèque'),
          library: library,
          source: _FakeSearch({
            'electro': [_song('l2', 'Daft Punk', title: 'One More Time')],
          }),
        );
        expect(found.map((s) => s['ytid']), [_id('l2')]);
      },
    );
  });

  group('helpers', () {
    test('same song under another upload is one song', () {
      expect(
        phraseSongKey(_song('a', 'Toto', title: 'Africa (Official Video)')),
        phraseSongKey(_song('b', 'Toto', title: 'Toto - Africa')),
      );
      final merged = mergeSongLists([
        [_song('a', 'Toto', title: 'Africa'), _song('c', 'Queen')],
        [_song('b', 'Toto', title: 'Africa [HD]'), _song('a', 'Toto')],
      ]);
      expect(merged.map((s) => s['ytid']), [_id('a'), _id('c')]);
    });

    test('unwanted versions', () {
      final plain = p('rock');
      expect(
        unwantedVersion({'title': 'Song (Karaoke Version)'}, plain),
        isTrue,
      );
      expect(unwantedVersion({'title': 'Song - sped up'}, plain), isTrue);
      expect(unwantedVersion({'title': '1 Hour of Rock'}, plain), isTrue);
      expect(unwantedVersion({'title': 'Livin on a Prayer'}, plain), isFalse);
      expect(unwantedVersion({'title': 'Delivery'}, plain), isFalse);
    });
  });
}
