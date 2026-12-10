// Breeze 2.3: the player's views (artwork, lyrics, queue) never show on top
// of each other. Orikami saw the big artwork, title and artist drawn over
// the queue: the copies that fly from the mini player while the player
// moves had stayed on screen. The tests build the app for real (router,
// shell, mini player, player), as breeze_motion_test.dart does.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/lecteur/player_controls.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/widgets/synced_lyrics_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';
import 'package:musify/widgets/song_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_player_views');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    ondeaHomeFeedSource = _NoConnection();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    // A queue to show, never played (no network in tests).
    await audioHandler.addPlaylistToQueue([
      for (var i = 0; i < 12; i++) _song(i),
    ]);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // A song shown, without playing it.
    audioHandler.mediaItem.add(mapToMediaItem(_song(0)));
    await tester.pumpWidget(const _App());
    NavigationManager.router.go('/home');
    await _pump(tester);
  }

  /// Opens the player from the mini player, and waits until it is there.
  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byType(OndeaMiniPlayerPill));
    await _pump(tester, frames: 8);
    expect(_page, findsOneWidget);
  }

  Future<void> finish(WidgetTester tester) async {
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .popUntil((r) => r.isFirst);
    await _pump(tester, frames: 8);
    audioHandler.mediaItem.add(null);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, frames: 3);
  }

  Future<void> tapButton(WidgetTester tester, IconData icon) async {
    await tester.tap(find.byIcon(icon).hitTestable().first);
    await _pump(tester);
  }

  Future<void> toggleQueue(WidgetTester tester) =>
      tapButton(tester, _queueIcon);
  Future<void> toggleLyrics(WidgetTester tester) =>
      tapButton(tester, _lyricsIcon);

  /// A finger goes up on the player, from [from].
  Future<void> swipeUp(WidgetTester tester, Offset from) async {
    final gesture = await tester.startGesture(from);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await _pump(tester, frames: 6);
  }

  group('phone', () {
    const size = Size(390, 844);

    testWidgets('a swipe up on the open player leaves nothing flying: the '
        'queue then shows under its small header only', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await open(tester);
        _expectAtRest(tester);
        final big = tester.getRect(_artTarget);
        expect(big.width, greaterThan(200));

        // Orikami's screen: a finger went up on the player, which was at
        // its place, then the queue was opened.
        await swipeUp(tester, big.center);
        await toggleQueue(tester);
        expect(find.byType(OndeaQueueView), findsOneWidget);
        expect(_inPlayer(find.text('Song 1')), findsOneWidget);
        // No big artwork, title or artist over the list.
        _expectNothingOver(tester, find.byType(OndeaQueueView));
        _expectAtRest(tester);
        // They are gone; the header has the small ones.
        expect(find.byKey(const ValueKey('art')), findsNothing);
        expect(_artTarget, findsOneWidget);
        expect(tester.getSize(_artTarget).width, 64);
        expect(tester.getRect(_frame), Offset.zero & size);
        // The bars under the full player rest again.
        expect(OndeaPlayerRoute.hidesBars.value, isTrue);

        // And back.
        await toggleQueue(tester);
        _expectAtRest(tester);
        expect(find.byType(OndeaQueueView), findsNothing);
        expect(tester.getRect(_artTarget), big);
        await finish(tester);
      });
    });

    testWidgets('the same from the queue and the lyrics: a swipe up on the '
        'header, then the other views', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await open(tester);
        await toggleQueue(tester);
        await swipeUp(tester, tester.getCenter(_artTarget));
        _expectAtRest(tester);

        await toggleLyrics(tester);
        _expectAtRest(tester);
        expect(find.byType(OndeaQueueView), findsNothing);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        expect(tester.getSize(_artTarget).width, 64);
        _expectNothingOver(tester, find.byType(SyncedLyricsView));

        await swipeUp(tester, tester.getCenter(_artTarget));
        await toggleLyrics(tester);
        _expectAtRest(tester);
        expect(find.byType(SyncedLyricsView), findsNothing);
        expect(tester.getSize(_artTarget).width, greaterThan(200));

        await toggleQueue(tester);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));
        await finish(tester);
      });
    });

    testWidgets('a finger that only rests, or goes down a little and back '
        'up, leaves nothing flying', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await open(tester);
        final big = tester.getRect(_artTarget);

        // Past the slop, upwards, held, then let go.
        var gesture = await tester.startGesture(const Offset(195, 40));
        await gesture.moveBy(const Offset(0, -30));
        await _pump(tester, frames: 3);
        // Held at its place: the player is itself, no picture of it.
        _expectAtRest(tester, held: true);
        await gesture.up();
        await _pump(tester, frames: 4);
        _expectAtRest(tester);

        // Down a little, then up past where it started.
        gesture = await tester.startGesture(const Offset(195, 40));
        for (final dy in const [20.0, 20.0, -30.0, -30.0, -30.0]) {
          await gesture.moveBy(Offset(0, dy));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await _pump(tester, frames: 8);
        _expectAtRest(tester);
        expect(tester.getRect(_frame), Offset.zero & size);
        expect(tester.getRect(_artTarget), big);

        await toggleQueue(tester);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));
        await finish(tester);
      });
    });

    testWidgets('the queue opened while the player grows, and views changed '
        'in a hurry', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await tester.tap(find.byType(OndeaMiniPlayerPill));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        // Still growing: its artwork flies.
        expect(_route(tester).animation!.isCompleted, isFalse);
        // Its button, pressed while it is still small.
        tester
            .widget<OndeaSquareButton>(
              find.widgetWithIcon(OndeaSquareButton, _queueIcon),
            )
            .onTap!();
        await _pump(tester);
        _expectAtRest(tester);
        expect(find.byType(OndeaQueueView), findsOneWidget);
        expect(find.byKey(const ValueKey('art')), findsNothing);
        _expectNothingOver(tester, find.byType(OndeaQueueView));

        // Queue, lyrics, queue, artwork, lyrics, a tap every few frames.
        for (final icon in const [
          _lyricsIcon,
          _queueIcon,
          _queueIcon,
          _lyricsIcon,
        ]) {
          await tester.tap(find.byIcon(icon).hitTestable().first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
        }
        await _pump(tester);
        _expectAtRest(tester);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        expect(find.byType(OndeaQueueView), findsNothing);
        expect(find.byKey(const ValueKey('art')), findsNothing);
        expect(find.byKey(const ValueKey('queue')), findsNothing);
        _expectNothingOver(tester, find.byType(SyncedLyricsView));
        await finish(tester);
      });
    });

    testWidgets('a double tap on the artwork, a new song: the queue still '
        'opens alone', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await open(tester);
        final art = tester.getCenter(_artTarget);
        await tester.tapAt(art);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(art);
        await _pump(tester, frames: 6);
        _expectAtRest(tester);

        await toggleQueue(tester);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));

        // The song changes while the queue is open, then while it closes.
        audioHandler.mediaItem.add(mapToMediaItem(_song(3)));
        await _pump(tester);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView), song: 3);
        // The title of the song before is gone from the header.
        expect(_outside(find.byType(OndeaQueueView), 'Song 0'), isEmpty);
        expect(_outside(find.byType(OndeaQueueView), 'Song 3'), hasLength(1));

        await tester.tap(find.byIcon(_queueIcon).hitTestable().first);
        await tester.pump();
        audioHandler.mediaItem.add(mapToMediaItem(_song(4)));
        await _pump(tester);
        _expectAtRest(tester);
        expect(find.byType(OndeaQueueView), findsNothing);
        expect(tester.getSize(_artTarget).width, greaterThan(200));

        await toggleQueue(tester);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView), song: 4);
        await finish(tester);
      });
    });

    testWidgets('another route comes over a player held half way: it grows '
        'back once the finger lets go', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size);
        await open(tester);
        final gesture = await tester.startGesture(const Offset(195, 40));
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.getRect(_frame).top, greaterThan(40));
        final navigator = tester.state<NavigatorState>(
          find.byType(Navigator).first,
        );
        unawaited(
          navigator.push(
            DialogRoute<void>(
              context: navigator.context,
              builder: (_) => const SizedBox.shrink(),
            ),
          ),
        );
        await _pump(tester, frames: 3);
        await gesture.up();
        await _pump(tester, frames: 8);
        navigator.pop();
        await _pump(tester, frames: 6);
        expect(_page, findsOneWidget);
        expect(tester.getRect(_frame), Offset.zero & size);
        _expectAtRest(tester);
        await finish(tester);
      });
    });
  });

  testWidgets('closed with the back key while a finger holds it half way: '
      'it goes on closing', (tester) async {
    await tester.runAsync(() async {
      await start(tester, const Size(390, 844));
      await open(tester);
      final gesture = await tester.startGesture(const Offset(195, 40));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await _pump(tester);
      expect(_page, findsNothing);
      expect(OndeaPlayerRoute.covering.value, isFalse);
      expect(OndeaPlayerRoute.hidesBars.value, isFalse);
      await finish(tester);
    });
  });

  testWidgets('closed and opened again at once: one player at rest, then '
      'the mini player back', (tester) async {
    await tester.runAsync(() async {
      const size = Size(390, 844);
      await start(tester, size);
      double pillOpacity() => tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find.byType(OndeaMiniPlayerPill),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      final navigator = tester.state<NavigatorState>(
        find.byType(Navigator).first,
      );
      await open(tester);
      // Closing: it is on its way back into the mini player...
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getRect(_frame).top, greaterThan(0));
      // ...when it is opened again.
      unawaited(openOngakuNowPlaying(navigator.context));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_page, findsNWidgets(2));
      expect(pillOpacity(), 0);
      await _pump(tester);
      expect(_page, findsOneWidget);
      expect(tester.getRect(_frame), Offset.zero & size);
      _expectAtRest(tester);
      expect(OndeaPlayerRoute.covering.value, isTrue);
      expect(OndeaPlayerRoute.hidesBars.value, isTrue);
      expect(pillOpacity(), 0);

      await toggleQueue(tester);
      _expectAtRest(tester);
      _expectNothingOver(tester, find.byType(OndeaQueueView));

      navigator.pop();
      await _pump(tester);
      expect(_page, findsNothing);
      expect(find.byType(OndeaPlayerMorph), findsNothing);
      expect(OndeaPlayerRoute.covering.value, isFalse);
      expect(OndeaPlayerRoute.hidesBars.value, isFalse);
      expect(pillOpacity(), 1);
      await finish(tester);
    });
  });

  group('wide screen', () {
    for (final (name, size) in const [
      ('landscape', Size(1180, 820)),
      ('portrait', Size(700, 900)),
    ]) {
      testWidgets('$name: a swipe up on the panel leaves nothing flying over '
          'its artwork, queue or lyrics', (tester) async {
        await tester.runAsync(() async {
          await Hive.box('settings').delete('breezeFoldPlayer');
          await start(tester, size);
          await open(tester);
          // Breeze 2.4: the panel keeps its big artwork; the lyrics and the
          // queue have their own cards beside it, both shown at first.
          _expectAtRest(tester);
          final queue = find.byType(OndeaQueueView);
          final lyrics = find.byType(SyncedLyricsView);
          expect(queue.hitTestable(), findsOneWidget);
          expect(lyrics.hitTestable(), findsOneWidget);
          expect(tester.getSize(_artTarget).width, greaterThan(150));
          final panel = tester.getRect(_frame);
          expect(tester.getRect(queue).right, lessThanOrEqualTo(panel.left));
          expect(tester.getRect(lyrics).right, lessThanOrEqualTo(panel.left));
          _expectNothingOver(tester, queue);
          _expectNothingOver(tester, lyrics);

          await swipeUp(tester, panel.topCenter + const Offset(30, 10));
          _expectAtRest(tester);
          expect(tester.getRect(_frame), panel);
          _expectNothingOver(tester, queue);

          // Queue closed: its card stays built, but is not touched; the
          // panel does not change.
          await toggleQueue(tester);
          _expectAtRest(tester);
          expect(queue.hitTestable(), findsNothing);
          expect(lyrics.hitTestable(), findsOneWidget);
          expect(_artTarget, findsOneWidget);
          expect(tester.getSize(_artTarget).width, greaterThan(150));
          expect(tester.getRect(_frame), panel);
          _expectNothingOver(tester, lyrics, hidden: queue);

          await swipeUp(tester, panel.topCenter + const Offset(30, 10));
          await toggleQueue(tester);
          _expectAtRest(tester);
          expect(queue.hitTestable(), findsOneWidget);
          _expectNothingOver(tester, queue);

          // The lyrics closed, then back.
          await toggleLyrics(tester);
          _expectAtRest(tester);
          expect(lyrics.hitTestable(), findsNothing);
          expect(queue.hitTestable(), findsOneWidget);
          _expectNothingOver(tester, queue, hidden: lyrics);
          await toggleLyrics(tester);
          _expectAtRest(tester);
          expect(lyrics.hitTestable(), findsOneWidget);
          _expectNothingOver(tester, lyrics);
          _expectNothingOver(tester, queue);
          await finish(tester);
        });
      });
    }
  });

  group('fold and unfold', () {
    const cover = Size(390, 844);
    const inner = Size(1180, 820);

    Future<void> resize(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size * 2;
      await _pump(tester);
    }

    testWidgets('with the queue open, each screen shows its own layout '
        'alone', (tester) async {
      await tester.runAsync(() async {
        await Hive.box('settings').delete('breezeFoldPlayer');
        await start(tester, cover);
        await open(tester);
        await toggleQueue(tester);
        _expectAtRest(tester);

        await resize(tester, inner);
        // Breeze 2.4: unfolded, the queue is in its own card.
        expect(find.byType(OndeaQueueView).hitTestable(), findsOneWidget);
        expect(_artTarget, findsOneWidget);
        expect(tester.getSize(_artTarget).width, greaterThan(150));
        final panel = tester.getRect(_frame);
        expect(panel.right, inner.width);
        expect(panel.width, lessThan(inner.width / 2));
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));

        await resize(tester, cover);
        expect(tester.getRect(_frame), Offset.zero & cover);
        expect(find.byType(OndeaQueueView), findsOneWidget);
        expect(find.byKey(const ValueKey('art')), findsNothing);
        expect(_artTarget, findsOneWidget);
        expect(tester.getSize(_artTarget).width, 64);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));

        // The lyrics, then unfolded with the queue closed there.
        await toggleLyrics(tester);
        await resize(tester, inner);
        _expectAtRest(tester);
        await toggleQueue(tester);
        expect(find.byType(OndeaQueueView).hitTestable(), findsNothing);
        expect(tester.getSize(_artTarget).width, greaterThan(150));
        await resize(tester, cover);
        _expectAtRest(tester);
        expect(find.byType(SyncedLyricsView), findsOneWidget);
        _expectNothingOver(tester, find.byType(SyncedLyricsView));
        await finish(tester);
      });
    });

    testWidgets('half folded (tabletop): the same after a swipe up, artwork '
        'or lyrics above the fold, the queue below', (tester) async {
      await tester.runAsync(() async {
        // The inner screen of a foldable standing on a table.
        const size = Size(840, 720);
        const fold = 360.0;
        // A fold across the screen, in logical pixels like the engine
        // reports it.
        tester.view.displayFeatures = [
          ui.DisplayFeature(
            bounds: Rect.fromLTWH(0, fold, size.width, 0),
            type: ui.DisplayFeatureType.fold,
            state: ui.DisplayFeatureState.postureHalfOpened,
          ),
        ];
        await start(tester, size);
        await open(tester);
        _expectAtRest(tester);
        expect(tester.getRect(_frame), Offset.zero & size);
        final art = tester.getRect(_artTarget);
        expect(art.bottom, lessThanOrEqualTo(fold));
        final queue = find.byType(OndeaQueueView);
        expect(tester.getRect(queue).top, greaterThanOrEqualTo(fold));

        await swipeUp(tester, const Offset(40, 30));
        _expectAtRest(tester);
        await toggleLyrics(tester);
        _expectAtRest(tester);
        expect(_artTarget, findsNothing);
        expect(find.byKey(const ValueKey('art')), findsNothing);
        final lyrics = tester.getRect(find.byType(SyncedLyricsView));
        expect(lyrics.bottom, lessThanOrEqualTo(fold));
        _expectNothingOver(tester, find.byType(SyncedLyricsView), parts: 2);
        _expectNothingOver(tester, queue, parts: 2);

        await swipeUp(tester, const Offset(40, 30));
        await toggleLyrics(tester);
        _expectAtRest(tester);
        expect(find.byType(SyncedLyricsView), findsNothing);
        expect(tester.getRect(_artTarget), art);
        _expectNothingOver(tester, queue);
        await finish(tester);
      });
    });

    testWidgets('unfolded under a finger that drags the player: it grows '
        'back into the panel', (tester) async {
      await tester.runAsync(() async {
        await start(tester, cover);
        await open(tester);
        final gesture = await tester.startGesture(const Offset(195, 40));
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(_route(tester).linear.value, isTrue);
        expect(tester.getRect(_frame).top, greaterThan(40));

        await resize(tester, inner);
        // The finger's player is gone: no end of its drag ever comes.
        final panel = tester.getRect(_frame);
        expect(panel.right, inner.width);
        expect(panel.top, 0);
        expect(panel.bottom, inner.height);
        _expectAtRest(tester);
        _expectNothingOver(tester, find.byType(OndeaQueueView));
        await gesture.up();
        await _pump(tester, frames: 3);
        _expectAtRest(tester);
        await finish(tester);
      });
    });
  });
}

const _queueIcon = Icons.format_list_bulleted_rounded;
const _lyricsIcon = Icons.format_quote_rounded;

final _page = find.byType(OngakuNowPlayingPage);
final _frame = find.byKey(OndeaPlayerMorph.frameKey);

/// Where the mini player's artwork lands: the player's own artwork.
final _artTarget = find.byWidgetPredicate(
  (w) => w is OndeaMorphTarget && w.part == OndeaMorphPart.art,
);

Finder _inPlayer(Finder finder) => find.descendant(of: _page, matching: finder);

/// The texts [text] of the player that are not in [view].
List<Element> _outside(Finder view, String text) {
  final own = find.descendant(of: view, matching: find.text(text)).evaluate();
  return _inPlayer(find.text(text))
      .evaluate()
      .where((e) => !own.contains(e))
      .toList();
}

OndeaPlayerRoute _route(WidgetTester tester) =>
    ModalRoute.of(tester.element(_page))! as OndeaPlayerRoute;

/// The player is at its place and is itself: no finger drives it, nothing
/// flies over it (the copies of the artwork, title and artist that come
/// from the mini player), its own artwork and title show, and it is drawn
/// live, not as the picture of it used while it moves. [held]: a finger is
/// on it, which has not moved it.
void _expectAtRest(WidgetTester tester, {bool held = false}) {
  final route = _route(tester);
  expect(route.animation!.value, 1);
  if (!held) expect(route.linear.value, isFalse, reason: 'a finger drives');

  final morph = find.byType(OndeaPlayerMorph);
  expect(morph, findsOneWidget);
  // Everything of the player is inside its frame: what is beside it flies.
  for (final type in [SongArtworkWidget, Text]) {
    final all = find.descendant(of: morph, matching: find.byType(type));
    final inFrame = find.descendant(of: _frame, matching: find.byType(type));
    expect(
      all.evaluate().length,
      inFrame.evaluate().length,
      reason: 'a $type flies over the player',
    );
  }
  final targets = find.descendant(
    of: _page,
    matching: find.byType(OndeaMorphTarget),
  );
  expect(targets, findsWidgets);
  for (final target in targets.evaluate()) {
    final opacity = tester.widget<Opacity>(
      find
          .descendant(
            of: find.byWidget(target.widget),
            matching: find.byType(Opacity),
          )
          .first,
    );
    final part = (target.widget as OndeaMorphTarget).part;
    expect(opacity.opacity, 1, reason: '$part is hidden');
  }
  final picture = tester.widget<SnapshotWidget>(
    find.descendant(of: morph, matching: find.byType(SnapshotWidget)),
  );
  expect(
    picture.controller.allowSnapshotting,
    isFalse,
    reason: 'the player is a picture',
  );
}

/// No artwork, title or artist of the player is drawn over [view] (the
/// queue or the lyrics); those inside [view] are its own.
void _expectNothingOver(
  WidgetTester tester,
  Finder view, {
  int song = 0,
  int parts = 3,
  Finder? hidden,
}) {
  expect(view, findsOneWidget);
  final rect = tester.getRect(view);
  expect(rect.height, greaterThan(100));
  // [hidden]: a card kept built but not drawn (open Fold), whose place the
  // view may take.
  final own = {
    for (final of in [view, ?hidden])
      for (final type in [SongArtworkWidget, Text])
        ...find.descendant(of: of, matching: find.byType(type)).evaluate(),
  };
  final found = [
    ...find
        .descendant(of: _page, matching: find.byType(SongArtworkWidget))
        .evaluate(),
    ...find.descendant(of: _page, matching: find.text('Song $song')).evaluate(),
    ...find
        .descendant(of: _page, matching: find.text('Artist $song'))
        .evaluate(),
  ].where((e) => !own.contains(e)).toList();
  // The header's artwork, title and artist at least.
  expect(found.length, greaterThanOrEqualTo(parts));
  for (final part in found) {
    final box = part.renderObject! as RenderBox;
    final at = box.localToGlobal(Offset.zero) & box.size;
    expect(
      at.overlaps(rect),
      isFalse,
      reason:
          '${part.widget} at $at is over ${view.describeMatch(Plurality.one)} at $rect',
    );
  }
}

Map<String, dynamic> _song(int i) => {
  'ytid': 'vue${i.toString().padLeft(8, '0')}',
  'title': 'Song $i',
  'artist': 'Artist $i',
  'image': '',
  'lowResImage': '',
  'highResImage': '',
  'isLive': false,
  'duration': 200 + i,
};

class _NoConnection implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) =>
      Future.error(const SocketException('offline'));

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error(const SocketException('offline'));
}

class _FakeExplore implements ExploreSource {
  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => [];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [];
}

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) {
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return MaterialApp.router(
      theme: theme,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: languageSetting,
      routerConfig: NavigationManager.router,
    );
  }
}

/// Real-time frames: the player and the pages start real timers.
Future<void> _pump(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// just_audio and path_provider answers, so the player builds without a
/// device.
void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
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
