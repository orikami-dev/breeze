// Breeze 2.3 « Mode voyage »: the downloads (Wi-Fi wait, stop, what is
// recorded as the trip's), the removal after the trip, and the page (space
// chips, groups with boxes, total against the space, cap warning,
// « Télécharger »). Made-up songs, no network, no real download.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/decouverte/travel_page.dart';
import 'package:musify/ongaku/decouverte/travel_planner.dart';
import 'package:musify/ongaku/decouverte/travel_service.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/common_services.dart' show userLikedSongsList;
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;

Map<String, dynamic> _s(String id, {int duration = 240}) => {
  'ytid': id,
  'title': 'T $id',
  'artist': 'A',
  'duration': duration,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late Set<String> downloaded;
  late List<String> asked;
  var ready = true;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_travel');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );
  });

  tearDownAll(() async {
    // A settings write made inside a widget test's fake clock never
    // completes: closing Hive does not wait for it.
    await Future.any<void>([
      Hive.close(),
      Future<void>.delayed(const Duration(seconds: 2)),
    ]);
    await directory.delete(recursive: true);
  });

  setUp(() {
    downloaded = {};
    asked = [];
    ready = true;
    userLikedSongsList.value = [];
    userCustomPlaylists.value = [];
    ondeaDownloadCap.value = 0;
    breezeTravelBudget.value = defaultTravelBudget;
    BreezeTravel.store = MemoryDecouverteStore();
    BreezeTravel.isDownloaded = downloaded.contains;
    BreezeTravel.networkReady = () => ready;
    BreezeTravel.waitStep = const Duration(milliseconds: 5);
    BreezeTravel.download = (song) async {
      final id = song['ytid'] as String;
      asked.add(id);
      downloaded.add(id);
      return true;
    };
    BreezeTravel.progress.value = const TravelProgress();
  });

  TravelPlan plan(List<Map> songs) => planTravel(
    groups: [TravelGroup(source: TravelSource.liked, songs: songs)],
    enabled: {'liked'},
    isDownloaded: downloaded.contains,
    budget: 1000000000,
    quality: 'high',
  );

  group('service', () {
    test('downloads the plan and records it as the trip', () async {
      userLikedSongsList.value = [_s('b')];
      await BreezeTravel.run(plan([_s('a'), _s('b'), _s('c')]));
      expect(asked, ['a', 'b', 'c']);
      expect(BreezeTravel.progress.value.done, 3);
      expect(BreezeTravel.progress.value.finished, isTrue);
      final added = BreezeTravel.added();
      expect(added.keys, {'a', 'b', 'c'});
      expect(added['b']!.liked, isTrue);
      expect(added['a']!.liked, isFalse);
    });

    test('waits for Wi-Fi, and stops when asked', () async {
      ready = false;
      final running = BreezeTravel.run(plan([_s('a'), _s('b')]));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(BreezeTravel.progress.value.waitingWifi, isTrue);
      expect(asked, isEmpty);
      ready = true;
      await running;
      expect(asked, ['a', 'b']);

      ready = false;
      downloaded.clear();
      asked.clear();
      final again = BreezeTravel.run(plan([_s('a'), _s('b')]));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      BreezeTravel.cancel();
      await again;
      expect(asked, isEmpty);
      expect(BreezeTravel.progress.value.cancelled, isTrue);
    });

    test('after the trip: removes only what was not liked or kept', () async {
      await BreezeTravel.run(plan([_s('a'), _s('b'), _s('c')]));
      // During the trip: « b » liked, « c » put in a playlist.
      userLikedSongsList.value = [_s('b')];
      userCustomPlaylists.value = [
        {
          'ytid': 'customId',
          'title': 'Route',
          'list': [_s('c')],
        },
      ];
      expect(BreezeTravel.removalPlan(), ['a']);
      final removed = <String>[];
      final count = await BreezeTravel.removeTravelSongs(
        remove: (id) async {
          removed.add(id);
          downloaded.remove(id);
          return true;
        },
      );
      expect(count, 1);
      expect(removed, ['a']);
      expect(BreezeTravel.added(), isEmpty);
    });
  });

  group('page', () {
    Future<void> show(WidgetTester tester, {int used = 0}) async {
      tester.view.physicalSize = const Size(390, 1600) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: getOngakuTheme(getOngakuColorScheme(null, null)),
          locale: const Locale('fr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: BreezeTravelPage(
            loadUsedBytes: () async => used,
            loadGroups: () async => [
              TravelGroup(
                source: TravelSource.liked,
                songs: [_s('l1', duration: 3600), _s('l2', duration: 3600)],
              ),
              TravelGroup(
                source: TravelSource.mostPlayed,
                songs: [_s('p1', duration: 3600)],
              ),
              TravelGroup(
                source: TravelSource.playlist,
                id: 'pl',
                title: 'Route du sud',
                songs: [_s('r1', duration: 3600)],
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('groups, total against the space, ticks and download', (
      tester,
    ) async {
      final strings = DecouverteStrings.forLanguage('fr');
      await show(tester);
      expect(find.text(strings.travel), findsOneWidget);
      expect(find.text(strings.groupLiked), findsOneWidget);
      expect(find.text('Route du sud'), findsOneWidget);
      // One hour at 160 kbit/s is 72 Mo: three hours ticked by default.
      expect(
        find.text(strings.travelTotal(3 * 72000000, 1000000000)),
        findsOneWidget,
      );

      // Tick the playlist: four hours.
      await tester.tap(find.text('Route du sud'));
      await tester.pump();
      expect(
        find.text(strings.travelTotal(4 * 72000000, 1000000000)),
        findsOneWidget,
      );

      // A smaller space: 500 Mo still holds them.
      await tester.tap(find.byKey(const ValueKey('breeze-travel-500000000')));
      await tester.pump();
      expect(breezeTravelBudget.value, 500000000);
      expect(
        find.text(strings.travelTotal(4 * 72000000, 500000000)),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('breeze-travel-download')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(asked, ['l1', 'l2', 'p1', 'r1']);
      expect(find.text(strings.travelDone), findsOneWidget);
    });

    testWidgets('a lower download limit is said and kept to', (tester) async {
      final strings = DecouverteStrings.forLanguage('fr');
      ondeaDownloadCap.value = 1000000000;
      await show(tester, used: 900000000);
      expect(find.text(strings.travelCapLower(1000000000)), findsOneWidget);
      // 100 Mo of room: one hour (72 Mo) only.
      expect(
        find.text(strings.travelTotal(72000000, 100000000)),
        findsOneWidget,
      );
    });
  });
}
