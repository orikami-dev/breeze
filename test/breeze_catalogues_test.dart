// Free music catalogues (Audius, Jamendo): parsers with answers shaped
// like the APIs' documented examples, gated tracks left out, request
// addresses (app_name, client_id), stream addresses of saved songs, cache,
// and Jamendo hidden without a client id; the user's own client id
// (« Chacun entre ses clés »): its format, its check and its requests.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show ondeaBackupBoxes, registerOndeaBackupBox;
import 'package:musify/ongaku/catalogues/audius_client.dart';
import 'package:musify/ongaku/catalogues/catalogue_cache.dart';
import 'package:musify/ongaku/catalogues/catalogue_http.dart';
import 'package:musify/ongaku/catalogues/catalogue_keys.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/catalogue_sources.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/catalogues/jamendo_client.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/ongaku/widgets/ongaku_key_editor.dart' show maskApiKey;

Map<String, Object?> audiusTrack(
  String id, {
  String title = 'Night Drive',
  Map<String, Object?> extra = const {},
}) => {
  'artwork': {
    '150x150': 'https://creatornode.audius.co/content/$id/150x150.jpg',
    '480x480': 'https://creatornode.audius.co/content/$id/480x480.jpg',
    '1000x1000': 'https://creatornode.audius.co/content/$id/1000x1000.jpg',
  },
  'description': 'Synthwave',
  'genre': 'Electronic',
  'id': id,
  'mood': 'Energizing',
  'release_date': '2024-05-01',
  'repost_count': 12,
  'favorite_count': 40,
  'tags': 'synthwave',
  'title': title,
  'user': {
    'id': 'nlGNe',
    'handle': 'neonhorizon',
    'name': 'Neon Horizon',
    'is_verified': true,
    'profile_picture': {
      '150x150': 'https://creatornode.audius.co/content/u/150x150.jpg',
      '480x480': 'https://creatornode.audius.co/content/u/480x480.jpg',
      '1000x1000': 'https://creatornode.audius.co/content/u/1000x1000.jpg',
    },
  },
  'duration': 214,
  'play_count': 1520,
  'permalink': '/neonhorizon/night-drive-$id',
  'is_streamable': true,
  'is_stream_gated': false,
  'stream_conditions': null,
  'access': {'stream': true, 'download': false},
  ...extra,
};

final _audiusTracksAnswer = {
  'data': [
    audiusTrack('D7KyD'),
    // Purchase gated (USDC): never shown.
    audiusTrack(
      'Premium1',
      title: 'Premium Track',
      extra: {
        'is_stream_gated': true,
        'stream_conditions': {
          'usdc_purchase': {'price': 199, 'splits': []},
        },
        'access': {'stream': false, 'download': false},
      },
    ),
    // Gated by a follow, flag missing: the conditions alone hide it.
    audiusTrack(
      'Follow1',
      title: 'Follow Gated',
      extra: {
        'stream_conditions': {'follow_user_id': 1},
      },
    ),
    // Locked to other apps' API keys.
    audiusTrack(
      'Keyed1',
      title: 'Keyed',
      extra: {
        'allowed_api_keys': ['0xabc'],
      },
    ),
    audiusTrack('Gone1', title: 'Deleted', extra: {'is_delete': true}),
    // Bad fields: plain-http artwork dropped, id with a slash refused.
    audiusTrack(
      'Xy9_2',
      title: 'Second\u202E Song',
      extra: {
        'artwork': {'150x150': 'http://insecure.example/a.jpg'},
      },
    ),
    {'id': '../etc', 'title': 'Bad id'},
    'not a map',
    audiusTrack('D7KyD'),
  ],
};

final _jamendoTracksAnswer = {
  'headers': {
    'status': 'success',
    'code': 0,
    'error_message': '',
    'warnings': '',
    'results_count': 2,
  },
  'results': [
    {
      'id': '1532771',
      'name': 'Morning Light',
      'duration': 183,
      'artist_id': '7908',
      'artist_name': 'Sunny Fields',
      'artist_idstr': 'sunny-fields',
      'album_name': 'Seasons',
      'album_id': '145774',
      'license_ccurl': 'https://creativecommons.org/licenses/by-nc-sa/3.0/',
      'position': 2,
      'releasedate': '2018-03-21',
      'album_image':
          'https://usercontent.jamendo.com?type=album&id=145774&width=300',
      'audio': 'https://prod-1.storage.jamendo.com/?trackid=1532771&format=mp32&from=app-test',
      'audiodownload':
          'https://prod-1.storage.jamendo.com/download/track/1532771/mp32/',
      'prourl': '',
      'shorturl': 'https://jamen.do/t/1532771',
      'shareurl': 'https://www.jamendo.com/track/1532771',
      'audiodownload_allowed': true,
      'image': 'https://usercontent.jamendo.com?type=album&id=145774&width=300&trackid=1532771',
    },
    {
      'id': '1532770',
      'name': 'Opening',
      'duration': 95,
      'artist_id': '7908',
      'artist_name': 'Sunny Fields',
      'album_name': 'Seasons',
      'album_id': '145774',
      'position': 1,
      // Old plain-http addresses of Jamendo are upgraded.
      'audio': 'http://prod-1.storage.jamendo.com/?trackid=1532770&format=mp32',
      'shareurl': 'https://www.jamendo.com/track/1532770',
      'image': 'https://evil.example.com/cover.jpg',
    },
    // No audio: cannot play, left out.
    {'id': '99', 'name': 'Silent', 'audio': ''},
  ],
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  group('Audius', () {
    test('parser keeps streamable tracks only, fields checked', () {
      final tracks = parseAudiusTracks(_audiusTracksAnswer);
      expect(tracks.map((t) => t.id), ['D7KyD', 'Xy9_2']);
      final first = tracks.first;
      expect(first.title, 'Night Drive');
      expect(first.artist, 'Neon Horizon');
      expect(first.artistId, 'nlGNe');
      expect(first.duration, 214);
      expect(first.image, contains('480x480'));
      expect(first.smallImage, contains('150x150'));
      expect(first.largeImage, contains('1000x1000'));
      expect(first.pageUrl, 'https://audius.co/neonhorizon/night-drive-D7KyD');
      expect(tracks[1].title, 'Second Song');
      expect(tracks[1].image, isNull);
    });

    test('a track becomes a Musify song with a src:audius id', () {
      final song = parseAudiusTracks(_audiusTracksAnswer).first.toSong();
      expect(song['ytid'], 'src:audius:D7KyD');
      expect(song['id'], 'src:audius:D7KyD');
      expect(song['source'], 'audius');
      expect(song['title'], 'Night Drive');
      expect(song['artist'], 'Neon Horizon');
      expect(song['duration'], 214);
      expect(song['highResImage'], contains('1000x1000'));
      expect(song['lowResImage'], contains('150x150'));
      expect(song['isLive'], isFalse);
      expect(isNotYoutubeSongId(song['ytid']), isTrue);
    });

    test('gate checks', () {
      expect(audiusIsGated(audiusTrack('a')), isFalse);
      expect(audiusIsGated({'is_stream_gated': true}), isTrue);
      expect(
        audiusIsGated({
          'stream_conditions': {'nft_collection': {}},
        }),
        isTrue,
      );
      expect(
        audiusIsGated({
          'access': {'stream': false},
        }),
        isTrue,
      );
      expect(audiusIsGated({'is_streamable': false}), isTrue);
      expect(audiusIsGated({'stream_conditions': <String, Object>{}}), isFalse);
      expect(
        audiusIsGated({
          'access_authorities': ['0x1'],
        }),
        isTrue,
      );
    });

    test('artists and playlists', () {
      final artists = parseAudiusArtists({
        'data': [
          {
            'id': 'nlGNe',
            'handle': 'neonhorizon',
            'name': 'Neon Horizon',
            'track_count': 12,
            'profile_picture': {
              '480x480': 'https://creatornode.audius.co/u/480x480.jpg',
            },
          },
          {'id': 'x1', 'name': 'Gone', 'is_deactivated': true},
        ],
      });
      expect(artists, hasLength(1));
      expect(artists.first.kind, CatalogueCollectionKind.artist);
      expect(artists.first.pageUrl, 'https://audius.co/neonhorizon');
      expect(artists.first.trackCount, 12);

      final playlists = parseAudiusPlaylists({
        'data': [
          {
            'id': 'DOPRl',
            'playlist_name': 'Late Night',
            'is_album': false,
            'track_count': 8,
            'permalink': '/neonhorizon/playlist/late-night-1',
            'user': {'name': 'Neon Horizon'},
            'artwork': {'480x480': 'https://creatornode.audius.co/p.jpg'},
            'is_stream_gated': false,
          },
          {
            'id': 'AlB1',
            'playlist_name': 'First EP',
            'is_album': true,
            'track_count': 4,
            'user': {'name': 'Neon Horizon'},
          },
          {
            'id': 'Paid',
            'playlist_name': 'Premium album',
            'is_album': true,
            'track_count': 4,
            'is_stream_gated': true,
            'stream_conditions': {
              'usdc_purchase': {'price': 500},
            },
          },
          {'id': 'Empty', 'playlist_name': 'Empty', 'track_count': 0},
          {'id': 'Priv', 'playlist_name': 'Private', 'is_private': true},
        ],
      });
      expect(playlists.map((p) => p.id), ['DOPRl', 'AlB1']);
      expect(playlists[0].kind, CatalogueCollectionKind.playlist);
      expect(playlists[1].kind, CatalogueCollectionKind.album);
      expect(playlists[0].subtitle, 'Neon Horizon');
      expect(
        playlists[0].pageUrl,
        'https://audius.co/neonhorizon/playlist/late-night-1',
      );
    });

    test('requests carry app_name, https only, optional api key', () {
      final uri = audiusUri('tracks/trending', {'time': 'week'});
      expect(uri.scheme, 'https');
      expect(uri.host, 'api.audius.co');
      expect(uri.path, '/v1/tracks/trending');
      expect(uri.queryParameters['app_name'], 'Breeze');
      expect(uri.queryParameters['time'], 'week');
      expect(uri.queryParameters.containsKey('api_key'), isFalse);
      expect(
        audiusUri('tracks/search', const {}, 'k1').queryParameters['api_key'],
        'k1',
      );
      expect(
        audiusStreamUrl('D7KyD'),
        'https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Breeze',
      );
    });

    test(
      'client: trending by genre, search, cache, stale when offline',
      () async {
        final asked = <Uri>[];
        var online = true;
        var now = DateTime(2026, 12, 8, 12);
        final client = AudiusClient(
          clock: () => now,
          cache: MemoryCatalogueCache(),
          client: MockClient((request) async {
            asked.add(request.url);
            if (!online) throw http.ClientException('offline');
            return switch (request.url.path) {
              '/v1/tracks/trending' ||
              '/v1/tracks/search' => _json(_audiusTracksAnswer),
              '/v1/users/search' => _json({'data': []}),
              '/v1/playlists/search' => _json({'data': 'oops'}),
              _ => _json({}, 404),
            };
          }),
        );

        final trending = await client.trending(genre: 'Electronic');
        expect(trending.map((t) => t.id), ['D7KyD', 'Xy9_2']);
        expect(asked.single.queryParameters['genre'], 'Electronic');
        expect(asked.single.queryParameters['app_name'], 'Breeze');

        // Fresh: no second request.
        await client.trending(genre: 'Electronic');
        expect(asked, hasLength(1));

        // Old and offline: the saved answer still shows.
        now = now.add(const Duration(days: 2));
        online = false;
        final stale = await client.trending(genre: 'Electronic');
        expect(stale, hasLength(2));
        expect(asked, hasLength(2));

        // Nothing saved and offline: an error the pages can show.
        await expectLater(
          client.trending(genre: 'Rock'),
          throwsA(isA<CatalogueException>()),
        );

        online = true;
        final found = await client.search('night drive');
        expect(found.tracks, hasLength(2));
        expect(found.artists, isEmpty);
        // A malformed answer of one kind leaves only that kind empty.
        expect(found.playlists, isEmpty);
      },
    );

    test('refuses too large and non-JSON answers', () async {
      final client = AudiusClient(
        client: MockClient(
          (request) async => http.Response('x' * (4 * 1024 * 1024), 200),
        ),
      );
      await expectLater(client.trending(), throwsA(isA<CatalogueException>()));
      final html = AudiusClient(
        client: MockClient((request) async => http.Response('<html>', 200)),
      );
      await expectLater(html.trending(), throwsA(isA<CatalogueException>()));
    });

    test('a saved Audius song streams from its id alone', () async {
      const source = AudiusSource();
      expect(
        await source.streamUrl('D7KyD'),
        'https://api.audius.co/v1/tracks/D7KyD/stream?app_name=Breeze',
      );
      expect(await source.streamUrl('../x'), isNull);
      registerOndeaSource(source);
      expect(
        await ondeaSourceStreamUrl('src:audius:D7KyD'),
        startsWith('https://api.audius.co/v1/tracks/D7KyD/stream'),
      );
    });
  });

  group('Jamendo', () {
    test('parser: audio required, Jamendo hosts only, http upgraded', () {
      final tracks = parseJamendoTracks(_jamendoTracksAnswer);
      expect(tracks.map((t) => t.id), ['1532771', '1532770']);
      final first = tracks.first;
      expect(first.title, 'Morning Light');
      expect(first.artist, 'Sunny Fields');
      expect(first.album, 'Seasons');
      expect(first.albumId, '145774');
      expect(first.position, 2);
      expect(first.pageUrl, 'https://www.jamendo.com/track/1532771');
      expect(first.license, startsWith('https://creativecommons.org/'));
      expect(first.image, startsWith('https://usercontent.jamendo.com'));
      // A picture on another host is dropped.
      expect(tracks[1].image, isNull);
      expect(
        jamendoAudioFromJson((_jamendoTracksAnswer['results']! as List)[1]),
        startsWith('https://prod-1.storage.jamendo.com/'),
      );
      final song = first.toSong();
      expect(song['ytid'], 'src:jamendo:1532771');
      expect(song['source'], 'jamendo');
      expect(song['sourceUrl'], 'https://www.jamendo.com/track/1532771');
    });

    test('an error header is an error, not an empty list', () {
      expect(
        () => parseJamendoTracks({
          'headers': {
            'status': 'failed',
            'code': 5,
            'error_message': 'Your credential is suspended',
          },
          'results': [],
        }),
        throwsA(isA<CatalogueException>()),
      );
    });

    test('albums and artists', () {
      final albums = parseJamendoAlbums({
        'headers': {'status': 'success', 'code': 0},
        'results': [
          {
            'id': '145774',
            'name': 'Seasons',
            'releasedate': '2018-03-21',
            'artist_id': '7908',
            'artist_name': 'Sunny Fields',
            'image': 'https://usercontent.jamendo.com?type=album&id=145774&width=300',
            'zip': 'https://prod-1.storage.jamendo.com/download/a145774/mp32/',
            'shareurl': 'https://www.jamendo.com/album/145774',
          },
        ],
      });
      expect(albums.single.kind, CatalogueCollectionKind.album);
      expect(albums.single.subtitle, 'Sunny Fields');
      expect(albums.single.pageUrl, 'https://www.jamendo.com/album/145774');

      final artists = parseJamendoArtists({
        'headers': {'status': 'success', 'code': 0},
        'results': [
          {
            'id': '7908',
            'name': 'Sunny Fields',
            'website': 'https://sunny.example',
            'joindate': '2010-01-01',
            'image': 'https://usercontent.jamendo.com?type=artist&id=7908',
            'shareurl': 'https://www.jamendo.com/artist/7908',
          },
        ],
      });
      expect(artists.single.kind, CatalogueCollectionKind.artist);
      expect(artists.single.subtitle, isNull);
    });

    test('requests carry client_id and json format', () {
      final uri = jamendoUri('tracks', {'search': 'rain'}, clientId: 'abc123');
      expect(
        uri.toString(),
        startsWith('https://api.jamendo.com/v3.0/tracks/'),
      );
      expect(uri.queryParameters['client_id'], 'abc123');
      expect(uri.queryParameters['format'], 'json');
      expect(uri.queryParameters['search'], 'rain');
    });

    test('client: album tracks in album order, popular, search', () async {
      final asked = <Uri>[];
      final client = JamendoClient(
        clientId: 'abc123',
        client: MockClient((request) async {
          asked.add(request.url);
          return switch (request.url.path) {
            '/v3.0/tracks/' => _json(_jamendoTracksAnswer),
            _ => _json({
              'headers': {'status': 'success', 'code': 0},
              'results': [],
            }),
          };
        }),
      );
      final album = await client.albumTracks('145774');
      expect(album.map((t) => t.position), [1, 2]);
      expect(asked.last.queryParameters['album_id'], '145774');
      expect(asked.last.queryParameters['audioformat'], 'mp32');
      expect(asked.last.queryParameters['client_id'], 'abc123');

      await client.popularTracks();
      expect(asked.last.queryParameters['order'], 'popularity_week');

      final found = await client.search('morning');
      expect(found.tracks, hasLength(2));
      expect(asked.map((u) => u.path), contains('/v3.0/albums/'));
      expect(asked.map((u) => u.path), contains('/v3.0/artists/'));
    });

    test('without a client id: no request at all', () async {
      var requests = 0;
      final client = JamendoClient(
        client: MockClient((request) async {
          requests++;
          return _json({});
        }),
      );
      expect(client.configured, isFalse);
      expect((await client.search('rain')).isEmpty, isTrue);
      await expectLater(
        client.popularTracks(),
        throwsA(isA<CatalogueException>()),
      );
      expect(await client.trackAudio('1532771'), isNull);
      final source = JamendoSource(jamendoClient: client);
      expect(await source.streamUrl('1532771'), isNull);
      expect(requests, 0);
    });

    test(
      'stream address looked up once, kept a day, old one offline',
      () async {
        var requests = 0;
        var online = true;
        var now = DateTime(2026, 12, 8);
        final cache = MemoryCatalogueCache();
        final client = JamendoClient(
          clientId: 'abc123',
          cache: cache,
          client: MockClient((request) async {
            requests++;
            if (!online) throw http.ClientException('offline');
            expect(request.url.queryParameters['id'], '1532771');
            return _json({
              'headers': {'status': 'success', 'code': 0},
              'results': [(_jamendoTracksAnswer['results']! as List).first],
            });
          }),
        );
        final source = JamendoSource(jamendoClient: client, clock: () => now);
        final url = await source.streamUrl('1532771');
        expect(url, startsWith('https://prod-1.storage.jamendo.com/'));
        expect(await source.streamUrl('1532771'), url);
        expect(requests, 1);

        now = now.add(const Duration(days: 2));
        online = false;
        expect(await source.streamUrl('1532771'), url);
        expect(requests, 2);
        expect(await source.streamUrl('bad/id'), isNull);
      },
    );
  });

  group('settings and search', () {
    tearDown(FreeMusicSettings.reset);

    test('Jamendo is hidden without a client id, Audius on by default', () {
      CatalogueKeys.jamendoUserId.value = null;
      expect(FreeMusicSettings.offered, [FreeCatalogue.audius]);
      expect(FreeMusicSettings.enabled, [FreeCatalogue.audius]);
      CatalogueKeys.jamendoUserId.value = 'abc12345';
      expect(FreeMusicSettings.offered, FreeCatalogue.values);
      expect(FreeMusicSettings.enabled, FreeCatalogue.values);
    });

    test('search asks only the catalogues switched on', () async {
      CatalogueKeys.jamendoUserId.value = null;
      final asked = <String>[];
      final music = FreeMusic(
        audiusClient: AudiusClient(
          client: MockClient((request) async {
            asked.add(request.url.host);
            return request.url.path == '/v1/tracks/search'
                ? _json(_audiusTracksAnswer)
                : _json({'data': []});
          }),
        ),
        jamendoClient: JamendoClient(
          clientId: 'abc123',
          client: MockClient((request) async {
            asked.add(request.url.host);
            return _json(_jamendoTracksAnswer);
          }),
        ),
      );
      final found = await music.search('night');
      expect(found.tracks, hasLength(2));
      expect(asked.toSet(), {'api.audius.co'});

      await FreeMusicSettings.setEnabled(FreeCatalogue.audius, false);
      expect((await music.search('night')).isEmpty, isTrue);

      CatalogueKeys.jamendoUserId.value = 'abc12345';
      asked.clear();
      final jamendo = await music.search('morning');
      expect(asked.toSet(), {'api.jamendo.com'});
      expect(jamendo.tracks.first.catalogue, FreeCatalogue.jamendo);
    });

    test('merge interleaves catalogues', () {
      CatalogueTrack t(FreeCatalogue c, String id) =>
          CatalogueTrack(catalogue: c, id: id, title: id, artist: '');
      final merged = CatalogueSearchResult.merge([
        CatalogueSearchResult(
          tracks: [
            t(FreeCatalogue.audius, 'a1'),
            t(FreeCatalogue.audius, 'a2'),
            t(FreeCatalogue.audius, 'a3'),
          ],
        ),
        CatalogueSearchResult(tracks: [t(FreeCatalogue.jamendo, 'j1')]),
      ]);
      expect(merged.tracks.map((t) => t.id), ['a1', 'j1', 'a2', 'a3']);
    });

    test('cache round trip keeps the checks', () {
      final track = parseAudiusTracks(_audiusTracksAnswer).first;
      final back = CatalogueTrack.fromJson(
        jsonDecode(jsonEncode(track.toJson())),
      )!;
      expect(back.toSong(), track.toSong());
      expect(
        CatalogueTrack.fromJson({
          'c': 'audius',
          'id': '1',
          'title': 'x',
          'image': 'file:///sdcard/x.jpg',
        })!.image,
        isNull,
      );
      expect(CatalogueTrack.fromJson({'c': 'youtube', 'id': '1'}), isNull);
    });
  });

  group('the user\'s own Jamendo client id', () {
    tearDown(FreeMusicSettings.reset);

    test('format: trimmed, letters and digits, 6 to 40', () {
      expect(cleanJamendoClientId('  709fa152 '), '709fa152');
      expect(cleanJamendoClientId('ab'), isNull);
      expect(cleanJamendoClientId('709fa152&x=1'), isNull);
      expect(cleanJamendoClientId('a' * 41), isNull);
      expect(cleanJamendoClientId(''), isNull);
    });

    test('masked: never in full', () {
      expect(maskApiKey('709fa152'), '•••• 52');
      expect(maskApiKey('0123456789abcdef0123456789abcdef'), '•••• cdef');
      expect(maskApiKey('abc'), '••••');
    });

    test('the shared client reads the saved id at each request', () async {
      final asked = <Uri>[];
      final client = JamendoClient(
        client: MockClient((request) async {
          asked.add(request.url);
          return _json(_jamendoTracksAnswer);
        }),
      );
      expect(client.configured, isFalse);
      CatalogueKeys.jamendoUserId.value = 'cafe1234';
      expect(client.configured, isTrue);
      await client.popularTracks();
      expect(asked.single.queryParameters['client_id'], 'cafe1234');
      expect(FreeMusicSettings.offered, contains(FreeCatalogue.jamendo));

      CatalogueKeys.jamendoUserId.value = null;
      expect(client.configured, isFalse);
      expect(FreeMusicSettings.offered, [FreeCatalogue.audius]);
      final source = JamendoSource(jamendoClient: client);
      expect(await source.streamUrl('1532771'), isNull);
      expect(asked, hasLength(1));
    });

    test('changes tells the listeners when the id comes and goes', () {
      var calls = 0;
      final changes = FreeMusicSettings.changes;
      void listener() => calls++;
      changes.addListener(listener);
      CatalogueKeys.jamendoUserId.value = 'cafe1234';
      CatalogueKeys.jamendoUserId.value = null;
      changes.removeListener(listener);
      expect(calls, 2);
    });

    test(
      'check: one track asked with the id; refused, busy, offline',
      () async {
        final asked = <Uri>[];
        var answer = _json(_jamendoTracksAnswer);
        Object? fail;
        final client = JamendoClient(
          client: MockClient((request) async {
            asked.add(request.url);
            if (fail != null) throw fail;
            return answer;
          }),
        );
        expect(await client.checkClientId(' cafe1234 '), JamendoIdCheck.ok);
        expect(asked.single.path, '/v3.0/tracks/');
        expect(asked.single.queryParameters['limit'], '1');
        expect(asked.single.queryParameters['client_id'], 'cafe1234');

        expect(await client.checkClientId('no'), JamendoIdCheck.invalid);
        expect(asked, hasLength(1));

        Map<String, Object?> failed(int code) => {
          'headers': {'status': 'failed', 'code': code, 'error_message': 'x'},
          'results': [],
        };
        answer = _json(failed(5));
        expect(await client.checkClientId('deadbeef'), JamendoIdCheck.refused);
        answer = _json(failed(11));
        expect(await client.checkClientId('deadbeef'), JamendoIdCheck.refused);
        answer = _json(failed(6));
        expect(await client.checkClientId('cafe1234'), JamendoIdCheck.busy);
        answer = _json({'error': 'nope'}, 401);
        expect(await client.checkClientId('deadbeef'), JamendoIdCheck.refused);
        answer = _json('not a map');
        expect(await client.checkClientId('cafe1234'), JamendoIdCheck.network);
        fail = http.ClientException('offline');
        expect(await client.checkClientId('cafe1234'), JamendoIdCheck.network);
        // Nothing of it was kept.
        expect(CatalogueKeys.jamendoUserId.value, isNull);
      },
    );

    test('kept out of every backup', () {
      // The app's own backup file: never userNoBackup.
      expect(ondeaBackupBoxes, isNot(contains(CatalogueKeys.boxName)));
      expect(
        () => registerOndeaBackupBox(CatalogueKeys.boxName.toLowerCase()),
        throwsArgumentError,
      );
      // Android's cloud backup and device transfer: Hive's file of the box
      // (Hive lower-cases box names) is excluded.
      for (final name in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        final xml = File('android/app/src/main/res/xml/$name')
            .readAsStringSync();
        expect(
          xml,
          contains('path="app_flutter/Musify/usernobackup.hive"'),
          reason: name,
        );
      }
      expect(
        RegExp('usernobackup.hive').allMatches(
          File('android/app/src/main/res/xml/data_extraction_rules.xml')
              .readAsStringSync(),
        ),
        hasLength(2),
      );
    });
  });
}
