// Podcasts (Breeze 2.1): subscriptions, places reached per episode, the
// source layer and the position keeper. Hive in memory, no network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_downloads.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/podcasts/podcast_playback.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show isSignalId;
import 'package:musify/ongaku/sources/ondea_source.dart';

const feedUrl = 'https://feeds.example.com/show.xml';

String feedXml({int episodes = 3, String title = 'Science Hour'}) =>
    '''<?xml version="1.0"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
<channel><title>$title</title><itunes:author>Lab</itunes:author>
${[for (var i = episodes; i > 0; i--) '''<item><title>Ep $i</title><guid>g$i</guid>
<pubDate>0$i Dec 2026 08:00:00 GMT</pubDate><itunes:duration>10:00</itunes:duration>
<enclosure url="http://cdn.example.com/$i.mp3" type="audio/mpeg"/></item>'''].join('\n')}
</channel></rss>''';

PodcastFeedFetcher fakeFetcher({
  String Function()? body,
  List<Uri>? asked,
  bool online = true,
}) => PodcastFeedFetcher(
  client: MockClient.streaming((request, _) async {
    asked?.add(request.url);
    if (!online) throw http.ClientException('offline');
    return http.StreamedResponse(
      Stream.value(utf8.encode((body ?? feedXml)())),
      200,
    );
  }),
);

void main() {
  late Directory directory;
  var boxCount = 0;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_podcasts');
    Hive.init(directory.path);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<(Box, Box)> boxes() async {
    boxCount++;
    return (
      await Hive.openBox('p$boxCount', bytes: Uint8List(0)),
      await Hive.openBox('f$boxCount', bytes: Uint8List(0)),
    );
  }

  final now = DateTime.utc(2026, 12, 8, 12);

  Future<PodcastLibrary> library({PodcastFeedFetcher? fetcher}) async {
    final (box, feeds) = await boxes();
    return PodcastLibrary(
      fetcherOverride: fetcher ?? fakeFetcher(),
      clock: () => now,
    )..attach(box, feeds);
  }

  test('subscribe, read the feed, new episodes, kept in the boxes', () async {
    final (box, feeds) = await boxes();
    final lib = PodcastLibrary(fetcherOverride: fakeFetcher(), clock: () => now)
      ..attach(box, feeds);
    expect(lib.hasSubscriptions, isFalse);

    final feed = await lib.refresh('http://feeds.example.com/show.xml');
    expect(feed!.show.feedUrl, 'https://feeds.example.com/show.xml');
    lib.subscribe(feed.show);
    expect(lib.isSubscribed(feedUrl), isTrue);
    expect(lib.isSubscribed('http://www.feeds.example.com/show.xml'), isTrue);

    final fresh = lib.newEpisodes();
    expect(fresh.map((e) => e.episode.title), ['Ep 3', 'Ep 2', 'Ep 1']);
    expect(fresh.first.show.title, 'Science Hour');

    lib.markPlayed(fresh.first.episode.key, true);
    expect(lib.newEpisodes().map((e) => e.episode.title), ['Ep 2', 'Ep 1']);

    // A new library on the same boxes finds everything again.
    final again = PodcastLibrary(clock: () => now)..attach(box, feeds);
    expect(again.subscriptions.single.title, 'Science Hour');
    expect(again.feedOf(feedUrl)!.episodes, hasLength(3));
    expect(again.progressOf(fresh.first.episode.key).played, isTrue);
    expect(
      await again.audioUrlOf(fresh[1].episode.key),
      'http://cdn.example.com/2.mp3',
    );

    lib.unsubscribe(feedUrl);
    expect(lib.hasSubscriptions, isFalse);
    expect(lib.newEpisodes(), isEmpty);
  });

  test('a refresh shares one request and respects maxAge', () async {
    final asked = <Uri>[];
    final lib = await library(fetcher: fakeFetcher(asked: asked));
    await Future.wait([lib.refresh(feedUrl), lib.refresh(feedUrl)]);
    expect(asked, hasLength(1));
    await lib.refresh(feedUrl, maxAge: const Duration(hours: 1));
    expect(asked, hasLength(1));
    await lib.refresh(feedUrl);
    expect(asked, hasLength(2));
  });

  test('an unreachable feed keeps what was known', () async {
    var online = true;
    final lib = await library(
      fetcher: PodcastFeedFetcher(
        client: MockClient.streaming((request, _) async {
          if (!online) throw http.ClientException('offline');
          return http.StreamedResponse(
            Stream.value(utf8.encode(feedXml())),
            200,
          );
        }),
      ),
    );
    final feed = await lib.refresh(feedUrl);
    lib.subscribe(feed!.show);
    online = false;
    await expectLater(lib.refresh(feedUrl), throwsA(isA<PodcastException>()));
    expect(lib.feedOf(feedUrl)!.episodes, hasLength(3));
    await lib.refreshSubscriptions(maxAge: Duration.zero); // never throws
    expect(lib.isRefreshing(feedUrl), isFalse);
  });

  test('places reached: saved, resumed, heard near the end', () async {
    final lib = await library();
    final feed = await lib.refresh(feedUrl);
    final key = feed!.episodes.first.key;
    const total = Duration(minutes: 10);

    expect(lib.progressOf(key), same(EpisodeProgress.none));
    lib.savePosition(key, const Duration(minutes: 4), total);
    var progress = lib.progressOf(key);
    expect(progress.started, isTrue);
    expect(progress.position, const Duration(minutes: 4));
    expect(progress.fraction, closeTo(0.4, 0.001));

    // The last 45 seconds count as heard, and the place goes back to 0.
    lib.savePosition(key, const Duration(minutes: 9, seconds: 30), total);
    progress = lib.progressOf(key);
    expect(progress.played, isTrue);
    expect(progress.position, Duration.zero);
    expect(progress.started, isFalse);

    lib.markPlayed(key, false);
    expect(lib.progressOf(key).played, isFalse);

    // Short positions are not "started".
    lib.savePosition(key, const Duration(seconds: 5), total);
    expect(lib.progressOf(key).started, isFalse);

    expect(
      podcastNearEnd(const Duration(seconds: 20), const Duration(seconds: 60)),
      isFalse,
    );
    expect(
      podcastNearEnd(const Duration(seconds: 58), const Duration(seconds: 60)),
      isTrue,
    );
    expect(podcastNearEnd(const Duration(minutes: 5), null), isFalse);
  });

  test('downloads stay out of the backed-up box', () async {
    final (box, feeds) = await boxes();
    final lib = PodcastLibrary(clock: () => now)..attach(box, feeds);
    final file = File('${directory.path}/0123456789abcdef01234567.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    const key = '0123456789abcdef01234567';
    lib.setDownloaded(key, file.path);
    expect(lib.downloadedPath(key), file.path);
    expect(box.keys.where((k) => '$k'.startsWith('d:')), isEmpty);
    expect(feeds.get('d:$key'), file.path);
    file.deleteSync();
    expect(lib.downloadedPath(key), isNull, reason: 'file gone');
    lib.setDownloaded(key, null);
    expect(feeds.get('d:$key'), isNull);
  });

  test(
    'downloads: https only, audio only, then played from the file',
    () async {
      final lib = await library();
      final feed = await lib.refresh(feedUrl);
      final episodes = feed!.episodes;
      final asked = <Uri>[];
      final root = await directory.createTemp('downloads');
      http.StreamedResponse Function(Uri url) answer = (url) => _Landed(
        Stream.value([1, 2, 3, 4]),
        200,
        url: url,
        headers: {'content-type': 'audio/mpeg'},
      );
      final downloads = PodcastDownloads(
        libraryOverride: lib,
        root: () => root.path,
        client: _FakeClient((url) {
          asked.add(url);
          return answer(url);
        }),
      );

      // The feed's plain-HTTP audio is asked over https, kept under its key.
      expect(await downloads.download(episodes[0]), isTrue);
      expect(asked.single.toString(), 'https://cdn.example.com/3.mp3');
      final path = lib.downloadedPath(episodes[0].key)!;
      expect(path, endsWith('/podcasts/${episodes[0].key}.mp3'));
      expect(File(path).readAsBytesSync(), [1, 2, 3, 4]);
      expect(lib.songOf(episodes[0])['audioPath'], path);
      expect(downloads.isDownloading(episodes[0].key), isFalse);

      // A web page instead of audio, a redirect to plain HTTP, too large:
      // nothing kept, no partial file left.
      answer = (url) => _Landed(
        Stream.value(utf8.encode('<html></html>')),
        200,
        url: url,
        headers: {'content-type': 'text/html'},
      );
      expect(await downloads.download(episodes[1]), isFalse);
      answer = (url) => _Landed(
        Stream.value([1, 2, 3]),
        200,
        url: url.replace(scheme: 'http'),
        headers: {'content-type': 'audio/mpeg'},
      );
      expect(await downloads.download(episodes[1]), isFalse);
      answer = (url) => _Landed(
        Stream.value([1]),
        200,
        url: url,
        contentLength: podcastMaxDownloadBytes + 1,
      );
      expect(await downloads.download(episodes[1]), isFalse);
      expect(lib.isDownloaded(episodes[1].key), isFalse);
      expect(Directory('${root.path}/podcasts').listSync().map((f) => f.path), [
        path,
      ]);

      await downloads.remove(episodes[0].key);
      expect(File(path).existsSync(), isFalse);
      expect(lib.songOf(episodes[0])['audioPath'], isNull);
    },
  );

  test('the source layer plays episodes from the library', () async {
    final lib = await library();
    final feed = await lib.refresh(feedUrl);
    final previous = PodcastLibrary.instance;
    PodcastLibrary.instance = lib;
    addTearDown(() => PodcastLibrary.instance = previous);
    registerOndeaSource(const PodcastSource());

    final episode = feed!.episodes.first;
    expect(
      await ondeaSourceStreamUrl(episode.songId),
      'http://cdn.example.com/3.mp3',
    );
    // Plain HTTP goes through the player's local proxy.
    expect(
      ondeaSourceStreamHeaders(
        episode.toSong(feed.show),
        Uri.parse(episode.audioUrl),
      ),
      isNotNull,
    );
    expect(await ondeaSourceStreamUrl('src:podcast:../../etc'), isNull);
    expect(
      await ondeaSourceStreamUrl('src:podcast:ffffffffffffffffffffffff'),
      isNull,
    );
  });

  test('podcast episodes are not taste signals', () {
    expect(isSignalId('dQw4w9WgXcQ'), isTrue);
    expect(isSignalId('src:jellyfin:abc'), isTrue);
    expect(isSignalId('src:podcast:0123456789abcdef01234567'), isFalse);
  });

  test('Accueil has a Podcasts section, shown as it comes', () {
    expect(HomeLayout.standard.visible, contains(HomeSection.podcasts));
    // An Accueil saved before 2.1 gets it at the end.
    final old = HomeLayout.read(
      [
        for (final s in HomeSection.values)
          if (s != HomeSection.podcasts) s.name,
      ],
      const ['radios'],
    );
    expect(old.order.last, HomeSection.podcasts);
    expect(old.visible, contains(HomeSection.podcasts));
  });

  group('position keeper', () {
    late PodcastLibrary lib;
    late StreamController<MediaItem?> items;
    late StreamController<PlayerState> states;
    late Duration position;
    late List<Duration> seeks;
    late PodcastPositionKeeper keeper;
    late PodcastEpisode episode;

    setUp(() async {
      lib = await library();
      episode = (await lib.refresh(feedUrl))!.episodes.first;
      items = StreamController();
      states = StreamController();
      position = Duration.zero;
      seeks = [];
      keeper = PodcastPositionKeeper(
        library: lib,
        items: items.stream,
        states: states.stream,
        position: () => position,
        duration: () => const Duration(minutes: 10),
        seek: (to) async {
          seeks.add(to);
          position = to;
        },
        every: const Duration(milliseconds: 20),
      )..start();
    });

    tearDown(() {
      keeper.dispose();
      items.close();
      states.close();
    });

    MediaItem item(String ytid) =>
        MediaItem(id: ytid, title: 't', extras: {'ytid': ytid});

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    test('goes back to where the episode was left', () async {
      lib.savePosition(episode.key, const Duration(minutes: 3), null);
      // The previous song is still ready when the episode is announced.
      position = const Duration(minutes: 2);
      items.add(item(episode.songId));
      states.add(PlayerState(true, ProcessingState.ready));
      await settle();
      expect(seeks, isEmpty, reason: 'ready of the previous song');

      position = Duration.zero;
      states
        ..add(PlayerState(false, ProcessingState.loading))
        ..add(PlayerState(true, ProcessingState.ready));
      await settle();
      expect(seeks, [const Duration(minutes: 3)]);
      expect(keeper.currentKey, episode.key);

      position = const Duration(minutes: 5);
      await settle();
      expect(lib.progressOf(episode.key).position, const Duration(minutes: 5));
    });

    test('saves on pause, heard at the end; music is left alone', () async {
      items.add(item(episode.songId));
      states
        ..add(PlayerState(false, ProcessingState.loading))
        ..add(PlayerState(true, ProcessingState.ready));
      await settle();
      expect(seeks, isEmpty);
      position = const Duration(minutes: 1, seconds: 10);
      states.add(PlayerState(false, ProcessingState.ready));
      await settle();
      expect(
        lib.progressOf(episode.key).position,
        const Duration(minutes: 1, seconds: 10),
      );
      states.add(PlayerState(false, ProcessingState.completed));
      await settle();
      expect(lib.progressOf(episode.key).played, isTrue);

      items.add(item('dQw4w9WgXcQ'));
      position = const Duration(minutes: 2);
      states
        ..add(PlayerState(false, ProcessingState.loading))
        ..add(PlayerState(true, ProcessingState.ready));
      await settle();
      expect(keeper.currentKey, isNull);
      expect(lib.progressOf(episode.key).played, isTrue);
    });
  });
}

/// A response that says where redirects led (as the platform clients do).
class _Landed extends http.StreamedResponse
    implements http.BaseResponseWithUrl {
  _Landed(
    super.stream,
    super.statusCode, {
    required this.url,
    super.contentLength,
    super.headers,
  });

  @override
  final Uri url;
}

/// Hands back [answer]'s response as it is (MockClient copies it and
/// drops where redirects led).
class _FakeClient extends http.BaseClient {
  _FakeClient(this.answer);

  final http.StreamedResponse Function(Uri url) answer;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      answer(request.url);
}
