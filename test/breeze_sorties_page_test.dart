// Breeze 2.3 « Sorties »: the service (check at start at most every 12 h,
// notifications only when asked and never on the first check), the page
// (newest first, dot until opened, « Tout marquer comme vu ») and the Home
// shelf (one with the feed's releases since 3.1). Made-up releases, no network.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/decouverte/sorties_checker.dart';
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/ongaku/decouverte/sorties_notifications.dart';
import 'package:musify/ongaku/decouverte/sorties_page.dart';
import 'package:musify/ongaku/decouverte/sorties_service.dart';
import 'package:musify/ongaku/home/artist_news.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/l10n/navigation_strings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

class _Fetcher extends SortiesFetcher {
  Map<String, List> pages = {};

  @override
  Future<List?> releasesOf(FollowedArtist artist) async => pages[artist.id];
}

class _Notifier extends SortiesNotifier {
  final shown = <List<SortieNotice>>[];
  final summaries = <SortieNotice?>[];
  bool grant = true;
  int asked = 0;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return grant;
  }

  @override
  Future<void> show(List<SortieNotice> items, SortieNotice? summary) async {
    shown.add(items);
    summaries.add(summary);
  }
}

Map<String, dynamic> _r(String id, String title) => {
  'ytid': id,
  'title': title,
  'year': '2026',
  'releaseType': 'Album',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late _Fetcher fetcher;
  late _Notifier notifier;
  late DateTime now;
  var notify = false;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_sorties');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    BreezeSorties.reset();
    fetcher = _Fetcher();
    notifier = _Notifier();
    now = DateTime(2026, 12, 10, 8);
    notify = false;
    BreezeSorties.store = MemoryDecouverteStore();
    BreezeSorties.fetcher = fetcher;
    BreezeSorties.notifier = notifier;
    BreezeSorties.clock = () => now;
    BreezeSorties.likedPlaylists = () => [
      {'ytid': 'UCnami', 'title': 'Nami', 'isArtist': true},
      {'ytid': 'PLmine', 'title': 'Mine'},
    ];
    BreezeSorties.mayUseNetwork = () => true;
    BreezeSorties.notificationsOn = () => notify;
  });

  group('service', () {
    test('first check records, then notifies new releases', () async {
      fetcher.pages['UCnami'] = [_r('MPREb_old', 'Ancien')];
      notify = true;
      expect(await BreezeSorties.check(), 0);
      expect(notifier.shown, isEmpty);

      // Within 12 hours: not again.
      now = now.add(const Duration(hours: 2));
      fetcher.pages['UCnami'] = [
        _r('MPREb_new', 'Lumière'),
        _r('MPREb_old', 'Ancien'),
      ];
      expect(await BreezeSorties.check(), isNull);

      now = now.add(const Duration(hours: 11));
      expect(await BreezeSorties.check(), 1);
      expect(notifier.shown.single.single.title, 'New: Lumière by Nami');
      expect(notifier.summaries.single, isNull);
      expect(BreezeSorties.state.value.unopened, 1);

      // Saved: a new session reads it back.
      final store = BreezeSorties.store;
      BreezeSorties.reset();
      BreezeSorties.store = store;
      await BreezeSorties.load();
      expect(BreezeSorties.state.value.releases.single.id, 'MPREb_new');
    });

    test('no notification when the setting is off', () async {
      fetcher.pages['UCnami'] = [_r('MPREb_a', 'A')];
      await BreezeSorties.check();
      fetcher.pages['UCnami'] = [_r('MPREb_b', 'B'), _r('MPREb_c', 'C')];
      expect(await BreezeSorties.check(force: true), 2);
      expect(notifier.shown, isEmpty);
    });

    test('several releases: grouped', () async {
      notify = true;
      fetcher.pages['UCnami'] = [_r('MPREb_a', 'A')];
      await BreezeSorties.check();
      fetcher.pages['UCnami'] = [_r('MPREb_b', 'B'), _r('MPREb_c', 'C')];
      await BreezeSorties.check(force: true);
      expect(notifier.shown.single, hasLength(2));
      expect(notifier.summaries.single!.title, '2 new releases');
    });

    test('no network or data saving: no check', () async {
      BreezeSorties.mayUseNetwork = () => false;
      fetcher.pages['UCnami'] = [_r('MPREb_a', 'A')];
      expect(await BreezeSorties.check(force: true), isNull);
      expect(BreezeSorties.state.value.seen, isEmpty);
    });

    test('the switch asks the permission and stays off when refused', () async {
      notifier.grant = false;
      expect(await BreezeSorties.setNotify(true), isFalse);
      expect(breezeNotifySorties.value, isFalse);
      notifier.grant = true;
      expect(await BreezeSorties.setNotify(true), isTrue);
      expect(breezeNotifySorties.value, isTrue);
      expect(notifier.asked, 2);
      await BreezeSorties.setNotify(false);
      expect(notifier.asked, 2);
      expect(breezeNotifySorties.value, isFalse);
    });
  });

  group('page', () {
    SortieRelease release(String id, String title, int hoursAgo) =>
        SortieRelease(
          id: id,
          title: title,
          artist: 'Nami',
          artistId: 'UCnami',
          foundAt: now.subtract(Duration(hours: hoursAgo)),
          year: 2026,
          type: 'Single',
          opened: hoursAgo > 10,
        );

    Future<void> show(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390, 844) * 3;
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
          home: child,
        ),
      );
      await tester.pump();
    }

    testWidgets('lists newest first with dots, all can be marked', (
      tester,
    ) async {
      final strings = DecouverteStrings.forLanguage('fr');
      BreezeSorties.state.value = SortiesState(
        releases: mergeSorties(const [], [
          release('MPREb_old', 'Ancien', 30),
          release('MPREb_new', 'Lumière', 1),
        ]),
      );
      await show(tester, const BreezeSortiesPage());
      expect(find.text(strings.sorties), findsOneWidget);
      final newer = tester.getTopLeft(find.text('Lumière')).dy;
      final older = tester.getTopLeft(find.text('Ancien')).dy;
      expect(newer, lessThan(older));
      expect(find.byKey(const ValueKey('breeze-sortie-dot')), findsOneWidget);

      await tester.tap(find.text(strings.sortiesAllRead));
      await tester.pump();
      expect(BreezeSorties.state.value.unopened, 0);
      expect(find.text(strings.sortiesAllRead), findsNothing);
      expect(find.byKey(const ValueKey('breeze-sortie-dot')), findsNothing);
    });

    testWidgets('empty: says how to get releases', (tester) async {
      final strings = DecouverteStrings.forLanguage('fr');
      await show(tester, const BreezeSortiesPage());
      expect(find.text(strings.sortiesEmpty), findsOneWidget);
      expect(find.text(strings.sortiesEmptyHint), findsOneWidget);
    });

    testWidgets('Home shelf: hidden when empty, shown with releases', (
      tester,
    ) async {
      // Breeze 3.1: the shelf is Home's one « Nouveautés de vos artistes ».
      final title = NavigationStrings.forLanguage('fr').newFromArtists;
      await show(
        tester,
        const Scaffold(
          body: Column(children: [BreezeArtistNewsShelf(feed: [])]),
        ),
      );
      expect(find.text(title), findsNothing);
      BreezeSorties.state.value = SortiesState(
        releases: [release('MPREb_new', 'Lumière', 1)],
      );
      await tester.pump();
      expect(find.text(title), findsOneWidget);
      expect(find.text('Lumière'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('breeze-artist-news-dot')),
        findsOneWidget,
      );
    });

    testWidgets('Home shelf: the feed releases join, once each', (
      tester,
    ) async {
      final title = NavigationStrings.forLanguage('fr').newFromArtists;
      BreezeSorties.state.value = SortiesState(
        releases: [release('MPREb_new', 'Lumière', 1)],
      );
      await show(
        tester,
        const Scaffold(
          body: Column(
            children: [
              BreezeArtistNewsShelf(
                feed: [
                  {'ytid': 'MPREb_new', 'title': 'Lumière', 'year': '2026'},
                  {'ytid': 'MPREb_top', 'title': 'Écouté', 'year': '2025'},
                ],
              ),
            ],
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(find.text('Lumière'), findsOneWidget);
      expect(find.text('Écouté'), findsOneWidget);
    });
  });
}
