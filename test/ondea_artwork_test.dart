import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/storage/artwork/artwork_urls.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart';
import 'package:musify/ongaku/storage/artwork/ondea_artwork.dart';

void main() {
  group('missing artwork', () {
    test('a YouTube song stands in with its own clip', () {
      expect(ondeaSongOwnVideoId({'ytid': 'dQw4w9WgXcQ'}), 'dQw4w9WgXcQ');
      expect(
        ondeaSongOwnVideoId({'ytid': 'dQw4w9WgXcQ', 'isLocal': true}),
        isNull,
      );
      expect(ondeaSongOwnVideoId({'ytid': 'local-12'}), isNull);
      expect(ondeaSongOwnVideoId({}), isNull);
    });

    test('an empty address becomes the clip thumbnail', () {
      final song = {'ytid': 'dQw4w9WgXcQ', 'title': 'T', 'artist': 'A'};
      for (final empty in ['', 'null']) {
        expect(
          ondeaArtUri(song, Uri.parse(empty)).toString(),
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
        );
      }
    });
  });

  group('YouTube thumbnails', () {
    test('video id from thumbnail addresses', () {
      expect(
        youtubeVideoIdFromImage(
          'https://img.youtube.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
        ),
        'dQw4w9WgXcQ',
      );
      expect(
        youtubeVideoIdFromImage(
          'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg?sqp=abc',
        ),
        'dQw4w9WgXcQ',
      );
      expect(
        youtubeVideoIdFromImage(
          'https://i3.ytimg.com/vi_webp/dQw4w9WgXcQ/sddefault.webp',
        ),
        'dQw4w9WgXcQ',
      );
    });

    test('album art and other hosts are not clips', () {
      expect(
        isYoutubeVideoThumbnail(
          'https://lh3.googleusercontent.com/abc=w60-h60-l90-rj',
        ),
        isFalse,
      );
      expect(
        isYoutubeVideoThumbnail('https://evil.com/vi/dQw4w9WgXcQ/a.jpg'),
        isFalse,
      );
      expect(isYoutubeVideoThumbnail('/data/artworks/x.jpg'), isFalse);
      expect(isYoutubeVideoThumbnail(null), isFalse);
      expect(
        isYoutubeVideoThumbnail('https://i.ytimg.com/vi/short/hq.jpg'),
        isFalse,
      );
    });

    test('best resolution first, light ones on data saver', () {
      expect(youtubeThumbnailOrder(), [
        YoutubeThumbnail.maxres,
        YoutubeThumbnail.sd,
        YoutubeThumbnail.hq,
      ]);
      expect(youtubeThumbnailOrder(lowData: true).first, YoutubeThumbnail.mq);
      expect(
        YoutubeThumbnail.maxres.urlFor('dQw4w9WgXcQ'),
        'https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      );
    });

    test('letterboxed 4:3 pictures zoom past their black bands', () {
      expect(YoutubeThumbnail.maxres.squareCropScale, 1);
      expect(YoutubeThumbnail.mq.squareCropScale, 1);
      // 480×360 with a 480×270 frame: the square crop is 270 px high.
      expect(YoutubeThumbnail.hq.squareCropScale, closeTo(360 / 270, 1e-9));
      expect(YoutubeThumbnail.sd.squareCropScale, closeTo(480 / 360, 1e-9));
    });

    test('song helpers', () {
      final clip = {
        'ytid': 'dQw4w9WgXcQ',
        'highResImage':
            'https://img.youtube.com/vi/dQw4w9WgXcQ/maxresdefault.jpg',
      };
      expect(songVideoId(clip), 'dQw4w9WgXcQ');
      expect(
        songVideoId({
          'ytid': 'dQw4w9WgXcQ',
          'image': 'https://lh3.googleusercontent.com/x=w120-h120',
        }),
        isNull,
      );
      expect(songArtworkUrl({'highResImage': '', 'image': 'a'}), 'a');
      expect(songArtworkUrl({'highResImage': 'null'}), isNull);
    });
  });

  group('resizing on the server', () {
    test('YouTube Music artwork', () {
      expect(
        resizeGoogleArtwork(
          'https://lh3.googleusercontent.com/abc=w60-h60-l90-rj',
          544,
        ),
        'https://lh3.googleusercontent.com/abc=w544-h544-l90-rj',
      );
      expect(
        resizeGoogleArtwork('https://yt3.ggpht.com/abc=s88-c-k', 128),
        'https://yt3.ggpht.com/abc=w128-h128-l90-rj',
      );
      expect(
        resizeGoogleArtwork('https://example.com/abc=w60-h60', 128),
        'https://example.com/abc=w60-h60',
      );
    });

    test('Apple artwork', () {
      expect(
        resizeAppleArtwork(
          'https://is1-ssl.mzstatic.com/image/thumb/a/b/100x100bb.jpg',
          600,
        ),
        'https://is1-ssl.mzstatic.com/image/thumb/a/b/600x600bb.jpg',
      );
    });

    test('decode size follows the screen, in steps', () {
      expect(decodePixels(48, 3), 192);
      expect(decodePixels(50, 3), 192);
      expect(decodePixels(56, 2.75), 192);
      expect(decodePixels(300, 3), 960);
      expect(decodePixels(2000, 3), 2048);
      expect(decodePixels(0, 3), 256);
      expect(decodePixels(double.infinity, 3), 256);
    });
  });

  group('strict matching', () {
    test('same song, other spellings', () {
      expect(
        coverMatches(
          wantArtist: 'Beyonce',
          wantTitle: 'Halo (Official Video)',
          gotArtist: 'Beyoncé',
          gotTitle: 'Halo',
        ),
        isTrue,
      );
      expect(
        coverMatches(
          wantArtist: 'Daft Punk',
          wantTitle: 'Get Lucky ft. Pharrell Williams',
          gotArtist: 'Daft Punk',
          gotTitle: 'Get Lucky (feat. Pharrell Williams & Nile Rodgers)',
        ),
        isTrue,
      );
      expect(
        coverMatches(
          wantArtist: 'The Beatles - Topic',
          wantTitle: 'Hey Jude',
          gotArtist: 'The Beatles',
          gotTitle: 'Hey Jude (Remastered 2015)',
        ),
        isTrue,
      );
      expect(
        coverMatches(
          wantArtist: 'Daft Punk',
          wantTitle: 'Get Lucky',
          gotArtist: 'Daft Punk, Pharrell Williams & Nile Rodgers',
          gotTitle: 'Get Lucky',
        ),
        isTrue,
      );
    });

    test('other songs, other artists, other versions', () {
      expect(
        coverMatches(
          wantArtist: 'Adele',
          wantTitle: 'Hello',
          gotArtist: 'Lionel Richie',
          gotTitle: 'Hello',
        ),
        isFalse,
      );
      expect(
        coverMatches(
          wantArtist: 'Adele',
          wantTitle: 'Hello',
          gotArtist: 'Adele',
          gotTitle: 'Hello (Live at the NRJ Awards)',
        ),
        isFalse,
      );
      expect(
        coverMatches(
          wantArtist: 'Adele',
          wantTitle: 'Hello',
          gotArtist: 'Adele',
          gotTitle: 'Hello Goodbye',
        ),
        isFalse,
      );
      expect(
        coverMatches(
          wantArtist: 'Adele',
          wantTitle: 'Hello',
          gotArtist: 'Adele Tribute Band',
          gotTitle: 'Hello',
        ),
        isFalse,
      );
      expect(
        coverMatches(
          wantArtist: 'Dua Lipa',
          wantTitle: 'Levitating',
          gotArtist: 'Dua Lipa',
          gotTitle: 'Levitating (Remix)',
        ),
        isFalse,
      );
    });
  });

  group('lookup', () {
    final itunesHit = {
      'resultCount': 3,
      'results': [
        {
          'artistName': 'Adele Tribute Band',
          'trackName': 'Hello',
          'artworkUrl100':
              'https://is1-ssl.mzstatic.com/image/thumb/wrong/100x100bb.jpg',
        },
        {
          'artistName': 'Adele',
          'trackName': 'Hello',
          'collectionArtistName': 'Various Artists',
          'artworkUrl100':
              'https://is1-ssl.mzstatic.com/image/thumb/compil/100x100bb.jpg',
        },
        {
          'artistName': 'Adele',
          'trackName': 'Hello',
          'artworkUrl100':
              'https://is1-ssl.mzstatic.com/image/thumb/25/100x100bb.jpg',
        },
      ],
    };

    CoverLookup lookup(
      MockClient client, {
      MemoryCoverLookupStore? store,
      DateTime Function()? now,
    }) => CoverLookup(
      client: client,
      store: store,
      itunesLimiter: PoliteRateLimiter(Duration.zero),
      musicBrainzLimiter: PoliteRateLimiter(Duration.zero),
      now: now,
    );

    test('iTunes: strict match, album before compilation, 600 px', () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        requests.add(request.url);
        return http.Response(jsonEncode(itunesHit), 200);
      });
      final store = MemoryCoverLookupStore();
      final url = await lookup(
        client,
        store: store,
      ).find('AdeleVEVO', 'Adele - Hello (Official Music Video)');
      expect(url, 'https://is1-ssl.mzstatic.com/image/thumb/25/600x600bb.jpg');
      expect(requests.single.host, 'itunes.apple.com');
      expect(requests.single.scheme, 'https');
      expect(requests.single.queryParameters['term'], 'Adele Hello');
      expect(store.values.values.single.source, 'itunes');
    });

    test('MusicBrainz and Cover Art Archive as fallback', () async {
      final requests = <http.BaseRequest>[];
      const group = '11111111-2222-3333-4444-555555555555';
      final client = MockClient((request) async {
        requests.add(request);
        switch (request.url.host) {
          case 'itunes.apple.com':
            return http.Response(jsonEncode({'results': []}), 200);
          case 'musicbrainz.org':
            return http.Response(
              jsonEncode({
                'recordings': [
                  {
                    'title': 'Tu me manques',
                    'artist-credit': [
                      {'name': 'Someone Else'},
                    ],
                    'releases': [
                      {
                        'status': 'Official',
                        'release-group': {
                          'id': '99999999-2222-3333-4444-555555555555',
                        },
                      },
                    ],
                  },
                  {
                    'title': 'Tu me manques',
                    'artist-credit': [
                      {'name': 'Artiste'},
                    ],
                    'releases': [
                      {
                        'status': 'Bootleg',
                        'release-group': {'id': 'not-an-id'},
                      },
                      {
                        'status': 'Official',
                        'release-group': {'id': group, 'primary-type': 'Album'},
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          case 'coverartarchive.org':
            expect(request.url.path, '/release-group/$group');
            return http.Response(
              jsonEncode({
                'images': [
                  {
                    'front': false,
                    'thumbnails': {'500': 'http://coverartarchive.org/back'},
                  },
                  {
                    'front': true,
                    'image': 'http://coverartarchive.org/release/x/1.jpg',
                    'thumbnails': {
                      '500': 'http://coverartarchive.org/release/x/1-500.jpg',
                    },
                  },
                ],
              }),
              200,
            );
        }
        return http.Response('', 404);
      });
      final url = await lookup(client).find('Artiste', 'Tu me manques');
      expect(url, 'https://coverartarchive.org/release/x/1-500.jpg');
      final mb = requests.firstWhere((r) => r.url.host == 'musicbrainz.org');
      expect(mb.headers['User-Agent'], CoverLookup.userAgent);
      expect(
        mb.url.queryParameters['query'],
        'recording:"Tu me manques" AND artist:"Artiste"',
      );
    });

    test('a miss is cached, then looked up again once expired', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return request.url.host == 'itunes.apple.com'
            ? http.Response(jsonEncode({'results': []}), 200)
            : http.Response(jsonEncode({'recordings': []}), 200);
      });
      var now = DateTime(2026);
      final store = MemoryCoverLookupStore();
      final service = lookup(client, store: store, now: () => now);

      expect(await service.find('Nobody', 'Unknown Song'), isNull);
      expect(calls, 2);
      expect(await service.find('Nobody', 'Unknown Song'), isNull);
      expect(calls, 2, reason: 'cached miss');
      expect(service.cached('Nobody', 'Unknown Song')?.found, isFalse);

      now = now.add(const Duration(days: 15));
      expect(service.cached('Nobody', 'Unknown Song'), isNull);
      await service.find('Nobody', 'Unknown Song');
      expect(calls, 4);
    });

    test('server errors expire after an hour', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response('busy', 503);
      });
      var now = DateTime(2026);
      final store = MemoryCoverLookupStore();
      final service = lookup(client, store: store, now: () => now);
      expect(await service.find('Adele', 'Hello'), isNull);
      expect(store.values.values.single.source, 'error');
      await service.find('Adele', 'Hello');
      expect(calls, 2);
      now = now.add(const Duration(hours: 2));
      await service.find('Adele', 'Hello');
      expect(calls, 4);
    });

    test('a found cover is served from the cache', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return http.Response(jsonEncode(itunesHit), 200);
      });
      final service = lookup(client);
      await service.find('Adele', 'Hello');
      expect(await service.find('Adele', 'Hello (Lyrics)'), isNotNull);
      expect(calls, 1);
      expect(service.cached('Adele', 'Hello')?.found, isTrue);
    });

    test('concurrent lookups of one song share a request', () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return http.Response(jsonEncode(itunesHit), 200);
      });
      final service = lookup(client);
      final results = await Future.wait([
        service.find('Adele', 'Hello'),
        service.find('Adele', 'Hello'),
      ]);
      expect(results[0], results[1]);
      expect(calls, 1);
    });

    test('unsafe or malformed answers are ignored', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'itunes.apple.com') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'artistName': 'Adele',
                  'trackName': 'Hello',
                  'artworkUrl100':
                      'http://is1-ssl.mzstatic.com/a/100x100bb.jpg',
                },
                {
                  'artistName': 'Adele',
                  'trackName': 'Hello',
                  'artworkUrl100': 'https://evil.example.com/100x100bb.jpg',
                },
                'garbage',
                {'artistName': 42},
              ],
            }),
            200,
          );
        }
        return http.Response('not json', 200);
      });
      expect(await lookup(client).find('Adele', 'Hello'), isNull);
    });

    test('nothing asked without an artist', () async {
      final client = MockClient((request) async => fail('no request'));
      expect(await lookup(client).find('', 'Hello'), isNull);
      expect(await lookup(client).find('Adele', '(Official Video)'), isNull);
    });

    test('result serialisation drops unsafe addresses', () {
      final result = CoverLookupResult.fromJson({
        'url': 'http://insecure.example.com/a.jpg',
        'at': 5,
        'source': 'itunes',
      });
      expect(result.url, isNull);
      final back = CoverLookupResult.fromJson(
        CoverLookupResult(
          url: 'https://is1-ssl.mzstatic.com/a.jpg',
          at: DateTime.fromMillisecondsSinceEpoch(9),
          source: 'itunes',
        ).toJson(),
      );
      expect(back.url, 'https://is1-ssl.mzstatic.com/a.jpg');
      expect(back.at.millisecondsSinceEpoch, 9);
    });
  });

  group('rate limiter', () {
    test('runs one call at a time, spaced', () async {
      final limiter = PoliteRateLimiter(const Duration(milliseconds: 30));
      final starts = <DateTime>[];
      await Future.wait([
        for (var i = 0; i < 3; i++)
          limiter.run(() async => starts.add(DateTime.now())),
      ]);
      expect(starts, hasLength(3));
      for (var i = 1; i < starts.length; i++) {
        expect(
          starts[i].difference(starts[i - 1]).inMilliseconds,
          greaterThanOrEqualTo(25),
        );
      }
    });

    test('refuses calls past its waiting room', () async {
      final limiter = PoliteRateLimiter(Duration.zero, maxWaiting: 1);
      final first = limiter.run(() async => 1);
      expect(limiter.run(() async => 2), throwsA(isA<RateLimitFull>()));
      expect(await first, 1);
    });
  });
}
