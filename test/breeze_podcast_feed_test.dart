// Podcasts (Breeze 2.1): RSS parser, episode keys, Apple's directory and
// the feed fetcher, against real-world-like samples. No network.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_feed_parser.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';

const feedUrl = 'https://feeds.example.com/show.xml';

/// Like a feed made by a big hosting service: iTunes and Podcasting 2.0
/// tags, CDATA HTML, permalink-less guids, mixed duration formats.
const realFeed = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"
  xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"
  xmlns:podcast="https://podcastindex.org/namespace/1.0"
  xmlns:content="http://purl.org/rss/1.0/modules/content/"
  xmlns:atom="http://www.w3.org/2005/Atom">
  <channel>
    <atom:link href="https://feeds.example.com/show.xml" rel="self" type="application/rss+xml"/>
    <title>Le Café des Sciences</title>
    <link>https://example.com/cafe</link>
    <description><![CDATA[<p>Chaque semaine, <b>une question</b> &amp; une réponse.</p><p>Second paragraphe.</p><script>alert(1)</script>]]></description>
    <itunes:author>Radio Exemple</itunes:author>
    <itunes:image href="https://cdn.example.com/cover.jpg"/>
    <podcast:guid>ead4c236-bf58-58c6-a2c6-a6b28d128cb6</podcast:guid>
    <podcast:locked>yes</podcast:locked>
    <item>
      <title>Épisode 2 : les trous noirs</title>
      <guid isPermaLink="false">ep-0002</guid>
      <pubDate>Tue, 01 Dec 2026 06:00:00 +0100</pubDate>
      <itunes:duration>01:02:03</itunes:duration>
      <itunes:image href="https://cdn.example.com/ep2.jpg"/>
      <description>Un épisode &lt;i&gt;sombre&lt;/i&gt;.</description>
      <enclosure url="https://cdn.example.com/ep2.mp3" length="5650000" type="audio/mpeg"/>
    </item>
    <item>
      <title>Épisode 1 : la lumière</title>
      <guid>ep-0001</guid>
      <pubDate>Tue, 24 Nov 2026 06:00:00 GMT</pubDate>
      <itunes:duration>2710</itunes:duration>
      <content:encoded><![CDATA[<p>Notes de l'épisode</p>]]></content:encoded>
      <enclosure url="http://old-cdn.example.com/ep1.m4a" length="0" type="audio/x-m4a"/>
    </item>
    <item>
      <title>Bande-annonce</title>
      <pubDate>Sun, 15 Nov 2026 12:00 EST</pubDate>
      <itunes:duration>45:30</itunes:duration>
      <podcast:alternateEnclosure type="audio/mpeg" length="100">
        <podcast:source uri="https://cdn.example.com/trailer.mp3"/>
      </podcast:alternateEnclosure>
    </item>
    <item>
      <title>Un PDF, pas un épisode</title>
      <guid>pdf</guid>
      <enclosure url="https://cdn.example.com/notes.pdf" type="application/pdf"/>
    </item>
    <item>
      <title>Adresse locale</title>
      <guid>local</guid>
      <enclosure url="http://127.0.0.1:8080/x.mp3" type="audio/mpeg"/>
    </item>
    <item>
      <guid>no-title</guid>
      <enclosure url="https://cdn.example.com/x.mp3" type="audio/mpeg"/>
    </item>
  </channel>
</rss>''';

String _item(int i) =>
    '<item><title>Episode $i</title><guid>g$i</guid>'
    '<pubDate>${_rfc(DateTime.utc(2020).add(Duration(days: i)))}</pubDate>'
    '<description>${'Long text. ' * 40}</description>'
    '<enclosure url="https://cdn.example.com/$i.mp3" type="audio/mpeg"/></item>';

String _rfc(DateTime d) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} '
      '${d.year} 10:00:00 GMT';
}

String _bigFeed(int count) =>
    '<?xml version="1.0"?><rss version="2.0"><channel><title>Big</title>'
    '${[for (var i = count; i > 0; i--) _item(i)].join()}</channel></rss>';

void main() {
  group('parsePodcastFeed', () {
    final feed = parsePodcastFeed(realFeed, feedUrl: feedUrl);

    test('reads the show with its itunes: tags', () {
      final show = feed.show;
      expect(show.title, 'Le Café des Sciences');
      expect(show.author, 'Radio Exemple');
      expect(show.artwork, 'https://cdn.example.com/cover.jpg');
      expect(show.link, 'https://example.com/cafe');
      expect(show.feedUrl, feedUrl);
    });

    test('HTML in descriptions becomes plain text, scripts dropped', () {
      expect(
        feed.show.description,
        'Chaque semaine, une question & une réponse.\nSecond paragraphe.',
      );
      expect(feed.show.description, isNot(contains('alert')));
      expect(feed.episodes.first.description, 'Un épisode sombre.');
      expect(feed.episodes[1].description, "Notes de l'épisode");
    });

    test('keeps playable episodes only, newest first', () {
      expect(feed.episodes.map((e) => e.title), [
        'Épisode 2 : les trous noirs',
        'Épisode 1 : la lumière',
        'Bande-annonce',
      ]);
      final first = feed.episodes.first;
      expect(first.guid, 'ep-0002');
      expect(first.duration, const Duration(hours: 1, minutes: 2, seconds: 3));
      expect(first.published, DateTime.utc(2026, 12, 1, 5));
      expect(first.image, 'https://cdn.example.com/ep2.jpg');
      expect(first.bytes, 5650000);
      expect(first.mimeType, 'audio/mpeg');
    });

    test('plain-HTTP audio is kept (it plays through the local proxy)', () {
      final second = feed.episodes[1];
      expect(second.audioUrl, 'http://old-cdn.example.com/ep1.m4a');
      expect(second.isPlainHttp, isTrue);
      expect(second.duration, const Duration(seconds: 2710));
      expect(second.bytes, isNull);
    });

    test('podcast:alternateEnclosure when there is no enclosure', () {
      final trailer = feed.episodes[2];
      expect(trailer.audioUrl, 'https://cdn.example.com/trailer.mp3');
      expect(trailer.guid, isNull);
      expect(trailer.duration, const Duration(minutes: 45, seconds: 30));
      expect(trailer.published, DateTime.utc(2026, 11, 15, 17));
    });

    test('missing fields: still a show, fields left out', () {
      final bare = parsePodcastFeed(
        '<rss><channel><item><enclosure url="https://a.example/1.mp3"/>'
        '<title>Only one</title></item></channel></rss>',
        feedUrl: 'https://bare.example/rss',
      );
      expect(bare.show.title, 'bare.example');
      expect(bare.show.author, isNull);
      expect(bare.show.artwork, isNull);
      expect(bare.show.description, isNull);
      expect(bare.episodes.single.title, 'Only one');
      expect(bare.episodes.single.published, isNull);
      expect(bare.episodes.single.duration, isNull);
    });

    test('undeclared itunes prefix still read; http artwork refused', () {
      final odd = parsePodcastFeed(
        '<rss><channel><title>T</title>'
        '<itunes:image href="http://insecure.example/a.jpg"/>'
        '<image><url>https://ok.example/b.png</url></image>'
        '<itunes:author>A</itunes:author></channel></rss>',
        feedUrl: feedUrl,
      );
      expect(odd.show.author, 'A');
      expect(odd.show.artwork, 'https://ok.example/b.png');
    });

    test('not a feed throws FormatException', () {
      expect(
        () =>
            parsePodcastFeed('<html><body>Hi</body></html>', feedUrl: feedUrl),
        throwsFormatException,
      );
      expect(
        () => parsePodcastFeed('{"json": true}', feedUrl: feedUrl),
        throwsFormatException,
      );
    });

    test('entities declared in the feed are not expanded', () {
      const bomb =
          '<?xml version="1.0"?><!DOCTYPE rss [<!ENTITY a "aaaaaaaaaa">'
          '<!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">'
          '<!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">'
          '<!ENTITY x SYSTEM "file:///etc/passwd">]>'
          '<rss><channel><title>&c;&x;</title></channel></rss>';
      final parsed = parsePodcastFeed(bomb, feedUrl: feedUrl);
      expect(parsed.show.title.length, lessThan(40));
      expect(parsed.show.title, isNot(contains('root')));
    });

    test('a huge feed keeps the newest episodes', () {
      final big = parsePodcastFeed(_bigFeed(400), feedUrl: feedUrl);
      expect(big.episodes, hasLength(podcastMaxEpisodes));
      expect(big.episodes.first.title, 'Episode 400');
      expect(big.truncated, isTrue);
      expect(
        big.episodes.first.description!.runes.length,
        lessThanOrEqualTo(podcastMaxDescription + 1),
      );
    });

    test('a feed cut in the middle keeps its complete episodes', () {
      final full = _bigFeed(10);
      final cut = full.substring(0, full.indexOf('<item><title>Episode 3<'));
      final partial = cut.substring(0, cut.length - 25);
      final parsed = parsePodcastFeed(
        partial,
        feedUrl: feedUrl,
        truncated: true,
      );
      expect(parsed.episodes.map((e) => e.title), [
        'Episode 10',
        'Episode 9',
        'Episode 8',
        'Episode 7',
        'Episode 6',
        'Episode 5',
      ]);
      expect(parsed.truncated, isTrue);
      expect(
        () => parsePodcastFeed(partial, feedUrl: feedUrl),
        throwsFormatException,
      );
    });
  });

  group('values', () {
    test('durations', () {
      expect(parsePodcastDuration('3600'), const Duration(hours: 1));
      expect(
        parsePodcastDuration('59:59'),
        const Duration(minutes: 59, seconds: 59),
      );
      expect(parsePodcastDuration('1:00:00'), const Duration(hours: 1));
      expect(parsePodcastDuration('3600.6'), const Duration(seconds: 3601));
      expect(parsePodcastDuration(''), isNull);
      expect(parsePodcastDuration('abc'), isNull);
      expect(parsePodcastDuration('1:2:3:4'), isNull);
      expect(parsePodcastDuration('-5'), isNull);
      expect(parsePodcastDuration('999999999'), isNull);
    });

    test('dates as feeds write them', () {
      final now = DateTime.utc(2026, 12, 8);
      expect(
        parsePodcastDate('Wed, 02 Oct 2002 08:00:00 EST', now: now),
        DateTime.utc(2002, 10, 2, 13),
      );
      expect(
        parsePodcastDate('2 Oct 2002 15:00 +0200', now: now),
        DateTime.utc(2002, 10, 2, 13),
      );
      expect(
        parsePodcastDate('Wednesday, 02 October 2002 13:00:00 GMT', now: now),
        DateTime.utc(2002, 10, 2, 13),
      );
      expect(
        parsePodcastDate('2026-11-30T10:00:00Z', now: now),
        DateTime.utc(2026, 11, 30, 10),
      );
      expect(parsePodcastDate('not a date', now: now), isNull);
      expect(parsePodcastDate('01 Jan 2099 00:00:00 GMT', now: now), isNull);
      expect(parsePodcastDate('01 Foo 2020 00:00:00 GMT', now: now), isNull);
    });

    test('plain text keeps paragraphs, drops control characters', () {
      expect(
        podcastPlainText('<p>A</p>\n\n\n<p>B<br>C</p>\u0007'),
        'A\n\nB\nC',
      );
      expect(podcastPlainText('Tom &amp; Jerry'), 'Tom & Jerry');
      expect(podcastPlainText('   '), isNull);
      expect(
        podcastPlainText('x' * 2000)!.runes.length,
        podcastMaxDescription + 1,
      );
    });
  });

  group('episode keys', () {
    test('same feed and guid, same key; http and https alike', () {
      final a = podcastEpisodeKey(
        'https://feeds.example.com/show.xml',
        guid: 'g1',
      );
      expect(a, hasLength(24));
      expect(isPodcastKey(a), isTrue);
      expect(
        podcastEpisodeKey(
          'http://www.feeds.example.com/show.xml/',
          guid: ' g1 ',
        ),
        a,
      );
      expect(
        podcastEpisodeKey('https://FEEDS.example.com:443/show.xml', guid: 'g1'),
        a,
      );
      expect(
        podcastEpisodeKey('https://feeds.example.com/other.xml', guid: 'g1'),
        isNot(a),
      );
      expect(
        podcastEpisodeKey('https://feeds.example.com/show.xml', guid: 'g2'),
        isNot(a),
      );
    });

    test('without a guid: the audio address, then title and date', () {
      final byUrl = podcastEpisodeKey(feedUrl, enclosureUrl: 'https://a/1.mp3');
      expect(
        podcastEpisodeKey(feedUrl, enclosureUrl: 'https://a/1.mp3'),
        byUrl,
      );
      final byTitle = podcastEpisodeKey(
        feedUrl,
        title: 'T',
        published: DateTime.utc(2026),
      );
      expect(
        podcastEpisodeKey(feedUrl, title: 'T', published: DateTime.utc(2026)),
        byTitle,
      );
      expect(byTitle, isNot(byUrl));
    });

    test('parsing twice gives the same keys, and song ids round-trip', () {
      final one = parsePodcastFeed(realFeed, feedUrl: feedUrl);
      final two = parsePodcastFeed(realFeed, feedUrl: feedUrl);
      expect(one.episodes.map((e) => e.key), two.episodes.map((e) => e.key));
      final episode = one.episodes.first;
      expect(episode.songId, 'src:podcast:${episode.key}');
      expect(isPodcastSongId(episode.songId), isTrue);
      expect(podcastKeyOf(episode.songId), episode.key);
      expect(podcastKeyOf('src:podcast:../../x'), isNull);
      expect(podcastKeyOf('dQw4w9WgXcQ'), isNull);
    });

    test('episodes and shows survive storage, through the same checks', () {
      final episode = parsePodcastFeed(realFeed, feedUrl: feedUrl).episodes[1];
      final back = PodcastEpisode.fromJson(
        jsonDecode(jsonEncode(episode.toJson())),
      )!;
      expect(back.key, episode.key);
      expect(back.audioUrl, episode.audioUrl);
      expect(back.published, episode.published);
      expect(
        PodcastEpisode.fromJson({...episode.toJson(), 'audioUrl': 'file:///x'}),
        isNull,
      );
      expect(
        PodcastEpisode.fromJson({...episode.toJson(), 'key': '../x'}),
        isNull,
      );
    });

    test('the song map plays through the source layer', () {
      final feed = parsePodcastFeed(realFeed, feedUrl: feedUrl);
      final song = feed.episodes.first.toSong(feed.show);
      expect(song['ytid'], feed.episodes.first.songId);
      expect(song['source'], 'podcast');
      expect(song['artist'], 'Le Café des Sciences');
      expect(song['duration'], 3723);
      expect(song['image'], 'https://cdn.example.com/ep2.jpg');
      expect(song.containsKey('audioPath'), isFalse);
    });
  });

  group('Apple directory', () {
    test('search answers: shows with a feed, https artwork in 600 px', () {
      final list = parseItunesSearch({
        'resultCount': 4,
        'results': [
          {
            'wrapperType': 'track',
            'kind': 'podcast',
            'collectionId': 1200361736,
            'collectionName': 'The Daily',
            'artistName': 'The New York Times',
            'feedUrl': 'https://feeds.simplecast.com/54nAGcIl',
            'artworkUrl600': 'https://is1-ssl.mzstatic.com/image/thumb/a/b/mza_1.jpg/600x600bb.jpg',
            'primaryGenreName': 'Daily News',
          },
          {'kind': 'podcast', 'collectionId': 1, 'collectionName': 'No feed'},
          {
            'kind': 'podcast',
            'collectionId': 2,
            'collectionName': 'Local',
            'feedUrl': 'file:///etc/passwd',
          },
          {
            'kind': 'podcast',
            'collectionId': 3,
            'collectionName': 'Old',
            'feedUrl': 'http://old.example/rss',
            'artworkUrl100': 'http://insecure.example/100x100bb.jpg',
          },
          'garbage',
        ],
      });
      expect(list.map((e) => e.itunesId), [1200361736, 3]);
      expect(list.first.title, 'The Daily');
      expect(list.first.genre, 'Daily News');
      expect(
        list.first.toShow()!.feedUrl,
        'https://feeds.simplecast.com/54nAGcIl',
      );
      expect(list[1].artwork, isNull);
      expect(() => parseItunesSearch([]), throwsFormatException);
    });

    test('top chart: in order, artwork made larger, no feed', () {
      final list = parseTopPodcasts({
        'feed': {
          'results': [
            {
              'artistName': 'Radio France',
              'id': '1234567',
              'name': 'Affaires sensibles',
              'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/x/mza_1.jpg/100x100bb.png',
              'genres': [
                {'genreId': '1324', 'name': 'Société et culture'},
              ],
            },
            {'id': 'abc', 'name': 'Bad id'},
            {'id': '7', 'name': 'Second'},
          ],
        },
      });
      expect(list.map((e) => e.title), ['Affaires sensibles', 'Second']);
      expect(
        list.first.artwork,
        'https://is1-ssl.mzstatic.com/image/thumb/x/mza_1.jpg/600x600bb.png',
      );
      expect(list.first.genre, 'Société et culture');
      expect(list.first.toShow(), isNull);
    });

    test('client: HTTPS, cached, slows down before Apple does', () async {
      final asked = <Uri>[];
      var now = DateTime(2026, 12, 8, 12);
      final directory = PodcastDirectory(
        clock: () => now,
        maxCallsPerMinute: 3,
        client: MockClient((request) async {
          asked.add(request.url);
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'kind': 'podcast',
                  'collectionId': 42,
                  'collectionName': 'Q ${request.url.queryParameters['term']}',
                  'feedUrl': 'https://f.example/rss',
                },
              ],
            }),
            200,
          );
        }),
      );
      final first = await directory.search('science', countryCode: 'FR');
      expect(first.single.title, 'Q science');
      expect(asked.single.scheme, 'https');
      expect(asked.single.host, 'itunes.apple.com');
      expect(asked.single.queryParameters['media'], 'podcast');
      expect(asked.single.queryParameters['country'], 'fr');
      await directory.search('science', countryCode: 'FR');
      expect(asked, hasLength(1), reason: 'cached');
      await directory.search('b');
      await directory.search('c');
      await expectLater(
        directory.search('d'),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'error',
            PodcastError.busy,
          ),
        ),
      );
      now = now.add(const Duration(minutes: 2));
      expect(await directory.search('d'), hasLength(1));
      expect((await directory.lookup(42))!.feedUrl, 'https://f.example/rss');
      expect(asked.last.path, '/lookup');
    });

    test('client: errors become PodcastException', () async {
      final busy = PodcastDirectory(
        client: MockClient((_) async => http.Response('', 429)),
      );
      await expectLater(
        busy.top(),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'e',
            PodcastError.busy,
          ),
        ),
      );
      final html = PodcastDirectory(
        client: MockClient((_) async => http.Response('<html>', 200)),
      );
      await expectLater(
        html.search('x'),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'e',
            PodcastError.notFeed,
          ),
        ),
      );
      final offline = PodcastDirectory(
        client: MockClient(
          (_) async => throw http.ClientException('no network'),
        ),
      );
      await expectLater(
        offline.search('x'),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'e',
            PodcastError.network,
          ),
        ),
      );
      expect(PodcastDirectory.country('FR'), 'fr');
      expect(PodcastDirectory.country('../x'), 'us');
      expect(PodcastDirectory.country(null), 'us');
    });
  });

  group('feed fetcher', () {
    http.StreamedResponse streamed(
      String body, {
      int status = 200,
      Map<String, String> headers = const {},
    }) => http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      headers: headers,
    );

    test('an http feed is asked over https first', () async {
      final asked = <Uri>[];
      final fetcher = PodcastFeedFetcher(
        client: MockClient.streaming((request, _) async {
          asked.add(request.url);
          return streamed(realFeed, headers: {'etag': '"v1"'});
        }),
      );
      final result = await fetcher.fetch('http://feeds.example.com/show.xml');
      expect(asked.single.toString(), 'https://feeds.example.com/show.xml');
      expect(result.url, 'https://feeds.example.com/show.xml');
      expect(result.etag, '"v1"');
      expect(result.feed!.episodes, hasLength(3));
    });

    test('falls back to plain HTTP when https is out of reach', () async {
      final asked = <Uri>[];
      final fetcher = PodcastFeedFetcher(
        client: MockClient.streaming((request, _) async {
          asked.add(request.url);
          if (request.url.isScheme('https')) {
            throw http.ClientException('handshake');
          }
          return streamed(realFeed);
        }),
      );
      final result = await fetcher.fetch('http://feeds.example.com/show.xml');
      expect(asked.map((u) => u.scheme), ['https', 'http']);
      expect(result.url, 'http://feeds.example.com/show.xml');
    });

    test('an https page that is not a feed is not retried over http', () async {
      var calls = 0;
      final fetcher = PodcastFeedFetcher(
        client: MockClient.streaming((request, _) async {
          calls++;
          return streamed('<html><body>Not here</body></html>');
        }),
      );
      await expectLater(
        fetcher.fetch('http://feeds.example.com/show.xml'),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'e',
            PodcastError.notFeed,
          ),
        ),
      );
      expect(calls, 1);
    });

    test('unchanged feeds: ETag sent, 304 understood', () async {
      final fetcher = PodcastFeedFetcher(
        client: MockClient.streaming((request, _) async {
          expect(request.headers['If-None-Match'], '"v1"');
          return streamed('', status: 304);
        }),
      );
      final result = await fetcher.fetch(feedUrl, etag: '"v1"');
      expect(result.notModified, isTrue);
      expect(result.etag, '"v1"');
    });

    test('reads at most maxBytes and keeps the complete episodes', () async {
      final body = utf8.encode(_bigFeed(200));
      final fetcher = PodcastFeedFetcher(
        maxBytes: body.length ~/ 3,
        client: MockClient.streaming((request, _) async {
          // Sent in small pieces, like a network.
          final chunks = <List<int>>[
            for (var i = 0; i < body.length; i += 4096)
              body.sublist(i, i + 4096 > body.length ? body.length : i + 4096),
          ];
          return http.StreamedResponse(Stream.fromIterable(chunks), 200);
        }),
      );
      final result = await fetcher.fetch(feedUrl);
      final feed = result.feed!;
      expect(feed.truncated, isTrue);
      expect(feed.episodes.length, inInclusiveRange(40, 80));
      expect(feed.episodes.first.title, 'Episode 200');
    });

    test('server errors and refused addresses', () async {
      final fetcher = PodcastFeedFetcher(
        client: MockClient.streaming(
          (request, _) async => streamed('', status: 500),
        ),
      );
      await expectLater(
        fetcher.fetch(feedUrl),
        throwsA(
          isA<PodcastException>().having(
            (e) => e.error,
            'e',
            PodcastError.network,
          ),
        ),
      );
      expect(PodcastFeedFetcher.candidates('file:///etc/passwd'), isEmpty);
      expect(PodcastFeedFetcher.candidates('https://localhost/rss'), isEmpty);
      expect(
        PodcastFeedFetcher.candidates('https://u:p@x.example/rss'),
        isEmpty,
      );
      expect(
        PodcastFeedFetcher.candidates('http://x.example:8080/rss')
            .map((u) => '$u'),
        ['https://x.example:8080/rss', 'http://x.example:8080/rss'],
      );
    });

    test('Latin-1 feeds are decoded as such', () {
      final bytes = Uint8List.fromList(
        latin1.encode(
          '<?xml version="1.0" encoding="ISO-8859-1"?><rss><channel>'
          '<title>Café</title></channel></rss>',
        ),
      );
      final text = decodeFeedBytes(bytes);
      expect(parsePodcastFeed(text, feedUrl: feedUrl).show.title, 'Café');
      expect(decodeFeedBytes(Uint8List.fromList(utf8.encode('é'))), 'é');
    });
  });
}
