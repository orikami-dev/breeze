// Ondéa 2.0 pages on small, short and large screens with large system
// text: nothing may overflow or throw. The app is built for real (router,
// shell, pages, Inter font) with fake network sources and a seeded library.

import 'dart:async';
import 'dart:convert';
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
import 'package:musify/ongaku/reco/reco_engine.dart' show weekKey;
import 'package:musify/ongaku/screens/ongaku_now_playing_page.dart';
import 'package:musify/ongaku/screens/ongaku_shell.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/widgets/ongaku_ui_scale.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_layout');
    applicationDirPath = directory.path;
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    await _loadFonts();
    languageSetting = const Locale('fr');
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    ondeaHomeFeedSource = _FakeFeed();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    _seed();
    await HomeFeedCache.write(_feed());
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  const routes = [
    '/home',
    '/home/mix/mix-layout-1',
    '/explore',
    '/explore/releases',
    '/explore/chart/FR',
    '/explore/category/ggMPOlay01',
    '/library',
    '/library/playlists',
    '/library/allSongs',
    '/library/artists',
    '/library/albums',
    '/library/radioStations',
    '/search',
    '/settings',
    '/settings/storage',
    '/settings/audio',
    '/settings/audio/devices', // Breeze 2.5
    '/settings/taste',
    '/settings/transfer',
    '/settings/backup',
    '/settings/reveil', // Breeze 2.5
    '/home/focus', // Breeze 2.5
    '/settings/routines', // Breeze 2.5
    '/settings/synchro', // Breeze 3.0
    '/settings/section/about', // Breeze 3.0.2: one page
    '/home/you',
    '/recap',
    '/library/ensemble', // Breeze 3.0
  ];

  Future<List<String>> visit(
    WidgetTester tester,
    Size size, {
    double textScale = 1.3,
    bool uiScale = true,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final problems = <String>[];
    final previous = FlutterError.onError;
    var route = '';
    FlutterError.onError = (details) {
      // The widget that overflowed, or the app's frames of the stack.
      final where = [
        ...details.toString().split('\n').where((l) => l.contains('/lib/')),
        ...details.stack
            .toString()
            .split('\n')
            .where((l) => l.contains('package:musify/')),
      ].take(2).map((l) => l.trim()).join(' | ');
      problems.add(
        '$route: ${details.exceptionAsString().split('\n').first} $where',
      );
    };
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(_App(uiScale: uiScale));
        for (final location in routes) {
          route = location;
          NavigationManager.router.go(location);
          await _pump(tester);
          // The rest of the page, one screen at a time.
          for (var i = 0; i < 12; i++) {
            final scrollables = find
                .byWidgetPredicate(
                  (w) =>
                      w is Scrollable &&
                      axisDirectionToAxis(w.axisDirection) == Axis.vertical,
                )
                .hitTestable();
            if (scrollables.evaluate().isEmpty) break;
            final position = tester
                .state<ScrollableState>(scrollables.first)
                .position;
            if (position.pixels >= position.maxScrollExtent) break;
            await tester.drag(
              scrollables.first,
              Offset(0, -size.height * 0.7),
              warnIfMissed: false,
            );
            await _pump(tester, frames: 4);
          }
        }
        // The player, its lyrics, queue and speed panels.
        route = 'player';
        NavigationManager.router.go('/home');
        await _pump(tester, frames: 4);
        final songs = [for (var i = 0; i < 6; i++) _song(i)];
        await audioHandler.addPlaylistToQueue(songs, replace: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        audioHandler.mediaItem.add(mapToMediaItem(songs.first));
        unawaited(
          openOngakuNowPlaying(tester.element(find.byType(OngakuShell))),
        );
        await _pump(tester, frames: 15);
        for (final (name, icon) in [
          ('player speed', Icons.speed_rounded),
          ('player sleep timer', Icons.bedtime_rounded),
          ('player lyrics', Icons.format_quote_rounded),
          ('player queue', Icons.format_list_bulleted_rounded),
        ]) {
          route = name;
          final button = find.byIcon(icon).hitTestable();
          if (button.evaluate().isEmpty) continue;
          await tester.tap(button.first);
          await _pump(tester);
          if (name == 'player speed' || name == 'player sleep timer') {
            // Close the panel.
            await tester.tapAt(const Offset(4, 4));
            await _pump(tester, frames: 8);
          }
        }
        route = 'player closed';
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .popUntil((r) => r.isFirst);
        await _pump(tester, frames: 6);
        await audioHandler.stop();
        NavigationManager.router.go('/home');
        await _pump(tester, frames: 4);
        await tester.pumpWidget(const SizedBox.shrink());
        await _pump(tester, frames: 3);
      });
    } finally {
      FlutterError.onError = previous;
    }
    return problems;
  }

  // Strictest case: 320 wide without the slightly smaller interface the
  // app gives narrow phones (OngakuUiScale), as a split screen could be.
  testWidgets('320 wide without the interface scale, text at 130 %', (
    tester,
  ) async {
    final problems = await visit(tester, const Size(320, 640), uiScale: false);
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  // The largest text Android allows.
  testWidgets('phone 360, text at 200 %: no overflow', (tester) async {
    final problems = await visit(tester, const Size(360, 740), textScale: 2);
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  // Breeze 2.4: the open Fold's player with the largest text.
  testWidgets('open Fold 880x700, text at 200 %: no overflow', (tester) async {
    final problems = await visit(tester, const Size(880, 700), textScale: 2);
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  for (final (name, size) in [
    ('small phone 320', const Size(320, 640)),
    ('phone 360', const Size(360, 740)),
    ('landscape phone', const Size(844, 390)),
    ('tablet', const Size(1280, 800)),
    // Breeze 2.4: the open Fold, where the player shows the lyrics and the
    // queue in cards beside it.
    ('open Fold portrait', const Size(700, 840)),
    ('open Fold landscape', const Size(880, 700)),
  ]) {
    testWidgets('$name, text at 130 %: no overflow', (tester) async {
      final problems = await visit(tester, size);
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }

  testWidgets('a new listener, nothing heard yet: no overflow or error', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await Hive.box('cache').delete(HomeFeedCache.key);
      await listeningStatsService.clearStats();
    });
    userRecentlyPlayed.value = [];
    userLikedSongsList.value = [];
    userCustomPlaylists.value = [];
    userLikedPlaylists.value = [];
    pinnedPlaylistIds.value = [];
    searchHistoryNotifier.value = [];
    addTearDown(_seed);
    final problems = await visit(tester, const Size(360, 740));
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}

void _seed() {
  final songs = [for (var i = 0; i < 12; i++) _song(i)];
  userRecentlyPlayed.value = songs.take(8).toList();
  userLikedSongsList.value = songs.take(5).toList();
  userCustomPlaylists.value = [
    {
      'ytid': 'customId-1',
      'title': 'Une playlist au titre vraiment très long pour un petit écran',
      'source': 'user-created',
      'list': songs,
    },
  ];
  userLikedPlaylists.value = [
    {
      'ytid': 'PLlayout001',
      'title': 'Lo-fi origami beats et autres titres pour travailler',
      'source': 'youtube',
      'list': songs,
    },
    {
      'ytid': 'MPREalbum01',
      'title': 'Paper Moons (Édition anniversaire remasterisée)',
      'artist': 'Hikari Ensemble',
      'source': 'youtube',
      'isAlbum': true,
      'list': songs,
    },
  ];
  pinnedPlaylistIds.value = ['customId-1', 'PLlayout001', 'MPREalbum01'];
  searchHistoryNotifier.value = ['lofi hip hop', 'city pop'];
  wrappedEnabled.value = true;
  final now = DateTime.now();
  for (var back = 2; back >= 0; back--) {
    final when = DateTime(now.year, now.month - back, 10, 21);
    for (var i = 0; i < 6; i++) {
      for (var p = 0; p < 6 - i; p++) {
        listeningStatsService.recordListening(
          songs[i],
          Duration(seconds: 180 + 10 * i),
          incrementPlayCount: true,
          listenedAt: when,
        );
      }
    }
  }
}

Map<String, dynamic> _song(int i) {
  const titles = [
    'Neon Lanterns over the Midnight Ferry (Extended Mix)',
    'Origami Heart',
    'Midnight Ferry',
    'Glass Garden',
    'Paper Planes',
    'Silver Tide',
    'Moonlit Steps',
    'Velvet Sky',
    'Summer Static',
    'Ink & Rain',
    'Golden Hour',
    'Northern Lines',
  ];
  const artists = [
    'Hikari Ensemble et le Grand Orchestre de Kyoto',
    'Nami',
    'Kazu',
    'Lumen Park',
  ];
  return {
    'ytid': 'lay${i.toString().padLeft(8, '0')}',
    'title': titles[i % titles.length],
    'artist': artists[i % artists.length],
    'image': '',
    'lowResImage': '',
    'highResImage': '',
    'isLive': false,
    'duration': 200 + i,
  };
}

class _FakeFeed implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) async => null;

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) async => [];
}

HomeFeed _feed() => HomeFeed(
  mixDay: dayKey(DateTime.now()),
  mixes: [
    for (var n = 1; n <= 3; n++)
      HomeMix(
        id: 'mix-layout-$n',
        number: n,
        artists: const ['Hikari Ensemble et le Grand Orchestre', 'Nami'],
        songs: [for (var i = 0; i < 12; i++) _song(i + n)],
      ),
  ],
  releases: [
    for (var i = 0; i < 6; i++)
      {
        'ytid': 'MPREb_lay0$i',
        'title': 'Paper Moons (Édition anniversaire remasterisée)',
        'artist': 'Hikari Ensemble et le Grand Orchestre',
        'year': '${DateTime.now().year}',
        'releaseType': 'Album',
        'source': 'youtube-album',
        'isAlbum': true,
      },
  ],
  because: HomeBecause(
    seed: _song(1),
    songs: [for (var i = 0; i < 8; i++) _song(i + 4)],
  ),
  discoveries: HomeDiscoveries(
    week: weekKey(DateTime.now()),
    songs: [for (var i = 0; i < 10; i++) _song(i + 2)],
  ),
);

class _FakeExplore implements ExploreSource {
  static List<ExploreItem> _songs(int from) => [
    for (var i = 0; i < 10; i++)
      ExploreItem(
        kind: ExploreKind.song,
        id: _song(i + from)['ytid'] as String,
        title: _song(i + from)['title'] as String,
        subtitle: _song(i + from)['artist'] as String,
      ),
  ];

  static List<ExploreItem> _playlists(String prefix) => [
    for (var i = 0; i < 6; i++)
      ExploreItem(
        kind: ExploreKind.playlist,
        id: 'PLlay$prefix$i',
        title: '$prefix ${i + 1}, une sélection au titre long',
        subtitle: 'YouTube Music',
      ),
  ];

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    ExploreSection(title: 'Playlists du moment', items: _playlists('Mix')),
    ExploreSection(title: 'Titres', items: _songs(2)),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    ExploreSection(title: 'Top titres', items: _songs(0)),
    ExploreSection(
      title: 'Top artistes',
      items: [
        for (final (i, name) in ['Nami', 'Kazu', 'Lumen Park'].indexed)
          ExploreItem(kind: ExploreKind.artist, id: 'UClay$i', title: name),
      ],
    ),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [
    ExploreCategory(
      title: 'Concentration',
      params: 'ggMPOlay01',
      color: 0xFF3949AB,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Entraînement',
      params: 'ggMPOlay02',
      color: 0xFFF4511E,
      group: 'Humeurs et moments',
    ),
    ExploreCategory(
      title: 'Musique classique',
      params: 'ggMPOlay03',
      color: 0xFF546E7A,
      group: 'Genres',
    ),
  ];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => [
    ExploreSection(
      title: 'Nouveaux albums et singles',
      items: [
        for (var i = 0; i < 8; i++)
          ExploreItem(
            kind: ExploreKind.album,
            id: 'MPREb_lay$i',
            title: 'Paper Moons, une édition très longue',
            subtitle: 'Hikari Ensemble et le Grand Orchestre',
          ),
      ],
    ),
    ExploreSection(title: 'Nouveaux clips', items: _songs(3)),
  ];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    ExploreSection(title: query, items: _playlists('Energy')),
  ];
}

class _App extends StatelessWidget {
  const _App({required this.uiScale});

  final bool uiScale;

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
      // As in the app: narrow phones get a slightly smaller interface.
      builder: uiScale
          ? (context, child) => OngakuUiScale(child: child!)
          : null,
    );
  }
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

/// Real-time frames: the player and the pages start real timers.
Future<void> _pump(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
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
