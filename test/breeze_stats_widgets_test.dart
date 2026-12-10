import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/l10n/stats_strings.dart';
import 'package:musify/ongaku/stats/artist_listening_view.dart';
import 'package:musify/ongaku/stats/month_recap_banner.dart';
import 'package:musify/ongaku/stats/month_recap_page.dart';
import 'package:musify/ongaku/stats/monthly_store.dart';
import 'package:musify/ongaku/stats/stats_aggregates.dart';

Map<String, dynamic> _song(String id, String title, String artist) => {
  'ytid': id,
  'title': title,
  'artist': artist,
  'album': 'Album $artist',
};

MonthlyStats _data() {
  final stats = MonthlyStats();
  void listen(Map song, DateTime at, int plays) {
    for (var i = 0; i < plays; i++) {
      final when = at.add(Duration(minutes: 4 * i));
      stats
        ..addTime(240, when)
        ..addSong(song, 240, when, play: true);
    }
  }

  listen(_song('aaaaaaaaaaa', 'Alpha', 'Adele'), DateTime(2026, 10, 1, 9), 5);
  listen(_song('aaaaaaaaaaa', 'Alpha', 'Adele'), DateTime(2026, 11, 3, 21), 4);
  listen(_song('bbbbbbbbbbb', 'Beta', 'Bjork'), DateTime(2026, 11, 8, 20), 3);
  listen(_song('ccccccccccc', 'Gamma', 'Cher'), DateTime(2026, 11, 8, 22), 2);
  return stats;
}

Widget _app(Widget child) => MaterialApp(home: child);

void main() {
  late Directory root;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('breeze_stats');
    Hive.init(root.path);
    await Hive.openBox('settings');
  });

  // Hive is not closed: the card's write was queued inside the widget
  // test's fake clock and would never finish.
  tearDownAll(() async {
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  testWidgets('month recap: cards follow each other', (tester) async {
    final recap = OndeaMonthRecap.of(
      _data(),
      '2026-11',
      now: DateTime(2026, 12, 2),
    );
    await tester.pumpWidget(
      _app(
        OndeaMonthRecapPage(
          monthKey: '2026-11',
          recap: recap,
          autoAdvance: null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your November'), findsOneWidget);

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('MINUTES LISTENED'), findsOneWidget);
    expect(find.text('36'), findsOneWidget);
    // October: 20 min; November: 36 min.
    expect(find.text('+80% vs October'), findsOneWidget);

    await tester.tap(find.byTooltip('Next'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR #1 SONG'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('4 plays'), findsOneWidget);
  });

  testWidgets('month recap: an empty month says so', (tester) async {
    final recap = OndeaMonthRecap.of(
      MonthlyStats(),
      '2026-11',
      now: DateTime(2026, 12, 2),
    );
    await tester.pumpWidget(
      _app(
        OndeaMonthRecapPage(
          monthKey: '2026-11',
          recap: recap,
          autoAdvance: null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not enough listening yet'), findsOneWidget);
  });

  testWidgets('home card: once, hidden with its button', (tester) async {
    final data = _data();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: OndeaMonthRecapBanner(now: DateTime(2026, 12, 3), stats: data),
        ),
      ),
    );
    expect(find.text('Your November'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide'));
    await tester.pump();
    expect(find.text('Your November'), findsNothing);

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: OndeaMonthRecapBanner(
            key: UniqueKey(),
            now: DateTime(2026, 12, 4),
            stats: data,
          ),
        ),
      ),
    );
    expect(find.text('Your November'), findsNothing);

    // Mid-month: nothing.
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: OndeaMonthRecapBanner(
            key: UniqueKey(),
            now: DateTime(2026, 11, 20),
            stats: data,
          ),
        ),
      ),
    );
    expect(find.textContaining('Your'), findsNothing);
  });

  testWidgets('artist block: shown when played, hidden otherwise', (
    tester,
  ) async {
    final data = _data();
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                OndeaArtistListeningBlock(
                  artist: 'adele',
                  stats: data,
                  now: DateTime(2026, 12, 2),
                ),
                OndeaArtistListeningBlock(
                  artist: 'Nobody',
                  stats: data,
                  now: DateTime(2026, 12, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Your listening'), findsOneWidget);
    expect(find.text('36 min'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Plays per month'), findsOneWidget);
    expect(find.textContaining('First listened'), findsOneWidget);
  });

  testWidgets('your artists: ranked list', (tester) async {
    final data = _data();
    await tester.pumpWidget(
      _app(OndeaYourArtistsPage(artists: allTimeArtists(data))),
    );
    expect(find.text('Your artists'), findsOneWidget);
    expect(find.text('Adele'), findsOneWidget);
    expect(find.text('Bjork'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Adele')).dy,
      lessThan(tester.getTopLeft(find.text('Bjork')).dy),
    );
  });

  test('French titles say « vous » and elide before a vowel', () {
    final fr = StatsStrings.forLanguage('fr');
    expect(fr.monthTitle('novembre'), 'Votre mois de novembre');
    expect(fr.monthTitle('octobre'), "Votre mois d'octobre");
    expect(fr.monthTitle('août'), "Votre mois d'août");
    expect(fr.change(12, 'octobre'), '+12 % par rapport à octobre');
    expect(fr.change(-5, 'mai'), '−5 % par rapport à mai');
    expect(fr.duration(3 * 3600 + 20 * 60), '3 h 20 min');
  });
}
