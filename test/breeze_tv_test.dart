// Breeze 3.0 « Écrans », tv10: the app on a TV, remote first. The real app
// (router, shell, pages) in TV mode at 960 x 540 and 1920 x 1080 logical
// pixels: the slim rail that opens with its labels while it has the remote,
// the TV pages (hero and shelves of large cards, row memory), the action
// list (long press on OK, menu key), the player (focus on play/pause, the
// progress bar's ±10 s, media keys), Settings in two columns (a switch turns
// with OK), the Back sequence and no focus trap on any page. A phone keeps
// its dock and its pages.
//
// Captures (1920 x 1080 pixels, dark and light):
//   flutter test test/breeze_tv_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/tv
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart'
    show RenderOffstage, RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/big_screen_home.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/home/home_layout.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart'
    show OndeaMiniPlayerPill;
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_cache.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/screens/ongaku_home_page.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/theme/ongaku_palettes.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_explore.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_home.dart';
import 'package:musify/ongaku/tv/tv_home_layout.dart';
import 'package:musify/ongaku/tv/tv_library.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/tv/tv_player_layout.dart';
import 'package:musify/ongaku/tv/tv_player_panels.dart';
import 'package:musify/ongaku/tv/tv_radio.dart';
import 'package:musify/ongaku/tv/tv_search.dart';
import 'package:musify/ongaku/tv/tv_settings.dart';
import 'package:musify/ongaku/tv/tv_shell.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;
import 'package:musify/utilities/mediaitem.dart';
import 'package:xml/xml.dart';

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/tv-shots',
);

final _transport = _Transport();
final _platformCalls = <String>[];

List<Map<String, dynamic>> _songs(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    {
      'ytid': '${prefix}id${i.toString().padLeft(7, '0')}',
      'title': '$prefix titre ${i + 1}',
      'artist': 'Artiste ${i + 1}',
      'image': '',
      'lowResImage': '',
    },
];

// Captures only: covers drawn here (no network in tests) and invented
// French titles, so the README pictures show a lived-in app. The tests
// themselves keep the plain fixtures above.
final _shotCovers = <String>[];

const _shotPalette = [
  (0xFF3949AB, 0xFFE91E63),
  (0xFF00897B, 0xFF1A237E),
  (0xFFFF8F00, 0xFFC62828),
  (0xFF8E24AA, 0xFF00ACC1),
  (0xFF43A047, 0xFF0D47A1),
  (0xFFF06292, 0xFFFFB74D),
  (0xFF5E35B1, 0xFF26A69A),
  (0xFF0277BD, 0xFF80DEEA),
  (0xFFD84315, 0xFF4A148C),
  (0xFF2E7D32, 0xFFCDDC39),
  (0xFF37474F, 0xFF90A4AE),
  (0xFFAD1457, 0xFF311B92),
];

const _shotTitles = [
  ('Nuit sur la ville', 'Les Ondes', 'Lumières'),
  ('Rue des Lilas', 'Clémence Arnaud', 'Printemps'),
  ('Marée basse', 'Port-Neuf', 'Marées'),
  ('Les heures bleues', 'Élise Garnier', 'Heures'),
  ('Soleil de minuit', 'Atelier Nord', 'Boréal'),
  ('Café des sables', 'Jules Marchal', 'Escales'),
  ('Dernier métro', 'Brume Lente', 'Quais'),
  ('Vent du large', 'Port-Neuf', 'Marées'),
];

/// The songs of the captures: local files with a cover each.
List<Map<String, dynamic>> _shotSongs(String dir) => [
  for (var i = 0; i < _shotTitles.length; i++)
    {
      'id': 'local_tv$i',
      'ytid': 'local_tv$i',
      'title': _shotTitles[i].$1,
      'artist': _shotTitles[i].$2,
      'album': _shotTitles[i].$3,
      'audioPath': '$dir/tv$i.mp3',
      'artworkPath': _shotCovers[i],
      'image': _shotCovers[i],
      'highResImage': _shotCovers[i],
      'lowResImage': _shotCovers[i],
      'isLive': false,
      'isLocal': true,
      'duration': 222,
    },
];

/// A square cover: a gradient and two soft discs, placed by [seed].
Future<Uint8List> _shotCover(int from, int to, int seed) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  const spots = [
    (Offset(260, 150), 90.0, Offset(120, 290), 60.0),
    (Offset(130, 130), 70.0, Offset(280, 280), 100.0),
    (Offset(200, 210), 120.0, Offset(320, 90), 40.0),
    (Offset(300, 300), 80.0, Offset(90, 110), 55.0),
  ];
  final (a, ra, b, rb) = spots[seed % spots.length];
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          seed.isEven ? Offset.zero : const Offset(400, 0),
          seed.isEven ? const Offset(400, 400) : const Offset(0, 400),
          [Color(from), Color(to)],
        ),
    )
    ..drawCircle(a, ra, Paint()..color = Colors.white.withValues(alpha: 0.25))
    ..drawCircle(b, rb, Paint()..color = Colors.black.withValues(alpha: 0.2));
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tv');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    OndeaVoiceSearch.debugAvailable = false;
    BreezeTvTransport.instance = _transport;
    // No lyrics lookup (network) from the player's lyrics panel.
    breezeTvLyricsLoader = (_) async => null;
    breezeTvSearchSources = _fakeSearch;
    RadioBrowserClient.shared = _fakeDirectory();
    if (_shots) {
      await _loadFonts();
      for (var i = 0; i < _shotPalette.length; i++) {
        final (from, to) = _shotPalette[i];
        final path = '${directory.path}/tv-cover-$i.png';
        await File(path).writeAsBytes(await _shotCover(from, to, i));
        _shotCovers.add(path);
      }
      for (var i = 0; i < _shotTitles.length; i++) {
        await File('${directory.path}/tv$i.mp3').writeAsString('');
      }
    }
  });

  tearDownAll(() async {
    BreezeTv.debugSet(false);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    BreezeTv.debugSet(true);
    offlineMode.value = false;
    ondeaHomeFeedSource = _NoConnection();
    userRecentlyPlayed.value = _songs('rc', 8);
    userOfflineSongs.value = [];
    userLikedRadioStations.value = [];
    OndeaHomeLayout.layout.value = HomeLayout.standard;
    _transport.calls.clear();
    _platformCalls.clear();
  });

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    ThemeMode mode = ThemeMode.dark,
    String path = '/home',
  }) async {
    // Android TV: 1920 x 1080 pixels at density 2 is 960 x 540 dp.
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(mode: mode));
    NavigationManager.router.go(path);
    await _pump(tester);
  }

  FocusNode? focused() => FocusManager.instance.primaryFocus;

  bool inRail() =>
      focused()?.context?.findAncestorWidgetOfExactType<BreezeTvShell>() !=
          null &&
      ((focused()?.debugLabel?.startsWith('Breeze TV tab') ?? false) ||
          (focused()?.debugLabel?.startsWith('Breeze TV rail') ?? false));

  /// The key of the widget of type [T] around the focus.
  Key? around<T extends Widget>() =>
      focused()?.context?.findAncestorWidgetOfExactType<T>()?.key;

  /// Whether the focus is inside the widget with [key].
  bool inside(Key key) {
    final context = focused()?.context;
    if (context == null) return false;
    if (context.widget.key == key) return true;
    var found = false;
    context.visitAncestorElements((e) {
      found = e.widget.key == key;
      return !found;
    });
    return found;
  }

  /// The index of the focused card in its row.
  int? item() {
    final label = focused()?.debugLabel ?? '';
    if (!label.startsWith('Breeze TV item ')) return null;
    return int.parse(label.substring('Breeze TV item '.length));
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await _pump(tester, frames: 5);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await _pump(tester, frames: 6);
  }

  /// Holds OK as long as a long press.
  Future<void> holdOk(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await _pump(tester, frames: 6);
  }

  /// Goes down the page until the remote is in the row [row].
  Future<void> downTo(WidgetTester tester, String row) async {
    for (var i = 0; i < 12 && around<BreezeTvRow>() != ValueKey(row); i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(around<BreezeTvRow>(), ValueKey(row));
  }

  double railWidth(WidgetTester tester) =>
      tester.getSize(find.byKey(const ValueKey('breeze-tv-tab-0'))).width;

  /// Walks a page with the arrows: the focus is never lost, never trapped:
  /// Left (enough times) always reaches the rail.
  Future<void> walk(WidgetTester tester, String page) async {
    for (final arrow in [
      ...List.filled(7, LogicalKeyboardKey.arrowDown),
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowRight,
      ...List.filled(9, LogicalKeyboardKey.arrowUp),
      LogicalKeyboardKey.arrowRight,
    ]) {
      await key(tester, arrow);
      final node = focused();
      expect(node, isNotNull, reason: '$page: focus lost');
      expect(node, isNot(isA<FocusScopeNode>()), reason: '$page: no widget');
      expect(node!.context?.mounted, isTrue, reason: '$page: invisible');
      expect(tester.takeException(), isNull, reason: page);
    }
    for (var i = 0; i < 14 && !inRail(); i++) {
      await key(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(inRail(), isTrue, reason: '$page: Left reaches the rail');
    // And back into the page.
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(inRail(), isFalse, reason: '$page: Right leaves the rail');
  }

  for (final size in const [Size(960, 540), Size(1920, 1080)]) {
    testWidgets('TV pages at ${size.width.toInt()}x${size.height.toInt()}: '
        'slim rail, no dock, no mini player, the TV pages', (tester) async {
      await tester.runAsync(() async {
        audioHandler.mediaItem.add(
          const MediaItem(id: 'tv-test', title: 'Titre', artist: 'Artiste'),
        );
        await start(tester, size: size);
        expect(find.byType(BreezeTvShell), findsOneWidget);
        for (final branch in [
          OndeaBranch.home,
          OndeaBranch.explore,
          OndeaBranch.library,
          OndeaBranch.radios,
          OndeaBranch.search,
        ]) {
          expect(find.byKey(ValueKey('breeze-tv-tab-$branch')), findsOneWidget);
          expect(find.byKey(ValueKey('ondea-tab-$branch')), findsNothing);
        }
        // Something plays: no floating pill, « À l'écoute » in the rail.
        expect(find.byType(OndeaMiniPlayerPill), findsNothing);
        expect(find.byKey(const ValueKey('breeze-tv-now-playing')), findsOne);
        // The rail is slim while the page has the remote.
        expect(railWidth(tester), lessThan(80));
        expect(find.byType(BreezeTvHomePage), findsOneWidget);
        expect(find.byType(OngakuHomePage), findsNothing);
        for (final (path, page) in [
          ('/explore', BreezeTvExplorePage),
          ('/library', BreezeTvLibraryPage),
          ('/radios', BreezeTvRadioPage),
          ('/search', BreezeTvSearchPage),
          ('/home', BreezeTvHomePage),
        ]) {
          NavigationManager.router.go(path);
          await _pump(tester);
          expect(find.byType(page), findsOneWidget, reason: path);
          expect(tester.takeException(), isNull, reason: path);
        }
        audioHandler.mediaItem.add(null);
        await _pump(tester);
      });
    });
  }

  testWidgets('Home: the remote starts on the hero, Up and Down go row to '
      'row, each row keeps its card, the card in focus grows', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      // The hero's first button has the remote at start.
      expect(inside(const ValueKey('breeze-tv-hero-play')), isTrue);
      expect(inRail(), isFalse);

      // Breeze 3.1.1: the hero's buttons fit on one line at 960 x 540.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-hero-open')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-mixes'));
      expect(item(), 0);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 1);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-moods'));
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 3);
      // The card in focus grows and lifts.
      final scale = tester.widget<AnimatedScale>(
        find
            .descendant(
              of: find.byWidgetPredicate(
                (w) => w is Focus && w.focusNode == focused(),
              ),
              matching: find.byType(AnimatedScale),
            )
            .first,
      );
      expect(scale.scale, closeTo(TvMetrics.focusScale, 0.001));

      // Up: the mixes row, on the card it had.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-mixes'));
      expect(item(), 1);
      // Down: the moods, on the card they had.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-moods'));
      expect(item(), 3);
      // Further down: the recent songs, « Personnaliser l'accueil » at the
      // end, then back up to the hero.
      await downTo(tester, 'breeze-tv-home-recent');
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(inside(const ValueKey('breeze-tv-home-customize')), isTrue);
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      // The hero, on the button it had.
      expect(inside(const ValueKey('breeze-tv-hero-open')), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the rail opens with its labels while it has the remote, and '
      'closes when the page takes it back', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      // The mixes, under the hero.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 1);
      // Left on the first card of a row (here: twice) opens the rail.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(item(), 0);
      expect(railWidth(tester), lessThan(80));
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inRail(), isTrue);
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.home}');
      expect(railWidth(tester), greaterThan(180));
      // Down the rail, Right: back to the page, on the same card.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.explore}');
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-mixes'));
      expect(item(), 0);
      expect(railWidth(tester), lessThan(80));
      // OK on an entry opens its tab and gives the remote to its page.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvExplorePage), findsOneWidget);
      expect(inRail(), isFalse);
      expect(inside(const ValueKey('breeze-tv-hero-play')), isTrue);
    });
  });

  testWidgets('a long press on OK, or the menu key, opens the action list '
      'with the remote inside; Back closes it', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await downTo(tester, 'breeze-tv-home-recent');
      await key(tester, LogicalKeyboardKey.arrowRight);
      final card = focused();
      await holdOk(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      expect(find.text('rc titre 2'), findsWidgets);
      // The remote is on the first action, Lire; the others follow.
      expect(inside(const ValueKey('breeze-tv-action-play')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-action-playNext')), isTrue);
      for (final label in [
        'Lire',
        'Lire ensuite',
        'Ajouter à la file',
        'Ajouter aux favoris',
        "Aller à l'artiste",
      ]) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('breeze-tv-actions')),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      await back(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsNothing);
      expect(focused(), card);

      // The menu key does the same.
      await key(tester, LogicalKeyboardKey.contextMenu);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      await back(tester);
      expect(focused(), card);
      // A short OK does not open it: it plays the card.
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsNothing);
      expect(_transport.calls.last, 'song rcid0000001');
    });
  });

  testWidgets('the player: the remote starts on play/pause, the progress bar '
      'moves 10 s, lyrics and queue shown together, Back leaves a panel then '
      'the player', (tester) async {
    await tester.runAsync(() async {
      await const BreezeTvPanels().save();
      audioHandler.mediaItem.add(
        const MediaItem(id: 'tv-test', title: 'Titre', artist: 'Artiste'),
      );
      await start(tester);
      // The hero shows the song; its second button opens the player.
      expect(find.text('Titre'), findsWidgets);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester, frames: 8);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-player-play')), isTrue);
      // Breeze 3.1.1: lyrics and queue both shown by default.
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('breeze-tv-player-queue-panel')),
        findsOneWidget,
      );

      // OK on play/pause.
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'play');
      // Up: the progress bar; Right and Left move 10 s.
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(inside(const ValueKey('breeze-tv-player-progress')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(_transport.calls.last, 'seek 10');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_transport.calls.last, 'seek -10');
      // Down: the buttons again, on play/pause; Right three times: Paroles.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-player-play')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(inside(const ValueKey('breeze-tv-player-previous')), isTrue);
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(inside(const ValueKey('breeze-tv-player-lyrics')), isTrue);
      // OK hides the lyrics, again shows them.
      await key(tester, LogicalKeyboardKey.select);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsNothing,
      );
      await key(tester, LogicalKeyboardKey.select);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsOneWidget,
      );
      // Right twice: into the lyrics (from the last button).
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(focused()?.debugLabel, 'Breeze TV lyrics');
      // Back: the remote back on the buttons; Back: the player closes.
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-player-queue')), isTrue);
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsNothing);
      expect(find.byType(BreezeTvHomePage), findsOneWidget);
      expect(focused(), isNotNull);
      audioHandler.mediaItem.add(null);
      await _pump(tester);
    });
  });

  testWidgets('the player beside its panels: a title on two lines fits, with '
      'large text too', (tester) async {
    await tester.runAsync(() async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await const BreezeTvPanels().save();
      audioHandler.mediaItem.add(
        const MediaItem(
          id: 'tv-long',
          title: 'Un titre vraiment très long, sur deux lignes',
          artist: 'Artiste',
        ),
      );
      await start(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester, frames: 8);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await back(tester);
      audioHandler.mediaItem.add(null);
      await _pump(tester);
    });
  });

  testWidgets('the media keys of the remote work on every page', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start(tester);
      for (final path in ['/home', '/library', '/search', '/explore']) {
        NavigationManager.router.go(path);
        await _pump(tester);
        _transport.calls.clear();
        await key(tester, LogicalKeyboardKey.mediaPlayPause);
        await key(tester, LogicalKeyboardKey.mediaTrackNext);
        await key(tester, LogicalKeyboardKey.mediaTrackPrevious);
        await key(tester, LogicalKeyboardKey.mediaFastForward);
        await key(tester, LogicalKeyboardKey.mediaRewind);
        _transport.playing = true;
        await key(tester, LogicalKeyboardKey.mediaPlayPause);
        _transport.playing = false;
        expect(_transport.calls, [
          'play',
          'next',
          'previous',
          'seek 10',
          'seek -10',
          'pause',
        ], reason: path);
      }
    });
  });

  testWidgets('Settings: two columns, Right into the rows, a switch turns '
      'with OK, Left and Back come back to the categories', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await back(tester); // the rail
      for (
        var i = 0;
        i < 8 && !inside(const ValueKey('breeze-tv-settings'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(inside(const ValueKey('breeze-tv-settings')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(BreezeTvSettings), findsOneWidget);
      // The remote is on a category; Down shows the next one at once.
      final first = around<Widget>();
      expect(focused()?.debugLabel, startsWith('Breeze TV settings '));
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(focused()?.debugLabel, startsWith('Breeze TV settings '));
      expect(focused()?.debugLabel, isNot(first.toString()));
      final category = focused();
      // Right: into the rows.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(
        focused()?.debugLabel ?? '',
        isNot(startsWith('Breeze TV settings ')),
      );
      expect(
        focused()?.context
            ?.findAncestorWidgetOfExactType<OngakuSettingsGroup>(),
        isNotNull,
      );
      // Down a few rows and Left: the category again.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focused(), category);
      // Back from the rows: the category; Back from it: Settings closes.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await back(tester);
      expect(focused(), category);
      await back(tester);
      await _pump(tester);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(BreezeTvHomePage), findsOneWidget);
      expect(inRail(), isFalse);
      expect(focused(), isNotNull);
    });
  });

  testWidgets('a settings row with a switch: one focusable row, OK turns it', (
    tester,
  ) async {
    var on = false;
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => BreezeTvLayer(child: child!),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OngakuSettingsRow(
              title: 'Option',
              icon: Icons.tune,
              trailing: Switch(
                value: on,
                onChanged: (value) => setState(() => on = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // The switch itself is out of the remote's way: the row has it.
    final row = tester.widget<InkWell>(find.byType(InkWell).first);
    expect(row.onTap, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      focused()?.context?.findAncestorWidgetOfExactType<OngakuSettingsRow>(),
      isNotNull,
    );
    expect(focused()?.context?.findAncestorWidgetOfExactType<Switch>(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(on, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(on, isFalse);
  });

  testWidgets('Back: page, rail, Accueil, then the app closes', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await back(tester);
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.home}');
      // Explorer, from the rail; Back: its entry in the rail.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvExplorePage), findsOneWidget);
      expect(inRail(), isFalse);
      await back(tester);
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.explore}');
      // Back again: Accueil, the remote on its entry.
      await back(tester);
      await _pump(tester);
      expect(find.byType(BreezeTvHomePage), findsOneWidget);
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.home}');
      expect(_platformCalls, isNot(contains('SystemNavigator.pop')));
      // Back on Accueil's entry: the app closes.
      await back(tester);
      expect(_platformCalls, contains('SystemNavigator.pop'));
    });
  });

  // Breeze 3.1.1 (« un peu buggy par moment »): the remote never ends on
  // nothing, nor on a widget out of view, whatever the way back: Back from
  // a page, an action list closed by its action, the player closed, a tab
  // changed and changed back, Settings closed, the rail left without
  // choosing.
  testWidgets('the remote is never lost: after Back, a closed list, the '
      'player, a tab and back, Settings', (tester) async {
    await tester.runAsync(() async {
      audioHandler.mediaItem.add(
        const MediaItem(id: 'tv-focus', title: 'Titre', artist: 'Artiste'),
      );
      await start(tester);
      void sane(String step) {
        final node = focused();
        expect(node, isNotNull, reason: '$step: focus lost');
        expect(node, isNot(isA<FocusScopeNode>()), reason: '$step: no widget');
        expect(node!.context?.mounted, isTrue, reason: '$step: unmounted');
        final box = node.context!.findRenderObject()! as RenderBox;
        expect(box.attached, isTrue, reason: step);
        RenderObject? up = box;
        while (up != null) {
          if (up is RenderOffstage) {
            expect(up.offstage, isFalse, reason: '$step: on a hidden page');
          }
          up = up.parent;
        }
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(
          rect.overlaps(Offset.zero & const Size(960, 540)),
          isTrue,
          reason: '$step: out of the screen ($rect)',
        );
        expect(tester.takeException(), isNull, reason: step);
      }

      // The rail's [entry]; returns where the remote was in the page just
      // before (Left goes along the row first).
      Future<FocusNode?> railTo(String entry) async {
        FocusNode? last;
        for (var i = 0; i < 6 && !inRail(); i++) {
          last = focused();
          await key(tester, LogicalKeyboardKey.arrowLeft);
        }
        expect(inRail(), isTrue, reason: entry);
        for (var i = 0; i < 8 && !inside(ValueKey(entry)); i++) {
          await key(tester, LogicalKeyboardKey.arrowUp);
        }
        for (var i = 0; i < 8 && !inside(ValueKey(entry)); i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(inside(ValueKey(entry)), isTrue, reason: entry);
        return last;
      }

      sane('start');
      // A card of « Récemment écoutés », then its action list, closed by
      // its action « Lire » (the test's transport): the remote is back on
      // the card.
      await downTo(tester, 'breeze-tv-home-recent');
      await key(tester, LogicalKeyboardKey.arrowRight);
      final card = focused();
      await holdOk(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-action-play')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsNothing);
      expect(_transport.calls.last, startsWith('song rcid0000001'));
      sane('the list closed by its action');
      expect(focused(), card);

      // Another tab and back: the remote where it was.
      final left = await railTo('breeze-tv-tab-${OndeaBranch.library}');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('Bibliothèque');
      expect(inRail(), isFalse);
      await railTo('breeze-tv-tab-${OndeaBranch.home}');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('Accueil again');
      expect(focused(), left);

      // The rail left with Right without choosing: the same card.
      final before = await railTo('breeze-tv-tab-${OndeaBranch.search}');
      await key(tester, LogicalKeyboardKey.arrowRight);
      sane('the rail left');
      expect(focused(), before);

      // Settings, then Back: the page and its card.
      await railTo('breeze-tv-settings');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('Settings');
      await key(tester, LogicalKeyboardKey.arrowRight);
      sane('Settings, a row');
      for (
        var i = 0;
        i < 3 && find.byType(BreezeTvSettings).evaluate().isNotEmpty;
        i++
      ) {
        await back(tester);
        await _pump(tester);
      }
      expect(find.byType(BreezeTvSettings), findsNothing);
      sane('Settings closed');

      // The player, from the hero, closed by Back.
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      for (
        var i = 0;
        i < 6 && !inside(const ValueKey('breeze-tv-hero-open'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      final open = focused();
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester, frames: 8);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      sane('the player');
      for (
        var i = 0;
        i < 3 && find.byType(BreezeTvPlayerPage).evaluate().isNotEmpty;
        i++
      ) {
        await back(tester);
        await _pump(tester);
      }
      expect(find.byType(BreezeTvPlayerPage), findsNothing);
      sane('the player closed');
      expect(focused(), open);

      // A page opened in Bibliothèque, another tab, Bibliothèque again:
      // the remote in that page; Back: the library's card.
      await railTo('breeze-tv-tab-${OndeaBranch.library}');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      final libraryCard = focused();
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('a page of the library');
      final inPage = focused();
      expect(inPage, isNot(libraryCard));
      await railTo('breeze-tv-tab-${OndeaBranch.explore}');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('Explorer');
      await railTo('breeze-tv-tab-${OndeaBranch.library}');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      sane('Bibliothèque again');
      expect(focused(), inPage);
      await back(tester);
      await _pump(tester);
      sane('Back from the page');
      expect(focused(), libraryCard);
    });
  });

  testWidgets('no focus trap: every TV page is walked with the arrows and '
      'left by the rail', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      for (final (path, page) in [
        ('/home', BreezeTvHomePage),
        ('/explore', BreezeTvExplorePage),
        ('/library', BreezeTvLibraryPage),
        ('/radios', BreezeTvRadioPage),
        ('/search', BreezeTvSearchPage),
      ]) {
        NavigationManager.router.go(path);
        await _pump(tester);
        expect(find.byType(page), findsOneWidget);
        // From the rail into the page.
        await back(tester);
        if (!inRail()) await back(tester);
        expect(inRail(), isTrue, reason: path);
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(inRail(), isFalse, reason: path);
        await walk(tester, path);
      }
      // Settings too.
      await key(tester, LogicalKeyboardKey.arrowLeft);
      for (
        var i = 0;
        i < 8 && !inside(const ValueKey('breeze-tv-settings'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvSettings), findsOneWidget);
      await walk(tester, 'settings');
    });
  });

  testWidgets('Search: voice first, results as shelves', (tester) async {
    await tester.runAsync(() async {
      await start(tester, path: '/search');
      // From the rail, the page's first button is « Parler ».
      await back(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-speak')), isTrue);
      expect(find.text('Parler'), findsOneWidget);
      // The remote's search key: no recognition here, Search stays.
      await key(tester, LogicalKeyboardKey.browserSearch);
      await _pump(tester);
      expect(
        NavigationManager.router.routerDelegate.currentConfiguration.uri.path,
        '/search',
      );
      // Words heard (or typed): the results come as shelves.
      ondeaSearchRequestForTest('nuit');
      await _pump(tester, frames: 8);
      for (final row in ['songs', 'artists', 'albums', 'playlists', 'radios']) {
        expect(
          find.byKey(ValueKey('breeze-tv-search-$row')),
          findsOneWidget,
          reason: row,
        );
      }
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-search-songs'));
      // Right from « Parler »: the field, which opens the keyboard on OK
      // only (arrows pass over it).
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-search-field')), isTrue);
      expect(breezeTvInTextField(focused()), isFalse);
      await key(tester, LogicalKeyboardKey.select);
      expect(breezeTvInTextField(focused()), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(breezeTvInTextField(focused()), isFalse);
    });
  });

  // Breeze 3.3.
  testWidgets('Home follows « Personnaliser l\'accueil », which the remote '
      'can use: hide, move, restore', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      List<String> rows() => [
        for (final element in find.byType(BreezeTvRow).evaluate())
          if (element.widget
              case BreezeTvRow(
                key: ValueKey<String>(:final value),
                :final itemCount,
              )
              when itemCount > 0 && value.startsWith('breeze-tv-home-'))
            value.substring('breeze-tv-home-'.length),
      ];
      expect(rows(), ['mixes', 'moods', 'recent', 'customize-row']);

      await downTo(tester, 'breeze-tv-home-customize-row');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvHomeLayoutPage), findsOneWidget);
      // One line per row of the TV, none for the phone's own sections.
      expect(find.byKey(const ValueKey('breeze-tv-layout-mixes')), findsOne);
      expect(
        find.byKey(const ValueKey('breeze-tv-layout-recap')),
        findsNothing,
      );
      expect(inside(const ValueKey('breeze-tv-layout-mixes-shown')), isTrue);
      // The first two stay at the top: nothing to move them with.
      expect(
        find.byKey(const ValueKey('breeze-tv-layout-mixes-up')),
        findsNothing,
      );

      // Écouté récemment, up to the first place under Reprendre: the
      // remote stays on the arrow, press after press.
      for (
        var i = 0;
        i < 12 && !inside(const ValueKey('breeze-tv-layout-recent-shown'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-layout-recent-up')), isTrue);
      for (var i = 0; i < 6; i++) {
        await key(tester, LogicalKeyboardKey.select);
        expect(
          inside(const ValueKey('breeze-tv-layout-recent-up')),
          isTrue,
          reason: 'press $i',
        );
        final rect = tester.getRect(
          find.byKey(const ValueKey('breeze-tv-layout-recent')),
        );
        await _pump(tester, frames: 4);
        expect(rect.overlaps(Offset.zero & const Size(960, 540)), isTrue);
      }
      expect(bigScreenOrder(OndeaHomeLayout.layout.value).take(4), [
        HomeSection.mixes,
        HomeSection.resume,
        HomeSection.recent,
        HomeSection.moods,
      ]);
      // The moods, hidden.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-layout-moods-shown')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(OndeaHomeLayout.layout.value.hidden, contains(HomeSection.moods));
      expect(find.text('Masquée'), findsWidgets);

      await back(tester);
      await _pump(tester);
      expect(rows(), ['mixes', 'recent', 'customize-row']);
      expect(inside(const ValueKey('breeze-tv-home-customize')), isTrue);

      // The original Accueil again.
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      for (
        var i = 0;
        i < 14 && !inside(const ValueKey('breeze-tv-layout-reset'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(OndeaHomeLayout.layout.value.isStandard, isTrue);
      expect(focused(), isNot(isA<FocusScopeNode>()));
      expect(
        find.byKey(const ValueKey('breeze-tv-layout-reset')),
        findsNothing,
      );
      await back(tester);
      await _pump(tester);
      expect(rows(), ['mixes', 'moods', 'recent', 'customize-row']);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Radios: from the rail, stations, favourites, country, and '
      'without the directory', (tester) async {
    await tester.runAsync(() async {
      addTearDown(() {
        RadioBrowserClient.shared = _fakeDirectory();
        ondeaRadioCountry.value = null;
      });
      ondeaRadioCountry.value = 'FR';
      await start(tester);
      await back(tester);
      expect(inRail(), isTrue);
      for (
        var i = 0;
        i < 8 && !inside(const ValueKey('breeze-tv-tab-${OndeaBranch.radios}'));
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(find.text('Radios'), findsWidgets);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvRadioPage), findsOneWidget);
      expect(find.byType(OndeaRadioPage), findsNothing);
      // No favourite yet: the genres first, then the country's stations.
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-radio-genres'));
      await downTo(tester, 'breeze-tv-radio-country');
      expect(find.text('Populaires : France'), findsOneWidget);

      // OK held: into the favourites, whose row comes at the top.
      await holdOk(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-action-like')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(userLikedRadioStations.value, hasLength(1));
      expect(find.text('Stations favorites'), findsOneWidget);

      // Another country, with the arrows only.
      await downTo(tester, 'breeze-tv-radio-country-row');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvCountryPage), findsOneWidget);
      expect(find.text('Pays de la télé'), findsOneWidget);
      // The countries with the most stations first.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(ondeaRadioCountry.value, 'US');
      expect(find.byType(BreezeTvCountryPage), findsNothing);
      expect(focused(), isNot(isA<FocusScopeNode>()));

      // A genre: its stations in lines.
      for (var i = 0; i < 6; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      await downTo(tester, 'breeze-tv-radio-genres');
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvStationsPage), findsOneWidget);
      expect(find.text('KEXP'), findsWidgets);
      await back(tester);
      await _pump(tester);
      expect(tester.takeException(), isNull);

      // The directory does not answer: the built-in stations, a retry.
      RadioBrowserClient.shared = _fakeDirectory(online: false);
      ondeaRadioCountry.value = 'BE';
      await _pump(tester, frames: 16);
      expect(
        find.byKey(const ValueKey('breeze-tv-radio-built-in')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('breeze-tv-retry')), findsOneWidget);

      // Offline, Radios leaves the rail and the page goes to Accueil.
      offlineMode.value = true;
      await _pump(tester);
      expect(
        find.byKey(const ValueKey('breeze-tv-tab-${OndeaBranch.radios}')),
        findsNothing,
      );
      expect(find.byType(BreezeTvHomePage), findsOneWidget);
      offlineMode.value = false;
      await _pump(tester);
    });
  });

  testWidgets('a phone keeps its dock and its pages', (tester) async {
    await tester.runAsync(() async {
      BreezeTv.debugSet(false);
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const _App());
      NavigationManager.router.go('/home');
      await _pump(tester);
      expect(find.byType(BreezeTvShell), findsNothing);
      expect(find.byType(BreezeTvHomePage), findsNothing);
      expect(find.byType(OngakuHomePage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.home}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.radios}')),
        findsNothing,
      );
      // The TV's link to Radios opens Explorer > Radio on a phone.
      NavigationManager.router.go('/radios');
      await _pump(tester);
      expect(
        NavigationManager.router.routerDelegate.currentConfiguration.uri.path,
        '/explore/radio',
      );
      expect(find.byType(OndeaRadioPage), findsOneWidget);
    });
  });

  group('manifest', () {
    const android = 'http://schemas.android.com/apk/res/android';
    final manifest = XmlDocument.parse(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
    );
    String? attr(XmlElement e, String name) =>
        e.getAttribute(name, namespace: android);

    test('the TV launcher has one card, the one of the theme', () {
      const res = 'android/app/src/main/res/drawable-xhdpi';
      Set<String?> categories(XmlElement e) => {
        for (final c in e.findAllElements('category')) attr(c, 'name'),
      };
      const leanback = 'android.intent.category.LEANBACK_LAUNCHER';
      const launcher = 'android.intent.category.LAUNCHER';
      // Breeze 3.3: one entry per theme, so the app's activity has none.
      final app = manifest
          .findAllElements('activity')
          .singleWhere(
            (a) => attr(a, 'name')!.endsWith('AudioServiceActivity'),
          );
      expect(categories(app), isNot(contains(leanback)));
      expect(categories(app), isNot(contains(launcher)));
      final cards = [
        for (final a in manifest.findAllElements('activity'))
          if (categories(a).contains(leanback)) a,
      ];
      expect(
        [for (final a in cards) attr(a, 'name')],
        [
          for (final p in OngakuPalette.values)
            'dev.orikami.breeze.tv.${p.name}',
        ],
      );
      expect(
        [
          for (final a in cards)
            if (attr(a, 'enabled') == 'true') attr(a, 'name'),
        ],
        ['dev.orikami.breeze.tv.${OngakuPalette.base.name}'],
      );
      final seen = <String>{};
      for (final a in cards) {
        // Not a phone's icon too: a phone switches its own ones.
        expect(categories(a), isNot(contains(launcher)));
        expect(attr(a, 'exported'), 'true');
        final name = attr(a, 'banner')!.replaceFirst('@drawable/', '');
        final bytes = File('$res/$name.webp').readAsBytesSync();
        expect(bytes.length, lessThan(12 * 1024), reason: name);
        // A card of 320 x 180 dp (640 x 360 px in xhdpi).
        expect(String.fromCharCodes(bytes.sublist(12, 16)), 'VP8 ');
        int size(int at) => (bytes[at] | bytes[at + 1] << 8) & 0x3fff;
        expect((size(26), size(28)), (640, 360), reason: name);
        expect(seen.add(base64Encode(bytes)), isTrue, reason: name);
        // The About page's card is the launcher's.
        final theme = attr(a, 'name')!.split('.').last;
        expect(File('assets/icons/tv/$theme.webp').readAsBytesSync(), bytes);
      }
      // What Android shows of the app elsewhere (its settings).
      expect(
        attr(manifest.findAllElements('application').single, 'banner'),
        '@drawable/breeze_tv_banner',
      );
    });

    test('Breeze 3.3: a TV opens on Breeze, not on a white screen', () {
      const res = 'android/app/src/main/res';
      XmlDocument read(String path) =>
          XmlDocument.parse(File('$res/$path').readAsStringSync());
      String item(XmlDocument file, String style, String name) => file
          .findAllElements('style')
          .singleWhere((e) => e.getAttribute('name') == style)
          .findElements('item')
          .singleWhere((e) => e.getAttribute('name') == 'android:$name')
          .innerText;
      for (final folder in ['values-television', 'values-television-v31']) {
        final styles = read('$folder/styles.xml');
        // Both: the embedding swaps them before the first picture.
        for (final style in ['LaunchTheme', 'NormalTheme']) {
          expect(
            item(styles, style, 'windowBackground'),
            '@drawable/breeze_tv_launch',
            reason: '$folder $style',
          );
        }
      }
      expect(
        item(
          read('values-television-v31/styles.xml'),
          'LaunchTheme',
          'windowSplashScreenBackground',
        ),
        '@color/breeze_tv_launch',
      );
      final color = read('values/breeze_tv_launch.xml')
          .findAllElements('color')
          .singleWhere((e) => e.getAttribute('name') == 'breeze_tv_launch')
          .innerText;
      expect(color, '#FF08090D');
      expect(
        File('$res/drawable/breeze_tv_launch.xml').readAsStringSync(),
        allOf(
          contains('@color/breeze_tv_launch'),
          contains('@drawable/breeze_tv_launch_logo'),
        ),
      );
      expect(
        File('$res/drawable-xhdpi/breeze_tv_launch_logo.webp').lengthSync(),
        lessThan(16 * 1024),
      );
      // Opened from its card: the logo and the night of the theme in use
      // (Orikami, 2026-12-26).
      for (final palette in OngakuPalette.values) {
        final name = palette.name;
        final entry = manifest
            .findAllElements('activity')
            .singleWhere(
              (a) =>
                  a.getAttribute('android:name') ==
                  'dev.orikami.breeze.tv.$name',
            );
        expect(
          entry.getAttribute('android:theme'),
          '@style/BreezeTvLaunch.$name',
        );
        for (final folder in ['values', 'values-v31']) {
          expect(
            item(
              read('$folder/breeze_tv_launch.xml'),
              'BreezeTvLaunch.$name',
              'windowBackground',
            ),
            '@drawable/breeze_tv_launch_$name',
          );
        }
        final night = read('values/breeze_tv_launch.xml')
            .findAllElements('color')
            .singleWhere(
              (e) => e.getAttribute('name') == 'breeze_tv_launch_$name',
            )
            .innerText;
        expect(
          int.parse(night.substring(1), radix: 16),
          palette.night.background.toARGB32(),
        );
        expect(
          File('$res/drawable/breeze_tv_launch_$name.xml').readAsStringSync(),
          allOf(
            contains('@color/breeze_tv_launch_$name'),
            contains('@drawable/breeze_tv_launch_logo_$name'),
          ),
        );
        expect(
          File('$res/drawable-xhdpi/breeze_tv_launch_logo_$name.webp')
              .lengthSync(),
          lessThan(16 * 1024),
        );
        // The class the entry opens.
        expect(
          File(
            'packages/ongaku_android/android/src/main/kotlin/dev/orikami/'
            'breeze/tv/BreezeTvOpening.kt',
          ).readAsStringSync(),
          contains('class $name : BreezeTvOpening()'),
        );
      }
      // Phones keep their plain background (no logo flashes).
      expect(
        File('$res/drawable/launch_background.xml').readAsStringSync(),
        isNot(contains('bitmap')),
      );
    });

    test('nothing a TV lacks is required', () {
      final features = {
        for (final f in manifest.findAllElements('uses-feature'))
          attr(f, 'name'): attr(f, 'required'),
      };
      for (final name in [
        'android.software.leanback',
        'android.hardware.touchscreen',
        'android.hardware.wifi',
        'android.hardware.bluetooth',
        'android.hardware.microphone',
      ]) {
        expect(features[name], 'false', reason: name);
      }
      final permissions = {
        for (final p in manifest.findAllElements('uses-permission'))
          attr(p, 'name'),
      };
      if (permissions.contains('android.permission.CAMERA')) {
        expect(features['android.hardware.camera'], 'false');
      }
    });
  });

  group('focus ring', () {
    test('no ring for a scope, a whole page or nothing', () {
      const screen = Size(960, 540);
      expect(breezeTvRingRect(null, screen), isNull);
      expect(breezeTvRingRect(FocusScopeNode(), screen), isNull);
      expect(breezeTvRingRect(FocusNode(), screen), isNull);
    });

    test('a round ring for round things, a rounded one otherwise', () {
      final round = _Canvas();
      const BreezeTvRingPainter(
        rect: Rect.fromLTWH(10, 10, 48, 48),
        color: Colors.blue,
      ).paint(round, const Size(960, 540));
      expect(round.radii.first, closeTo(28, 0.01));
      final tile = _Canvas();
      const BreezeTvRingPainter(
        rect: Rect.fromLTWH(10, 10, 160, 200),
        color: Colors.blue,
      ).paint(tile, const Size(960, 540));
      expect(tile.radii.first, 16);
    });
  });

  group('captures', () {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('TV ${mode.name}', (tester) async {
        // The real, blurred shadows (tests draw them solid by default).
        debugDisableShadows = false;
        await tester.runAsync(() async {
          final m = mode.name;
          // The captures' own library: covers and French titles.
          final songs = _shotSongs(directory.path);
          final explore = ondeaExploreSource;
          final search = breezeTvSearchSources;
          ondeaExploreSource = _ShotExplore();
          breezeTvSearchSources = _shotSearch(songs);
          addTearDown(() {
            ondeaExploreSource = explore;
            breezeTvSearchSources = search;
            userLikedSongsList.value = [];
            userCustomPlaylists.value = [];
          });
          _mockReadyPlayer();
          // A song paused at 1:24, so the player has a cover, a backdrop
          // and a progress bar.
          await audioHandler.addPlaylistToQueue(songs, replace: true);
          await Future<void>.delayed(const Duration(milliseconds: 300));
          audioHandler.mediaItem.add(mapToMediaItem(songs.first));
          audioHandler.playbackState.add(
            audioHandler.playbackState.value.copyWith(
              processingState: AudioProcessingState.ready,
              playing: false,
            ),
          );
          userRecentlyPlayed.value = [...songs.skip(1), songs.first];
          userLikedSongsList.value = songs.take(5).toList();
          userCustomPlaylists.value = [
            {
              'ytid': 'customId-tv1',
              'title': 'Soirée vinyle',
              'source': 'user-created',
              'image': _shotCovers[8],
              'list': songs,
            },
            {
              'ytid': 'customId-tv2',
              'title': 'Dimanche lent',
              'source': 'user-created',
              'image': _shotCovers[9],
              'list': songs.take(4).toList(),
            },
          ];
          await start(tester, mode: mode);
          // Home: the hero, then the remote on the first card below it.
          await _capture(tester, 'tv-home-hero-$m');
          for (var i = 1; i <= 7; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
            await _pump(tester);
            await _capture(tester, 'tv-home-row-$i-$m');
          }
          for (var i = 1; i <= 8; i++) {
            await key(tester, LogicalKeyboardKey.arrowUp);
          }
          await _pump(tester);
          // Home, the remote on a card of the second row.
          await key(tester, LogicalKeyboardKey.arrowDown);
          await key(tester, LogicalKeyboardKey.arrowDown);
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-home-$m');
          // The rail open.
          await key(tester, LogicalKeyboardKey.arrowLeft);
          await key(tester, LogicalKeyboardKey.arrowLeft);
          await _pump(tester);
          await _capture(tester, 'tv-home-rail-$m');
          await key(tester, LogicalKeyboardKey.arrowRight);
          // The action list of a recent song.
          await downTo(tester, 'breeze-tv-home-recent');
          await key(tester, LogicalKeyboardKey.contextMenu);
          await _pump(tester);
          await _capture(tester, 'tv-actions-$m');
          await back(tester);
          // « Personnaliser l'accueil », on the arrow of a row.
          NavigationManager.router.go('/home/customize');
          await _pump(tester);
          for (var i = 0; i < 4; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-customize-$m');
          // Radios with favourites.
          ondeaRadioCountry.value = 'FR';
          final stations = await RadioBrowserClient.shared.top();
          for (final station in stations.skip(1).take(4)) {
            await toggleFavoriteStation(station);
          }
          NavigationManager.router.go('/radios');
          await _pump(tester);
          await back(tester);
          if (!inRail()) await back(tester);
          await _capture(tester, 'tv-radios-rail-$m');
          await key(tester, LogicalKeyboardKey.arrowRight);
          await key(tester, LogicalKeyboardKey.arrowDown);
          await _pump(tester);
          await _capture(tester, 'tv-radios-$m');
          await key(tester, LogicalKeyboardKey.arrowDown);
          await _pump(tester);
          await _capture(tester, 'tv-radios-country-$m');
          NavigationManager.router.go('/explore');
          await _pump(tester);
          await back(tester);
          if (!inRail()) await back(tester);
          await key(tester, LogicalKeyboardKey.arrowRight);
          await downTo(tester, 'breeze-tv-explore-moods');
          await _pump(tester);
          await _capture(tester, 'tv-explore-moods-$m');
          await key(tester, LogicalKeyboardKey.arrowDown);
          await _pump(tester);
          await _capture(tester, 'tv-explore-genres-$m');
          for (var i = 0; i < 8; i++) {
            await key(tester, LogicalKeyboardKey.arrowUp);
          }
          for (final (path, name) in [
            ('/explore', 'explore'),
            ('/library', 'library'),
          ]) {
            NavigationManager.router.go(path);
            await _pump(tester);
            await back(tester);
            if (!inRail()) await back(tester);
            await key(tester, LogicalKeyboardKey.arrowRight);
            await key(tester, LogicalKeyboardKey.arrowDown);
            await _pump(tester);
            await _capture(tester, 'tv-$name-$m');
          }
          NavigationManager.router.go('/search');
          await _pump(tester);
          ondeaSearchRequestForTest('nuit');
          await _pump(tester, frames: 8);
          await back(tester);
          if (!inRail()) await back(tester);
          await key(tester, LogicalKeyboardKey.arrowRight);
          await key(tester, LogicalKeyboardKey.arrowDown);
          await _pump(tester);
          await _capture(tester, 'tv-search-$m');
          // Settings.
          await key(tester, LogicalKeyboardKey.arrowLeft);
          for (
            var i = 0;
            i < 8 && !inside(const ValueKey('breeze-tv-settings'));
            i++
          ) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          await key(tester, LogicalKeyboardKey.select);
          await _pump(tester);
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-settings-$m');
          await back(tester);
          await back(tester);
          // The player, then its lyrics.
          await tester.tap(find.byKey(const ValueKey('breeze-tv-now-playing')));
          await _pump(tester);
          // Breeze 3.1.1: lyrics and queue beside the player by default.
          await _capture(tester, 'tv-player-$m');
          await back(tester);
          audioHandler.mediaItem.add(null);
          await _pump(tester);
        });
        debugDisableShadows = true;
      });
    }
  }, skip: !_shots);
}

/// Captures only: a player that loads at once, paused at 1:24 of 3:42.
void _mockReadyPlayer() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        messenger
          ..setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (c) async => c.method == 'load'
                ? {'duration': 222 * 1000 * 1000}
                : <String, dynamic>{},
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.events.$id'),
            _ReadyEvents(),
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.data.$id'),
            _NoEvents(),
          );
      }
      return <String, dynamic>{};
    },
  );
}

class _ReadyEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    events.success({
      'processingState': 2, // ready
      'updateTime': DateTime.now().millisecondsSinceEpoch,
      'updatePosition': 84 * 1000 * 1000,
      'bufferedPosition': 120 * 1000 * 1000,
      'duration': 222 * 1000 * 1000,
      'currentIndex': 0,
      'icyMetadata': null,
      'androidAudioSessionId': null,
    });
  }

  @override
  void onCancel(Object? arguments) {}
}

/// Captures only: Explore with covers and French names.
class _ShotExplore implements ExploreSource {
  static List<ExploreItem> _playlists() => [
    for (final (i, title) in const [
      'Route de nuit',
      'Chanson douce',
      'Café crème',
      'Pluie d’été',
      'Grand large',
    ].indexed)
      ExploreItem(
        kind: ExploreKind.playlist,
        id: 'PLshot000$i',
        title: title,
        subtitle: 'Breeze',
        image: _shotCovers[(i + 3) % _shotCovers.length],
      ),
  ];

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    ExploreSection(title: 'Playlists', items: _playlists()),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    ExploreSection(title: 'Top', items: _playlists()),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [
    ExploreCategory(title: 'Chill', params: 'ggMPOg1uX1', group: 'Moods'),
    ExploreCategory(title: 'Rock', params: 'ggMPOg1uX2', group: 'Genres'),
  ];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => [
    ExploreSection(
      title: 'Nouveaux albums',
      items: [
        for (var i = 0; i < 6; i++)
          ExploreItem(
            kind: ExploreKind.album,
            id: 'MPREb_shot$i',
            title: _shotTitles[i].$3,
            subtitle: _shotTitles[i].$2,
            image: _shotCovers[i],
          ),
      ],
    ),
  ];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    ExploreSection(title: 'Playlists', items: _playlists()),
  ];
}

/// Captures only: search results with covers and French names.
OndeaSearchSources _shotSearch(List<Map<String, dynamic>> songs) =>
    OndeaSearchSources(
      songs: (q) async => songs,
      artists: (q) async => [
        for (var i = 0; i < 5; i++)
          {
            'ytid': 'UCshot$i',
            'title': _shotTitles[i].$2,
            'image': _shotCovers[(i + 6) % _shotCovers.length],
          },
      ],
      albums: (q) async => [
        for (var i = 0; i < 5; i++)
          {
            'ytid': 'MPREshot$i',
            'title': _shotTitles[i].$3,
            'artist': _shotTitles[i].$2,
            'image': _shotCovers[i],
          },
      ],
      playlists: (q) async => [
        for (final (i, title) in const [
          'Nuits blanches',
          'Ville la nuit',
          'Retour de soirée',
        ].indexed)
          {
            'ytid': 'PLshot$i',
            'title': title,
            'image': _shotCovers[(i + 9) % _shotCovers.length],
          },
      ],
      radios: (q, {online = true}) async => const [],
      phone: (q) => const [],
      suggestions: (q) async => const [],
    );

class _Canvas extends Fake implements Canvas {
  final radii = <double>[];

  @override
  void drawRRect(RRect rrect, Paint paint) => radii.add(rrect.tlRadiusX);
}

class _App extends StatelessWidget {
  const _App({this.mode = ThemeMode.dark});

  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    themes.brightness = mode == ThemeMode.light
        ? Brightness.light
        : Brightness.dark;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: languageSetting,
        routerConfig: NavigationManager.router,
        builder: (context, child) => BreezeTvLayer(child: child!),
      ),
    );
  }
}

Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_shots) return;
  await Directory(_shotsDir).create(recursive: true);
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_shotsDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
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

class _NoConnection implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) =>
      Future.error(const SocketException('offline'));

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error(const SocketException('offline'));
}

class _FakeExplore implements ExploreSource {
  static const _playlist = ExploreItem(
    kind: ExploreKind.playlist,
    id: 'PLfake0001',
    title: 'Fake playlist',
  );

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    const ExploreSection(title: 'Playlists', items: [_playlist]),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    const ExploreSection(title: 'Top', items: [_playlist]),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [
    ExploreCategory(title: 'Chill', params: 'ggMPOg1uX1', group: 'Moods'),
    ExploreCategory(title: 'Rock', params: 'ggMPOg1uX2', group: 'Genres'),
  ];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => [
    const ExploreSection(
      title: 'New albums',
      items: [
        ExploreItem(kind: ExploreKind.album, id: 'MPREb_fake', title: 'Album'),
      ],
    ),
  ];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    const ExploreSection(title: 'Search', items: [_playlist]),
  ];
}

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      _platformCalls.add(call.method);
      return null;
    })
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id'] as String;
          messenger
            ..setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (c) async => <String, dynamic>{},
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              _NoEvents(),
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.data.$id'),
              _NoEvents(),
            );
        }
        return <String, dynamic>{};
      },
    );
}

class _NoEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

const _shotStations = [
  ('France Inter', 'FR', 'France', 'talk'),
  ('FIP', 'FR', 'France', 'eclectic'),
  ('Nova', 'FR', 'France', 'electro'),
  ('TSF Jazz', 'FR', 'France', 'jazz'),
  ('KEXP', 'US', 'The United States Of America', 'indie'),
  ('Radio Swiss Jazz', 'CH', 'Switzerland', 'jazz'),
];

/// The radio directory: a few stations, four countries.
RadioBrowserClient _fakeDirectory({bool online = true}) => RadioBrowserClient(
  client: MockClient((request) async {
    if (!online) throw http.ClientException('offline');
    final countries = request.url.path.contains('countries');
    return http.Response(
      jsonEncode(
        countries
            ? [
                for (final (code, name, count) in const [
                  ('BE', 'Belgium', 700),
                  ('FR', 'France', 2300),
                  ('CH', 'Switzerland', 400),
                  ('US', 'The United States Of America', 6900),
                ])
                  {'name': name, 'iso_3166_1': code, 'stationcount': count},
              ]
            : [
                for (final (i, station) in _shotStations.indexed)
                  {
                    'stationuuid': '1111111$i-1111-4111-8111-111111111111',
                    'name': station.$1,
                    'url': 'https://radio.example/$i.mp3',
                    'url_resolved': 'https://radio.example/$i.mp3',
                    'countrycode': station.$2,
                    'country': station.$3,
                    'tags': station.$4,
                    'codec': 'MP3',
                    'bitrate': 128,
                    'lastcheckok': 1,
                  },
              ],
      ),
      200,
    );
  }),
  discoverHosts: () async => const [],
  cache: MemoryRadioCache(),
  requestTimeout: const Duration(milliseconds: 200),
);

void ondeaSearchRequestForTest(String query) =>
    ondeaSearchRequest.value = query;

/// Records what the remote asks of the player.
class _Transport extends BreezeTvTransport {
  final calls = <String>[];

  @override
  bool playing = false;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> seekBy(Duration by) async => calls.add('seek ${by.inSeconds}');

  // Recorded, not played: the real handler would look the song up on the
  // network and keep changing the song playing under the tests that follow.
  @override
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) async =>
      calls.add('song ${song['ytid']}');
}

final _fakeSearch = OndeaSearchSources(
  songs: (q) async => _songs('so', 6),
  artists: (q) async => [
    for (var i = 0; i < 4; i++) {'ytid': 'UCartist$i', 'title': 'Artiste $i'},
  ],
  albums: (q) async => [
    for (var i = 0; i < 4; i++)
      {'ytid': 'MPREalbum$i', 'title': 'Album $i', 'artist': 'Artiste'},
  ],
  playlists: (q) async => [
    for (var i = 0; i < 4; i++) {'ytid': 'PLlist$i', 'title': 'Playlist $i'},
  ],
  radios: (q, {online = true}) async => builtInStations().take(3).toList(),
  phone: (q) => const [],
  suggestions: (q) async => const [],
);
