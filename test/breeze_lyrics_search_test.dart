// Breeze 2.4: finding a song from a few words of its lyrics: the matcher,
// the client (LRCLIB through a MockClient, no network) and the « Paroles »
// chip of the Search tab.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/lyrics/lyrics_search.dart';
import 'package:musify/ongaku/lyrics/lyrics_search_view.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show nowPlayingStream;
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/unified_search_view.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/settings_manager.dart' show offlineMode;

Map<String, dynamic> _song(String id, String title, String artist) => {
  'id': 0,
  'ytid': id,
  'title': title,
  'artist': artist,
  'image': '',
  'highResImage': '',
  'lowResImage': '',
  'duration': 200,
  'isLive': false,
};

final _bohemian = _song('aaaaaaaaaa1', 'Bohemian Rhapsody', 'Queen');
final _cover = _song('aaaaaaaaaa2', 'Real Life (Official Video)', 'Someone');
final _other = _song('aaaaaaaaaa3', 'Fantasy', 'Other Band');

const _lyrics =
    'Is this the real life?\nIs this just fantasy?\n'
    'Caught in a landslide\nNo escape from reality';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

LyricsSearch _search(
  MockClientHandler handler, {
  List<Map> songs = const [],
  int maxChecked = 6,
}) => LyricsSearch(
  client: MockClient(handler),
  candidates: (_) async => songs,
  pause: Duration.zero,
  timeout: const Duration(milliseconds: 300),
  maxChecked: maxChecked,
);

void main() {
  group('looksLikeLyrics', () {
    test('three words or more', () {
      expect(looksLikeLyrics('daft punk'), isFalse);
      expect(looksLikeLyrics('Queen'), isFalse);
      expect(looksLikeLyrics(''), isFalse);
      expect(looksLikeLyrics('  !!  ?? '), isFalse);
      expect(looksLikeLyrics('is this the real life'), isTrue);
      expect(looksLikeLyrics("J'ai demandé à la lune"), isTrue);
    });
  });

  group('findLyricLine', () {
    test('the words in a row, whatever the case, accents and punctuation', () {
      expect(
        findLyricLine(_lyrics, 'IS THIS just fantasy'),
        'Is this just fantasy?',
      );
      expect(
        findLyricLine(
          'Et si tu n’existais pas\nDis-moi pourquoi',
          'si tu n\'existais pas',
        ),
        'Et si tu n’existais pas',
      );
      expect(
        findLyricLine('Où sont les étés, là-bas ?', 'ou sont les etes'),
        'Où sont les étés, là-bas ?',
      );
    });

    test('across a line break: the line where it starts', () {
      expect(
        findLyricLine(_lyrics, 'real life is this just'),
        'Is this the real life?',
      );
      // Not across two breaks.
      expect(
        findLyricLine('one two\nthree\nfour five', 'two three four'),
        isNull,
      );
    });

    test('LRC and word tags are ignored', () {
      expect(
        findLyricLine(
          '[00:01.00]<00:01.00>Is <00:01.20>this the real life?\n[00:03.00]Next',
          'is this the real life',
        ),
        'Is this the real life?',
      );
    });

    test('one misheard word passes in a phrase of five or more, not less', () {
      expect(
        findLyricLine(_lyrics, 'caught in the landslide no escape'),
        'Caught in a landslide',
      );
      expect(findLyricLine(_lyrics, 'caught on a landslide'), isNull);
      expect(
        findLyricLine(_lyrics, 'two totally different words here'),
        isNull,
      );
    });

    test('words out of order, empty lyrics, a single word: no match', () {
      expect(findLyricLine(_lyrics, 'fantasy just this is'), isNull);
      expect(findLyricLine('', 'is this the real life'), isNull);
      expect(findLyricLine(_lyrics, 'fantasy'), isNull);
    });
  });

  group('LyricsSearch', () {
    test(
      'candidates come first; confirmed ones move up with their line',
      () async {
        final asked = <Uri>[];
        final search = _search((request) async {
          asked.add(request.url);
          expect(request.headers['User-Agent'], contains('Breeze'));
          return switch (request.url.queryParameters['track_name']) {
            'Bohemian Rhapsody' => _json({
              'id': 1,
              'plainLyrics': _lyrics,
              'syncedLyrics': null,
            }),
            'Fantasy' => _json({'plainLyrics': 'Other words entirely'}),
            _ => _json({'message': 'Failed to find', 'statusCode': 404}, 404),
          };
        }, songs: [_cover, _other, _bohemian]);

        final states = await search.search('is this the real life').toList();
        // First the candidates in YouTube Music's order, nothing confirmed.
        expect(states.first.map((h) => h.song['ytid']), [
          'aaaaaaaaaa2',
          'aaaaaaaaaa3',
          'aaaaaaaaaa1',
        ]);
        expect(states.first.any((h) => h.confirmed), isFalse);
        // Then the confirmed one first, with the line found.
        final last = states.last;
        expect(last.first.song['ytid'], 'aaaaaaaaaa1');
        expect(last.first.line, 'Is this the real life?');
        expect(last.skip(1).any((h) => h.confirmed), isFalse);
        expect(last, hasLength(3));

        // LRCLIB over HTTPS, its documented endpoint and parameters; the
        // title is asked without « (Official Video) ».
        expect(asked, hasLength(3));
        for (final uri in asked) {
          expect(uri.scheme, 'https');
          expect(uri.host, 'lrclib.net');
          expect(uri.path, '/api/get');
          expect(
            uri.queryParameters.keys,
            containsAll(['track_name', 'artist_name']),
          );
          expect(uri.queryParameters['duration'], '200');
        }
        expect(asked.first.queryParameters['track_name'], 'Real Life');

        // Asked again: from memory, nothing sent.
        final again = await search.search('Is this the REAL life?').toList();
        expect(again.single.first.line, 'Is this the real life?');
        expect(asked, hasLength(3));
      },
    );

    test('synced lyrics confirm too when there is no plain text', () async {
      final search = _search(
        (_) async => _json({
          'plainLyrics': null,
          'syncedLyrics': '[00:01.00]Is this the real life?\n[00:04.00]Is this just fantasy?',
        }),
        songs: [_bohemian],
      );
      final last = (await search.search('is this just fantasy').toList()).last;
      expect(last.single.line, 'Is this just fantasy?');
    });

    test('only the first candidates are checked', () async {
      var requests = 0;
      final search = _search(
        (_) async {
          requests++;
          return _json({'plainLyrics': _lyrics});
        },
        songs: [
          for (var i = 0; i < 9; i++) _song('bbbbbbbbbb$i', 'Song $i', 'Band'),
        ],
        maxChecked: 4,
      );
      final last = (await search.search('is this the real life').toList()).last;
      expect(requests, 4);
      expect(last.where((h) => h.confirmed), hasLength(4));
      expect(last, hasLength(9));
    });

    test('bad answers never throw: the song stays a candidate', () async {
      final answers = <http.Response>[
        http.Response('<html>not json</html>', 200),
        _json(['a', 'list']),
        _json({'plainLyrics': 42, 'syncedLyrics': false}),
        http.Response.bytes(List.filled(LyricsSearch.maxBytes + 1, 0x20), 200),
        _json({'plainLyrics': ''}),
        _json({'message': 'duration: must be between 1 and 3600'}, 400),
      ];
      var i = 0;
      final search = _search(
        (_) async => answers[i++],
        songs: [
          for (var n = 0; n < 6; n++) _song('cccccccccc$n', 'Song $n', 'Band'),
        ],
      );
      final states = await search.search('is this the real life').toList();
      expect(i, 6);
      expect(states.last, hasLength(6));
      expect(states.last.any((h) => h.confirmed), isFalse);
    });

    test('LRCLIB busy (429) or down: checking stops, candidates stay, and '
        'the answer is not kept', () async {
      for (final status in [429, 503]) {
        var requests = 0;
        final search = _search((_) async {
          requests++;
          return _json({'name': 'RateLimitExceeded'}, status);
        }, songs: [_bohemian, _other, _cover]);
        final states = await search.search('is this the real life').toList();
        expect(requests, 1, reason: '$status');
        expect(states.last, hasLength(3));
        // Asked again later: LRCLIB is tried again.
        await search.search('is this the real life').toList();
        expect(requests, 2);
      }
    });

    test('a slow or unreachable LRCLIB: the candidates still come', () async {
      final slow = _search((_) async {
        await Future<void>.delayed(const Duration(seconds: 2));
        return _json({'plainLyrics': _lyrics});
      }, songs: [_bohemian]);
      final states = await slow.search('is this the real life').toList();
      expect(states.last.single.confirmed, isFalse);

      final down = _search(
        (_) async => throw const SocketException('no network'),
        songs: [_bohemian],
      );
      expect(
        (await down.search('is this the real life').toList()).last,
        hasLength(1),
      );
    });

    test(
      'no candidates, candidates that fail, odd songs, short queries',
      () async {
        var requests = 0;
        Future<http.Response> handler(http.Request _) async {
          requests++;
          return _json({'plainLyrics': _lyrics});
        }

        expect(
          (await _search(
            handler,
          ).search('is this the real life').toList()).single,
          isEmpty,
        );
        final failing = LyricsSearch(
          client: MockClient(handler),
          candidates: (_) async => throw StateError('YouTube Music is down'),
          pause: Duration.zero,
        );
        expect(
          (await failing.search('is this the real life').toList()).single,
          isEmpty,
        );
        // Songs without an id or a title are left out; without an artist
        // they are not checked (LRCLIB needs one).
        final odd = _search(
          handler,
          songs: [
            {'title': 'No id'},
            {'ytid': 'dddddddddd1', 'title': '  '},
            {'ytid': 12, 'title': 'Bad id'},
            _song('dddddddddd2', 'No artist', ''),
          ],
        );
        final states = await odd.search('is this the real life').toList();
        expect(states.last.single.song['ytid'], 'dddddddddd2');
        expect(requests, 0);
        expect(
          (await _search(
            handler,
            songs: [_bohemian],
          ).search('fantasy').toList()).single,
          isEmpty,
        );
      },
    );
  });

  group('the « Paroles » chip of Search', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('breeze_lyrics_search');
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name, bytes: Uint8List(0));
      }
      nowPlayingStream = () => const Stream.empty();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => directory.path,
          );
    });

    tearDownAll(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    setUp(() {
      searchHistoryNotifier.value = [];
      offlineMode.value = false;
    });

    final asked = <String>[];
    OndeaSearchSources sources() => OndeaSearchSources(
      songs: (q) async => [_other],
      artists: (q) async => const [],
      albums: (q) async => const [],
      playlists: (q) async => const [],
      radios: (q, {online = true}) async => const <WorldStation>[],
      phone: (q) => const [],
      suggestions: (q) async => const [],
    );

    LyricsSearch lyricsSearch() => LyricsSearch(
      client: MockClient(
        (request) async =>
            request.url.queryParameters['track_name'] == 'Bohemian Rhapsody'
            ? _json({'plainLyrics': _lyrics})
            : _json({'statusCode': 404}, 404),
      ),
      candidates: (q) async {
        asked.add(q);
        return q.contains('nothing') ? const [] : [_cover, _bohemian];
      },
      pause: Duration.zero,
    );

    Widget app(LyricsSearch search) => MaterialApp(
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: OndeaUnifiedSearch(sources: sources(), lyricsSearch: search),
      ),
    );

    Future<void> submit(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('a phrase offers « Paroles » after « Tout »; choosing it '
        'lists the songs with these lyrics, the line found under them', (
      tester,
    ) async {
      asked.clear();
      await tester.pumpWidget(app(lyricsSearch()));
      await submit(tester, 'is this the real life');

      final chip = find.text('Paroles');
      expect(chip, findsOneWidget);
      // Right after « Tout », before « Titres ».
      expect(
        tester.getTopLeft(chip).dx,
        greaterThan(tester.getTopLeft(find.text('Tout')).dx),
      );
      expect(
        tester.getTopLeft(chip).dx,
        lessThan(tester.getTopLeft(find.text('Titres').first).dx),
      );
      // Nothing is asked before the chip is chosen.
      expect(asked, isEmpty);
      expect(find.byType(LyricsSearchSliver), findsNothing);

      await tester.tap(chip);
      await settle(tester);
      expect(asked, ['is this the real life']);
      expect(find.text('Avec ces paroles'), findsOneWidget);
      expect(find.text('Bohemian Rhapsody'), findsOneWidget);
      expect(find.text('« Is this the real life? »'), findsOneWidget);
      // The unconfirmed candidate stays, below.
      expect(find.text('Peut-être'), findsOneWidget);
      final maybe = find.byKey(const ValueKey('lyrics-maybe-aaaaaaaaaa2'));
      expect(maybe, findsOneWidget);
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('lyrics-hit-aaaaaaaaaa1')))
            .dy,
        lessThan(tester.getTopLeft(maybe).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a name or a title (two words) does not offer it, and a new '
        'short query leaves « Paroles »', (tester) async {
      asked.clear();
      await tester.pumpWidget(app(lyricsSearch()));
      await submit(tester, 'daft punk');
      expect(find.text('Tout'), findsOneWidget);
      expect(find.text('Paroles'), findsNothing);

      await submit(tester, 'is this the real life');
      await tester.tap(find.text('Paroles'));
      await settle(tester);
      expect(find.byType(LyricsSearchSliver), findsOneWidget);

      await submit(tester, 'queen');
      expect(find.text('Paroles'), findsNothing);
      expect(find.byType(LyricsSearchSliver), findsNothing);
      // Back on « Tout »: the usual results.
      expect(find.text('Fantasy'), findsWidgets);
    });

    testWidgets('nothing found: a short message, no crash', (tester) async {
      asked.clear();
      await tester.pumpWidget(app(lyricsSearch()));
      await submit(tester, 'nothing like this anywhere');
      await tester.tap(find.text('Paroles'));
      await settle(tester);
      expect(find.text('Aucun titre trouvé'), findsOneWidget);
      expect(find.text('Essayez avec quelques mots de plus.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
