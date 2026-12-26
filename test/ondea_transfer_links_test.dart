import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_readers.dart';

void main() {
  PlaylistLink link(String text) {
    final parsed = recognizePlaylistLink(text);
    expect(parsed, isNotNull, reason: text);
    return parsed!;
  }

  void none(String text) =>
      expect(recognizePlaylistLink(text), isNull, reason: text);

  group('Spotify', () {
    test('playlist links with tracking, country and user forms', () {
      const id = '37i9dQZF1DXcBWIGoYBM5M';
      for (final text in [
        'https://open.spotify.com/playlist/$id',
        'https://open.spotify.com/playlist/$id?si=4f1c2a9e8b7d4c3a',
        'https://open.spotify.com/intl-fr/playlist/$id?si=abc&pi=x',
        'https://open.spotify.com/embed/playlist/$id?utm_source=generator',
        'https://open.spotify.com/user/spotify/playlist/$id',
        'http://open.spotify.com/playlist/$id',
        'open.spotify.com/playlist/$id',
        'spotify:playlist:$id',
        'spotify:user:someone:playlist:$id',
        "Écoute « Today's Top Hits » sur Spotify : https://open.spotify.com/playlist/$id?si=x.",
        'Spotify:https://open.spotify.com/playlist/$id',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.spotify, reason: text);
        expect(l.kind, PlaylistKind.playlist, reason: text);
        expect(l.id, id, reason: text);
        expect(l.url, 'https://open.spotify.com/playlist/$id', reason: text);
        expect(l.key, 'spotify:playlist:$id', reason: text);
      }
    });

    test('albums are playlists too; songs and artists are not', () {
      final album = link(
        'https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy?si=q',
      );
      expect(album.kind, PlaylistKind.album);
      expect(
        album.url,
        'https://open.spotify.com/album/4aawyAB9vmqN3uQ7FjRGTy',
      );
      none('https://open.spotify.com/track/11dFghVXANMlKmJXsNCbNl?si=1');
      none('https://open.spotify.com/artist/0OdUWJ0sBjDrqHygGUXeCF');
      none('https://open.spotify.com/collection/tracks');
    });

    test('short links are recognised, to be followed', () {
      for (final text in [
        'https://spotify.link/AbCdEf1234',
        'Regarde ça https://spotify.app.link/XyZ12345?_p=c',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.spotify);
        expect(l.short, isTrue);
        expect(l.key, startsWith('short:'));
      }
      expect(
        link('https://spotify.link/AbCdEf1234').url,
        'https://spotify.link/AbCdEf1234',
      );
    });
  });

  group('Deezer', () {
    test('playlists and albums with or without a language', () {
      for (final text in [
        'https://www.deezer.com/fr/playlist/908622995',
        'https://www.deezer.com/playlist/908622995?utm_source=deezer',
        'https://deezer.com/en/playlist/908622995',
        'Découvre ma playlist sur Deezer ! https://www.deezer.com/pt-br/playlist/908622995',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.deezer);
        expect(l.id, '908622995');
        expect(l.url, 'https://www.deezer.com/playlist/908622995');
      }
      expect(
        link('https://www.deezer.com/fr/album/302127').kind,
        PlaylistKind.album,
      );
      none('https://www.deezer.com/fr/track/3135556');
      none('https://www.deezer.com/fr/artist/27');
    });

    test('share links', () {
      for (final text in [
        'https://deezer.page.link/1BDA4sXUdPbW8SFf7',
        'https://dzr.page.link/abcdEFG',
        'Écoute ça sur Deezer : https://link.deezer.com/s/30A2ehz3J1V8vKZbLr2mH',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.deezer, reason: text);
        expect(l.short, isTrue, reason: text);
      }
    });
  });

  group('Apple Music', () {
    test('with or without a country', () {
      final withCountry = link(
        'https://music.apple.com/fr/playlist/chill-vibes/pl.u-mJy81XrCq4zZ',
      );
      expect(withCountry.service, MusicService.appleMusic);
      expect(withCountry.id, 'pl.u-mJy81XrCq4zZ');
      expect(
        withCountry.url,
        'https://music.apple.com/fr/playlist/chill-vibes/pl.u-mJy81XrCq4zZ',
      );
      final without = link(
        'https://music.apple.com/playlist/chill-vibes/pl.u-mJy81XrCq4zZ',
      );
      expect(without.key, withCountry.key);
      expect(
        without.url,
        'https://music.apple.com/us/playlist/chill-vibes/pl.u-mJy81XrCq4zZ',
      );
      expect(
        link(
          'https://music.apple.com/us/playlist/pl.f4d106fed2bd41149aaacabb233eb5eb',
        ).url,
        'https://music.apple.com/us/playlist/playlist/pl.f4d106fed2bd41149aaacabb233eb5eb',
      );
      expect(
        link('https://itunes.apple.com/gb/playlist/x/pl.u-abcd123').service,
        MusicService.appleMusic,
      );
    });

    test('albums yes, a song shared as its album no', () {
      final album = link(
        'https://music.apple.com/fr/album/random-access-memories/617154241',
      );
      expect(album.kind, PlaylistKind.album);
      expect(album.id, '617154241');
      none('https://music.apple.com/fr/album/get-lucky/617154241?i=617154366');
      none('https://music.apple.com/library/playlist/p.ZOAXxAPcyb3A');
      none('https://music.apple.com/fr/artist/daft-punk/5468295');
    });
  });

  group('YouTube and YouTube Music', () {
    const list = 'PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI';

    test('playlist pages, with tracking', () {
      final music = link(
        'https://music.youtube.com/playlist?list=$list&si=AbCdEf123',
      );
      expect(music.service, MusicService.youtubeMusic);
      expect(music.id, list);
      expect(music.url, 'https://music.youtube.com/playlist?list=$list');
      expect(music.hasSong, isFalse);

      for (final text in [
        'https://www.youtube.com/playlist?list=$list',
        'https://youtube.com/playlist?list=$list&si=xyz',
        'https://m.youtube.com/playlist?list=$list&feature=share',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.youtube, reason: text);
        expect(l.key, music.key, reason: text);
        expect(l.hasSong, isFalse, reason: text);
      }
      expect(link('https://music.youtube.com/browse/VL$list').id, list);
    });

    test('a song played from a playlist is marked, a song alone is not a '
        'playlist', () {
      final inList = link('https://youtu.be/dQw4w9WgXcQ?list=$list&si=x');
      expect(inList.hasSong, isTrue);
      expect(inList.id, list);
      expect(
        link('https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=$list').hasSong,
        isTrue,
      );
      none('https://youtu.be/dQw4w9WgXcQ?si=abc');
      none('https://music.youtube.com/watch?v=dQw4w9WgXcQ&si=abc');
    });

    test('albums, curated playlists, and private or personal lists', () {
      expect(
        link(
          'https://music.youtube.com/playlist?list=OLAK5uy_kq9mW9ojZQRDx1t1Bw1j1yVmFxYuF2Qvs',
        ).kind,
        PlaylistKind.album,
      );
      expect(
        link(
          'https://music.youtube.com/playlist?list=RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs',
        ).service,
        MusicService.youtubeMusic,
      );
      none('https://music.youtube.com/playlist?list=LM');
      none('https://www.youtube.com/playlist?list=WL');
      none('https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDdQw4w9WgXcQ');
    });
  });

  group('SoundCloud', () {
    test('sets, private sets, share links', () {
      final set = link(
        'https://soundcloud.com/Some-Artist/sets/summer-2024?si=abc&utm_source=clipboard&utm_medium=text',
      );
      expect(set.service, MusicService.soundCloud);
      expect(set.id, 'some-artist/summer-2024');
      expect(set.url, 'https://soundcloud.com/Some-Artist/sets/summer-2024');
      expect(
        link('https://m.soundcloud.com/some-artist/sets/summer-2024').key,
        set.key,
      );
      final secret = link(
        'https://soundcloud.com/some-artist/sets/summer-2024/s-AbCdE123',
      );
      expect(
        secret.url,
        'https://soundcloud.com/some-artist/sets/summer-2024/s-AbCdE123',
      );
      expect(secret.key, set.key);
      final short = link('https://on.soundcloud.com/AbC123xyz');
      expect(short.short, isTrue);
      expect(short.service, MusicService.soundCloud);
      none('https://soundcloud.com/some-artist/a-song');
      none('https://soundcloud.com/discover/sets/personalized-tracks::x:1');
    });
  });

  group('TIDAL, Amazon Music, Qobuz', () {
    test('TIDAL playlists and albums', () {
      const uuid = '36ea71a8-445e-41a4-82ab-6628c581535d';
      for (final text in [
        'https://tidal.com/browse/playlist/$uuid',
        'https://tidal.com/browse/playlist/$uuid?u',
        'https://listen.tidal.com/playlist/$uuid',
        'https://tidal.com/playlist/$uuid',
        'https://embed.tidal.com/playlists/$uuid',
      ]) {
        final l = link(text);
        expect(l.service, MusicService.tidal, reason: text);
        expect(l.id, uuid, reason: text);
        expect(l.url, 'https://tidal.com/browse/playlist/$uuid', reason: text);
      }
      expect(
        link('https://tidal.com/browse/album/251380836?u').kind,
        PlaylistKind.album,
      );
      none('https://tidal.com/browse/track/251380837');
    });

    test('Amazon Music', () {
      final catalog = link(
        'https://music.amazon.com/playlists/B07H8W1JGV?ref=dm_sh_abcd',
      );
      expect(catalog.service, MusicService.amazonMusic);
      expect(catalog.url, 'https://music.amazon.com/playlists/B07H8W1JGV');
      expect(
        link('https://music.amazon.fr/playlists/B07H8W1JGV').key,
        catalog.key,
      );
      expect(
        link(
          'https://music.amazon.com/user-playlists/4b5d1c2e3f4a5b6c7d8e9f0a1b2c3d4e',
        ).kind,
        PlaylistKind.playlist,
      );
      expect(
        link('https://music.amazon.co.uk/albums/B0B1234567').kind,
        PlaylistKind.album,
      );
      none('https://music.amazon.com/artists/B000QJPN3O');
      none('https://www.amazon.com/dp/B07H8W1JGV');
    });

    test('Qobuz', () {
      expect(link('https://open.qobuz.com/playlist/12345678').id, '12345678');
      expect(
        link('https://play.qobuz.com/album/qxjbxh1dc3xyb').kind,
        PlaylistKind.album,
      );
      expect(
        link('https://www.qobuz.com/fr-fr/playlists/jazz-essentials/12345678')
            .url,
        'https://open.qobuz.com/playlist/12345678',
      );
    });
  });

  group('anything else', () {
    test('no link, other sites, oversized text', () {
      none('');
      none('Une super playlist, je te la conseille');
      none('https://example.com/playlist/123');
      none(
        'https://evil.example/open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M',
      );
      none('javascript:alert(1)');
      none('https://open.spotify.com/playlist/${'a' * 3000}');
    });

    test('the first playlist of a text with several links', () {
      final l = link(
        'Mes deux préférées : https://open.spotify.com/track/11dFghVXANMlKmJXsNCbNl '
        'et https://www.deezer.com/fr/playlist/908622995 !',
      );
      expect(l.service, MusicService.deezer);
    });
  });

  group('short link pages', () {
    test('every playlist of a text, each once', () {
      const spotify =
          'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M';
      final links = recognizePlaylistLinks(
        '$spotify?si=1\nhttps://deezer.com/album/302127\n$spotify?si=2\n'
        'https://example.org/playlist/1',
      );
      expect(links.map((l) => l.key), [
        'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M',
        'deezer:album:302127',
      ]);
      expect(recognizePlaylistLinks(null), isEmpty);
      expect(recognizePlaylistLinks('  '), isEmpty);
      // A very long list stops at twenty.
      expect(
        recognizePlaylistLinks(
          [for (var i = 1; i < 40; i++) 'https://deezer.com/playlist/$i']
              .join('\n'),
        ),
        hasLength(20),
      );
    });

    test('redirects only lead to internet names', () {
      expect(isPublicHost('open.spotify.com'), isTrue);
      expect(isPublicHost('192.168.1.1'), isFalse);
      expect(isPublicHost('localhost'), isFalse);
      expect(isPublicHost('printer.local'), isFalse);
      expect(isPublicHost('[::1]'), isFalse);
      expect(isPublicHost('intranet'), isFalse);
    });

    test('short links are followed to the playlist', () async {
      final asked = <String>[];
      final client = MockClient((request) async {
        asked.add(request.url.toString());
        return switch (request.url.host) {
          'spotify.link' => http.Response(
            '',
            302,
            headers: {
              'location': 'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=1',
            },
          ),
          'link.deezer.com' => http.Response(
            '',
            301,
            headers: {'location': '/redirect/next'},
          ),
          'deezer.page.link' => http.Response(
            '<script>location="https://www.deezer.com/fr/playlist/908622995"</script>',
            200,
          ),
          'on.soundcloud.com' => http.Response(
            '',
            302,
            headers: {'location': 'https://192.168.1.10/sets/x'},
          ),
          _ => http.Response('nothing here', 200),
        };
      });
      final spotify = await resolveShortLink(
        parsePlaylistUrl('https://spotify.link/AbCdEf')!,
        client: client,
      );
      expect(spotify?.key, 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
      final deezer = await resolveShortLink(
        parsePlaylistUrl('https://deezer.page.link/AbCdEf')!,
        client: client,
      );
      expect(deezer?.key, 'deezer:playlist:908622995');
      // A relative redirect stays on the same host, then finds nothing.
      expect(
        await resolveShortLink(
          parsePlaylistUrl('https://link.deezer.com/s/AbCdEf')!,
          client: client,
        ),
        isNull,
      );
      // Never to the local network.
      expect(
        await resolveShortLink(
          parsePlaylistUrl('https://on.soundcloud.com/AbCdEf')!,
          client: client,
        ),
        isNull,
      );
      expect(asked, isNot(contains(startsWith('https://192.168'))));
    });

    test('a share page that redirects with a script', () {
      const page =
          '<html><head><meta property="og:url" '
          r'content="https:\/\/open.spotify.com\/playlist\/37i9dQZF1DXcBWIGoYBM5M?si=1">'
          '</head></html>';
      final found = linkInPage(page, MusicService.spotify);
      expect(found?.key, 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
      expect(linkInPage(page, MusicService.deezer), isNull);
    });
  });

  group('public pages (TIDAL, Amazon Music, Qobuz)', () {
    test('schema.org playlist', () {
      const page = '''
<html><head>
<meta property="og:title" content="Fallback title">
<meta property="og:image" content="https://example.org/cover.jpg">
<script type="application/ld+json">
{"@context":"https://schema.org","@type":"MusicPlaylist","name":"Late Night",
 "image":"https://example.org/real.jpg",
 "track":[
  {"@type":"MusicRecording","name":"Song A","byArtist":{"@type":"MusicGroup","name":"Artist A"}},
  {"@type":"MusicRecording","name":"Song B","byArtist":[{"name":"B1"},{"name":"B2"}]},
  {"@type":"MusicRecording","name":"  "}
 ]}
</script></head></html>''';
      final playlist = parsePublicPlaylistPage(page);
      expect(playlist.name, 'Late Night');
      expect(playlist.image, 'https://example.org/real.jpg');
      expect(playlist.tracks.map((t) => '$t'), [
        'Song A - Artist A',
        'Song B - B1, B2',
      ]);
    });

    test('schema.org album with an item list, and a page without data', () {
      const page = '''
<script type="application/ld+json">
{"@graph":[{"@type":"MusicAlbum","name":"Album","byArtist":{"name":"Band"},
 "track":{"@type":"ItemList","itemListElement":[
   {"@type":"ListItem","position":1,"item":{"@type":"MusicRecording","name":"One"}},
   {"@type":"ListItem","position":2,"item":{"@type":"MusicRecording","name":"Two"}}]}}]}
</script>''';
      final album = parsePublicPlaylistPage(page);
      expect(album.tracks.map((t) => '$t'), ['One - Band', 'Two - Band']);

      final empty = parsePublicPlaylistPage(
        '<meta property="og:title" content="Only a title"><div id="app"></div>',
      );
      expect(empty.name, 'Only a title');
      expect(empty.tracks, isEmpty);
    });
  });
}
