// Breeze 3.2: songs played from SoundCloud, for the songs of an imported
// SoundCloud playlist that YouTube does not have. No network: SoundCloud
// is played by the test.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/catalogues/soundcloud_source.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/import/track_matcher.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';

Map<String, dynamic> _stream(
  String kind, {
  String protocol = 'hls',
  String quality = 'sq',
  bool snipped = false,
}) => {
  'url':
      'https://api-v2.soundcloud.com/media/soundcloud:tracks:7/x/stream/$kind',
  'preset': kind,
  'snipped': snipped,
  'format': {'protocol': protocol, 'mime_type': 'audio/mp4'},
  'quality': quality,
};

Map<String, dynamic> _track({
  int id = 7,
  String policy = 'MONETIZE',
  List<Map<String, dynamic>>? streams,
}) => {
  'id': id,
  'title': ' KING OF SOUL ',
  'policy': policy,
  'streamable': true,
  'duration': 30000,
  'full_duration': 169049,
  'artwork_url': 'https://i1.sndcdn.com/artworks-abc-large.jpg',
  'permalink_url': 'https://soundcloud.com/someone/king-of-soul',
  'track_authorization': 'auth-token',
  'publisher_metadata': {'artist': 'Ye, Kanye West'},
  'user': {'username': 'uploader'},
  'media': {
    'transcodings':
        streams ?? [_stream('aac_96k', quality: 'lq'), _stream('abr_sq')],
  },
};

void main() {
  group('what SoundCloud plays to anyone', () {
    test('plain streams only, the better first', () {
      final streams = soundCloudStreams(
        _track(
          streams: [
            _stream('aac_96k', quality: 'lq'),
            _stream('ctr', protocol: 'ctr-encrypted-hls'),
            _stream('cbc', protocol: 'cbc-encrypted-hls'),
            _stream('snip', snipped: true),
            _stream('abr_sq'),
            _stream('mp3', protocol: 'progressive'),
            {
              'url': 'https://elsewhere.example/stream',
              'format': {'protocol': 'hls'},
              'quality': 'sq',
            },
          ],
        ),
      );
      expect(streams.map((u) => u.pathSegments.last), [
        'mp3',
        'abr_sq',
        'aac_96k',
      ]);
    });

    test('an extract, a blocked or an encrypted song is no song', () {
      expect(soundCloudPlaysInFull(_track()), isTrue);
      expect(soundCloudPlaysInFull(_track(policy: 'SNIP')), isFalse);
      expect(soundCloudPlaysInFull(_track(policy: 'BLOCK')), isFalse);
      expect(
        soundCloudPlaysInFull(_track(streams: [_stream('s', snipped: true)])),
        isFalse,
      );
      expect(
        soundCloudPlaysInFull(
          _track(streams: [_stream('c', protocol: 'ctr-encrypted-hls')]),
        ),
        isFalse,
      );
      expect(soundCloudPlaysInFull({'id': 7, 'title': 'x'}), isFalse);
      expect(soundCloudSong(_track(policy: 'SNIP')), isNull);
    });

    test('the song as the app keeps it', () {
      final song = soundCloudSong(_track())!;
      expect(song['ytid'], 'src:soundcloud:7');
      expect(isOndeaSourceId(song['ytid']), isTrue);
      expect(song['source'], 'soundcloud');
      expect(song['title'], 'KING OF SOUL');
      expect(song['artist'], 'Ye, Kanye West');
      expect(song['duration'], 169);
      expect(song['image'], 'https://i1.sndcdn.com/artworks-abc-t500x500.jpg');
      expect(song['sourceUrl'], 'https://soundcloud.com/someone/king-of-soul');
      // A page elsewhere is not kept.
      final other = soundCloudSong(
        _track()..['permalink_url'] = 'https://evil.example/x',
      )!;
      expect(other.containsKey('sourceUrl'), isFalse);
    });
  });

  group('client', () {
    late List<Uri> asked;
    late String key;
    late Set<String> refused;

    SoundCloudClient client() => SoundCloudClient(
      client: MockClient((request) async {
        asked.add(request.url);
        final url = request.url;
        if (url.host == 'soundcloud.com') {
          return http.Response(
            '<script crossorigin src="https://a-v2.sndcdn.com/assets/0-a.js"></script>'
            '<script crossorigin src="https://a-v2.sndcdn.com/assets/9-z.js"></script>',
            200,
          );
        }
        if (url.host == 'a-v2.sndcdn.com') {
          return http.Response(
            url.path.endsWith('9-z.js')
                ? 'x={client_id:"$key",env:"production"}'
                : 'nothing here',
            200,
          );
        }
        if (refused.contains(url.queryParameters['client_id'])) {
          return http.Response('{}', 401);
        }
        if (url.path == '/tracks/7') {
          return http.Response(jsonEncode(_track()), 200);
        }
        if (url.path.endsWith('/stream/abr_sq')) {
          return http.Response('{}', 404);
        }
        if (url.path.endsWith('/stream/aac_96k')) {
          expect(url.queryParameters['track_authorization'], 'auth-token');
          return http.Response(
            jsonEncode({
              'url': 'https://playback.example/aac/playlist.m3u8?Policy=p',
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    setUp(() {
      asked = [];
      key = 'a' * 32;
      refused = {};
    });

    test(
      'reads the site\'s key once, then plays the first stream given',
      () async {
        final sc = client();
        expect(
          await sc.streamUrl('7'),
          'https://playback.example/aac/playlist.m3u8?Policy=p',
        );
        expect(await sc.streamUrl('7'), isNotNull);
        expect(asked.where((u) => u.host == 'soundcloud.com'), hasLength(1));
        // The better stream is asked first; SoundCloud not giving it, the
        // next one plays.
        expect(
          asked
              .where((u) => u.path.contains('/stream/'))
              .map((u) => u.pathSegments.last),
          // ... and the one it does not give is not asked first again.
          ['abr_sq', 'aac_96k', 'aac_96k'],
        );
      },
    );

    test('a key SoundCloud changed is read again', () async {
      final sc = client();
      expect(await sc.clientId(), 'a' * 32);
      refused = {'a' * 32};
      key = 'b' * 32;
      expect(await sc.streamUrl('7'), isNotNull);
      expect(await sc.clientId(), 'b' * 32);
    });

    test(
      'an id that is not one, or a song not played, gives nothing',
      () async {
        final sc = client();
        expect(await sc.streamUrl('7/../../me'), isNull);
        expect(await sc.streamUrl('8'), isNull);
        expect(asked.where((u) => u.path.contains('..')), isEmpty);
      },
    );

    test('the source plays through it, never offline', () async {
      var offline = false;
      final source = SoundCloudSource(client: client(), offline: () => offline);
      expect(source.id, 'soundcloud');
      expect(await source.streamUrl('7'), isNotNull);
      offline = true;
      expect(await source.streamUrl('7'), isNull);
    });

    test('an address is kept a while, asked again when it fails', () async {
      var now = DateTime(2026, 12, 22, 3);
      final source = SoundCloudSource(
        client: client(),
        offline: () => false,
        clock: () => now,
      );
      int lookups() => asked.where((u) => u.path == '/tracks/7').length;
      await source.streamUrl('7');
      await source.streamUrl('7');
      expect(lookups(), 1);
      // The player could not read it.
      registerOndeaSource(source);
      ondeaSourceForget('src:soundcloud:7');
      await source.streamUrl('7');
      expect(lookups(), 2);
      now = now.add(source.addressLife);
      await source.streamUrl('7');
      expect(lookups(), 3);
    });
  });

  test('a row says when its song plays from SoundCloud', () {
    final song = soundCloudSong(_track())!;
    expect(soundCloudArtistLine(song, 'Ye'), 'Ye • SoundCloud');
    expect(soundCloudArtistLine(song, ''), 'SoundCloud');
    expect(soundCloudArtistLine({'ytid': 'abcdefghijk'}, 'Ye'), 'Ye');
    expect(soundCloudArtistLine(null, 'Ye'), 'Ye');
  });

  test('the song\'s menu leads to its page on SoundCloud', () {
    final song = soundCloudSong(_track())!;
    expect(
      ondeaSongMenuExtras(song, offline: false),
      contains(OndeaSongAction.catalogueSite),
    );
    expect(
      ondeaSongMenuExtras({...song}..remove('sourceUrl'), offline: false),
      isNot(contains(OndeaSongAction.catalogueSite)),
    );
  });

  group('import', () {
    test('a SoundCloud song carries what plays it', () {
      final track = soundCloudTrack(_track())!;
      expect(track.title, 'KING OF SOUL');
      expect(track.fallback?['ytid'], 'src:soundcloud:7');
      expect(soundCloudTrack(_track(policy: 'SNIP'))!.fallback, isNull);
    });

    test(
      'YouTube first; what it does not have plays from SoundCloud',
      () async {
        final here = soundCloudTrack(_track())!;
        final there = soundCloudTrack(_track(id: 9)..['title'] = 'SUNDAY')!;
        const nowhere = ImportedTrack('BEHOLD', 'Ye');
        final result = await matchTracks(
          [here, there, nowhere],
          batchPause: Duration.zero,
          onProgress: (_, _) {},
          searchSongs: (query) async => const [],
          searchVideos: (query) async => const [],
        );
        expect(
          [for (final song in result.found) song['ytid']],
          ['src:soundcloud:7', 'src:soundcloud:9'],
        );
        expect(result.missing.map((t) => t.title), ['BEHOLD']);
      },
    );
  });
}
