import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';
import 'package:musify/ongaku/reco/taste_store.dart';
import 'package:musify/ongaku/stats/lastfm_import_client.dart';

const _key = '0123456789abcdef0123456789abcdef';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, Object> _artistsPage(int page, int totalPages, int count) => {
  'topartists': {
    'artist': [
      for (var i = 0; i < count; i++)
        {
          'name': 'Artist ${(page - 1) * count + i}',
          'playcount': '${1000 - i}',
          '@attr': {'rank': '${i + 1}'},
        },
    ],
    '@attr': {
      'user': 'someone',
      'page': '$page',
      'totalPages': '$totalPages',
      'total': '${totalPages * count}',
    },
  },
};

LastFmImportClient _client(
  Future<http.Response> Function(http.Request) handler, {
  List<Duration>? waits,
  int pageSize = 200,
}) => LastFmImportClient(
  apiKey: _key,
  client: MockClient(handler),
  pageSize: pageSize,
  gap: Duration.zero,
  wait: (d) async => waits?.add(d),
);

void main() {
  group('client', () {
    test('reads pages over HTTPS with the read methods only', () async {
      final requests = <Uri>[];
      final client = _client((request) async {
        requests.add(request.url);
        expect(request.method, 'GET');
        final page = int.parse(request.url.queryParameters['page']!);
        return _json(_artistsPage(page, 5, 2));
      }, pageSize: 2);
      final artists = await client.topArtists('some_one', max: 5);
      expect(artists.length, 5);
      expect(artists.first.name, 'Artist 0');
      expect(artists.first.plays, 1000);
      expect(requests.length, 3);
      for (final uri in requests) {
        expect(uri.scheme, 'https');
        expect(uri.host, 'ws.audioscrobbler.com');
        expect(uri.queryParameters['method'], 'user.gettopartists');
        expect(uri.queryParameters['user'], 'some_one');
        expect(uri.queryParameters['period'], 'overall');
        expect(uri.queryParameters['format'], 'json');
        expect(uri.queryParameters.containsKey('api_sig'), isFalse);
        expect(uri.queryParameters.containsKey('sk'), isFalse);
      }
    });

    test('stops at the last page', () async {
      var calls = 0;
      final client = _client((request) async {
        calls++;
        return _json(_artistsPage(1, 1, 3));
      });
      expect((await client.topArtists('someone')).length, 3);
      expect(calls, 1);
    });

    test('top tracks, a single item as an object, bad items skipped', () async {
      final client = _client(
        (request) async => _json({
          'toptracks': {
            'track': [
              {
                'name': 'Hello',
                'playcount': '42',
                'artist': {'name': 'Adele'},
              },
              {
                'name': '',
                'artist': {'name': 'X'},
              },
              {'name': 'No artist'},
              {
                'name': 'Bad count',
                'playcount': '-3',
                'artist': {'name': 'Y'},
              },
              'garbage',
            ],
            '@attr': {'totalPages': '1'},
          },
        }),
      );
      final tracks = await client.topTracks(
        'someone',
        period: LastFmPeriod.year,
      );
      expect(tracks.length, 2);
      expect(tracks[0].title, 'Hello');
      expect(tracks[0].artist, 'Adele');
      expect(tracks[0].plays, 42);
      expect(tracks[1].plays, 0);

      final single = _client(
        (request) async => _json({
          'lovedtracks': {
            'track': {
              'name': 'Only one',
              'artist': {'name': 'Solo', 'url': 'https://x'},
              'date': {'uts': '1700000000', '#text': '...'},
            },
            '@attr': {'totalPages': '1'},
          },
        }),
      );
      final loved = await single.lovedTracks('someone');
      expect(loved.single.title, 'Only one');
      expect(loved.single.lovedAt, isNotNull);
    });

    test('errors: unknown user, refused key, rate limit retried', () async {
      final unknown = _client(
        (request) async =>
            _json({'error': 6, 'message': 'User not found'}, 404),
      );
      await expectLater(
        unknown.topArtists('someone'),
        throwsA(
          isA<LastFmImportException>().having(
            (e) => e.failure,
            'failure',
            LastFmImportFailure.user,
          ),
        ),
      );

      final key = _client(
        (request) async => _json({'error': 10, 'message': 'Invalid API key'}),
      );
      await expectLater(
        key.topArtists('someone'),
        throwsA(
          isA<LastFmImportException>().having(
            (e) => e.failure,
            'failure',
            LastFmImportFailure.key,
          ),
        ),
      );

      var calls = 0;
      final waits = <Duration>[];
      final limited = _client((request) async {
        calls++;
        if (calls < 3) return _json({'error': 29, 'message': 'Rate limit'});
        return _json(_artistsPage(1, 1, 1));
      }, waits: waits);
      expect((await limited.topArtists('someone')).length, 1);
      expect(calls, 3);
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);

      final always = _client(
        (request) async => http.Response('', 429),
        waits: [],
      );
      await expectLater(
        always.topArtists('someone'),
        throwsA(
          isA<LastFmImportException>().having(
            (e) => e.failure,
            'failure',
            LastFmImportFailure.rate,
          ),
        ),
      );
    });

    test('never sends a bad name or key, and stops when cancelled', () async {
      var calls = 0;
      final client = _client((request) async {
        calls++;
        return _json(_artistsPage(1, 1, 1));
      });
      await expectLater(
        client.topArtists('bad name/../'),
        throwsA(isA<LastFmImportException>()),
      );
      await expectLater(
        LastFmImportClient(
          apiKey: 'short',
          client: MockClient((_) async => _json({})),
        ).topArtists('someone'),
        throwsA(isA<LastFmImportException>()),
      );
      await expectLater(
        client.topArtists('someone', cancelled: () => true),
        throwsA(
          isA<LastFmImportException>().having(
            (e) => e.failure,
            'failure',
            LastFmImportFailure.cancelled,
          ),
        ),
      );
      expect(calls, 0);
    });

    test('a broken or huge answer is an error, not a crash', () async {
      final broken = _client((request) async => http.Response('<html>', 200));
      await expectLater(
        broken.topArtists('someone'),
        throwsA(isA<LastFmImportException>()),
      );
      final huge = LastFmImportClient(
        apiKey: _key,
        maxResponseBytes: 10,
        gap: Duration.zero,
        client: MockClient((_) async => _json(_artistsPage(1, 1, 5))),
      );
      await expectLater(
        huge.topArtists('someone'),
        throwsA(isA<LastFmImportException>()),
      );
    });

    test('user names', () {
      expect(cleanLastFmUser('  RJ '), 'RJ');
      expect(cleanLastFmUser('a'), isNull);
      expect(cleanLastFmUser('1abc'), isNull);
      expect(cleanLastFmUser('ab cd'), isNull);
      expect(cleanLastFmUser('abc&method=x'), isNull);
    });
  });

  group('taste mapping', () {
    final now = DateTime(2026, 12, 10);
    ImportedTaste taste({DateTime? at}) => ImportedTaste(
      source: 'lastfm',
      user: 'someone',
      at: at ?? now,
      artists: [
        for (var i = 0; i < 200; i++) ImportedArtist('Artist $i', plays: 10),
      ],
      tracks: const [
        ImportedSong('Hello', 'Adele', plays: 50),
        ImportedSong('Hello', 'Adele', plays: 50),
      ],
      loved: const [ImportedSong('Hello (Official Video)', 'Adele - Topic')],
    );

    test('ranks, caps and matches songs by title and artist', () {
      final weights = importedWeights(taste(), now);
      final first = weights.artists[artistKey('Artist 0')]!;
      final fortieth = weights.artists[artistKey('Artist 40')]!;
      final last = weights.artists[artistKey('Artist 199')]!;
      expect(first, closeTo(2.8, 0.01));
      expect(fortieth, closeTo(1.55, 0.01));
      expect(last, lessThan(0.5));
      expect(weights.artists[artistKey('Adele')]!, lessThanOrEqualTo(3));
      final hello = weights.songs[songMatchKey('hello', 'ADELE')]!;
      expect(hello, maxImportedSongScore);
      expect(
        songMatchKey('Hello (Official Video)', 'Adele - Topic'),
        songMatchKey('Hello', 'Adele'),
      );
    });

    test('fades with the import age', () {
      final old = importedWeights(
        taste(at: now.subtract(importedHalfLife)),
        now,
      );
      expect(old.artists[artistKey('Artist 0')]!, closeTo(1.4, 0.01));
      expect(importedWeights(null, now).isEmpty, isTrue);
    });

    test('real listening outweighs the import over time', () {
      final weights = importedWeights(taste(), now);
      final imported = TasteProfile.build(
        const [],
        now: now,
        imported: weights,
      );
      final song = {'ytid': 'abcdefghijk', 'title': 'Hello', 'artist': 'Adele'};
      final other = {'ytid': 'zzzzzzzzzzz', 'title': 'Song', 'artist': 'New'};
      expect(imported.isFamiliar(song), isTrue);
      expect(imported.affinity(song), greaterThan(imported.affinity(other)));

      // A month of listening to "New", three times a week.
      final plays = [
        for (var d = 30; d > 0; d -= 2)
          TasteEvent.play(
            other,
            at: now.subtract(Duration(days: d)),
            listened: const Duration(minutes: 3),
            duration: const Duration(minutes: 3),
            end: PlayEnd.natural,
          ),
      ];
      final later = TasteProfile.build(
        plays,
        now: now,
        imported: importedWeights(taste(), now),
      );
      expect(
        later.artistScore(artistKey('New')),
        greaterThan(later.artistScore(artistKey('Artist 0'))),
      );
    });

    test('stored with the signals, removable, round trip', () {
      final store = TasteStore()..setImported(taste());
      expect(store.imported!.artists.length, 200);
      final back = ImportedTaste.fromJson(store.imported!.toJson())!;
      expect(back.user, 'someone');
      expect(back.loved.single.artist, 'Adele - Topic');
      expect(ImportedTaste.fromJson({'s': 1}), isNull);
      final version = store.version;
      store.removeImported();
      expect(store.imported, isNull);
      expect(store.version, greaterThan(version));
    });
  });
}
