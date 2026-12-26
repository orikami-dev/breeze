// Breeze 3.3: far fewer requests to YouTube for a song, and a rest when it
// limits them (Orikami's TV: 16 refusals out of 16, shown as « Connexion
// lente »).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/lecteur/stream_resolve.dart';
import 'package:musify/ongaku/lecteur/youtube_calm.dart';
import 'package:musify/ongaku/reco/related_songs.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _songs = ['dQw4w9WgXcQ', '9bZkp7q19f0', 'kJQP7kiw5Fk'];

const _page =
    '<html><head><meta property="og:url" content="u"></head><body>'
    '<div id="player"></div><script>var a = 1;</script>'
    '<script>ytcfg.set({"STS": 20444, "INNERTUBE_CONTEXT": {"client": '
    '{"visitorData": "VISITOR"}}});</script></body></html>';

String _player({String status = 'OK', String? reason}) => jsonEncode({
  'playabilityStatus': {'status': status, 'reason': ?reason},
  'videoDetails': {'videoId': 'x'},
  'streamingData': {
    'adaptiveFormats': [
      {
        'itag': 140,
        'url': 'https://r1.googlevideo.com/videoplayback?itag=140',
        'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
        'bitrate': 130000,
        'contentLength': '1000',
      },
    ],
  },
});

/// YouTube as the player sees it: what was asked, and what it answers.
class _YouTube {
  final asked = <String>[];
  final players = <http.Request>[];
  http.Response? Function(http.Request request)? answer;

  late final YoutubeExplode client = YoutubeExplode(
    httpClient: YoutubeHttpClient(
      MockClient((request) async {
        asked.add('${request.method} ${request.url.path}');
        if (request.url.path.endsWith('/player')) players.add(request);
        final special = answer?.call(request);
        if (special != null) return special;
        if (request.url.path == '/watch') {
          return http.Response(
            _page,
            200,
            request: request,
            headers: {'set-cookie': 'YSC=abc; Path=/'},
          );
        }
        if (request.url.path.endsWith('/player')) {
          return http.Response(_player(), 200, request: request);
        }
        return http.Response('', 200, request: request);
      }),
    ),
  );

  int get pages => asked.where((a) => a == 'GET /watch').length;

  Future<StreamManifest> song(String id, {bool page = true}) =>
      client.videos.streams.getManifest(
        id,
        ytClients: [YoutubeApiClient.visionOs],
        requireWatchPage: page,
      );
}

http.Response _limited(http.Request request) =>
    http.Response('', 429, request: request);

void main() {
  tearDown(() {
    BreezeYoutubeCalm.reset();
    BreezeRelated.reset();
  });

  group('requests for a song', () {
    test('one watch page serves the following songs, with the same visitor '
        'and cookies', () async {
      final youtube = _YouTube();
      for (final id in _songs) {
        expect((await youtube.song(id)).audioOnly, isNotEmpty);
      }
      expect(youtube.pages, 1);
      expect(youtube.players, hasLength(3));
      for (final request in youtube.players) {
        expect(request.headers['X-Goog-Visitor-Id'], 'VISITOR');
        expect(request.headers['Cookie'], contains('YSC=abc'));
        expect(request.body, contains('"signatureTimestamp":"20444"'));
      }
    });

    test('a refusal is not asked again, nor by the next songs', () async {
      final youtube = _YouTube()
        ..answer = (r) => r.url.path == '/watch' ? _limited(r) : null;
      for (final id in _songs) {
        await expectLater(
          youtube.song(id),
          throwsA(isA<WatchPageRefusedException>()),
        );
      }
      // It was 9 requests per client and per song.
      expect(youtube.asked, ['GET /watch']);
      // The player API is still there without a page.
      expect((await youtube.song(_songs.first, page: false)).audioOnly, [
        isA<AudioOnlyStreamInfo>(),
      ]);
    });

    test(
      '« prove you are not a robot »: asked once, then pages rest',
      () async {
        final youtube = _YouTube()
          ..answer = (r) => r.url.path == '/watch'
              ? http.Response.bytes(
                  utf8.encode(
                    '<html><body><div id="player"></div><script>var x = '
                    '{"playabilityStatus":{"status":"LOGIN_REQUIRED",'
                    '"reason":"Sign in to confirm you’re not a bot"}}'
                    '</script></body></html>',
                  ),
                  200,
                  request: r,
                  headers: {
                    'set-cookie': 'YSC=abc; Path=/',
                    'content-type': 'text/html; charset=utf-8',
                  },
                )
              : null;
        for (final id in _songs) {
          await expectLater(
            youtube.song(id),
            throwsA(isA<WatchPageRefusedException>()),
          );
        }
        expect(youtube.asked, ['GET /watch']);
      },
    );

    test('a page without its video is not asked five times over', () async {
      final youtube = _YouTube()
        ..answer = (r) => r.url.path == '/watch'
            ? http.Response(
                '<html><body><div id="player"></div></body></html>',
                200,
                request: r,
                headers: {'set-cookie': 'YSC=abc; Path=/'},
              )
            : null;
      await expectLater(
        youtube.song(_songs.first),
        throwsA(isA<WatchPageUnavailableException>()),
      );
      expect(youtube.pages, 1);
    });

    test('a kept session YouTube no longer takes: a new page', () async {
      final youtube = _YouTube();
      await youtube.song(_songs[0]);
      var refusals = 1;
      youtube.answer = (r) => r.url.path.endsWith('/player') && refusals-- > 0
          ? http.Response(
              _player(status: 'LOGIN_REQUIRED', reason: 'Sign in'),
              200,
              request: r,
            )
          : null;
      expect((await youtube.song(_songs[1])).audioOnly, isNotEmpty);
      expect(youtube.pages, 2);
    });

    test('a song YouTube removed is still « unplayable » when no new page '
        'can be had', () async {
      final youtube = _YouTube();
      await youtube.song(_songs[0]);
      youtube.answer = (r) => r.url.path == '/watch'
          ? _limited(r)
          : r.url.path.endsWith('/player')
          ? http.Response(
              _player(status: 'ERROR', reason: 'Video unavailable'),
              200,
              request: r,
            )
          : null;
      await expectLater(
        youtube.song(_songs[1]),
        throwsA(isA<VideoUnplayableException>()),
      );
    });

    test(
      'a stream address refused (403): the next try has a new page',
      () async {
        final youtube = _YouTube();
        await youtube.song(_songs[0]);
        var refusals = 1;
        youtube.answer = (r) => r.method == 'HEAD' && refusals-- > 0
            ? http.Response('', 403, request: r)
            : null;
        expect((await youtube.song(_songs[1])).audioOnly, isNotEmpty);
        expect(youtube.pages, 2);
      },
    );
  });

  group('the pages are limited', () {
    const clients = [YoutubeApiClient.visionOs, YoutubeApiClient.android];

    Future<ResolvedManifest<String>> resolve(
      List<(YoutubeApiClient, bool)> calls, {
      Object? withoutPage,
    }) =>
        BreezeStreamResolver(
          slow: () => true,
          network: () => 'wifi',
          log: (_) {},
        ).resolve<String>(
          _songs.first,
          clients: clients,
          usable: (value) => value.isNotEmpty,
          fetch: (client, {required watchPage}) async {
            calls.add((client, watchPage));
            if (watchPage) throw WatchPageRefusedException();
            if (withoutPage != null) throw withoutPage;
            if (client == clients.first) {
              throw VideoUnplayableException('Reason: none');
            }
            return 'm';
          },
        );

    test('each client is asked without a page', () async {
      final calls = <(YoutubeApiClient, bool)>[];
      final result = await resolve(calls);
      expect(result.client, clients.last);
      expect(calls, [
        (clients[0], true),
        (clients[1], true),
        (clients[0], false),
        (clients[1], false),
      ]);
      expect(BreezeYoutubeCalm.on, isFalse);
    });

    test('nothing works: refused, not « unplayable »; the songs ahead stop, '
        'the song asked for does not', () async {
      final calls = <(YoutubeApiClient, bool)>[];
      final refused = throwsA(
        isA<ResolveError>().having(
          (e) => e.kind,
          'kind',
          ResolveFailureKind.blocked,
        ),
      );
      final no = VideoUnplayableException('Reason: none');
      await expectLater(resolve(calls, withoutPage: no), refused);
      expect(BreezeYoutubeCalm.on, isTrue);

      calls.clear();
      await expectLater(
        breezeBackgroundResolve(() => resolve(calls, withoutPage: no)),
        refused,
      );
      expect(calls, isEmpty);
      await resolve(calls);
      expect(calls, isNotEmpty);
      expect(BreezeYoutubeCalm.on, isFalse); // served: over
    });
  });

  group("Accueil's requests", () {
    test('stop once YouTube refuses one, for five minutes; a song someone '
        'waits for still passes', () async {
      var now = DateTime(2026, 12, 26, 17);
      BreezeYoutubeCalm.clock = () => now;
      final asked = <String>[];
      BreezeRelated.fetch = (id) async {
        asked.add(id);
        if (id == 'first') return const [];
        throw RequestLimitExceededException('limited');
      };
      final limited = throwsA(isA<RequestLimitExceededException>());
      await expectLater(BreezeRelated.of('a'), limited);
      await expectLater(BreezeRelated.of('b'), limited);
      expect(asked, ['a']);
      expect(await BreezeRelated.of('first', first: true), isEmpty);
      now = now.add(BreezeYoutubeCalm.rest);
      await expectLater(BreezeRelated.of('b'), limited);
      expect(asked, ['a', 'first', 'b']);
    });
  });
}
