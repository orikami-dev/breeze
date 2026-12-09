import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/lecteur/queue_view.dart';

void main() {
  test('the last 50 songs, most recent first, broken entries left out', () {
    final recent =
        <Object?>[
          for (var i = 0; i < 80; i++) {'ytid': 'id$i', 'title': 'T$i'},
        ]..insertAll(1, [
          null,
          'x',
          <String, Object>{'title': 'no id'},
        ]);
    final songs = ondeaRecentSongs(recent);
    expect(songs, hasLength(50));
    expect(songs.first['ytid'], 'id0');
    expect(songs[1]['ytid'], 'id1');
    expect(songs.last['ytid'], 'id49');
    expect(ondeaRecentSongs(const []), isEmpty);
  });

  testWidgets('Historique lists the songs played and plays one on tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final played = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOndeaRecentSheet(
                context,
                songs: () => [
                  {'ytid': 'a', 'title': 'Skipped song', 'artist': 'X'},
                  {'ytid': 'b', 'title': 'Older song', 'artist': 'Y'},
                ],
                play: (song) async => played.add(song['ytid'] as String),
                artworkBuilder: (_) => const ColoredBox(color: Colors.grey),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Récemment écoutés'), findsOneWidget);
    expect(find.text('Older song'), findsOneWidget);
    await tester.tap(find.text('Skipped song'));
    await tester.pumpAndSettle();
    expect(played, ['a']);
    expect(find.text('Older song'), findsNothing);
  });

  testWidgets('an empty history says so', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showOndeaRecentSheet(context, songs: () => []),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing played yet'), findsOneWidget);
  });
}
