// Breeze 3.3: a TV opens at once. YouTube's related songs go through one
// door (lib/ongaku/reco/related_songs.dart), a few at a time and never on
// the UI thread, and the app knows it is on a TV before its first picture.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:musify/ongaku/home/home_feed.dart' show homeRequestTimeout;
import 'package:musify/ongaku/reco/related_songs.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _ids = ['dQw4w9WgXcQ', '9bZkp7q19f0', 'kJQP7kiw5Fk'];

final _any = http.Request('GET', Uri.parse('https://www.youtube.com/'));

Map<String, dynamic> _compact(String id, {String length = '3:30'}) => {
  'compactVideoRenderer': {
    'videoId': id,
    'title': {'simpleText': 'Song $id'},
    'longBylineText': {
      'runs': [
        {
          'text': 'Artist',
          'navigationEndpoint': {
            'browseEndpoint': {'browseId': 'UC38IQsAvIsxxjztdMZQtwHA'},
          },
        },
      ],
    },
    'publishedTimeText': {'simpleText': '1 day ago'},
    'lengthText': {'simpleText': length},
    'viewCountText': {'simpleText': '12 views'},
  },
};

/// What both `next` and the watch page hold.
String _data(List<String> ids) => jsonEncode({
  'contents': {
    'twoColumnWatchNextResults': {
      'secondaryResults': {
        'secondaryResults': {
          'results': [
            {'chipCloudRenderer': <String, dynamic>{}},
            {
              'itemSectionRenderer': {
                'contents': [for (final id in ids) _compact(id)],
              },
            },
          ],
        },
      },
    },
  },
});

String _page(List<String> ids) =>
    '<html><head><meta property="og:url" content="u"></head><body>'
    '<div id="player"></div>'
    '<script>var ytInitialData = ${_data(ids)};</script></body></html>';

Video _video(String id) => Video(
  VideoId(id),
  id,
  'Artist',
  ChannelId('UC38IQsAvIsxxjztdMZQtwHA'),
  null,
  null,
  null,
  '',
  const Duration(minutes: 3),
  ThumbnailSet(id),
  const [],
  const Engagement(0, null, null),
  false,
);

void main() {
  tearDown(() {
    BreezeRelated.reset();
    BreezeTv.debugSet(false);
  });

  group('the request', () {
    late List<String> asked;

    YoutubeExplode client(http.Response Function(http.Request) answer) =>
        YoutubeExplode(
          httpClient: YoutubeHttpClient(
            MockClient((request) async {
              asked.add('${request.method} ${request.url.path}');
              return answer(request);
            }),
          ),
        );

    setUp(() => asked = []);

    test('the light answer is enough: no watch page', () async {
      final yt = client((_) => http.Response(_data(_ids), 200, request: _any));
      final videos = await yt.videos.getRelated('fJ9rUzIMcZQ');
      expect([for (final v in videos) v.id.value], _ids);
      expect(videos.first.duration, const Duration(minutes: 3, seconds: 30));
      expect(asked, ['POST /youtubei/v1/next']);
    });

    test('nothing in it: the watch page, once', () async {
      final yt = client(
        (request) => request.method == 'POST'
            ? http.Response('{}', 200, request: _any)
            : http.Response(_page(_ids), 200, request: _any),
      );
      final videos = await yt.videos.getRelated('fJ9rUzIMcZQ');
      expect([for (final v in videos) v.id.value], _ids);
      expect(asked, ['POST /youtubei/v1/next', 'GET /watch']);
    });
  });

  group('one door', () {
    late Map<String, Completer<List<Video>>> running;
    late List<String> order;

    setUp(() {
      running = {};
      order = [];
      BreezeRelated.fetch = (id) {
        order.add(id);
        return (running[id] = Completer()).future;
      };
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('a TV asks two at a time, the next one takes the place left, and '
        'a song somebody waits for goes first', () async {
      BreezeTv.debugSet(true);
      final answers = [for (var i = 0; i < 5; i++) BreezeRelated.of('home$i')];
      final next = BreezeRelated.of('next', first: true);
      await settle();
      expect(order, ['home0', 'home1']);
      running['home0']!.complete([_video(_ids[0])]);
      await settle();
      expect(order, ['home0', 'home1', 'next']);
      // One that fails leaves its place too.
      final failed = expectLater(answers[1], throwsStateError);
      running['home1']!.completeError(StateError('no'));
      await settle();
      await failed;
      expect(order, ['home0', 'home1', 'next', 'home2']);
      for (final id in ['next', 'home2', 'home3', 'home4']) {
        await settle();
        running[id]!.complete([_video(_ids[1])]);
      }
      await Future.wait([next, answers[2], answers[3], answers[4]]);
      // The door is free again.
      final after = [for (var i = 0; i < 3; i++) BreezeRelated.of('late$i')];
      await settle();
      expect(order.where((id) => id.startsWith('late')), ['late0', 'late1']);
      for (var i = 0; i < 3; i++) {
        await settle();
        running['late$i']!.complete(const []);
      }
      await Future.wait(after);
    });

    test('a phone asks five at a time', () async {
      final answers = [for (var i = 0; i < 7; i++) BreezeRelated.of('home$i')];
      await settle();
      expect(order, hasLength(5));
      for (var i = 0; i < 7; i++) {
        await settle();
        running['home$i']!.complete(const []);
      }
      await Future.wait(answers);
    });

    test('the same song is asked once, then kept half an hour; an empty '
        'answer is not kept', () async {
      var now = DateTime(2026, 12, 26, 16);
      BreezeRelated.clock = () => now;
      final twice = [BreezeRelated.of('a'), BreezeRelated.of('a')];
      await settle();
      running['a']!.complete([_video(_ids[0])]);
      expect((await Future.wait(twice)).map((v) => v.length), [1, 1]);
      expect(await BreezeRelated.of('a'), hasLength(1));
      expect(order, ['a']);

      now = now.add(const Duration(minutes: 31));
      final again = BreezeRelated.of('a');
      await settle();
      running['a']!.complete(const []);
      expect(await again, isEmpty);
      final third = BreezeRelated.of('a');
      await settle();
      running['a']!.complete(const []);
      await third;
      expect(order, ['a', 'a', 'a']);
    });
  });

  test('a TV leaves its queue the time it needs', () {
    expect(homeRequestTimeout, const Duration(seconds: 25));
    BreezeTv.debugSet(true);
    expect(homeRequestTimeout, const Duration(seconds: 90));
  });

  // The phone's Home shown first turned the TV to portrait and back, and
  // asked YouTube for everything twice.
  test('the app knows it is on a TV before its first picture', () {
    final main = File('lib/main.dart').readAsStringSync();
    final body = main.substring(main.indexOf('void main() async {'));
    final detect = body.indexOf('await BreezeTv.detect()');
    expect(detect, isPositive);
    expect(detect, lessThan(body.indexOf('runApp(')));
  });

  test('nobody reads a watch page for related songs any more', () {
    final users = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('getRelatedVideos('))
          file.path,
    ];
    expect(users, isEmpty);
  });
}
