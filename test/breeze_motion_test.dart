// Breeze 2.1 motion: the player grows out of the mini player and back into
// it (phone and wide screen), and the pages of the tabs follow the dock's
// lens. The player tests build the app for real (router, shell, player)
// with fake network sources.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/lecteur/player_morph.dart';
import 'package:musify/ongaku/navigation/ondea_bars.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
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

    Future<void> pump(WidgetTester tester, {bool reduced = false}) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var selected = OndeaBranch.home;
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
                      children: [
                        for (var i = 0; i < 5; i++)
                          ColoredBox(
                            key: ValueKey('page-$i'),
                            color: Colors.primaries[i],
                            child: const SizedBox.expand(),
                          ),
                      ],
                    ),
                  ),
                  OndeaPillDock(
                    tabs: tabs,
                    selected: selected,
                    onSelected: (branch) => setState(() => selected = branch),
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

    double pageX(WidgetTester tester, int branch) =>
        tester.getTopLeft(find.byKey(ValueKey('page-$branch'))).dx;

    testWidgets('to the right: the new page comes from the right, in step', (
      tester,
    ) async {
      await pump(tester);
      final from = tabX(tester, 'Accueil');
      final to = tabX(tester, 'Bibliothèque');
      await tester.tap(find.text('Bibliothèque'));
      await tester.pump();
      for (final ms in [16, 32, 48, 64]) {
        await tester.pump(const Duration(milliseconds: 16));
        final lens = (lensX(tester) - from) / (to - from);
        // The page's own progress, from its offset (72 points at the start).
        final page = 1 - pageX(tester, OndeaBranch.library) / 72;
        expect(lens, greaterThan(0), reason: '$ms ms');
        expect(page, closeTo(lens, 0.03), reason: '$ms ms');
        // The old page leaves to the left meanwhile.
        expect(pageX(tester, OndeaBranch.home), lessThan(0));
      }
      await tester.pumpAndSettle();
      expect(pageX(tester, OndeaBranch.library), 0);
      expect(find.byKey(const ValueKey('page-0')).hitTestable(), findsNothing);
    });

    testWidgets('to the left: the new page comes from the left', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Recherche'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Explorer'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(pageX(tester, OndeaBranch.explore), lessThan(0));
      expect(pageX(tester, OndeaBranch.search), greaterThan(0));
      await tester.pumpAndSettle();
      expect(pageX(tester, OndeaBranch.explore), 0);
    });

    testWidgets('held lens: the page leans towards it', (tester) async {
      await pump(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Accueil')),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(ondeaLensLean.value, greaterThan(0));
      final lean = tester.widget<Transform>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('page-0')),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(lean.transform.getTranslation().x, lessThan(0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(ondeaLensLean.value, isNull);
    });

    testWidgets('animations removed: a fade, nothing slides', (tester) async {
      await pump(tester, reduced: true);
      await tester.tap(find.text('Bibliothèque'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(pageX(tester, OndeaBranch.library), 0);
      await tester.pumpAndSettle();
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

        // A tap on the dimmed app closes it back into the pill.
        await tester.tapAt(const Offset(100, 400));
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
        expect(find.text('Bonjour'), findsWidgets);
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
