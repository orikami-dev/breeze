// Musique libre screens with fake Audius and Jamendo answers: the Explore
// shelf (one card per catalogue switched on, Jamendo hidden without a
// client id), a catalogue page (trending by genre, credit), an album page,
// the settings switches and the search chip.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/catalogues/audius_client.dart';
import 'package:musify/ongaku/catalogues/catalogue_keys.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_routes.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings_entry.dart';
import 'package:musify/ongaku/catalogues/catalogue_widgets.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/catalogues/jamendo_client.dart';
import 'package:musify/ongaku/ongaku_routes.dart' show ongakuPushPage;
import 'package:musify/ongaku/radio/radio_widgets.dart' show nowPlayingStream;
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

Map<String, Object?> _audiusTrack(String id, String title) => {
  'id': id,
  'title': title,
  'duration': 200,
  'permalink': '/artist/$id',
  'is_streamable': true,
  'is_stream_gated': false,
  'access': {'stream': true, 'download': false},
  'user': {'id': 'u1', 'name': 'Neon Horizon', 'handle': 'neon'},
};

Map<String, Object?> _jamendoTrack(String id, String title, int position) => {
  'id': id,
  'name': title,
  'duration': 180,
  'artist_id': '7908',
  'artist_name': 'Sunny Fields',
  'album_id': '145774',
  'album_name': 'Seasons',
  'position': position,
  'audio': 'https://prod-1.storage.jamendo.com/?trackid=$id&format=mp32',
  'shareurl': 'https://www.jamendo.com/track/$id',
};

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

final _jamendoOk = {'status': 'success', 'code': 0};

void main() {
  late Directory directory;
  final asked = <Uri>[];

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_catalogues');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    nowPlayingStream = () => const Stream.empty();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    asked.clear();
    offlineMode.value = false;
    await Hive.box('settings').clear();
    await Hive.box('userNoBackup').clear();
    FreeMusicSettings.reset();
    // The user's own client id (« Chacun entre ses clés »).
    await CatalogueKeys.saveJamendo('testclient1');
    FreeMusic.instance = FreeMusic(
      audiusClient: AudiusClient(
        client: MockClient((request) async {
          asked.add(request.url);
          final genre = request.url.queryParameters['genre'];
          return switch (request.url.path) {
            '/v1/tracks/trending' => _json({
              'data': [
                _audiusTrack('a1', genre == null ? 'Night Drive' : 'Pulse'),
                {
                  ..._audiusTrack('paid', 'Premium Song'),
                  'is_stream_gated': true,
                  'stream_conditions': {
                    'usdc_purchase': {'price': 100},
                  },
                },
              ],
            }),
            '/v1/tracks/search' => _json({
              'data': [_audiusTrack('a2', 'Rainy Streets')],
            }),
            _ => _json({'data': []}),
          };
        }),
      ),
      jamendoClient: JamendoClient(
        client: MockClient((request) async {
          asked.add(request.url);
          final id = request.url.queryParameters['client_id'];
          if (id == 'deadbeef') {
            // Jamendo's answer for an unknown client id.
            return _json({
              'headers': {
                'status': 'failed',
                'code': 5,
                'error_message': 'Invalid Client Id',
              },
              'results': [],
            });
          }
          return switch (request.url.path) {
            '/v3.0/tracks/' => _json({
              'headers': _jamendoOk,
              'results': [
                _jamendoTrack('j2', 'Afternoon', 2),
                _jamendoTrack('j1', 'Morning Light', 1),
              ],
            }),
            '/v3.0/albums/' => _json({
              'headers': _jamendoOk,
              'results': [
                {
                  'id': '145774',
                  'name': 'Seasons',
                  'artist_name': 'Sunny Fields',
                  'shareurl': 'https://www.jamendo.com/album/145774',
                },
              ],
            }),
            _ => _json({'headers': _jamendoOk, 'results': []}),
          };
        }),
      ),
    );
  });

  Widget app(Widget home) {
    final router = GoRouter(
      initialLocation: '/explore',
      routes: [
        GoRoute(
          path: '/explore',
          builder: (context, state) =>
              Scaffold(body: ListView(children: [home])),
          routes: freeMusicRoutes(ongakuPushPage),
        ),
      ],
    );
    return MaterialApp.router(
      locale: const Locale('fr'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      routerConfig: router,
    );
  }

  Future<void> pumpPhone(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pump();
  }

  testWidgets('Explore shelf: a card per catalogue, none for Jamendo '
      'without a client id, nothing offline', (tester) async {
    await pumpPhone(tester, app(const FreeMusicShelf()));
    expect(find.text('Musique libre'), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-free-audius')), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsOneWidget);
    // The shelf asks nothing until a card is opened.
    expect(asked, isEmpty);

    FreeMusicSettings.reset();
    await CatalogueKeys.removeJamendo();
    await pumpPhone(tester, app(const FreeMusicShelf(key: ValueKey(2))));
    expect(find.byKey(const ValueKey('ondea-free-audius')), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsNothing);

    offlineMode.value = true;
    await tester.pump();
    expect(find.text('Musique libre'), findsNothing);
  });

  testWidgets('Audius page: trending without gated songs, genres, credit', (
    tester,
  ) async {
    await pumpPhone(tester, app(const FreeMusicShelf()));
    await tester.tap(find.byKey(const ValueKey('ondea-free-audius')));
    await tester.pumpAndSettle();

    expect(find.text('Audius'), findsWidgets);
    expect(find.text('Tendances'), findsOneWidget);
    expect(find.text('Night Drive'), findsOneWidget);
    expect(find.text('Premium Song'), findsNothing);
    expect(asked.last.queryParameters['app_name'], 'Breeze');

    await tester.tap(find.text('Électro'));
    await tester.pumpAndSettle();
    expect(asked.last.queryParameters['genre'], 'Electronic');
    expect(find.text('Pulse'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Voir sur Audius'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Musique d’Audius, par ses artistes.'), findsOneWidget);
  });

  testWidgets('Jamendo page: popular albums, then an album in track order', (
    tester,
  ) async {
    await pumpPhone(tester, app(const FreeMusicShelf()));
    await tester.tap(find.byKey(const ValueKey('ondea-free-jamendo')));
    await tester.pumpAndSettle();

    expect(find.text('Albums populaires'), findsOneWidget);
    expect(find.text('Populaires'), findsOneWidget);
    expect(
      asked.every((u) => u.queryParameters['client_id'] == 'testclient1'),
      isTrue,
    );

    await tester.tap(find.text('Seasons').first);
    await tester.pumpAndSettle();
    expect(find.text('Album · Sunny Fields · Jamendo'), findsOneWidget);
    final first = tester.getTopLeft(find.text('Morning Light')).dy;
    final second = tester.getTopLeft(find.text('Afternoon')).dy;
    expect(first, lessThan(second));
    await tester.scrollUntilVisible(
      find.text('Voir sur Jamendo'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Voir sur Jamendo'), findsOneWidget);
  });

  testWidgets('Jamendo route without a client id shows nothing of it', (
    tester,
  ) async {
    await CatalogueKeys.removeJamendo();
    await pumpPhone(tester, app(const SizedBox()));
    unawaited(
      GoRouter.of(tester.element(find.byType(ListView).first))
          .push('/explore/free/jamendo'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rien ici.'), findsOneWidget);
    expect(asked, isEmpty);
  });

  testWidgets('settings: switches per catalogue, the shelf follows', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      app(const Column(children: [FreeMusicSettingsRow(), FreeMusicShelf()])),
    );
    expect(find.text('Audius, Jamendo'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ondea-free-music-settings')));
    await tester.pumpAndSettle();
    expect(find.byType(FreeMusicSettingsPage), findsOneWidget);
    expect(find.text('Artistes indépendants.'), findsWidgets);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('ondea-free-switch-audius')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    expect(Hive.box('settings').get('ondeaCatalogue_audius'), isFalse);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(FreeMusicSettingsPage), findsNothing);
    expect(find.byKey(const ValueKey('ondea-free-audius')), findsNothing);
    expect(find.text('Jamendo'), findsWidgets);
  });

  testWidgets('Jamendo Client ID: masked once saved, removed, then a bad '
      'one refused and a good one saved; everything follows live', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      app(const Column(children: [FreeMusicSettingsRow(), FreeMusicShelf()])),
    );
    await tester.tap(find.byKey(const ValueKey('ondea-free-music-settings')));
    await tester.pumpAndSettle();

    // Saved: never shown in full, with « Modifier » and « Supprimer ».
    expect(find.text('•••• t1'), findsOneWidget);
    expect(find.textContaining('testclient1'), findsNothing);
    expect(find.text('Modifier'), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-free-switch-jamendo')), findsOne);

    // Kept on this phone only: not in `settings` (backed up), in
    // `userNoBackup` (out of the app's backups and Android's).
    expect(
      Hive.box('userNoBackup').get(CatalogueKeys.jamendoKey),
      'testclient1',
    );
    expect(
      Hive.box('settings').values.whereType<String>(),
      isNot(contains('testclient1')),
    );

    await tester.tap(find.byKey(const ValueKey('ondea-jamendo-key-remove')));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer le Client ID ?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
    expect(Hive.box('userNoBackup').get(CatalogueKeys.jamendoKey), isNull);
    expect(
      find.byKey(const ValueKey('ondea-free-switch-jamendo')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('ondea-jamendo-key-editor')), findsOne);
    expect(find.text('Créer un Client ID'), findsOneWidget);
    expect(asked, isEmpty);

    final field = find.byKey(const ValueKey('ondea-key-jamendo'));
    final message = find.byKey(const ValueKey('ondea-key-message'));
    // Badly shaped: nothing sent.
    await tester.enterText(field, ' ab ');
    await tester.tap(find.byKey(const ValueKey('ondea-key-test')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(message).data, "Ce n'est pas un Client ID.");
    expect(asked, isEmpty);

    // Unknown to Jamendo: one small request, refused, not saved.
    await tester.enterText(field, 'deadbeef');
    await tester.tap(find.byKey(const ValueKey('ondea-key-save')));
    await tester.pumpAndSettle();
    expect(find.text('Client ID refusé par Jamendo.'), findsOneWidget);
    expect(asked.single.queryParameters['limit'], '1');
    expect(asked.single.path, '/v3.0/tracks/');
    expect(CatalogueKeys.jamendoUserId.value, isNull);

    // Good one, trimmed: « Tester » says so, « Enregistrer » keeps it.
    await tester.enterText(field, '  cafe1234 ');
    await tester.tap(find.byKey(const ValueKey('ondea-key-test')));
    await tester.pumpAndSettle();
    expect(find.text('Client ID valide.'), findsOneWidget);
    expect(CatalogueKeys.jamendoUserId.value, isNull);
    await tester.tap(find.byKey(const ValueKey('ondea-key-save')));
    await tester.pumpAndSettle();
    expect(Hive.box('userNoBackup').get(CatalogueKeys.jamendoKey), 'cafe1234');
    expect(find.text('•••• 34'), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-free-switch-jamendo')), findsOne);

    // The shelf behind followed, no restart.
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsOneWidget);
    expect(find.text('Audius, Jamendo'), findsOneWidget);

    // And requests carry the user's id.
    asked.clear();
    await tester.tap(find.byKey(const ValueKey('ondea-free-jamendo')));
    await tester.pumpAndSettle();
    expect(asked, isNotEmpty);
    expect(asked.map((u) => u.queryParameters['client_id']).toSet(), {
      'cafe1234',
    });
  });

  testWidgets(
    'Jamendo appears and hides live when the id is added or removed',
    (tester) async {
      await pumpPhone(
        tester,
        app(const Column(children: [FreeMusicSettingsRow(), FreeMusicShelf()])),
      );
      expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsOneWidget);
      await CatalogueKeys.removeJamendo();
      await tester.pump();
      expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsNothing);
      expect(find.text('Audius'), findsWidgets);
      expect(FreeMusicSettings.enabled, [FreeCatalogue.audius]);
      await CatalogueKeys.saveJamendo('cafe1234');
      await tester.pump();
      expect(find.byKey(const ValueKey('ondea-free-jamendo')), findsOneWidget);
      expect(find.text('Audius, Jamendo'), findsOneWidget);
    },
  );

  testWidgets('search: one « Musique libre » chip with its results', (
    tester,
  ) async {
    await CatalogueKeys.removeJamendo();
    final sources = OndeaSearchSources(
      songs: (q) async => const [],
      artists: (q) async => const [],
      albums: (q) async => const [],
      playlists: (q) async => const [],
      radios: (q, {online = true}) async => const [],
      phone: (q) => const [],
      suggestions: (q) async => const [],
      free: (q) => FreeMusic.instance.search(q),
    );
    await pumpPhone(
      tester,
      MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SearchPage(sources: sources),
      ),
    );
    await tester.enterText(find.byType(TextField), 'rain');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    final chips = find.byKey(const ValueKey('ondea-search-filters'));
    expect(
      find.descendant(of: chips, matching: find.text('Musique libre')),
      findsOneWidget,
    );
    expect(find.text('Rainy Streets'), findsOneWidget);
    expect(find.byType(CatalogueBadge), findsWidgets);

    await tester.ensureVisible(
      find.descendant(of: chips, matching: find.text('Musique libre')),
    );
    await tester.tap(
      find.descendant(of: chips, matching: find.text('Musique libre')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rainy Streets'), findsOneWidget);
    expect(find.text(FreeCatalogue.audius.label), findsWidgets);
  });

  testWidgets('cover screen and inner screen: no overflow', (tester) async {
    for (final size in const [Size(320, 760), Size(840, 1000)]) {
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(1.3),
          ),
          child: app(FreeMusicShelf(key: ValueKey(size))),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('ondea-free-jamendo')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Morning Light'), findsOneWidget);
    }
  });

  testWidgets('Musique libre page on the cover screen, editor open: no '
      'overflow', (tester) async {
    await CatalogueKeys.removeJamendo();
    for (final size in const [Size(320, 760), Size(840, 1000)]) {
      tester.view.physicalSize = size * 2.5;
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(1.3),
          ),
          child: MaterialApp(
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: FreeMusicSettingsPage(key: ValueKey(size)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Créer un Client ID'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
