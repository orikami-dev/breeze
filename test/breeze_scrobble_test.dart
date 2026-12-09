import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/scrobble/lastfm_client.dart';
import 'package:musify/ongaku/scrobble/listenbrainz_client.dart';
import 'package:musify/ongaku/scrobble/scrobble_errors.dart';
import 'package:musify/ongaku/scrobble/scrobble_queue.dart';
import 'package:musify/ongaku/scrobble/scrobble_rule.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

// The user's own Last.fm API account (« Chacun entre ses clés »).
const _userKey = '0123456789abcdef0123456789abcdef';
const _userSecret = 'fedcba9876543210fedcba9876543210';
const _otherKey = 'ffffffffffffffffffffffffffffffff';
const _otherUserKey = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _otherUserSecret = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _keys = LastFmKeys(_userKey, _userSecret);

/// Last.fm as it checks the API account: error 10 for an unknown key, 13
/// when the signature was not made with that key's secret.
http.Client _userKeysServer(List<Map<String, String>> seen) =>
    MockClient(_userKeysHandler(seen));

MockClientHandler _userKeysHandler(List<Map<String, String>> seen) =>
    (request) async {
      final body = request.bodyFields;
      seen.add(body);
      const secrets = {_userKey: _userSecret, _otherUserKey: _otherUserSecret};
      final secret = secrets[body['api_key']];
      if (secret == null) {
        return http.Response('{"error":10,"message":"Invalid API key"}', 403);
      }
      final signed = {...body}
        ..remove('api_sig')
        ..remove('format');
      if (body['api_sig'] != lastFmSignature(signed, secret)) {
        return http.Response('{"error":13,"message":"Invalid signature"}', 403);
      }
      return switch (body['method']) {
        'auth.getToken' => http.Response('{"token":"cf45fe5a3e3cebe1"}', 200),
        'auth.getMobileSession' => http.Response(
          '{"session":{"name":"me","key":"abcdef0123456789abcdef0123456789"}}',
          200,
        ),
        _ => http.Response(
          '{"scrobbles":{"@attr":{"accepted":1,"ignored":0}}}',
          200,
        ),
      };
    };

/// A clock the tests move by hand.
class _Clock {
  DateTime now = DateTime.utc(2026, 12, 8, 20);
  DateTime call() => now;
  void advance(Duration d) => now = now.add(d);
}

Map<String, Object?> _song({
  String ytid = 'dQw4w9WgXcQ',
  String title = 'Never Gonna Give You Up',
  String artist = 'Rick Astley',
  int? duration = 212,
  bool isLive = false,
  String? album,
}) => {
  'ytid': ytid,
  'title': title,
  'artist': artist,
  'duration': duration,
  'isLive': isLive,
  'album': ?album,
};

ScrobbleTrack _track(int i) => ScrobbleTrack(
  artist: 'Artist $i',
  title: 'Song $i',
  startedAt: 1765224000 + i * 300,
  duration: 200,
);

void main() {
  group('scrobble rule', () {
    late _Clock clock;
    late List<ScrobbleTrack> nowPlaying;
    late List<ScrobbleTrack> scrobbled;
    late ScrobbleTracker tracker;

    setUp(() {
      clock = _Clock();
      nowPlaying = [];
      scrobbled = [];
      tracker = ScrobbleTracker(
        clock: clock.call,
        onNowPlaying: nowPlaying.add,
        onScrobble: scrobbled.add,
      );
    });

    test('threshold: half the track or 4 minutes, nothing at 30 s', () {
      expect(scrobbleThreshold(const Duration(seconds: 30)), isNull);
      expect(scrobbleThreshold(null), isNull);
      expect(
        scrobbleThreshold(const Duration(seconds: 31)),
        const Duration(milliseconds: 15500),
      );
      expect(
        scrobbleThreshold(const Duration(minutes: 3)),
        const Duration(seconds: 90),
      );
      expect(
        scrobbleThreshold(const Duration(minutes: 20)),
        const Duration(minutes: 4),
      );
    });

    test('now playing at start, one scrobble at half the song', () {
      tracker.onSong(_song(duration: 200), key: '1');
      expect(nowPlaying, isEmpty, reason: 'not playing yet');
      tracker.onPlaying(true);
      expect(nowPlaying, hasLength(1));
      clock.advance(const Duration(seconds: 60));
      expect(tracker.check(), const Duration(seconds: 40));
      expect(scrobbled, isEmpty);
      clock.advance(const Duration(seconds: 40));
      expect(tracker.check(), isNull);
      expect(scrobbled, hasLength(1));
      expect(scrobbled.single.title, 'Never Gonna Give You Up');
      expect(
        scrobbled.single.startedAt,
        DateTime.utc(2026, 12, 8, 20).millisecondsSinceEpoch ~/ 1000,
      );
      // Only once for this play.
      clock.advance(const Duration(seconds: 100));
      tracker
        ..check()
        ..onStopped();
      expect(scrobbled, hasLength(1));
      expect(nowPlaying, hasLength(1));
    });

    test('paused time does not count', () {
      tracker
        ..onSong(_song(duration: 200), key: '1')
        ..onPlaying(true);
      clock.advance(const Duration(seconds: 50));
      tracker.onPlaying(false);
      clock.advance(const Duration(hours: 1));
      expect(tracker.check(), isNull);
      expect(scrobbled, isEmpty);
      tracker.onPlaying(true);
      clock.advance(const Duration(seconds: 49));
      tracker.check();
      expect(scrobbled, isEmpty);
      clock.advance(const Duration(seconds: 1));
      tracker.check();
      expect(scrobbled, hasLength(1));
    });

    test('a seek to the end does not scrobble', () {
      tracker
        ..onSong(_song(duration: 200), key: '1')
        ..onPlaying(true);
      clock.advance(const Duration(seconds: 5));
      // The user drags to the end: only the position moves.
      tracker
        ..onPlaying(false)
        ..onPlaying(true);
      clock.advance(const Duration(seconds: 3));
      tracker
        ..onCompleted()
        ..onStopped();
      expect(scrobbled, isEmpty);
    });

    test('4 minutes is enough for a long track', () {
      tracker
        ..onSong(_song(duration: 3600), key: '1')
        ..onPlaying(true);
      clock.advance(const Duration(minutes: 4));
      tracker.check();
      expect(scrobbled, hasLength(1));
    });

    test('a repeat counts again', () {
      tracker
        ..onSong(_song(duration: 100), key: '1')
        ..onPlaying(true);
      clock.advance(const Duration(seconds: 100));
      tracker.onCompleted();
      expect(scrobbled, hasLength(1));
      // Repeat one: the same entry starts over.
      tracker
        ..onSong(_song(duration: 100), key: '1')
        ..onPlaying(true);
      expect(nowPlaying, hasLength(2));
      clock.advance(const Duration(seconds: 60));
      tracker.check();
      expect(scrobbled, hasLength(2));
      expect(scrobbled[1].startedAt, greaterThan(scrobbled[0].startedAt));
    });

    test('the same entry re-announced (length update) is the same play', () {
      tracker
        ..onSong(_song(duration: null), key: '1')
        ..onPlaying(true);
      expect(nowPlaying, isEmpty, reason: 'length unknown');
      clock.advance(const Duration(seconds: 70));
      tracker.onSong(
        _song(duration: null),
        key: '1',
        duration: const Duration(seconds: 120),
      );
      expect(nowPlaying, hasLength(1));
      expect(scrobbled, hasLength(1));
    });

    test('skipping to the next song before the threshold: nothing', () {
      tracker
        ..onSong(_song(duration: 200), key: '1')
        ..onPlaying(true);
      clock.advance(const Duration(seconds: 30));
      tracker.onSong(
        _song(ytid: 'aaaaaaaaaaa', title: 'Other'),
        key: '2',
      );
      expect(scrobbled, isEmpty);
      expect(tracker.currentKey, '2');
    });

    test('speed counts: twice as fast, half the time', () {
      tracker
        ..onSong(_song(duration: 200), key: '1')
        ..onPlaying(true, speed: 2);
      clock.advance(const Duration(seconds: 50));
      tracker.check();
      expect(scrobbled, hasLength(1));
    });

    test('short clips, radios and podcasts are never scrobbled', () {
      for (final song in [
        _song(duration: 30),
        _song(duration: 12),
        _song(duration: null, isLive: true),
        _song(isLive: true),
        _song(ytid: 'src:podcast:feed-1/ep-3', title: 'Episode 3'),
      ]) {
        tracker
          ..onSong(song, key: '${song.hashCode}')
          ..onPlaying(true);
        clock.advance(const Duration(minutes: 10));
        tracker
          ..check()
          ..onStopped();
      }
      expect(nowPlaying, isEmpty);
      expect(scrobbled, isEmpty);
    });

    test('songs of other sources and phone files are scrobbled', () {
      for (final id in ['src:jellyfin:abc', 'local_123']) {
        expect(
          scrobbleTrackFromSong(
            _song(ytid: id, title: 'Title (Official Video)', album: 'LP'),
            startedAt: clock.now,
          ),
          isA<ScrobbleTrack>()
              .having((t) => t.title, 'tags kept', 'Title (Official Video)')
              .having((t) => t.album, 'album', 'LP')
              .having((t) => t.videoId, 'no YouTube id', isNull),
        );
      }
    });
  });

  group('title cleaning', () {
    ScrobbleNames? clean(String title, String artist) =>
        cleanScrobbleMetadata(title: title, artist: artist);

    test('noise goes, real information stays', () {
      expect(clean('Hello (Official Video)', 'Adele'), (
        artist: 'Adele',
        title: 'Hello',
      ));
      expect(clean('Levels (Lyrics)', 'Avicii'), (
        artist: 'Avicii',
        title: 'Levels',
      ));
      expect(clean('Alors on danse (Clip officiel)', 'Stromae'), (
        artist: 'Stromae',
        title: 'Alors on danse',
      ));
      expect(clean('Song [HD]', 'Band'), (artist: 'Band', title: 'Song'));
      expect(
        clean('Song (Official Audio) 4K', 'Band')!.title,
        isNot(contains('Audio')),
      );
      expect(clean('Yesterday (Remastered 2009)', 'The Beatles - Topic'), (
        artist: 'The Beatles',
        title: 'Yesterday (Remastered 2009)',
      ));
      expect(clean('Song (Live)', 'Band')!.title, 'Song (Live)');
      expect(clean('Song (Remix)', 'Band')!.title, 'Song (Remix)');
    });

    test('Artist - Title, VEVO and guests', () {
      expect(clean('Adele - Hello (Official Music Video)', 'Adele'), (
        artist: 'Adele',
        title: 'Hello',
      ));
      expect(clean('Hello', 'AdeleVEVO')!.artist, 'Adele');
      expect(clean('Daft Punk - One More Time', ''), (
        artist: 'Daft Punk',
        title: 'One More Time',
      ));
      expect(clean('Get Lucky (feat. Pharrell Williams)', 'Daft Punk'), (
        artist: 'Daft Punk',
        title: 'Get Lucky (feat. Pharrell Williams)',
      ));
      expect(clean('', 'Band'), isNull);
      expect(clean('Untitled', ''), isNull);
    });

    test('album "null" or "Live Stream" is not sent', () {
      final now = DateTime.utc(2026, 12, 8);
      expect(
        scrobbleTrackFromSong(_song(album: 'null'), startedAt: now)!.album,
        isNull,
      );
      expect(
        scrobbleTrackFromSong(_song(album: 'Whenever'), startedAt: now)!.album,
        'Whenever',
      );
    });
  });

  group('ListenBrainz payloads', () {
    const track = ScrobbleTrack(
      artist: 'Rick Astley',
      title: 'Never Gonna Give You Up',
      album: 'Whenever You Need Somebody',
      startedAt: 1765224000,
      duration: 212,
      videoId: 'dQw4w9WgXcQ',
    );

    test('single listen', () {
      final payload = listenBrainzPayload([track]);
      expect(payload['listen_type'], 'single');
      final listen = (payload['payload']! as List).single as Map;
      expect(listen['listened_at'], 1765224000);
      final meta = listen['track_metadata'] as Map;
      expect(meta['artist_name'], 'Rick Astley');
      expect(meta['track_name'], 'Never Gonna Give You Up');
      expect(meta['release_name'], 'Whenever You Need Somebody');
      final info = meta['additional_info'] as Map;
      expect(info['duration_ms'], 212000);
      expect(info['media_player'], 'Breeze');
      expect(info['submission_client'], 'Breeze');
      expect(info['submission_client_version'], isNotEmpty);
      expect(info['music_service'], 'youtube.com');
      expect(info['origin_url'], 'https://www.youtube.com/watch?v=dQw4w9WgXcQ');
      expect(info.containsKey('duration'), isFalse);
    });

    test('playing now has no listened_at; batches are imports', () {
      final now = listenBrainzPayload([track], playingNow: true);
      expect(now['listen_type'], 'playing_now');
      expect(
        ((now['payload']! as List).single as Map).containsKey('listened_at'),
        isFalse,
      );
      final batch = listenBrainzPayload([_track(1), _track(2)]);
      expect(batch['listen_type'], 'import');
      final first = (batch['payload']! as List).first as Map;
      final info = (first['track_metadata'] as Map)['additional_info'] as Map;
      expect(info.containsKey('origin_url'), isFalse);
      expect(
        (first['track_metadata'] as Map).containsKey('release_name'),
        isFalse,
      );
    });

    test(
      'validate-token gives the user name; the token goes in a header',
      () async {
        late http.Request seen;
        final client = ListenBrainzClient(
          client: MockClient((request) async {
            seen = request;
            return http.Response(
              jsonEncode({
                'code': 200,
                'message': 'Token valid.',
                'valid': true,
                'user_name': 'orikami_test',
              }),
              200,
            );
          }),
        );
        const token = '6f1b9c0a-1234-4cde-8f00-abcdefabcdef';
        expect(await client.validateToken(' $token '), 'orikami_test');
        expect(
          seen.url.toString(),
          'https://api.listenbrainz.org/1/validate-token',
        );
        expect(seen.headers['Authorization'], 'Token $token');
        expect(seen.url.query, isEmpty);
      },
    );

    test('an invalid token is refused', () async {
      final client = ListenBrainzClient(
        client: MockClient(
          (_) async => http.Response('{"valid": false, "code": 200}', 200),
        ),
      );
      await expectLater(
        client.validateToken('6f1b9c0a-1234-4cde-8f00-abcdefabcdef'),
        throwsA(
          isA<ScrobbleException>().having(
            (e) => e.failure,
            'failure',
            ScrobbleFailure.auth,
          ),
        ),
      );
      await expectLater(
        client.validateToken('not a token!'),
        throwsA(isA<ScrobbleException>()),
      );
    });

    test('rate limit headers are read', () {
      final limit = RateLimit.fromHeaders({
        'x-ratelimit-remaining': '0',
        'x-ratelimit-reset-in': '7',
      })!;
      expect(limit.remaining, 0);
      expect(limit.resetIn, const Duration(seconds: 7));
      expect(RateLimit.fromHeaders({}), isNull);
    });
  });

  group('Last.fm', () {
    test('signature of the documented example', () {
      // md5("api_keyxxxxxxxxmethodauth.getMobileSessionpasswordxxxxxxx"
      //     "usernamexxxxxxxxmysecret"), worked out with Python's hashlib.
      expect(
        lastFmSignature({
          'username': 'xxxxxxxx',
          'password': 'xxxxxxx',
          'method': 'auth.getMobileSession',
          'api_key': 'xxxxxxxx',
          'format': 'json',
        }, 'mysecret'),
        '23243626fa2278a773439d3590e09cf4',
      );
    });

    test('array parameters sort by bytes: artist[10] before artist[1]', () {
      final names = (lastFmScrobbleParams([
        for (var i = 0; i < 11; i++) _track(i),
      ]).keys.where((k) => k.startsWith('artist')).toList()..sort());
      expect(names.indexOf('artist[10]'), lessThan(names.indexOf('artist[1]')));
      final params = lastFmScrobbleParams([_track(0)]);
      expect(params['timestamp[0]'], '1765224000');
      expect(params['duration[0]'], '200');
      expect(params.containsKey('album[0]'), isFalse);
    });

    test('mobile session: signed HTTPS POST, only the key is kept', () async {
      late http.Request seen;
      final client = LastFmClient(
        keys: const LastFmKeys('fakekey', 'fakesecret'),
        client: MockClient((request) async {
          seen = request;
          return http.Response(
            '{"session":{"subscriber":0,"name":"Orikami",'
            '"key":"d580d57f32848f5dcf574d1ce18d78b2"}}',
            200,
          );
        }),
      );
      final session = await client.getMobileSession('Orikami', 'pässword');
      expect(session.name, 'Orikami');
      expect(session.key, 'd580d57f32848f5dcf574d1ce18d78b2');
      expect(seen.method, 'POST');
      expect(seen.url.scheme, 'https');
      expect(seen.url.host, 'ws.audioscrobbler.com');
      final body = seen.bodyFields;
      expect(body['format'], 'json');
      expect(body['method'], 'auth.getMobileSession');
      final expected = lastFmSignature({
        'method': 'auth.getMobileSession',
        'username': 'Orikami',
        'password': 'pässword',
        'api_key': 'fakekey',
      }, 'fakesecret');
      expect(body['api_sig'], expected);
    });

    test(
      'error codes: 4 and 9 sign in again, 11/16 retry, 6 refused',
      () async {
        Future<ScrobbleFailure> failure(int code) async {
          final client = LastFmClient(
            keys: const LastFmKeys('k', 's'),
            client: MockClient(
              (_) async => http.Response('{"error":$code,"message":"x"}', 403),
            ),
          );
          try {
            await client.scrobble('sessionkey123', [_track(1)]);
          } on ScrobbleException catch (e) {
            return e.failure;
          }
          fail('no error');
        }

        expect(await failure(4), ScrobbleFailure.auth);
        expect(await failure(9), ScrobbleFailure.auth);
        expect(await failure(11), ScrobbleFailure.retry);
        expect(await failure(16), ScrobbleFailure.retry);
        expect(await failure(6), ScrobbleFailure.rejected);
        // The API account: invalid key, wrong secret, suspended key.
        expect(await failure(10), ScrobbleFailure.keys);
        expect(await failure(13), ScrobbleFailure.keys);
        expect(await failure(26), ScrobbleFailure.keys);
      },
    );

    test('no keys given at build time in tests: Last.fm needs the user\'s', () {
      expect(LastFmKeys.fromEnvironment.isSet, isFalse);
      expect(
        OndeaScrobbler(store: MemoryScrobbleStore()).lastFmAvailable,
        isFalse,
      );
    });

    test('keys: 32 letters or digits each, trimmed', () {
      expect(LastFmKeys.parse(' $_userKey ', _userSecret), _keys);
      expect(LastFmKeys.parse(_userKey, ''), isNull);
      expect(LastFmKeys.parse('${_userKey}0', _userSecret), isNull);
      expect(
        LastFmKeys.parse(_userKey.replaceFirst('a', '-'), _userSecret),
        isNull,
      );
      expect('$_keys', 'LastFmKeys(set)');
    });

    test('key check: auth.getToken signed with the user\'s secret', () async {
      late Map<String, String> body;
      final client = LastFmClient(
        keys: _keys,
        client: MockClient((request) async {
          body = request.bodyFields;
          return http.Response(
            '{"token":"cf45fe5a3e3cebe168480a086d7fe481"}',
            200,
          );
        }),
      );
      await client.checkKeys();
      expect(body['method'], 'auth.getToken');
      expect(body['api_key'], _userKey);
      expect(
        body['api_sig'],
        lastFmSignature({
          'method': 'auth.getToken',
          'api_key': _userKey,
        }, _userSecret),
      );
    });
  });

  group('queue and service', () {
    test('the queue survives a restart, keeps 1,000 at most', () async {
      final store = MemoryScrobbleStore();
      final queue = ScrobbleQueue(store, max: 3);
      for (var i = 0; i < 5; i++) {
        await queue.add(_track(i), {
          ScrobbleService.listenBrainz,
          ScrobbleService.lastFm,
        });
      }
      expect(queue.length, 3);
      final again = ScrobbleQueue(store)..load();
      expect(again.length, 3);
      expect(
        again.waitingFor(ScrobbleService.lastFm, 10).first.track.title,
        'Song 2',
      );
      await again.done(
        ScrobbleService.listenBrainz,
        again.waitingFor(ScrobbleService.listenBrainz, 2),
      );
      expect(again.length, 3, reason: 'Last.fm still waits for them');
      expect(again.countFor(ScrobbleService.listenBrainz), 1);
      await again.dropService(ScrobbleService.lastFm);
      expect(again.length, 1);
      expect(scrobbleQueueMax, 1000);
    });

    test('garbage in the store is skipped', () {
      final store = MemoryScrobbleStore()
        ..values[ScrobbleQueue.storageKey] = [
          'x',
          {
            't': {'a': 'A'},
            's': ['lb'],
          },
          {
            't': {'a': 'A', 't': 'T', 'ts': 1765224000},
            's': ['zz'],
          },
          {
            't': {'a': 'A', 't': 'T', 'ts': 1765224000, 'v': 'bad id'},
            's': ['lb'],
          },
        ];
      final queue = ScrobbleQueue(store)..load();
      expect(queue.length, 1);
      expect(
        queue.waitingFor(ScrobbleService.listenBrainz, 1).single.track.videoId,
        isNull,
      );
    });

    test('offline: listens wait, retry with a growing wait, then go', () async {
      final clock = _Clock();
      final store = MemoryScrobbleStore();
      var online = false;
      final bodies = <Map>[];
      final listenBrainz = ListenBrainzClient(
        client: MockClient((request) async {
          if (request.url.path == '/1/validate-token') {
            return http.Response('{"valid":true,"user_name":"me"}', 200);
          }
          if (!online) throw http.ClientException('offline');
          bodies.add(jsonDecode(request.body) as Map);
          return http.Response('{"status":"ok"}', 200);
        }),
      );
      final scrobbler = OndeaScrobbler(
        store: store,
        listenBrainz: listenBrainz,
        clock: clock.call,
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      await scrobbler.connectListenBrainz(
        '6f1b9c0a-1234-4cde-8f00-abcdefabcdef',
      );
      expect(scrobbler.listenBrainzUser.value, 'me');

      await scrobbler.scrobble(_track(1));
      await scrobbler.flush();
      expect(scrobbler.pending.value, 1);
      final firstRetry = scrobbler.retryAt(ScrobbleService.listenBrainz)!;
      expect(firstRetry.difference(clock.now), scrobbleFirstBackoff);

      // Still offline at the retry: the wait doubles.
      clock.advance(scrobbleFirstBackoff);
      await scrobbler.flush();
      expect(
        scrobbler.retryAt(ScrobbleService.listenBrainz)!.difference(clock.now),
        scrobbleFirstBackoff * 2,
      );

      // A new listen meanwhile is queued, not sent.
      await scrobbler.scrobble(_track(2));
      expect(scrobbler.pending.value, 2);
      expect(bodies, isEmpty);

      // Restart: the queue is read back.
      final restarted = OndeaScrobbler(
        store: store,
        listenBrainz: listenBrainz,
        clock: clock.call,
        wait: (_) async {},
      )..load();
      addTearDown(restarted.dispose);
      expect(restarted.pending.value, 2);
      expect(restarted.listenBrainzUser.value, 'me');

      online = true;
      await restarted.flush();
      expect(restarted.pending.value, 0);
      expect(bodies, hasLength(1));
      expect(bodies.single['listen_type'], 'import');
      expect(
        [
          for (final l in bodies.single['payload'] as List)
            l['track_metadata']['track_name'],
        ],
        ['Song 1', 'Song 2'],
      );
    });

    test('a refused listen does not take the others with it', () async {
      final sent = <String>[];
      final scrobbler = OndeaScrobbler(
        store: MemoryScrobbleStore(),
        listenBrainz: ListenBrainzClient(
          client: MockClient((request) async {
            if (request.url.path == '/1/validate-token') {
              return http.Response('{"valid":true,"user_name":"me"}', 200);
            }
            if (request.body.contains('Song 2')) {
              return http.Response('{"code":400}', 400);
            }
            for (final l in (jsonDecode(request.body) as Map)['payload']) {
              sent.add(l['track_metadata']['track_name'] as String);
            }
            return http.Response('{"status":"ok"}', 200);
          }),
        ),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      await scrobbler.setPaused(true);
      await scrobbler.connectListenBrainz(
        '6f1b9c0a-1234-4cde-8f00-abcdefabcdef',
      );
      for (var i = 1; i <= 3; i++) {
        await scrobbler.queue.add(_track(i), {ScrobbleService.listenBrainz});
      }
      await scrobbler.setPaused(false);
      await scrobbler.flush();
      expect(sent, ['Song 1', 'Song 3']);
      expect(scrobbler.pending.value, 0);
    });

    test(
      'a revoked token keeps the listens and asks to connect again',
      () async {
        final scrobbler = OndeaScrobbler(
          store: MemoryScrobbleStore(),
          listenBrainz: ListenBrainzClient(
            client: MockClient((request) async {
              if (request.url.path == '/1/validate-token') {
                return http.Response('{"valid":true,"user_name":"me"}', 200);
              }
              return http.Response('{"code":401}', 401);
            }),
          ),
          wait: (_) async {},
        );
        addTearDown(scrobbler.dispose);
        await scrobbler.connectListenBrainz(
          '6f1b9c0a-1234-4cde-8f00-abcdefabcdef',
        );
        await scrobbler.scrobble(_track(1));
        await scrobbler.flush();
        expect(scrobbler.expired.value, {ScrobbleService.listenBrainz});
        expect(scrobbler.pending.value, 1);
      },
    );

    test('paused: nothing recorded; disconnect drops its listens', () async {
      final store = MemoryScrobbleStore();
      final scrobbler = OndeaScrobbler(
        store: store,
        listenBrainz: ListenBrainzClient(
          client: MockClient((request) async {
            if (request.url.path == '/1/validate-token') {
              return http.Response('{"valid":true,"user_name":"me"}', 200);
            }
            throw http.ClientException('offline');
          }),
        ),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      await scrobbler.scrobble(_track(0));
      expect(scrobbler.pending.value, 0, reason: 'no account');
      await scrobbler.connectListenBrainz(
        '6f1b9c0a-1234-4cde-8f00-abcdefabcdef',
      );
      await scrobbler.setPaused(true);
      await scrobbler.scrobble(_track(1));
      expect(scrobbler.pending.value, 0);
      await scrobbler.setPaused(false);
      await scrobbler.scrobble(_track(2));
      expect(scrobbler.pending.value, 1);
      await scrobbler.disconnect(ScrobbleService.listenBrainz);
      expect(scrobbler.pending.value, 0);
      expect(scrobbler.listenBrainzUser.value, isNull);
      expect(
        store.values[OndeaScrobbler.accountsKey],
        isNot(contains('lbToken')),
      );
    });

    test('Last.fm: batches of 50, the password is never stored', () async {
      final store = MemoryScrobbleStore();
      final batches = <int>[];
      final scrobbler = OndeaScrobbler(
        store: store,
        lastFmKeys: const LastFmKeys('fakekey', 'fakesecret'),
        lastFmHttp: MockClient((request) async {
          final body = request.bodyFields;
          if (body['method'] == 'auth.getMobileSession') {
            return http.Response(
              '{"session":{"name":"me","key":"abcdef0123456789abcdef0123456789"}}',
              200,
            );
          }
          final n = body.keys.where((k) => k.startsWith('track[')).length;
          batches.add(n);
          return http.Response(
            '{"scrobbles":{"@attr":{"accepted":$n,"ignored":0}}}',
            200,
          );
        }),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      expect(scrobbler.lastFmAvailable, isTrue);
      await scrobbler.setPaused(true);
      await scrobbler.connectLastFm('me', 'secret-password');
      await scrobbler.setPaused(false);
      await scrobbler.setPaused(true);
      for (var i = 0; i < 120; i++) {
        await scrobbler.queue.add(_track(i), {ScrobbleService.lastFm});
      }
      await scrobbler.setPaused(false);
      await scrobbler.flush();
      expect(batches, [50, 50, 20]);
      expect(scrobbler.pending.value, 0);
      final saved = jsonEncode(store.values);
      expect(saved, isNot(contains('secret-password')));
      expect(saved, contains('abcdef0123456789abcdef0123456789'));
    });

    test('Last.fm with the user\'s own keys: checked, kept, every call '
        'signed with them; changed keys need a new sign-in', () async {
      final store = MemoryScrobbleStore();
      final seen = <Map<String, String>>[];
      final scrobbler = OndeaScrobbler(
        store: store,
        lastFmHttp: _userKeysServer(seen),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      var notified = 0;
      scrobbler.changes.addListener(() => notified++);
      expect(scrobbler.lastFmAvailable, isFalse);

      // Badly shaped: refused before any request.
      await expectLater(
        scrobbler.saveLastFmKeys('short', _userSecret),
        throwsA(
          isA<ScrobbleException>()
              .having((e) => e.failure, 'failure', ScrobbleFailure.keys)
              .having((e) => e.reason, 'reason', 'format'),
        ),
      );
      expect(seen, isEmpty);

      // A wrong secret: Last.fm answers 13 (invalid signature).
      await expectLater(
        scrobbler.saveLastFmKeys(_userKey, _otherKey),
        throwsA(
          isA<ScrobbleException>().having(
            (e) => e.failure,
            'failure',
            ScrobbleFailure.keys,
          ),
        ),
      );
      // A wrong key: 10 (invalid API key).
      await expectLater(
        scrobbler.checkLastFmKeys(_otherKey, _userSecret),
        throwsA(
          isA<ScrobbleException>().having(
            (e) => e.failure,
            'failure',
            ScrobbleFailure.keys,
          ),
        ),
      );
      expect(scrobbler.lastFmAvailable, isFalse);
      expect(store.values, isEmpty);

      // The right ones, with spaces around: trimmed, checked with
      // auth.getToken, kept; the page hears it.
      await scrobbler.saveLastFmKeys(' $_userKey ', '$_userSecret\n');
      expect(seen.last['method'], 'auth.getToken');
      expect(scrobbler.lastFmAvailable, isTrue);
      expect(scrobbler.lastFmOwnKeys.value, _keys);
      expect(notified, greaterThan(0));

      seen.clear();
      await scrobbler.connectLastFm('me', 'secret-password');
      await scrobbler.scrobble(_track(1));
      await scrobbler.flush();
      final methods = [for (final b in seen) b['method']];
      expect(
        methods,
        containsAllInOrder(['auth.getMobileSession', 'track.scrobble']),
      );
      for (final body in seen) {
        expect(body['api_key'], _userKey);
      }
      expect(scrobbler.pending.value, 0);

      // Stored: the session key and the user's key and secret, never the
      // password; and nothing of them in toString.
      final accounts = store.values[OndeaScrobbler.accountsKey]! as Map;
      expect(accounts['lfmApiKey'], _userKey);
      expect(accounts['lfmSecret'], _userSecret);
      expect(accounts['lfmKey'], 'abcdef0123456789abcdef0123456789');
      expect(jsonEncode(store.values), isNot(contains('secret-password')));
      expect('${scrobbler.lastFmOwnKeys.value}', isNot(contains(_userKey)));

      // After a restart: read back.
      final again = OndeaScrobbler(
        store: store,
        lastFmHttp: _userKeysServer(seen),
        wait: (_) async {},
      )..load();
      addTearDown(again.dispose);
      expect(again.lastFmOwnKeys.value, _keys);
      expect(again.isConnected(ScrobbleService.lastFm), isTrue);

      // Other keys: the session made with the old ones is dropped.
      await again.queue.add(_track(2), {ScrobbleService.lastFm});
      await again.saveLastFmKeys(_otherUserKey, _otherUserSecret);
      expect(again.lastFmUser.value, isNull);
      expect(again.isConnected(ScrobbleService.lastFm), isFalse);
      expect(again.queue.countFor(ScrobbleService.lastFm), 1);

      // Removed: keys, session and Last.fm's waiting listens gone.
      await again.removeLastFmKeys();
      expect(again.lastFmAvailable, isFalse);
      expect(again.queue.countFor(ScrobbleService.lastFm), 0);
      final left = jsonEncode(store.values);
      expect(left, isNot(contains(_otherUserKey)));
      expect(left, isNot(contains(_userSecret)));
    });

    test('the user\'s keys win over keys given at build time', () async {
      final seen = <Map<String, String>>[];
      final scrobbler = OndeaScrobbler(
        store: MemoryScrobbleStore(),
        lastFmKeys: const LastFmKeys('buildkey', 'buildsecret'),
        lastFmHttp: _userKeysServer(seen),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      expect(scrobbler.lastFmKeys, const LastFmKeys('buildkey', 'buildsecret'));
      expect(scrobbler.lastFmOwnKeys.value, isNull);
      await scrobbler.saveLastFmKeys(_userKey, _userSecret);
      expect(scrobbler.lastFmKeys, _keys);
      await scrobbler.connectLastFm('me', 'pw');
      expect(seen.last['api_key'], _userKey);
      await scrobbler.removeLastFmKeys();
      expect(scrobbler.lastFmKeys, const LastFmKeys('buildkey', 'buildsecret'));
    });

    test('keys refused while sending: listens kept, sign in again', () async {
      final store = MemoryScrobbleStore();
      var refuse = false;
      final seen = <Map<String, String>>[];
      final server = _userKeysHandler(seen);
      final scrobbler = OndeaScrobbler(
        store: store,
        lastFmHttp: MockClient((request) async {
          if (refuse && request.bodyFields['method'] == 'track.scrobble') {
            return http.Response('{"error":26,"message":"Suspended"}', 403);
          }
          return server(request);
        }),
        wait: (_) async {},
      );
      addTearDown(scrobbler.dispose);
      await scrobbler.saveLastFmKeys(_userKey, _userSecret);
      await scrobbler.connectLastFm('me', 'pw');
      refuse = true;
      await scrobbler.scrobble(_track(3));
      await scrobbler.flush();
      expect(scrobbler.expired.value, {ScrobbleService.lastFm});
      expect(scrobbler.queue.countFor(ScrobbleService.lastFm), 1);
    });
  });
}
