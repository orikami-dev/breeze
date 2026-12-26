// Ondéa 2.0 structure: the four tabs, Settings opened from the Home title,
// Explore, and Home showing its saved feed without a connection. The app is
// built for real (router, shell, pages) with fake network sources.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_browse_page.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/explore/explore_page.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/navigation/ondea_navigation.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show breezeOldSettingsPaths;
import 'package:musify/ongaku/screens/ongaku_home_page.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/transfert/transfer_page.dart';
import 'package:musify/ongaku/widgets/ongaku_credits.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_nav');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    offlineMode.value = false;
    ondeaHomeFeedSource = _NoConnection();
    userRecentlyPlayed.value = [];
    userOfflineSongs.value = [];
  });

  Future<void> start(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const _App());
    NavigationManager.router.go(location);
    await _pump(tester);
  }

  testWidgets('four tabs; Settings opens from the Home title and closes', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start(tester, '/home');

      // Accueil, Explorer, Bibliothèque, Recherche; Settings is not a tab.
      for (final branch in [
        OndeaBranch.home,
        OndeaBranch.explore,
        OndeaBranch.library,
        OndeaBranch.search,
      ]) {
        expect(find.byKey(ValueKey('ondea-tab-$branch')), findsOneWidget);
      }
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.settings}')),
        findsNothing,
      );
      for (final label in [
        'Accueil',
        'Explorer',
        'Bibliothèque',
        'Recherche',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.byType(OngakuHomePage), findsOneWidget);

      // Explore.
      await tester.tap(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.explore}')),
      );
      await _pump(tester);
      expect(find.byType(OndeaExplorePage), findsOneWidget);
      expect(find.text('Top France'), findsOneWidget);
      // A fake mood tile, below the radio shelf.
      await tester.scrollUntilVisible(
        find.text('Chill'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Chill'), findsOneWidget);

      // Back to Home, then the settings button of the large title.
      await tester.tap(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.home}')),
      );
      await _pump(tester);
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-button')).first,
      );
      await _pump(tester);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(OndeaSettingsHost), findsOneWidget);
      // Settings is a full page: no dock (nor mini player) over it.
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.home}')),
        findsNothing,
      );

      // Its back chevron goes back to Home.
      await tester.tap(find.byTooltip('Retour'));
      await _pump(tester);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(OngakuHomePage), findsOneWidget);

      // The /settings links still work; Breeze 3.0.2: the About page is
      // « À propos et aide », one page.
      NavigationManager.router.go('/settings/about');
      await _pump(tester);
      expect(
        NavigationManager.router.routerDelegate.currentConfiguration.uri.path,
        '/settings/section/about',
      );
      expect(
        tester.widget<SettingsPage>(find.byType(SettingsPage).last).section,
        'about',
      );
      expect(find.byType(OngakuAboutHeader), findsOneWidget);

      // Breeze 3.1: the routes nothing opens any more send an old link to
      // Breeze's equalizer or to « Importer une playlist ».
      for (final MapEntry(key: old, value: target)
          in breezeOldSettingsPaths.entries) {
        NavigationManager.router.go('/settings/$old');
        await _pump(tester);
        expect(
          NavigationManager.router.routerDelegate.currentConfiguration.uri.path,
          target,
          reason: old,
        );
      }

      // Breeze 3.2: « Importer une playlist » in the « + » of the library.
      NavigationManager.router.go('/library');
      await _pump(tester);
      await tester.tap(find.byTooltip('Ajouter une playlist'));
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('breeze-add-import')));
      await _pump(tester);
      expect(find.byType(OndeaTransferPage), findsOneWidget);
      expect(find.text('Coller'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _pump(tester);
      expect(find.byType(OndeaTransferPage), findsNothing);

      // Breeze 2.3: a category opens inside Settings, the system back
      // returns to the categories; its link works too.
      NavigationManager.router.go('/settings');
      await _pump(tester);
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-category-sound')),
      );
      await _pump(tester);
      expect(find.text('Qualité en Wi-Fi'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _pump(tester);
      expect(find.text('Qualité en Wi-Fi'), findsNothing);
      expect(
        find.byKey(const ValueKey('ondea-settings-category-sound')),
        findsOneWidget,
      );
      NavigationManager.router.go('/settings/section/appearance');
      await _pump(tester);
      expect(find.text('Langue'), findsOneWidget);

      // Offline, Recherche leaves the bar.
      NavigationManager.router.go('/home');
      offlineMode.value = true;
      await _pump(tester);
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.search}')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('ondea-tab-${OndeaBranch.explore}')),
        findsOneWidget,
      );
      offlineMode.value = false;
      await _pump(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, frames: 3);
    });
  });

  testWidgets('tapping the current tab again: first page, then the top', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start(tester, '/explore');
      final exploreTab = find.byKey(
        const ValueKey('ondea-tab-${OndeaBranch.explore}'),
      );

      // A category opened from Explore...
      await tester.scrollUntilVisible(
        find.text('Chill'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await _pump(tester, frames: 4);
      await tester.tap(find.text('Chill'));
      await _pump(tester);
      expect(find.byType(ExploreBrowsePage), findsOneWidget);

      // ...closes when Explorer is tapped again.
      await tester.tap(exploreTab);
      await _pump(tester);
      expect(find.byType(ExploreBrowsePage), findsNothing);
      expect(find.byType(OndeaExplorePage), findsOneWidget);

      // On the first page, the tap scrolls back to the top.
      final scrollable = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(OndeaExplorePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      scrollable.position.jumpTo(300);
      await _pump(tester, frames: 2);
      expect(scrollable.position.pixels, greaterThan(0));
      await tester.tap(exploreTab);
      await _pump(tester);
      expect(scrollable.position.pixels, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, frames: 3);
    });
  });

  testWidgets('Home shows its saved feed at once without a connection', (
    tester,
  ) async {
    await tester.runAsync(() async {
      // Last session's feed, saved in Hive.
      await HomeFeedCache.write(
        HomeFeed(
          mixDay: '2000-01-01',
          mixes: [
            HomeMix(
              id: 'mix-2000-01-01-1',
              number: 1,
              artists: const ['Nami'],
              songs: [for (var i = 0; i < 6; i++) _song('mix$i', 'Mix $i')],
            ),
          ],
          because: HomeBecause(
            seed: _song('seed01', 'Paper Cranes'),
            songs: [for (var i = 0; i < 4; i++) _song('bec$i', 'Because $i')],
          ),
        ),
      );
      // Something heard, so Home asks the network (which fails here).
      userRecentlyPlayed.value = [_song('seed01', 'Paper Cranes')];

      await start(tester, '/home');

      expect(find.text('Mix du jour 1'), findsOneWidget);
      expect(
        find.text('Parce que vous avez écouté Paper Cranes'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ondea-shuffle-mix')), findsOneWidget);
      // The refresh found no connection: the saved copy stays, with a note.
      expect(find.byKey(const ValueKey('ondea-home-cached')), findsOneWidget);
      expect(find.textContaining('contenu enregistré'), findsOneWidget);

      // Offline mode: what plays without a connection.
      userOfflineSongs.value = [_song('down01', 'Downloaded song')];
      offlineMode.value = true;
      await _pump(tester);
      expect(find.byKey(const ValueKey('ondea-home-offline')), findsOneWidget);
      expect(find.text('Téléchargés'), findsOneWidget);
      expect(find.text('Downloaded song'), findsWidgets);
      expect(find.text('Mix du jour 1'), findsNothing);
      offlineMode.value = false;
      await _pump(tester);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, frames: 3);
    });
  });
}

Map<String, dynamic> _song(String id, String title) => {
  'ytid': '${id}_abcdef'.substring(0, 11),
  'title': title,
  'artist': 'Nami',
  'image': '',
  'lowResImage': '',
  'highResImage': '',
  'isLive': false,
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
Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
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
