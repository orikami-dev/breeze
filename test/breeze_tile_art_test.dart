// Breeze 2.3: pictures on the genre and mood tiles — which artwork of a
// category page, how long it is kept, when it may be fetched, at most 3
// lookups at once, the scrim's contrast; and the tile with and without a
// picture.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_parser.dart';
import 'package:musify/ongaku/explore/explore_tiles.dart';
import 'package:musify/ongaku/explore/tile_art.dart';
import 'package:musify/ongaku/explore/tile_art_logic.dart';
import 'package:musify/ongaku/navigation/ondea_cache.dart';

Map<String, dynamic> _runs(String text) => {
  'runs': [
    {'text': text},
  ],
};

Map<String, dynamic> _thumb(String url) => {
  'musicThumbnailRenderer': {
    'thumbnail': {
      'thumbnails': [
        {'url': url},
      ],
    },
  },
};

const _explicitBadge = {
  'musicInlineBadgeRenderer': {
    'icon': {'iconType': 'MUSIC_EXPLICIT_BADGE'},
  },
};

Map<String, dynamic> _twoRow(
  String title,
  String browseId,
  String image, {
  bool explicit = false,
}) => {
  'musicTwoRowItemRenderer': {
    'title': _runs(title),
    'subtitle': _runs('Playlist • YouTube Music'),
    'thumbnailRenderer': _thumb(image),
    'subtitleBadges': [if (explicit) _explicitBadge],
    'navigationEndpoint': {
      'browseEndpoint': {'browseId': browseId},
    },
  },
};

Map<String, dynamic> _songRow(String title, String videoId) => {
  'musicResponsiveListItemRenderer': {
    'thumbnail': _thumb('https://i.ytimg.com/vi/$videoId/hq.jpg'),
    'playlistItemData': {'videoId': videoId},
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {'text': _runs(title)},
      },
    ],
  },
};

/// A mood page like YouTube Music's: a song shelf first, then playlists
/// (one explicit, one grey placeholder, one the same cover in another
/// size).
Map<String, dynamic> _categoryPage() => {
  'contents': {
    'singleColumnBrowseResultsRenderer': {
      'tabs': [
        {
          'tabRenderer': {
            'content': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'musicShelfRenderer': {
                      'title': _runs('Titres'),
                      'contents': [_songRow('Tokyo Rain', 'abcdefghijk')],
                    },
                  },
                  {
                    'gridRenderer': {
                      'header': {
                        'gridHeaderRenderer': {'title': _runs('Playlists')},
                      },
                      'items': [
                        _twoRow(
                          'Loud',
                          'VLPLloud01',
                          'https://lh3.googleusercontent.com/loud=w226-h226-l90-rj',
                          explicit: true,
                        ),
                        _twoRow(
                          'Grey',
                          'VLPLgrey01',
                          'https://i.ytimg.com/img/no_thumbnail.jpg',
                        ),
                        _twoRow(
                          'Calm',
                          'VLPLcalm01',
                          'https://lh3.googleusercontent.com/calm=w226-h226-l90-rj',
                        ),
                        _twoRow(
                          'Calm again',
                          'VLPLcalm02',
                          'https://lh3.googleusercontent.com/calm=w544-h544-l90-rj',
                        ),
                        _twoRow(
                          'Rain',
                          'VLPLrain01',
                          'https://lh3.googleusercontent.com/rain=w226-h226-l90-rj',
                        ),
                      ],
                    },
                  },
                ],
              },
            },
          },
        },
      ],
    },
  },
};

/// A coloured picture made in the test (no network in tests).
Future<Uint8List> _picture(Color a, Color b) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(64, 64);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(64, 64), [a, b]),
  );
  final image = await recorder.endRecording().toImage(64, 64);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  group('which picture', () {
    test('playlists first, no explicit, no placeholder, no duplicate', () {
      final sections = parseExploreSections(_categoryPage());
      expect(sections, isNotEmpty);
      expect(pickTileImages(sections), [
        'https://lh3.googleusercontent.com/calm=w226-h226-l90-rj',
        'https://lh3.googleusercontent.com/rain=w226-h226-l90-rj',
        'https://i.ytimg.com/vi/abcdefghijk/hq.jpg',
      ]);
      expect(pickTileImages(sections, count: 1), hasLength(1));
      expect(pickTileImages(const []), isEmpty);
    });

    test('placeholders and unsafe URLs are refused', () {
      expect(isGoodTileImage(null), isFalse);
      expect(isGoodTileImage('http://example.com/a.jpg'), isFalse);
      expect(
        isGoodTileImage('https://i.ytimg.com/img/no_thumbnail.jpg'),
        isFalse,
      );
      expect(isGoodTileImage('https://example.com/placeholder.png'), isFalse);
      expect(
        isGoodTileImage('https://lh3.googleusercontent.com/a=w60'),
        isTrue,
      );
    });

    test('Google artwork asked at the tile size', () {
      expect(
        sizedTileImage(
          'https://lh3.googleusercontent.com/x=w226-h226-l90-rj',
          500,
        ),
        'https://lh3.googleusercontent.com/x=w500-h500-l90-rj',
      );
      expect(
        sizedTileImage(
          'https://lh3.googleusercontent.com/x=w226-h226-l90-rj',
          5000,
        ),
        'https://lh3.googleusercontent.com/x=w720-h720-l90-rj',
      );
      expect(
        sizedTileImage('https://i.ytimg.com/vi/abc/hq.jpg', 300),
        'https://i.ytimg.com/vi/abc/hq.jpg',
      );
    });

    test('search genres: radios for news, playlists otherwise', () {
      expect(radioArtTags, contains('news'));
      expect(searchGenreQuery('pop'), 'pop music');
      expect(searchGenreQuery('80s'), '80s hits');
    });
  });

  group('kept 7 days, fetched only when allowed', () {
    final now = DateTime(2026, 12, 10, 12);
    test('expiry and round trip', () {
      final entry = TileArtEntry(
        images: const ['https://lh3.googleusercontent.com/a=w226'],
        savedAt: now.subtract(const Duration(days: 6)),
      );
      expect(entry.isStale(now), isFalse);
      expect(entry.isStale(now.add(const Duration(days: 2))), isTrue);
      final back = TileArtEntry.fromJson(entry.toJson())!;
      expect(back.images, entry.images);
      expect(back.savedAt, entry.savedAt);
      expect(
        TileArtEntry.fromJson({
          'v': 1,
          'images': ['http://x/a'],
          'at': '2026-01-01',
        })!.images,
        isEmpty,
      );
      expect(TileArtEntry.fromJson('nope'), isNull);
      expect(TileArtEntry.fromJson({'v': 2}), isNull);
    });

    test('gating', () {
      expect(mayFetchTileArt(offline: false, savingData: false), isTrue);
      expect(mayFetchTileArt(offline: true, savingData: false), isFalse);
      expect(mayFetchTileArt(offline: false, savingData: true), isFalse);
      final fresh = TileArtEntry(images: const [], savedAt: now);
      final old = TileArtEntry(
        images: const [],
        savedAt: now.subtract(const Duration(days: 8)),
      );
      expect(shouldFetchTileArt(kept: null, now: now, allowed: true), isTrue);
      expect(shouldFetchTileArt(kept: fresh, now: now, allowed: true), isFalse);
      expect(shouldFetchTileArt(kept: old, now: now, allowed: true), isTrue);
      expect(shouldFetchTileArt(kept: old, now: now, allowed: false), isFalse);
      expect(
        shouldFetchTileArt(kept: null, now: now, allowed: true, failed: true),
        isFalse,
      );
    });

    test('at most 3 lookups at once', () async {
      final limiter = TileArtLimiter();
      var running = 0;
      var most = 0;
      final gates = [for (var i = 0; i < 8; i++) Completer<void>()];
      final jobs = [
        for (final gate in gates)
          limiter.run(() async {
            running++;
            most = running > most ? running : most;
            await gate.future;
            running--;
            return 1;
          }),
      ];
      await Future<void>.delayed(Duration.zero);
      expect(limiter.running, 3);
      expect(limiter.waiting, 5);
      for (final gate in gates) {
        gate.complete();
        await Future<void>.delayed(Duration.zero);
      }
      expect(await Future.wait(jobs), List.filled(8, 1));
      expect(most, 3);
      expect(limiter.running, 0);
    });
  });

  group('scrim', () {
    test('white title readable over a white picture for every colour', () {
      const white = Color(0xFFFFFFFF);
      for (var hue = 0; hue < 360; hue += 15) {
        for (final lightness in [0.3, 0.5, 0.7, 0.85]) {
          final color = HSLColor.fromAHSL(
            1,
            hue.toDouble(),
            0.7,
            lightness,
          ).toColor();
          final scrim = tileScrimColor(color);
          for (final picture in [white, const Color(0xFF000000), color]) {
            final behind = blend(scrim, tileScrimOpacity, picture);
            expect(
              contrastRatio(white, behind),
              greaterThanOrEqualTo(tileTitleContrast),
              reason: '$color over $picture',
            );
          }
        }
      }
    });

    test('dark colours keep their colour', () {
      const navy = Color(0xFF1E3A8A);
      expect(tileScrimColor(navy), navy);
    });
  });

  group('tile', () {
    late Directory dir;
    late Uint8List png;

    setUpAll(() async {
      dir = await Directory.systemTemp.createTemp('breeze_tile_art');
      Hive.init(dir.path);
      await Hive.openBox('cache');
    });
    // Hive is not closed: writes started inside the widget tests' fake
    // time never finish there, and closing would wait for them.
    tearDownAll(() => dir.delete(recursive: true));

    setUp(() {
      BreezeTileArt.resetForTests();
      BreezeTileArt.allowed = () => true;
    });

    test('category request reads a saved page first', () async {
      await saveSections(
        ExploreKeys.category('ggMPOcalm', 'fr'),
        parseExploreSections(_categoryPage()),
      );
      final request = TileArtRequest.category('ggMPOcalm', 'fr');
      expect(request.local!(), hasLength(3));
    });

    Widget app(Widget child, {double width = 344}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800)),
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

    testWidgets('picture fades in, the disc goes; fallback without one', (
      tester,
    ) async {
      await tester.runAsync(() async {
        png = await _picture(const Color(0xFFFFFFFF), const Color(0xFFEEEEEE));
      });
      BreezeTileArt.provider = (_) => MemoryImage(png);
      var asked = 0;
      final request = TileArtRequest(
        id: 'test:calm',
        remote: () async {
          asked++;
          return ['https://lh3.googleusercontent.com/calm=w226-h226'];
        },
      );
      await tester.pumpWidget(
        app(
          OndeaTileGrid(
            itemCount: 2,
            itemBuilder: (context, i) => OndeaGradientTile(
              title: i == 0 ? 'Concentration et travail du soir' : 'Calme',
              colors: gradientForColor(0xFFE8D24A),
              art: i == 0 ? request : null,
            ),
          ),
        ),
      );
      // Gradient and disc at once.
      expect(find.byType(Image), findsNothing);
      await tester.runAsync(() async {
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pumpAndSettle();
      expect(asked, 1);
      expect(find.byType(Image), findsOneWidget);
      // Saved for next time.
      expect(
        TileArtEntry.fromJson(
          OndeaCache.read(BreezeTileArt.cacheKey('test:calm')),
        )!.images,
        hasLength(1),
      );
      // No overflow at the cover-screen width, title kept to two lines.
      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(
        find.text('Concentration et travail du soir'),
      );
      expect(title.maxLines, 2);

      // A second build reads the saved picture, without asking again.
      BreezeTileArt.resetForTests();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        app(
          OndeaGradientTile(
            title: 'Calme',
            colors: gradientForColor(0xFF2E7D32),
            art: request,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(asked, 1);
    });

    testWidgets('nothing fetched when not allowed', (tester) async {
      BreezeTileArt.allowed = () => false;
      var asked = 0;
      await tester.pumpWidget(
        app(
          SizedBox(
            height: 100,
            child: OndeaGradientTile(
              title: 'Énergie',
              colors: gradientForColor(0xFFE8D24A),
              art: TileArtRequest(
                id: 'test:offline',
                remote: () async {
                  asked++;
                  return const [];
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(asked, 0);
      expect(find.byType(Image), findsNothing);
      expect(find.text('Énergie'), findsOneWidget);
    });

    testWidgets('Explore grid in a page: only tiles near the screen ask', (
      tester,
    ) async {
      final asked = <int>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: OndeaTileGrid(
                    itemCount: 120,
                    itemBuilder: (context, i) => OndeaGradientTile(
                      title: 'Tile $i',
                      colors: gradientForColor(null, seed: i),
                      art: TileArtRequest(
                        id: 'test:grid:$i',
                        remote: () async {
                          asked.add(i);
                          return const [];
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(asked, isNotEmpty);
      expect(asked.length, lessThan(40));
      expect(asked.contains(119), isFalse);
      // Scrolling down asks for the next ones.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
      await tester.pump();
      await tester.pump();
      expect(asked.any((i) => i > 40), isTrue);
    });

    testWidgets('only tiles near the screen ask', (tester) async {
      final asked = <int>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 1.75,
                  ),
                  itemCount: 120,
                  itemBuilder: (context, i) => OndeaGradientTile(
                    title: 'Tile $i',
                    colors: gradientForColor(null, seed: i),
                    art: TileArtRequest(
                      id: 'test:lazy:$i',
                      remote: () async {
                        asked.add(i);
                        return const [];
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(asked, isNotEmpty);
      expect(asked.length, lessThan(60));
      expect(asked.contains(119), isFalse);
    });
  });
}
