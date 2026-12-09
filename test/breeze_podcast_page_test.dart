// Podcasts (Breeze 2.1): the show page and Library > Podcasts, against a
// fake feed and a fake directory, in French, on a phone, the Fold's cover
// screen and a tablet.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/podcasts/podcast_client.dart';
import 'package:musify/ongaku/podcasts/podcast_library.dart';
import 'package:musify/ongaku/podcasts/podcast_models.dart';
import 'package:musify/ongaku/podcasts/podcast_page.dart';
import 'package:musify/ongaku/podcasts/podcast_widgets.dart';

const feedUrl = 'https://feeds.example.com/show.xml';

final feedXml =
    '''<?xml version="1.0"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
<channel><title>Le Café des Sciences</title>
<itunes:author>Radio Exemple</itunes:author>
<description><![CDATA[<p>Une question <b>par semaine</b>.</p>]]></description>
${[for (var i = 3; i > 0; i--) '''<item><title>Épisode $i</title><guid>g$i</guid>
<pubDate>0$i Dec 2026 08:00:00 GMT</pubDate><itunes:duration>20:00</itunes:duration>
<description>Résumé de l'épisode $i.</description>
<enclosure url="https://cdn.example.com/$i.mp3" type="audio/mpeg"/></item>'''].join('\n')}
</channel></rss>''';

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  late Directory directory;
  late PodcastLibrary library;
  final played = <String>[];
  final queued = <String>[];
  final toasts = <String>[];
  var boxes = 0;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_podcast_page');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    PodcastActions.current = PodcastActions(
      play: (episode, [show]) async => played.add(episode.title),
      queue: (episode, [show]) async => queued.add(episode.title),
      toast: (context, text) => toasts.add(text),
    );
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    played.clear();
    queued.clear();
    toasts.clear();
    boxes++;
    library =
        PodcastLibrary(
          clock: () => DateTime.utc(2026, 12, 8, 12),
          fetcherOverride: PodcastFeedFetcher(
            client: MockClient.streaming(
              (request, _) async => http.StreamedResponse(
                Stream.value(utf8.encode(feedXml)),
                200,
              ),
            ),
          ),
        )..attach(
          await Hive.openBox('p$boxes', bytes: Uint8List(0)),
          await Hive.openBox('f$boxes', bytes: Uint8List(0)),
        );
    PodcastLibrary.instance = library;
  });

  Future<void> pump(WidgetTester tester, Widget page, {Size? size}) async {
    tester.view.physicalSize = (size ?? const Size(390, 844)) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(page));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();
  }

  const show = PodcastShow(feedUrl: feedUrl, title: 'Le Café des Sciences');

  testWidgets('show page: details, episodes, subscribe, play, queue', (
    tester,
  ) async {
    await pump(tester, const PodcastShowPage(show: show));

    expect(find.text('Le Café des Sciences'), findsOneWidget);
    expect(find.text('Radio Exemple'), findsOneWidget);
    expect(find.text('Une question par semaine.'), findsOneWidget);
    expect(find.text('Épisodes · 3'), findsOneWidget);
    expect(find.text('Épisode 3'), findsOneWidget);
    expect(find.text("Résumé de l'épisode 3."), findsOneWidget);
    expect(find.text('20 min'), findsWidgets);

    // S'abonner / Se désabonner.
    await tester.tap(find.text("S'abonner"));
    await tester.pumpAndSettle();
    expect(library.isSubscribed(feedUrl), isTrue);
    expect(find.text('Se désabonner'), findsOneWidget);
    await tester.tap(find.text('Se désabonner'));
    await tester.pumpAndSettle();
    expect(library.isSubscribed(feedUrl), isFalse);
    expect(toasts, ['Abonnement ajouté', 'Abonnement retiré']);

    // Lire: the newest episode; a tap on a row plays that one.
    await tester.tap(find.byKey(const ValueKey('podcast-play')));
    await tester.tap(find.text('Épisode 2'));
    await tester.pump();
    expect(played, ['Épisode 3', 'Épisode 2']);

    // Lire à la suite, from the episode's menu.
    final episode = library.feedOf(feedUrl)!.episodes.last;
    await tester.ensureVisible(
      find.byKey(ValueKey('podcast-menu-${episode.key}')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('podcast-menu-${episode.key}')));
    await tester.pumpAndSettle();
    expect(find.text('Marquer comme écouté'), findsOneWidget);
    expect(find.text('Télécharger'), findsOneWidget);
    await tester.tap(find.text('Lire à la suite'));
    await tester.pumpAndSettle();
    expect(queued, ['Épisode 1']);
    expect(toasts.last, "Ajouté à la file d'attente");
  });

  testWidgets('show page: place reached and heard episodes', (tester) async {
    await pump(tester, const PodcastShowPage(show: show));
    final episodes = library.feedOf(feedUrl)!.episodes;
    library
      ..savePosition(episodes[0].key, const Duration(minutes: 5), null)
      ..markPlayed(episodes[1].key, true);
    await tester.pumpAndSettle();
    expect(find.text('Reste 15 min'), findsOneWidget);
    expect(find.text('Écouté'), findsOneWidget);
    expect(find.text('Reprendre'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('show page: an unreachable feed says so', (tester) async {
    library =
        PodcastLibrary(
          fetcherOverride: PodcastFeedFetcher(
            client: MockClient.streaming(
              (request, _) async => throw http.ClientException('offline'),
            ),
          ),
        )..attach(
          await Hive.openBox('p-err', bytes: Uint8List(0)),
          await Hive.openBox('f-err', bytes: Uint8List(0)),
        );
    PodcastLibrary.instance = library;
    await pump(tester, const PodcastShowPage(show: show));
    expect(
      find.text('Podcast injoignable. Réessayez plus tard.'),
      findsOneWidget,
    );
    expect(find.text('Actualiser'), findsOneWidget);
    expect(find.byKey(const ValueKey('podcast-plain-http')), findsNothing);
  });

  testWidgets('show page: a feed only over plain HTTP says so', (tester) async {
    final asked = <String>[];
    library =
        PodcastLibrary(
          fetcherOverride: PodcastFeedFetcher(
            client: MockClient.streaming((request, _) async {
              asked.add(request.url.scheme);
              if (request.url.isScheme('https')) {
                throw http.ClientException('no TLS here');
              }
              return http.StreamedResponse(
                Stream.value(utf8.encode(feedXml)),
                200,
              );
            }),
          ),
        )..attach(
          await Hive.openBox('p-http', bytes: Uint8List(0)),
          await Hive.openBox('f-http', bytes: Uint8List(0)),
        );
    PodcastLibrary.instance = library;
    await pump(
      tester,
      const PodcastShowPage(
        show: PodcastShow(
          feedUrl: 'http://feeds.example.com/old.xml',
          title: 'Ancien',
        ),
      ),
    );
    expect(asked, ['https', 'http']);
    expect(find.text('Épisode 3'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('podcast-plain-http')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text("Ce flux n'est pas sécurisé (HTTP, sans HTTPS)."),
      findsOneWidget,
    );
  });

  testWidgets('Library > Podcasts: new episodes, subscriptions, popular', (
    tester,
  ) async {
    final feed = await library.refresh(feedUrl);
    library.subscribe(feed!.show);
    final directory = PodcastDirectory(
      client: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'feed': {
              'results': [
                {'id': '11', 'name': 'Affaires sensibles', 'artistName': 'RF'},
              ],
            },
          }),
          200,
        ),
      ),
    );
    for (final size in const [
      Size(320, 700),
      Size(390, 844),
      Size(1000, 800),
    ]) {
      await pump(
        tester,
        PodcastsPage(key: ValueKey(size), directory: directory),
        size: size,
      );
      expect(find.text('Podcasts'), findsOneWidget);
      expect(find.text('Nouveaux épisodes'), findsOneWidget);
      expect(find.text('Épisode 3'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Populaires'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Abonnements'), findsOneWidget);
      expect(find.text('Affaires sensibles'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Library > Podcasts: empty, with the link button', (
    tester,
  ) async {
    await pump(
      tester,
      PodcastsPage(
        directory: PodcastDirectory(
          client: MockClient((_) async => http.Response('', 500)),
        ),
      ),
    );
    expect(find.text('Aucun podcast'), findsOneWidget);
    expect(
      find.text('Recherchez une émission ou ajoutez son lien.'),
      findsOneWidget,
    );
    expect(find.text('Populaires'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('podcast-add-link')));
    await tester.pumpAndSettle();
    expect(find.text('Ajouter par lien'), findsOneWidget);
    expect(find.text('Lien du flux RSS'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
  });

  testWidgets('the player skip glyph shows its seconds', (tester) async {
    await pump(
      tester,
      const Center(
        child: PodcastSkipGlyph(
          seconds: 30,
          forward: true,
          size: 46,
          color: Colors.black,
        ),
      ),
    );
    expect(find.text('30'), findsOneWidget);
  });
}
