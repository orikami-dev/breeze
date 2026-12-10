// Breeze 2.1 motion: the player grows out of the mini player and back into
// it (phone and wide screen), and the pages of the tabs follow the dock's
// lens. The player tests build the app for real (router, shell, player)
// with fake network sources.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_page.dart';
import 'package:musify/ongaku/home/greeting_title.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('tabs follow the lens', () {
    const tabs = [
      OndeaTab(
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        label: 'Accueil',
        branch: OndeaBranch.home,
      ),
      OndeaTab(
        icon: Icons.explore_outlined,
        selectedIcon: Icons.explore_rounded,
        label: 'Explorer',
        branch: OndeaBranch.explore,
      ),
      OndeaTab(
        icon: Icons.library_music_outlined,
        selectedIcon: Icons.library_music_rounded,
        label: 'Bibliothèque',
        branch: OndeaBranch.library,
      ),
      OndeaTab(
        icon: Icons.search_rounded,
        selectedIcon: Icons.search_rounded,
        label: 'Recherche',
        branch: OndeaBranch.search,
      ),
    ];

    final holders = [for (var i = 0; i < 5; i++) GlobalKey()];
    late List<int> builds;
    late List<int> inits;
    late List<int> chosen;

    Future<void> pump(WidgetTester tester, {bool reduced = false}) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      builds = List.filled(5, 0);
      inits = List.filled(5, 0);
      chosen = [];
      var selected = OndeaBranch.home;
      // The same widgets at every build, as a router keeps its navigators.
      final pages = [
        for (var i = 0; i < 5; i++)
          _CountedPage(key: holders[i], index: i, builds: builds, inits: inits),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(400, 800),
              disableAnimations: reduced,
            ),
            child: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  Expanded(
                    child: OndeaBranchContainer(
                      currentIndex: selected,
                      children: pages,
                    ),
                  ),
                  OndeaPillDock(
                    tabs: tabs,
                    selected: selected,
                    onSelected: (branch) {
                      chosen.add(branch);
                      setState(() => selected = branch);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    double lensX(WidgetTester tester) => tester
        .getCenter(
          find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_GlassLens',
          ),
        )
        .dx;

    double tabX(WidgetTester tester, String label) =>
        tester.getCenter(find.text(label)).dx;

    Finder page(int branch) => find.byKey(ValueKey('page-$branch'));

    double pageX(WidgetTester tester, int branch) =>
        tester.getTopLeft(page(branch)).dx;

    testWidgets('a tap scrolls to the next page, which lands without '
        'going past its place', (tester) async {
      await pump(tester);
      final from = tabX(tester, 'Accueil');
      final to = tabX(tester, 'Explorer');
      await tester.tap(find.text('Explorer'));
      await tester.pump();
      var last = 400.0;
      for (var ms = 16; ms <= 240; ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        final x = pageX(tester, OndeaBranch.explore);
        // The new page comes from the right, the old one leaves by the
        // left, side by side like the pages of a pager.
        expect(x, lessThan(last), reason: '$ms ms');
        expect(x, greaterThanOrEqualTo(0), reason: '$ms ms');
        expect(pageX(tester, OndeaBranch.home), closeTo(x - 400, 0.01));
        expect((lensX(tester) - from) / (to - from), greaterThan(0));
        last = x;
      }
      // Half way within a tenth of a second: it follows the lens closely.
      await tester.pumpAndSettle();
      expect(pageX(tester, OndeaBranch.explore), 0);
      expect(page(OndeaBranch.home), findsNothing);
      expect(lensX(tester), closeTo(to, 0.5));
    });

    testWidgets('a tap on a far tab scrolls one page, not through the others', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Recherche'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final x = pageX(tester, OndeaBranch.search);
      expect(x, inExclusiveRange(0, 400));
      expect(pageX(tester, OndeaBranch.home), closeTo(x - 400, 0.01));
      expect(page(OndeaBranch.explore), findsNothing);
      expect(page(OndeaBranch.library), findsNothing);
      await tester.pumpAndSettle();
      expect(pageX(tester, OndeaBranch.search), 0);
      expect(page(OndeaBranch.home), findsNothing);
    });

    testWidgets('to the left: the new page comes from the left', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Bibliothèque'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Explorer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(pageX(tester, OndeaBranch.explore), lessThan(0));
      expect(pageX(tester, OndeaBranch.library), greaterThan(0));
      await tester.pumpAndSettle();
      expect(pageX(tester, OndeaBranch.explore), 0);
    });

    testWidgets('held and slid: lens and pages follow the finger, the '
        'nearest tab opens on release', (tester) async {
      await pump(tester);
      final slot = tabX(tester, 'Explorer') - tabX(tester, 'Accueil');
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Accueil')),
      );
      // Held: nothing has moved yet.
      await tester.pump(const Duration(milliseconds: 300));
      expect(pageX(tester, OndeaBranch.home), 0);
      final lens = lensX(tester);
      // A third of a tab to the right: a third of the next page shows.
      await gesture.moveBy(Offset(slot / 3, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(ondeaLensDrag.value, closeTo(1 / 3, 0.01));
      expect(lensX(tester), closeTo(lens + slot / 3, 0.5));
      expect(pageX(tester, OndeaBranch.home), closeTo(-400 / 3, 1));
      expect(pageX(tester, OndeaBranch.explore), closeTo(400 * 2 / 3, 1));
      // On to the third tab and a little past it.
      await gesture.moveBy(Offset(slot * 1.9, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(pageX(tester, OndeaBranch.home), lessThan(-400));
      expect(page(OndeaBranch.explore), findsNothing);
      expect(pageX(tester, OndeaBranch.library), closeTo(-400 * 0.233, 2));
      expect(pageX(tester, OndeaBranch.search), closeTo(400 * 0.767, 2));
      // Nothing opens while the finger is down.
      expect(chosen, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.library]);
      expect(ondeaLensDrag.value, isNull);
      expect(pageX(tester, OndeaBranch.library), 0);
      expect(page(OndeaBranch.explore), findsNothing);
      expect(page(OndeaBranch.search), findsNothing);
      expect(lensX(tester), closeTo(tabX(tester, 'Bibliothèque'), 0.5));
    });

    testWidgets('held on another tab: the lens comes under the finger and '
        'the pages with it', (tester) async {
      await pump(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Explorer')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 64));
      expect(pageX(tester, OndeaBranch.home), lessThan(0));
      expect(pageX(tester, OndeaBranch.explore), inExclusiveRange(0, 400));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.explore]);
      expect(pageX(tester, OndeaBranch.explore), 0);
    });

    testWidgets('slid a little and let go: back to the same page', (
      tester,
    ) async {
      await pump(tester);
      final slot = tabX(tester, 'Explorer') - tabX(tester, 'Accueil');
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Accueil')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.moveBy(Offset(slot * 0.3, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(pageX(tester, OndeaBranch.home), lessThan(-50));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(chosen, isEmpty);
      expect(pageX(tester, OndeaBranch.home), 0);
      expect(page(OndeaBranch.explore), findsNothing);
    });

    testWidgets('a quick flick on the dock goes one tab that way', (
      tester,
    ) async {
      await pump(tester);
      // From anywhere on the dock, without holding.
      await tester.fling(find.text('Bibliothèque'), const Offset(50, 0), 900);
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.explore]);
      expect(pageX(tester, OndeaBranch.explore), 0);
      await tester.fling(find.text('Bibliothèque'), const Offset(-50, 0), 900);
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.explore, OndeaBranch.home]);
      // Already the first tab: it stays.
      await tester.fling(find.text('Bibliothèque'), const Offset(-50, 0), 900);
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.explore, OndeaBranch.home]);
      expect(pageX(tester, OndeaBranch.home), 0);
    });

    testWidgets('held without sliding is a slow tap, also on the lit tab', (
      tester,
    ) async {
      await pump(tester);
      await tester.longPress(find.text('Accueil'));
      await tester.pumpAndSettle();
      expect(chosen, [OndeaBranch.home]);
    });

    testWidgets('changing tab or sliding never rebuilds a page, and '
        'nothing ticks once landed', (tester) async {
      await pump(tester);
      // Only the lit tab's page has been laid out so far.
      expect(inits, [1, 1, 1, 1, 1]);
      final before = List.of(builds);
      await tester.tap(find.text('Bibliothèque'));
      await tester.pump();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 400));
      // Landed within three quarters of a second: no ticker, no frame due.
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Bibliothèque')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(-8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(chosen.length, 2);

      // Every page kept its state and was never built again.
      expect(inits, [1, 1, 1, 1, 1]);
      expect(builds, before);
    });

    testWidgets('animations removed: a fade, nothing slides', (tester) async {
      await pump(tester, reduced: true);
      await tester.tap(find.text('Bibliothèque'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(pageX(tester, OndeaBranch.library), 0);
      expect(pageX(tester, OndeaBranch.home), 0);
      await tester.pumpAndSettle();
      expect(page(OndeaBranch.home), findsNothing);
    });
  });

  group('player grows out of the mini player', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('breeze_motion');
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
    });

    tearDownAll(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    Future<void> start(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      // A song shown, without playing it (no network in tests).
      audioHandler.mediaItem.add(mapToMediaItem(_song(0)));
      await tester.pumpWidget(const _App());
      NavigationManager.router.go('/home');
      await _pump(tester);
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

    double pillOpacity(WidgetTester tester) => tester
        .widget<Opacity>(
          find
              .descendant(
                of: find.byType(OndeaMiniPlayerPill),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    Rect frameRect(WidgetTester tester) =>
        tester.getRect(find.byKey(OndeaPlayerMorph.frameKey));

    BorderRadiusGeometry frameRadius(WidgetTester tester) => tester
        .widget<ClipRRect>(
          find
              .descendant(
                of: find.byKey(OndeaPlayerMorph.frameKey),
                matching: find.byType(ClipRRect),
              )
              .first,
        )
        .borderRadius;

    for (final (name, size) in const [
      ('phone', Size(390, 844)),
      ('wide screen, the dock at the top', Size(1100, 800)),
    ]) {
      testWidgets('$name: a held dock button slides the lens and scrolls '
          'the pages, the nearest tab opens on release', (tester) async {
        await tester.runAsync(() async {
          await start(tester, size);
          // The greeting changes with the time of day: found by its widget.
          final greeting = find.byType(BreezeGreetingText);
          final home = find.byKey(const ValueKey('ondea-tab-0'));
          final explore = find.byKey(const ValueKey('ondea-tab-4'));
          final dock = tester.getCenter(find.byType(OndeaPillDock));
          expect(
            dock.dy,
            size.width > size.height ? lessThan(100) : greaterThan(700),
          );
          final slot = tester.getCenter(explore).dx - tester.getCenter(home).dx;
          final rest = tester.getTopLeft(greeting.first).dx;
          String location() => NavigationManager.router.state.matchedLocation;

          // Held, then slid half a tab to the right.
          final gesture = await tester.startGesture(tester.getCenter(home));
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await _pump(tester, frames: 2);
          for (var i = 0; i < 5; i++) {
            await gesture.moveBy(Offset(slot / 10, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          // The page went half a screen to the left with the lens; the
          // next tab, never opened, shows its outline beside it.
          expect(ondeaLensDrag.value, closeTo(0.5, 0.02));
          expect(
            tester.getTopLeft(greeting.first).dx,
            closeTo(rest - size.width / 2, 2),
          );
          final outline = find.byKey(const ValueKey('ondea-tab-outline-4'));
          expect(tester.getTopLeft(outline).dx, closeTo(size.width / 2, 2));
          expect(
            find.descendant(of: outline, matching: find.text('Explorer')),
            findsOneWidget,
          );
          expect(location(), '/home');
          await gesture.moveBy(Offset(slot / 4, 0));
          await _pump(tester, frames: 3);
          await gesture.up();
          await _pump(tester);
          expect(location(), '/explore');
          expect(ondeaLensDrag.value, isNull);
          expect(tester.binding.transientCallbackCount, 0);
          // The real page, at its place.
          expect(outline, findsNothing);
          expect(find.byType(OndeaExplorePage).hitTestable(), findsOneWidget);
          expect(tester.getTopLeft(find.byType(OndeaExplorePage)).dx, 0);

          // Back by a slide without holding: both real pages scroll.
          final back = await tester.startGesture(tester.getCenter(explore));
          for (var i = 0; i < 6; i++) {
            await back.moveBy(Offset(-slot / 10, 0));
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(
            tester.getTopLeft(find.byType(OndeaExplorePage)).dx,
            greaterThan(size.width * 0.3),
          );
          expect(tester.getTopLeft(greeting.first).dx, lessThan(rest));
          await _pump(tester, frames: 3);
          await back.up();
          await _pump(tester);
          expect(location(), '/home');
          expect(tester.getTopLeft(greeting.first).dx, rest);

          // A plain tap still opens a tab, and the page lands at its place.
          await tester.tap(find.byKey(const ValueKey('ondea-tab-2')));
          await _pump(tester);
          expect(location(), '/library');
          expect(tester.binding.transientCallbackCount, 0);
          NavigationManager.router.go('/home');
          await _pump(tester, frames: 6);
          await finish(tester);
        });
      });
    }

    testWidgets('phone: while it grows the frame has one blur and shows a '
        'picture of the player, which is not rebuilt; open, the dock rests', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start(tester, const Size(390, 844));
        final frame = find.byKey(OndeaPlayerMorph.frameKey);
        // The blurs at work under [within], the player's own page aside
        // (it has a small one on its artwork, hidden while that flies).
        int blurs(Finder within) => find
            .descendant(of: within, matching: find.byType(BackdropFilter))
            .evaluate()
            .where(
              (element) =>
                  (element.widget as BackdropFilter).enabled &&
                  element.findAncestorWidgetOfExactType<SnapshotWidget>() ==
                      null,
            )
            .length;
        bool picture() => tester
            .widget<SnapshotWidget>(
              find.descendant(of: frame, matching: find.byType(SnapshotWidget)),
            )
            .controller
            .allowSnapshotting;
        final dock = find.byType(OndeaPillDock);
        expect(blurs(dock), 1);
        expect(OndeaPlayerRoute.hidesBars.value, isFalse);

        await tester.tap(find.text('Song 0').first);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // Counted from here: the first frames build the player, once.
        final rebuilt = <String, int>{};
        debugOnRebuildDirtyWidget = (element, _) {
          final name = element.widget.runtimeType.toString();
          rebuilt[name] = (rebuilt[name] ?? 0) + 1;
        };
        var most = 0;
        for (var i = 0; i < 6; i++) {
          final before = rebuilt.values.fold(0, (a, b) => a + b);
          await tester.pump(const Duration(milliseconds: 16));
          most = math.max(
            most,
            rebuilt.values.fold(0, (a, b) => a + b) - before,
          );
          // One blur of the page for the whole frame, at a constant
          // strength, whatever fades over it; the dock's own beside it.
          expect(blurs(frame), 1, reason: 'frame $i');
          expect(blurs(dock), 1);
          expect(picture(), isTrue, reason: 'frame $i');
        }
        debugOnRebuildDirtyWidget = null;
        // Per frame: the frame's few own widgets, never the player's.
        expect(most, lessThan(40), reason: '$rebuilt');
        for (final name in const [
          'OngakuNowPlayingPage',
          'OndeaQueueView',
          'SyncedLyricsView',
          'ArtworkBackground',
          'SongArtworkWidget',
        ]) {
          expect(rebuilt[name], isNull, reason: name);
        }

        await _pump(tester, frames: 8);
        // Open: the player draws itself again, nothing ticks for the
        // morph, and the dock under it no longer blurs the page.
        expect(picture(), isFalse);
        expect(OndeaPlayerRoute.hidesBars.value, isTrue);
        expect(blurs(dock), 0);
        expect(blurs(frame), 1);

        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .popUntil((r) => r.isFirst);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        // On its way back the dock shows through again.
        expect(OndeaPlayerRoute.hidesBars.value, isFalse);
        expect(blurs(dock), 1);
        await finish(tester);
        expect(OndeaPlayerRoute.hidesBars.value, isFalse);
        expect(OndeaPlayerRoute.covering.value, isFalse);
      });
    });

    testWidgets('phone: grows to full screen, the pill hidden, and back', (
      tester,
    ) async {
      await tester.runAsync(() async {
        const size = Size(390, 844);
        await start(tester, size);
        final pill = find.byType(OndeaMiniPlayerPill);
        expect(pill, findsOneWidget);
        final pillRect = tester.getRect(pill);
        expect(pillOpacity(tester), 1);

        await tester.tap(find.text('Song 0').first);
        await tester.pump();
        await tester.pump();
        // The pill hides at once: the player is the pill, grown.
        expect(OndeaPlayerRoute.covering.value, isTrue);
        expect(pillOpacity(tester), 0);
        // First frame: the frame is the pill.
        final first = frameRect(tester);
        expect(first.top, closeTo(pillRect.top, 2));
        expect(first.width, closeTo(pillRect.width, 2));

        // Halfway: between the pill and the screen, corners rounded.
        await tester.pump(const Duration(milliseconds: 120));
        final half = frameRect(tester);
        expect(half.top, lessThan(pillRect.top - 50));
        expect(half.top, greaterThan(0));
        expect(half.height, greaterThan(pillRect.height));
        expect(frameRadius(tester), isNot(BorderRadius.zero));
        // The artwork flies: the player's own is hidden meanwhile.
        expect(_artTargetOpacity(tester), 0);

        await _pump(tester, frames: 8);
        expect(frameRect(tester), Offset.zero & size);
        expect(frameRadius(tester), BorderRadius.zero);
        expect(_artTargetOpacity(tester), 1);
        expect(pillOpacity(tester), 0);

        // Dragged down, the player follows the finger...
        final gesture = await tester.startGesture(const Offset(195, 40));
        await tester.pump();
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final dragged = frameRect(tester);
        expect(dragged.top, closeTo(200 - 18, 30));
        expect(dragged.width, lessThan(size.width));
        expect(OndeaPlayerRoute.covering.value, isTrue);
        // ...and, let go past the middle, shrinks back into the pill.
        for (var i = 0; i < 10; i++) {
          await gesture.moveBy(const Offset(0, 20));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final landing = frameRect(tester);
        expect(landing.top, greaterThan(dragged.top));
        await _pump(tester, frames: 8);
        expect(find.byType(OngakuNowPlayingPage), findsNothing);
        expect(OndeaPlayerRoute.covering.value, isFalse);
        expect(pillOpacity(tester), 1);
        expect(tester.getRect(pill), pillRect);

        await finish(tester);
      });
    });

    testWidgets('phone: a short drag lets the player grow back', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start(tester, const Size(390, 844));
        await tester.tap(find.text('Song 0').first);
        await _pump(tester, frames: 8);
        final gesture = await tester.startGesture(const Offset(195, 40));
        await tester.pump();
        for (var i = 0; i < 5; i++) {
          await gesture.moveBy(const Offset(0, 16));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up();
        await _pump(tester, frames: 8);
        expect(find.byType(OngakuNowPlayingPage), findsOneWidget);
        expect(frameRect(tester), Offset.zero & const Size(390, 844));
        await finish(tester);
      });
    });

    testWidgets('wide: grows into the side panel, its inner edge rounded', (
      tester,
    ) async {
      await tester.runAsync(() async {
        const size = Size(1180, 820);
        await start(tester, size);
        final pillRect = tester.getRect(find.byType(OndeaMiniPlayerPill));
        await tester.tap(find.text('Song 0').first);
        await tester.pump();
        await tester.pump();
        expect(pillOpacity(tester), 0);
        expect(frameRect(tester).center.dx, closeTo(pillRect.center.dx, 2));

        await _pump(tester, frames: 8);
        final panel = frameRect(tester);
        // On the right, full height.
        expect(panel.right, size.width);
        expect(panel.top, 0);
        expect(panel.bottom, size.height);
        expect(panel.width, lessThan(size.width / 2));
        // The edge facing the middle of the screen is rounded, the other
        // one square.
        expect(
          frameRadius(tester),
          const BorderRadius.horizontal(left: Radius.circular(34)),
        );

        // A tap on the dimmed app closes it back into the pill (Breeze
        // 2.4: the lyrics and queue cards fill the left, the margin around
        // them is still the dimmed app).
        await tester.tapAt(const Offset(4, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        final closing = frameRect(tester);
        expect(closing.left, lessThan(panel.left));
        expect(closing.top, greaterThan(panel.top));
        await _pump(tester, frames: 8);
        expect(find.byType(OngakuNowPlayingPage), findsNothing);
        expect(pillOpacity(tester), 1);
        await finish(tester);
      });
    });

    testWidgets('video full screen: cross-fade in and easy ways out', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await start(tester, const Size(390, 844));
        final context = tester.element(find.byType(OndeaMiniPlayerPill));
        // A live video that never loads: the page and its controls only.
        Future<Uri> never() => Completer<Uri>().future;

        Future<void> open() async {
          unawaited(openLiveVideo(context, title: 'Radio Test', url: never));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 150));
        }

        bool videoShown() => find.text('Radio Test').evaluate().isNotEmpty;
        double controlsOpacity() => tester
            .widget<AnimatedOpacity>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('ondea-video-close')),
                    matching: find.byType(AnimatedOpacity),
                  )
                  .first,
            )
            .opacity;

        // Halfway: both are on screen, the video fading in over the app.
        await open();
        final fade = tester.widget<FadeTransition>(
          find
              .ancestor(
                of: find.text('Radio Test'),
                matching: find.byType(FadeTransition),
              )
              .last,
        );
        expect(fade.opacity.value, inExclusiveRange(0, 1));
        expect(find.byType(BreezeGreetingText), findsWidgets);
        await _pump(tester, frames: 6);
        // The way back shows at once, with a hint.
        expect(
          find.byKey(const ValueKey('ondea-video-close')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ondea-video-exit')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.text('Touchez ou glissez vers le bas pour revenir'),
          findsOneWidget,
        );

        // Opened by mistake: a tap anywhere goes back, fading out.
        await tester.tapAt(const Offset(195, 420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(videoShown(), isTrue);
        await _pump(tester, frames: 6);
        expect(videoShown(), isFalse);

        // Later, a tap shows the controls (they hide by themselves) and
        // the close button goes back.
        await open();
        await _pump(tester, frames: 4);
        await Future<void>.delayed(const Duration(milliseconds: 3200));
        await _pump(tester, frames: 6);
        expect(controlsOpacity(), 0);
        expect(
          find.text('Touchez ou glissez vers le bas pour revenir'),
          findsNothing,
        );
        await tester.tapAt(const Offset(195, 420));
        await _pump(tester, frames: 6);
        expect(videoShown(), isTrue);
        expect(controlsOpacity(), 1);
        await tester.tap(find.byKey(const ValueKey('ondea-video-close')));
        await _pump(tester, frames: 6);
        expect(videoShown(), isFalse);

        // Swiped down, it goes back too.
        await open();
        await _pump(tester, frames: 6);
        await tester.dragFrom(const Offset(195, 300), const Offset(0, 260));
        await _pump(tester, frames: 6);
        expect(videoShown(), isFalse);

        // And the system's back.
        await open();
        await _pump(tester, frames: 6);
        await tester.binding.handlePopRoute();
        await _pump(tester, frames: 6);
        expect(videoShown(), isFalse);

        await finish(tester);
      });
    });

    testWidgets('animations removed: a fade, nothing flies', (tester) async {
      await tester.runAsync(() async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        const size = Size(390, 844);
        await start(tester, size);
        await tester.tap(find.text('Song 0').first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        expect(frameRect(tester), Offset.zero & size);
        await _pump(tester, frames: 4);
        await finish(tester);
      });
    });
  });
}

double _artTargetOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find
          .descendant(
            of: find.byWidgetPredicate(
              (w) => w is OndeaMorphTarget && w.part == OndeaMorphPart.art,
            ),
            matching: find.byType(Opacity),
          )
          .first,
    )
    .opacity;

Map<String, dynamic> _song(int i) => {
  'ytid': 'mot${i.toString().padLeft(8, '0')}',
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

/// A tab's page that counts how often it is created and built.
class _CountedPage extends StatefulWidget {
  const _CountedPage({
    super.key,
    required this.index,
    required this.builds,
    required this.inits,
  });

  final int index;
  final List<int> builds;
  final List<int> inits;

  @override
  State<_CountedPage> createState() => _CountedPageState();
}

class _CountedPageState extends State<_CountedPage> {
  @override
  void initState() {
    super.initState();
    widget.inits[widget.index]++;
  }

  @override
  Widget build(BuildContext context) {
    widget.builds[widget.index]++;
    return ColoredBox(
      key: ValueKey('page-${widget.index}'),
      color: Colors.primaries[widget.index],
      child: const SizedBox.expand(),
    );
  }
}
