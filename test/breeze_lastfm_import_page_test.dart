import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/import/playlist_sources.dart' show ImportedTrack;
import 'package:musify/ongaku/import/track_matcher.dart' show MatchResult;
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/reco_service.dart';
import 'package:musify/ongaku/scrobble/scrobble_queue.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/stats/lastfm_import_client.dart';
import 'package:musify/ongaku/stats/lastfm_import_page.dart';
import 'package:musify/ongaku/stats/lastfm_importer.dart';

const _key = '0123456789abcdef0123456789abcdef';
const _secret = 'fedcba9876543210fedcba9876543210';

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('fr'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

/// A Last.fm with two artists, one track and two loved tracks for
/// `someone`; any other user is unknown.
http.Client _server({List<Uri>? log}) => MockClient((request) async {
  log?.add(request.url);
  final q = request.url.queryParameters;
  if (q['api_key'] != _key) {
    return http.Response('{"error":10,"message":"Invalid API key"}', 403);
  }
  if (q['user'] != 'someone') {
    return http.Response('{"error":6,"message":"User not found"}', 404);
  }
  final body = switch (q['method']) {
    'user.gettopartists' => {
      'topartists': {
        'artist': [
          {'name': 'Adele', 'playcount': '90'},
          {'name': 'Bjork', 'playcount': '40'},
        ],
        '@attr': {'totalPages': '1'},
      },
    },
    'user.gettoptracks' => {
      'toptracks': {
        'track': [
          {
            'name': 'Hello',
            'playcount': '30',
            'artist': {'name': 'Adele'},
          },
        ],
        '@attr': {'totalPages': '1'},
      },
    },
    'user.getlovedtracks' => {
      'lovedtracks': {
        'track': [
          {
            'name': 'Hello',
            'artist': {'name': 'Adele'},
            'date': {'uts': '1700000000'},
          },
          {
            'name': 'Unknown song',
            'artist': {'name': 'Nobody'},
            'date': {'uts': '1700000000'},
          },
        ],
        '@attr': {'totalPages': '1'},
      },
    },
    _ => {'error': 3, 'message': 'Invalid method'},
  };
  return http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
});

LastFmImportClient _client({List<Uri>? log}) => LastFmImportClient(
  apiKey: _key,
  client: _server(log: log),
  gap: Duration.zero,
  wait: (_) async {},
);

Future<MatchResult> _fakeMatcher(
  List<ImportedTrack> tracks, {
  required void Function(int done, int total) onProgress,
}) async {
  onProgress(tracks.length, tracks.length);
  return MatchResult(
    [
      for (final t in tracks)
        if (t.artist != 'Nobody')
          {'ytid': 'abcdefghijk', 'title': t.title, 'artist': t.artist},
    ],
    [
      for (final t in tracks)
        if (t.artist == 'Nobody') t,
    ],
    rateLimited: false,
  );
}

void main() {
  setUp(() async => OndeaReco.resetForTests());

  group('importer', () {
    test('imports, merges tracks, saves, reads only', () async {
      final log = <Uri>[];
      ImportedTaste? saved;
      final importer = LastFmImporter(
        client: _client(log: log),
        save: (taste) => saved = taste,
        matcher: _fakeMatcher,
        clock: () => DateTime(2026, 12, 10),
      );
      final taste = await importer.run(' someone ');
      expect(taste, isNotNull);
      expect(importer.state, LastFmJobState.done);
      expect(saved!.user, 'someone');
      expect(saved!.artists.map((a) => a.name), ['Adele', 'Bjork']);
      // 12 months and all time give the same song: kept once.
      expect(saved!.tracks.length, 1);
      expect(saved!.loved.length, 2);
      expect(log.map((u) => u.queryParameters['method']).toSet(), {
        'user.gettopartists',
        'user.gettoptracks',
        'user.getlovedtracks',
      });

      final matched = await importer.matchLoved(saved!.loved);
      expect(matched!.found.length, 1);
      expect(matched.missing.single.title, 'Unknown song');
      expect(importer.playlistState, LastFmJobState.done);
    });

    test('unknown user and bad name fail cleanly', () async {
      final importer = LastFmImporter(client: _client(), save: (_) {});
      expect(await importer.run('nobody_here'), isNull);
      expect(importer.failure, LastFmImportFailure.user);
      expect(await importer.run('not a name'), isNull);
      expect(importer.state, LastFmJobState.failed);
    });

    test('cancel stops between requests', () async {
      late LastFmImporter importer;
      var calls = 0;
      importer = LastFmImporter(
        client: LastFmImportClient(
          apiKey: _key,
          gap: Duration.zero,
          client: MockClient((request) async {
            calls++;
            importer.cancel();
            return http.Response(
              '{"topartists":{"artist":[{"name":"A"}],'
              '"@attr":{"totalPages":"3"}}}',
              200,
            );
          }),
        ),
        save: (_) => fail('nothing is saved'),
      );
      expect(await importer.run('someone'), isNull);
      expect(importer.state, LastFmJobState.cancelled);
      expect(calls, 1);
    });
  });

  testWidgets('page: no key explains, with a key imports and removes', (
    tester,
  ) async {
    final noKey = OndeaScrobbler(
      store: MemoryScrobbleStore(),
      wait: (_) async {},
    );
    await tester.pumpWidget(_app(OndeaLastFmImportPage(scrobbler: noKey)));
    await tester.pump();
    expect(find.byKey(const ValueKey('lastfmNeedKey')), findsOneWidget);
    expect(find.text('Créer une clé'), findsOneWidget);

    final store = MemoryScrobbleStore();
    store.values[OndeaScrobbler.accountsKey] = {
      'lfmApiKey': _key,
      'lfmSecret': _secret,
      'lfmKey': 'abcdef0123456789',
      'lfmUser': 'someone',
    };
    final scrobbler = OndeaScrobbler(store: store, wait: (_) async {});
    final created = <(String, int)>[];
    final importer = LastFmImporter(
      client: _client(),
      save: OndeaReco.setImported,
      matcher: _fakeMatcher,
    );
    await tester.pumpWidget(
      _app(
        OndeaLastFmImportPage(
          key: UniqueKey(),
          scrobbler: scrobbler,
          importer: importer,
          createPlaylist: (name, songs) => created.add((name, songs.length)),
        ),
      ),
    );
    await tester.pump();
    // The scrobbling account's name is there already.
    expect(find.text('someone'), findsOneWidget);
    expect(find.text('Lecture seule : rien ne change sur Last.fm.'), findsOne);

    await tester.tap(find.byKey(const ValueKey('lastfmStart')));
    await tester.pumpAndSettle();
    expect(OndeaReco.store.imported, isNotNull);
    expect(OndeaReco.profile().artistScore('adele'), greaterThan(0));
    expect(find.byKey(const ValueKey('lastfmRemove')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lastfmPlaylist')));
    await tester.pumpAndSettle();
    expect(find.text('Non trouvés (1)'), findsOneWidget);
    expect(created, [('Last.fm – Coups de cœur', 1)]);
    expect(find.text('Playlist créée : 1 titre.'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const ValueKey('lastfmRemove')));
    await tester.tap(find.byKey(const ValueKey('lastfmRemove')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, "Retirer l'import"));
    await tester.pumpAndSettle();
    expect(OndeaReco.store.imported, isNull);
    expect(find.byKey(const ValueKey('lastfmRemove')), findsNothing);
  });
}
