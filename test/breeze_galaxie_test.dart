// Breeze 3.2 « Galaxie »: the library in 3D, a star per artist.
//
// Captures (skipped in a normal run):
//   flutter test test/breeze_galaxie_test.dart --plain-name captures \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/galaxie-shots
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/galaxie/galaxy_camera.dart';
import 'package:musify/ongaku/galaxie/galaxy_model.dart';
import 'package:musify/ongaku/galaxie/galaxy_page.dart';
import 'package:musify/ongaku/galaxie/galaxy_scene.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/galaxie-shots',
);

Map _song(String id, String artist, [String? title]) => {
  'ytid': id,
  'title': title ?? 'Song $id',
  'artist': artist,
};

Galaxy _galaxy(
  List<Map> songs, {
  List<List> playlists = const [],
  Map<String, double> scores = const {},
  int limit = galaxyMaxStars,
}) {
  final builder = GalaxyBuilder();
  songs.forEach(builder.addSong);
  playlists.forEach(builder.addPlaylist);
  return builder.build(scores: scores, limit: limit);
}

/// A made-up library: [artists] artists in a few playlists by style.
GalaxyLibrary _library(int artists) {
  const first = ['Nova', 'Lune', 'Echo', 'Velvet', 'Neon', 'Iris', 'Sable'];
  const second = ['Rivers', 'Club', 'Machine', 'Garden', 'Atlas', 'Motel'];
  final random = math.Random(5);
  final songs = <Map>[];
  final playlists = List.generate(8, (_) => <Map>[]);
  for (var a = 0; a < artists; a++) {
    final name =
        '${first[a % 7]} ${second[(a ~/ 7) % 6]}'
        '${a >= 42 ? ' ${a ~/ 42 + 1}' : ''}';
    final count = 1 + (random.nextDouble() * random.nextDouble() * 24).floor();
    for (var s = 0; s < count; s++) {
      final song = _song('a${a}s$s', name);
      songs.add(song);
      if (s == 0 && a % 5 != 4) playlists[(a * 3) % 8].add(song);
    }
  }
  return (songs: songs, playlists: playlists, scores: const {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the galaxy of a library', () {
    test('a star per artist, each song once, the biggest first', () {
      final galaxy = _galaxy([
        _song('1', 'Ana'),
        _song('2', 'Bo'),
        _song('2', 'Bo'),
        _song('3', 'Bo'),
        {..._song('4', 'Radio'), 'isLive': true},
        _song('src:podcast:5', 'Show'),
        _song('', 'Nobody'),
        _song('6', ''),
      ]);
      expect(galaxy.stars.map((s) => s.name), ['Bo', 'Ana']);
      expect(galaxy.stars.first.songs, hasLength(2));
      expect(galaxy.stars.first.size, 1);
      expect(galaxy.stars.last.size, 0);
      expect(galaxy.constellations, isEmpty);
      expect(galaxy.stars.first.constellation, -1);
    });

    test('an artist listened to a lot grows', () {
      final songs = [_song('1', 'Ana'), _song('2', 'Bo'), _song('3', 'Bo')];
      expect(_galaxy(songs).stars.first.name, 'Bo');
      final key = _galaxy(songs).stars.last.key;
      expect(_galaxy(songs, scores: {key: 30}).stars.first.name, 'Ana');
    });

    test('playlists and duets make constellations', () {
      final a = _song('1', 'Ana'), b = _song('2', 'Bo');
      final c = _song('3', 'Cy'), d = _song('4', 'Dee', 'Night (feat. Cy)');
      final e = _song('5', 'Eve');
      final galaxy = _galaxy(
        [a, b, c, d, e],
        playlists: [
          [a, b],
        ],
      );
      int group(String name) =>
          galaxy.stars.firstWhere((s) => s.name == name).constellation;
      expect(galaxy.constellations, hasLength(2));
      expect(group('Ana'), group('Bo'));
      expect(group('Cy'), group('Dee'));
      expect(group('Ana'), isNot(group('Cy')));
      expect(group('Eve'), -1);
      final ana = galaxy.stars.indexWhere((s) => s.name == 'Ana');
      expect(galaxy.neighbours(ana).map((i) => galaxy.stars[i].name), ['Bo']);
      expect(galaxy.constellationSongs(ana).map((s) => s['ytid']).toSet(), {
        '1',
        '2',
      });
      final eve = galaxy.stars.indexWhere((s) => s.name == 'Eve');
      expect(galaxy.constellationSongs(eve).map((s) => s['ytid']), ['5']);
    });

    test('playlists with a few artists in common stay apart', () {
      final songs = [for (var i = 0; i < 40; i++) _song('$i', 'Artist $i')];
      final galaxy = _galaxy(
        songs,
        playlists: [
          for (var p = 0; p < 4; p++) songs.sublist(p * 9, p * 9 + 12),
        ],
      );
      expect(galaxy.constellations, hasLength(inInclusiveRange(3, 5)));
      // A figure joins its stars without a loop.
      final own = galaxy.links.where(
        (l) =>
            galaxy.stars[l.a].constellation == galaxy.stars[l.b].constellation,
      );
      final joined = galaxy.constellations.fold(0, (n, g) => n + g.length - 1);
      expect(own, hasLength(joined));
    });

    test('a very long playlist links nobody', () {
      final songs = [for (var i = 0; i < 90; i++) _song('$i', 'Artist $i')];
      expect(_galaxy(songs, playlists: [songs]).links, isEmpty);
      expect(
        _galaxy(songs, playlists: [songs.sublist(0, 9)]).links,
        isNotEmpty,
      );
    });

    test('at most so many stars, all within the ball, always the same', () {
      final library = _library(260);
      Galaxy make() => _galaxy(library.songs, playlists: library.playlists);
      final clock = Stopwatch()..start();
      final galaxy = make();
      expect(clock.elapsedMilliseconds, lessThan(3000));
      expect(galaxy.stars, hasLength(galaxyMaxStars));
      for (final star in galaxy.stars) {
        final far = star.x * star.x + star.y * star.y + star.z * star.z;
        expect(far.isFinite && far <= 1.0001, isTrue);
      }
      for (final link in galaxy.links) {
        expect(link.a, lessThan(galaxy.stars.length));
        expect(link.b, lessThan(galaxy.stars.length));
      }
      final again = make();
      expect(again.stars.map((s) => s.x), galaxy.stars.map((s) => s.x));
    });

    test('linked artists are closer than the others', () {
      final library = _library(80);
      final galaxy = _galaxy(library.songs, playlists: library.playlists);
      double between(int a, int b) {
        final p = galaxy.stars[a], q = galaxy.stars[b];
        return math.sqrt(
          math.pow(p.x - q.x, 2) +
              math.pow(p.y - q.y, 2) +
              math.pow(p.z - q.z, 2),
        );
      }

      var linked = 0.0, all = 0.0, pairs = 0;
      for (final link in galaxy.links) {
        linked += between(link.a, link.b) / galaxy.links.length;
      }
      for (var i = 0; i < galaxy.stars.length; i++) {
        for (var j = i + 1; j < galaxy.stars.length; j++) {
          all += between(i, j);
          pairs++;
        }
      }
      expect(linked, lessThan(all / pairs * 0.7));
    });

    test('nothing, or one artist', () {
      expect(_galaxy([]).isEmpty, isTrue);
      final one = _galaxy([_song('1', 'Ana')]);
      expect(one.stars.single.x, 0);
      expect(one.stars.single.size, 0.5);
    });
  });

  group('the camera', () {
    const size = Size(400, 800);
    final center = size.center(Offset.zero);

    test('flies to a star, which ends in the middle', () {
      final galaxy = _galaxy(_library(30).songs);
      final camera = GalaxyCamera();
      final star = galaxy.stars[4];
      camera.look(star);
      expect(camera.flying, isTrue);
      var steps = 0;
      while (camera.tick(1 / 60)) {
        expect(++steps, lessThan(400));
      }
      final p = camera.project(star.x, star.y, star.z, size, center)!;
      expect((p.at - center).distance, lessThan(1));
      expect(camera.zoom, GalaxyCamera.starZoom);
      camera.look(null, jump: true);
      expect(camera.flying, isFalse);
      expect(camera.zoom, 1);
    });

    test('a swipe slows down and stops; the zoom keeps its limits', () {
      final camera = GalaxyCamera()..fling(const Offset(9000, 9000), size);
      expect(camera.yawSpeed, lessThanOrEqualTo(6));
      var steps = 0;
      while (camera.tick(1 / 60)) {
        expect(++steps, lessThan(600));
      }
      expect(camera.pitch.abs(), lessThan(math.pi / 2));
      camera.zoomTo(99);
      expect(camera.zoom, GalaxyCamera.maxZoom);
      camera.zoomTo(0);
      expect(camera.zoom, GalaxyCamera.minZoom);
    });

    test('a finger takes the star in front', () {
      const back = (at: Offset(100, 100), scale: 1.0, near: 0.0);
      const front = (at: Offset(104, 100), scale: 1.0, near: 1.0);
      double radius(int _) => 4;
      expect(galaxyStarAt(const Offset(101, 100), [back, front], radius), 1);
      expect(galaxyStarAt(const Offset(101, 100), [back, null], radius), 0);
      expect(galaxyStarAt(const Offset(300, 100), [back, front], radius), -1);
    });
  });

  group('the page', () {
    late Directory directory;

    setUpAll(() async {
      if (_shots) await _loadFonts();
      directory = await Directory.systemTemp.createTemp('breeze_galaxie');
      Hive.init(directory.path);
      for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
        await Hive.openBox(name, bytes: Uint8List(0));
      }
    });

    tearDownAll(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    setUp(() => offlineMode.value = false);

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(400, 860),
      GalaxyLibrary? library,
      Stream<Map?>? nowPlaying,
      void Function(BuildContext, List<Map>)? play,
      bool still = false,
      double text = 1,
    }) async {
      tester.view
        ..devicePixelRatio = _shots ? 2 : 1
        ..physicalSize = size * (_shots ? 2 : 1);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: getOngakuTheme(getOngakuColorScheme(null, null)),
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: still,
                textScaler: TextScaler.linear(text),
                padding: const EdgeInsets.only(top: 32, bottom: 96),
              ),
              child: child!,
            ),
            home: GalaxyPage(
              library: () => library ?? _library(60),
              nowPlaying: nowPlaying ?? const Stream.empty(),
              play: play ?? (_, _) {},
            ),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    GalaxyScene scene(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<GalaxyPainter>()
        .single
        .scene;

    /// Where a star is on the screen (the galaxy starts under the title).
    Offset at(WidgetTester tester, int star) =>
        tester.getTopLeft(
          find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is GalaxyPainter,
          ),
        ) +
        scene(tester).points[star]!.at;

    testWidgets('a touch chooses a star; its songs or constellation play', (
      tester,
    ) async {
      final played = <List<Map>>[];
      await open(tester, play: (_, songs) => played.add(songs));
      expect(find.textContaining('60 artistes'), findsOneWidget);
      final s = scene(tester);
      // The star most in front, which nothing hides.
      var star = 0;
      for (var i = 0; i < s.points.length; i++) {
        if (s.galaxy.stars[i].constellation < 0) continue;
        if (s.points[i]!.near > s.points[star]!.near) star = i;
      }
      await tester.tapAt(at(tester, star));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(s.selected, isNonNegative);
      final chosen = s.galaxy.stars[s.selected];
      expect(find.text(chosen.name), findsWidgets);
      expect((s.points[s.selected]!.at - s.view.center).distance, lessThan(6));
      await tester.tap(find.byKey(const ValueKey('galaxy-play')));
      expect(played.last.toSet(), chosen.songs.toSet());
      await tester.tap(find.byKey(const ValueKey('galaxy-play-constellation')));
      expect(played.last.length, greaterThan(chosen.songs.length));
      await tester.tap(find.byTooltip('Fermer'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(s.selected, -1);
      expect(find.byKey(const ValueKey('galaxy-play')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a finger turns it, then it comes to rest', (tester) async {
      await open(tester);
      final s = scene(tester);
      final before = s.camera.yaw;
      await tester.drag(find.byType(GalaxyPage), const Offset(-120, 40));
      expect(s.camera.yaw, isNot(closeTo(before, 0.05)));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 50));
      // It turns by itself for a while, then draws nothing more.
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(minutes: 3),
      );
      expect(s.spin, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('« remove animations »: still at once', (tester) async {
      await open(tester, still: true);
      expect(tester.binding.hasScheduledFrame, isFalse);
      final s = scene(tester);
      expect(s.birth, 1);
      await tester.tap(find.byTooltip('Surprise'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(s.selected, isNonNegative);
      expect(s.camera.flying, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('the artist playing is found again', (tester) async {
      final playing = StreamController<Map?>();
      final library = _library(60);
      await open(tester, library: library, nowPlaying: playing.stream);
      expect(find.byTooltip('En cours de lecture'), findsNothing);
      playing.add(library.songs.first);
      await tester.pump();
      await tester.pump();
      final s = scene(tester);
      expect(s.galaxy.stars[s.playing].name, library.songs.first['artist']);
      await tester.tap(find.byTooltip('En cours de lecture'));
      await tester.pump();
      expect(s.selected, s.playing);
      await tester.pumpWidget(const SizedBox());
      unawaited(playing.close());
    });

    testWidgets('wears the colours of the app, and follows them', (
      tester,
    ) async {
      await open(tester, still: true);
      final s = scene(tester);
      final colors = Theme.of(tester.element(find.byType(GalaxyPage)))
          .colorScheme;
      expect(s.look, GalaxyLook(colors));
      expect(s.look.accent, colors.primary);
      // Close tones of the accent; a lone star is grey.
      final accent = HSLColor.fromColor(colors.primary).hue;
      for (final star in s.galaxy.stars) {
        if (star.constellation < 0) {
          expect(s.look.of(star), colors.onSurfaceVariant);
          continue;
        }
        final hue = HSLColor.fromColor(s.look.of(star)).hue;
        final apart = (hue - accent).abs();
        expect(math.min(apart, 360 - apart), lessThan(24));
      }
    });

    testWidgets('follows the theme when it changes while open', (tester) async {
      final library = _library(60);
      final page = GalaxyPage(
        library: () => library,
        nowPlaying: const Stream.empty(),
        play: (_, _) {},
      );
      Widget app(ColorScheme colors) => MaterialApp(
        theme: getOngakuTheme(colors),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: page,
        ),
      );
      final night = ColorScheme.fromSeed(
        seedColor: Colors.pink,
        brightness: Brightness.dark,
      );
      final day = ColorScheme.fromSeed(seedColor: Colors.green);
      await tester.pumpWidget(app(night));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final before = scene(tester);
      expect(before.look, GalaxyLook(night));
      await tester.pumpWidget(app(day));
      await tester.pumpAndSettle();
      expect(scene(tester), same(before));
      expect(before.look, GalaxyLook(day));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty library says what to do', (tester) async {
      await open(tester, library: (songs: [], playlists: [], scores: const {}));
      expect(find.text("Pas encore d'étoiles"), findsOneWidget);
      expect(find.byTooltip('Surprise'), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    for (final (name, size) in const [
      ('cover screen', Size(320, 720)),
      ('unfolded', Size(840, 720)),
      ('landscape', Size(860, 360)),
    ]) {
      testWidgets('fits at 200 % text: $name', (tester) async {
        await open(tester, size: size, text: 2, still: true);
        await tester.tap(find.byTooltip('Surprise'));
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('captures', (tester) async {
      Directory(_outDir).createSync(recursive: true);
      final playing = StreamController<Map?>.broadcast();
      final library = _library(130);
      await open(tester, library: library, nowPlaying: playing.stream);
      await _capture(tester, 'telephone');
      final s = scene(tester);
      playing.add(s.galaxy.stars[1].songs.first);
      await tester.pump();
      await tester.tapAt(at(tester, 1));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _capture(tester, 'telephone-etoile');
      await tester.pumpWidget(const SizedBox());
      await open(tester, library: library, size: const Size(840, 760));
      await _capture(tester, 'deplie');
      await tester.tap(find.byTooltip('Surprise'));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _capture(tester, 'deplie-etoile');
      await tester.pumpWidget(const SizedBox());
      await open(tester, library: _library(9));
      await _capture(tester, 'petite');
      await tester.pumpWidget(const SizedBox());
      await open(tester, library: library, size: const Size(860, 400));
      await tester.tap(find.byTooltip('Surprise'));
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _capture(tester, 'paysage');
      await tester.pumpWidget(const SizedBox());
      unawaited(playing.close());
    }, skip: !_shots);
  });
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}
