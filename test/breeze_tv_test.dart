// Breeze 3.0 « Écrans »: the app on a TV. The real app (router, shell,
// pages) in TV mode at 960 x 540 and 1920 x 1080 logical pixels: the side
// rail instead of the phone dock, the remote's arrows through the main
// pages and back to the rail (no focus trap), OK, Back and the search key.
//
// Captures (TV Home, player, Search, dark and light, 1920 x 1080 pixels):
//   flutter test test/breeze_tv_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/tv
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart' show StatefulNavigationShell;
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/screens/ongaku_home_page.dart';
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_shell.dart';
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
    userRecentlyPlayed.value = [];
    userOfflineSongs.value = [];
  });

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    ThemeMode mode = ThemeMode.dark,
  }) async {
    // Android TV: 1920 x 1080 pixels at density 2 is 960 x 540 dp.
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(mode: mode));
    NavigationManager.router.go('/home');
    await _pump(tester);
  }

  FocusNode? focused() => FocusManager.instance.primaryFocus;

  bool inRail() =>
      focused()?.context?.findAncestorWidgetOfExactType<BreezeTvShell>() !=
          null &&
      (focused()?.debugLabel?.startsWith('Breeze TV tab') ?? false);

  bool inPage() {
    final context = focused()?.context;
    if (context == null || inRail()) return false;
    var found = false;
    context.visitAncestorElements((element) {
      if (element.widget is StatefulNavigationShell) found = true;
      return !found;
    });
    return found;
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await _pump(tester, frames: 4);
  }

  for (final size in const [Size(960, 540), Size(1920, 1080)]) {
    testWidgets('TV layout at ${size.width.toInt()}x${size.height.toInt()}: '
        'side rail, no phone dock, main pages', (tester) async {
      await tester.runAsync(() async {
        await start(tester, size: size);
        expect(find.byType(BreezeTvShell), findsOneWidget);
        for (final branch in [
          OndeaBranch.home,
          OndeaBranch.explore,
          OndeaBranch.library,
          OndeaBranch.search,
        ]) {
          expect(find.byKey(ValueKey('breeze-tv-tab-$branch')), findsOneWidget);
          // The phone's floating dock is not there.
          expect(find.byKey(ValueKey('ondea-tab-$branch')), findsNothing);
        }
        expect(
          find.byKey(const ValueKey('breeze-tv-settings')),
          findsOneWidget,
        );
        expect(find.byType(OngakuHomePage), findsOneWidget);
        for (final path in ['/explore', '/library', '/search', '/home']) {
          NavigationManager.router.go(path);
          await _pump(tester);
          expect(tester.takeException(), isNull, reason: path);
        }
      });
    });
  }

  testWidgets('the remote: rail at start, arrows through every tab and back '
      'to the rail, OK opens, Back', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      // The current tab's entry has the remote at start.
      expect(focused()?.debugLabel, 'Breeze TV tab ${OndeaBranch.home}');

      // Down the rail, OK on each tab, into the page and back each time.
      final order = [
        OndeaBranch.explore,
        OndeaBranch.library,
        OndeaBranch.search,
      ];
      for (final branch in order) {
        await key(tester, LogicalKeyboardKey.arrowDown);
        expect(focused()?.debugLabel, 'Breeze TV tab $branch');
        await key(tester, LogicalKeyboardKey.select);
        await _pump(tester);
        expect(
          StatefulNavigationShell.maybeOf(
            tester.element(find.byType(OngakuHomePage, skipOffstage: false)),
          )?.currentIndex,
          branch,
        );
        // Right: into the page.
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(inPage(), isTrue, reason: 'tab $branch: right enters the page');
        // A walk down the page never leaves the app without a focus.
        for (var i = 0; i < 6; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
          expect(focused(), isNotNull);
          expect(tester.takeException(), isNull);
        }
        // Left (a few times, from wherever the walk ended): back to the
        // rail, on this tab's entry or a neighbour.
        for (var i = 0; i < 8 && !inRail(); i++) {
          await key(tester, LogicalKeyboardKey.arrowLeft);
        }
        if (!inRail()) {
          // A row that scrolls sideways keeps Left for itself: Back brings
          // the remote to the rail.
          await tester.binding.handlePopRoute();
          await _pump(tester, frames: 4);
        }
        expect(inRail(), isTrue, reason: 'tab $branch: no focus trap');
        // Back to this tab's entry for the next step down.
        _tabNodeOf(tester, branch).requestFocus();
        await _pump(tester, frames: 2);
      }

      // Back from the page: first the rail, then Accueil.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inPage(), isTrue);
      await tester.binding.handlePopRoute();
      await _pump(tester, frames: 4);
      expect(inRail(), isTrue);
      await tester.binding.handlePopRoute();
      await _pump(tester);
      expect(find.byType(OngakuHomePage), findsOneWidget);
    });
  });

  testWidgets('the player: the remote reaches its buttons, Back closes it', (
    tester,
  ) async {
    await tester.runAsync(() async {
      audioHandler.mediaItem.add(
        const MediaItem(id: 'tv-test', title: 'Titre', artist: 'Artiste'),
      );
      await start(tester);
      expect(find.byKey(const ValueKey('breeze-tv-now-playing')), findsOne);
      await tester.tap(find.byKey(const ValueKey('breeze-tv-now-playing')));
      await _pump(tester, frames: 16);
      expect(find.byType(OngakuNowPlayingPage), findsOneWidget);
      final seen = <FocusNode>{};
      for (final arrow in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
      ]) {
        await key(tester, arrow);
        final node = focused();
        expect(node, isNotNull);
        // Inside the player, never on the shell under it.
        expect(
          node!.context?.findAncestorWidgetOfExactType<OngakuNowPlayingPage>(),
          isNotNull,
        );
        seen.add(node);
      }
      expect(seen.length, greaterThanOrEqualTo(3));
      await tester.binding.handlePopRoute();
      await _pump(tester, frames: 16);
      expect(find.byType(OngakuNowPlayingPage), findsNothing);
      audioHandler.mediaItem.add(null);
      await _pump(tester);
    });
  });

  testWidgets('Settings from the rail, Back closes it', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await tester.tap(find.byKey(const ValueKey('breeze-tv-settings')));
      await _pump(tester);
      expect(find.byType(SettingsPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _pump(tester);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(OngakuHomePage), findsOneWidget);
    });
  });

  testWidgets('the search key opens Search', (tester) async {
    await tester.runAsync(() async {
      await start(tester);
      await key(tester, LogicalKeyboardKey.browserSearch);
      await _pump(tester);
      expect(
        NavigationManager.router.routerDelegate.currentConfiguration.uri.path,
        '/search',
      );
    });
  });

  testWidgets('a phone keeps its dock', (tester) async {
    await tester.runAsync(() async {
      BreezeTv.debugSet(false);
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const _App());
      NavigationManager.router.go('/home');
      await _pump(tester);
      expect(find.byType(BreezeTvShell), findsNothing);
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
      // Not a phone launcher entry: those are the theme aliases.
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
        // RECORD_AUDIO comes from a plugin's manifest (merged at build).
        'android.hardware.microphone',
      ]) {
        expect(features[name], 'false', reason: name);
      }
      // A permission that would make a microphone or a camera required
      // needs its uses-feature too.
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
      // Not attached to a widget: nothing to measure.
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
        await tester.runAsync(() async {
          audioHandler.mediaItem.add(
            const MediaItem(
              id: 'tv-demo',
              title: 'Nuit sur la ville',
              artist: 'Les Ondes',
              album: 'Lumières',
              duration: Duration(minutes: 3, seconds: 42),
            ),
          );
          // A 1080p TV: 960 x 540 dp, captured at 1920 x 1080 pixels.
          await start(tester, mode: mode);
          await _capture(tester, 'tv-home-${mode.name}');
          // The remote moves into the page: the ring shows.
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _capture(tester, 'tv-home-focus-${mode.name}');
          NavigationManager.router.go('/search');
          await _pump(tester);
          await _capture(tester, 'tv-search-${mode.name}');
          await tester.tap(find.byKey(const ValueKey('breeze-tv-now-playing')));
          await _pump(tester, frames: 20);
          await _capture(tester, 'tv-player-${mode.name}');
          await tester.binding.handlePopRoute();
          await _pump(tester);
          audioHandler.mediaItem.add(null);
          await _pump(tester);
        });
      });
    }
  }, skip: !_shots);
}

FocusNode _tabNodeOf(WidgetTester tester, int branch) {
  final element = tester.element(find.byKey(ValueKey('breeze-tv-tab-$branch')));
  FocusNode? node;
  void visit(Element e) {
    if (node != null) return;
    final widget = e.widget;
    if (widget is Focus && widget.focusNode != null) {
      node = widget.focusNode;
      return;
    }
    e.visitChildElements(visit);
  }

  element.visitChildElements(visit);
  return node!;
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
