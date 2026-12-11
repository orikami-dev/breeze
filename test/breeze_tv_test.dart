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
    show RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/credits/search_request.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart'
    show OndeaMiniPlayerPill;
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_home_page.dart';
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_explore.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_home.dart';
import 'package:musify/ongaku/tv/tv_library.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/tv/tv_search.dart';
import 'package:musify/ongaku/tv/tv_settings.dart';
import 'package:musify/ongaku/tv/tv_shell.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;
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
    breezeTvSearchSources = _fakeSearch;
    if (_shots) await _loadFonts();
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
      // Further down: the recent songs, then back up to the hero.
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-recent'));
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(inside(const ValueKey('breeze-tv-hero-play')), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the rail opens with its labels while it has the remote, and '
      'closes when the page takes it back', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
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
      expect(railWidth(tester), greaterThan(200));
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
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-home-recent'));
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
        'Aller à l’artiste',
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
      // A short OK does not open it.
      await key(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsNothing);
    });
  });

  testWidgets('the player: the remote starts on play/pause, the progress bar '
      'moves 10 s, lyrics as a panel, Back closes the panel then the player', (
    tester,
  ) async {
    await tester.runAsync(() async {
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
      await key(tester, LogicalKeyboardKey.select);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsOneWidget,
      );
      // The panel is reached from the progress bar.
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(focused()?.debugLabel, 'Breeze TV lyrics');
      // Back: the panel closes, the remote on Paroles; Back: the player.
      await back(tester);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-lyrics-panel')),
        findsNothing,
      );
      expect(inside(const ValueKey('breeze-tv-player-lyrics')), isTrue);
      // The queue opens the same way.
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.select);
      expect(
        find.byKey(const ValueKey('breeze-tv-player-queue-panel')),
        findsOneWidget,
      );
      await back(tester);
      await back(tester);
      expect(find.byType(BreezeTvPlayerPage), findsNothing);
      expect(find.byType(BreezeTvHomePage), findsOneWidget);
      expect(focused(), isNotNull);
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

  testWidgets('no focus trap: every TV page is walked with the arrows and '
      'left by the rail', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      for (final (path, page) in [
        ('/home', BreezeTvHomePage),
        ('/explore', BreezeTvExplorePage),
        ('/library', BreezeTvLibraryPage),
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
      for (final row in ['songs', 'artists', 'albums', 'playlists']) {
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
    });
  });

  group('manifest', () {
    const android = 'http://schemas.android.com/apk/res/android';
    final manifest = XmlDocument.parse(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
    );
    String? attr(XmlElement e, String name) =>
        e.getAttribute(name, namespace: android);

    test('the TV launcher opens the app, with a banner', () {
      final activity = manifest
          .findAllElements('activity')
          .singleWhere(
            (a) => attr(a, 'name')!.endsWith('AudioServiceActivity'),
          );
      final categories = {
        for (final c in activity.findAllElements('category')) attr(c, 'name'),
      };
      expect(categories, contains('android.intent.category.LEANBACK_LAUNCHER'));
      expect(categories, isNot(contains('android.intent.category.LAUNCHER')));
      final application = manifest.findAllElements('application').single;
      expect(attr(application, 'banner'), '@drawable/breeze_tv_banner');
      final banner = File(
        'android/app/src/main/res/drawable-xhdpi/breeze_tv_banner.webp',
      );
      expect(banner.existsSync(), isTrue);
      expect(banner.lengthSync(), lessThan(12 * 1024));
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
          audioHandler.mediaItem.add(
            const MediaItem(
              id: 'tv-demo',
              title: 'Nuit sur la ville',
              artist: 'Les Ondes',
              album: 'Lumières',
              duration: Duration(minutes: 3, seconds: 42),
            ),
          );
          await start(tester, mode: mode);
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
          for (var i = 0; i < 3; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          await key(tester, LogicalKeyboardKey.contextMenu);
          await _pump(tester);
          await _capture(tester, 'tv-actions-$m');
          await back(tester);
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
          await _capture(tester, 'tv-player-$m');
          for (var i = 0; i < 3; i++) {
            await key(tester, LogicalKeyboardKey.arrowRight);
          }
          await key(tester, LogicalKeyboardKey.select);
          await _pump(tester, frames: 8);
          await _capture(tester, 'tv-player-lyrics-$m');
          await back(tester);
          await back(tester);
          audioHandler.mediaItem.add(null);
          await _pump(tester);
        });
        debugDisableShadows = true;
      });
    }
  }, skip: !_shots);
}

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
  radios: (q, {online = true}) async => const [],
  phone: (q) => const [],
  suggestions: (q) async => const [],
);
