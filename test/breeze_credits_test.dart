// Breeze 2.4 « Crédits »: the MusicBrainz client (search, strict matching,
// relationships, bad data, 503/429, size cap), the cache (found, misses,
// expiry, offline), and the sheet in French. Made-up data, no network.
// Breeze 3.0.2: « À propos et aide », one page (Breeze's banner, the rows in
// groups, the credits, « Soutenir le projet »): today's Breeze, its GitHub
// links, no « bientôt »; the search and the old /settings/about land there.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/credits/credits_model.dart';
import 'package:musify/ongaku/credits/credits_service.dart';
import 'package:musify/ongaku/credits/credits_sheet.dart';
import 'package:musify/ongaku/credits/musicbrainz_credits.dart';
import 'package:musify/ongaku/harmonie/song_menu.dart';
import 'package:musify/ongaku/maj/whats_new.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart'
    show PoliteRateLimiter;
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/widgets/ongaku_credits.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/about_page.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

const _rec = '11111111-2222-3333-4444-555555555555';
const _other = '99999999-2222-3333-4444-555555555555';
const _release = 'aaaaaaaa-2222-3333-4444-555555555555';
const _single = 'bbbbbbbb-2222-3333-4444-555555555555';

Map<String, Object?> _hit({
  String id = _rec,
  String title = 'Sakura Night',
  String artist = 'Hikari Ensemble',
  int? length = 200000,
  int score = 100,
}) => {
  'id': id,
  'score': score,
  'title': title,
  'length': length,
  'artist-credit': [
    {
      'name': artist,
      'artist': {'name': artist},
    },
  ],
  'releases': [
    {
      'id': _single,
      'title': 'Sakura Night (Remixes)',
      'status': 'Official',
      'date': '2018-03-01',
      'release-group': {
        'primary-type': 'Single',
        'secondary-types': ['Remix'],
      },
    },
    {
      'id': _release,
      'title': 'Paper Lanterns',
      'status': 'Official',
      'date': '2017-05-17',
      'release-group': {'primary-type': 'Album'},
    },
  ],
};

Map<String, Object?> _rel(String type, String name, {List? attributes}) => {
  'type': type,
  'target-type': 'artist',
  'artist': {'name': name},
  'attributes': ?attributes,
};

final _lookup = <String, Object?>{
  'id': _rec,
  'title': 'Sakura Night',
  'length': 200400,
  'first-release-date': '2017-05-17',
  'artist-credit': [
    {
      'name': 'Hikari Ensemble',
      'artist': {'name': 'Hikari Ensemble'},
    },
  ],
  'releases': [
    {'id': _release, 'title': 'Paper Lanterns', 'date': '2017-05-17'},
  ],
  'relations': [
    _rel('producer', 'Mika Sato'),
    _rel('vocal', 'Aiko Mori', attributes: ['lead vocals']),
    _rel('instrument', 'Ken Ito', attributes: ['guitar']),
    _rel('instrument', 'Ken Ito', attributes: ['bass']),
    _rel('mix', 'Ignored Engineer'),
    {
      'type': 'performance',
      'target-type': 'work',
      'work': {
        'title': 'Sakura Night',
        'relations': [
          _rel('composer', 'Yuki Tanaka'),
          _rel('lyricist', 'Aiko Mori'),
          _rel('writer', 'Yuki Tanaka'),
          {'type': 'composer', 'target-type': 'artist', 'artist': 'bad'},
        ],
      },
    },
  ],
};

final _releaseJson = {
  'id': _release,
  'label-info': [
    {
      'label': {'name': 'Lantern Records'},
    },
  ],
};

/// A MusicBrainz that answers [search], [lookup], [release]; counts calls
/// and checks the User-Agent and HTTPS of every request.
({MockClient client, List<Uri> calls}) _mb({
  Object? search,
  Object? lookup,
  Object? release,
  int status = 200,
}) {
  final calls = <Uri>[];
  final client = MockClient((request) async {
    calls.add(request.url);
    expect(request.url.scheme, 'https');
    expect(request.url.host, 'musicbrainz.org');
    expect(request.headers['User-Agent'], MusicBrainzCredits.userAgent);
    if (status != 200) return http.Response('slow down', status);
    final path = request.url.path;
    final Object? body;
    if (path == '/ws/2/recording') {
      body = search ?? {'recordings': []};
    } else if (path.startsWith('/ws/2/recording/')) {
      body = lookup ?? _lookup;
    } else if (path.startsWith('/ws/2/release/')) {
      body = release ?? _releaseJson;
    } else {
      return http.Response('not found', 404);
    }
    return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
  });
  return (client: client, calls: calls);
}

MusicBrainzCredits _client(MockClient client) => MusicBrainzCredits(
  client: client,
  limiter: PoliteRateLimiter(Duration.zero),
);

Widget _app(Widget home, {Locale locale = const Locale('fr')}) => MaterialApp(
  theme: getOngakuTheme(getOngakuColorScheme(null, null)),
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_credits');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() => offlineMode.value = false);

  group('MusicBrainz client', () {
    test(
      'search, strict match, people of the recording and its work',
      () async {
        final mb = _mb(
          search: {
            'recordings': [_hit()],
          },
        );
        final result = await _client(mb.client).find(
          title: 'Sakura Night (Official Video)',
          artist: 'Hikari Ensemble',
          duration: 201,
          album: 'Paper Lanterns',
        );
        expect(result.status, CreditsStatus.found);
        final c = result.credits!;
        expect(c.artists, ['Hikari Ensemble']);
        expect(c.writers.map((p) => p.name), ['Yuki Tanaka', 'Aiko Mori']);
        expect(c.writers.first.roles, ['composer', 'writer']);
        expect(c.writers.last.roles, ['lyricist']);
        expect(c.producers.single.name, 'Mika Sato');
        expect(c.performers.map((p) => p.name), ['Aiko Mori', 'Ken Ito']);
        expect(c.performers.last.roles, ['guitar', 'bass']);
        expect(c.album, 'Paper Lanterns');
        expect(c.releaseDate, '2017-05-17');
        expect(c.label, 'Lantern Records');
        expect(c.duration, 200);
        // Search, recording, release: three requests, no more.
        expect(mb.calls, hasLength(3));
        expect(mb.calls[0].queryParameters['query'], contains('Sakura Night'));
        expect(
          mb.calls[0].queryParameters['query'],
          isNot(contains('Official')),
        );
        expect(mb.calls[1].path, '/ws/2/recording/$_rec');
        expect(mb.calls[1].queryParameters['inc'], contains('work-level-rels'));
        expect(mb.calls[2].path, '/ws/2/release/$_release');
      },
    );

    test('another artist, another title or a far duration: nothing', () async {
      for (final hit in [
        _hit(artist: 'Someone Else'),
        _hit(title: 'Sakura Night (Live)'),
        _hit(length: 260000),
        _hit(length: null),
      ]) {
        final mb = _mb(
          search: {
            'recordings': [hit],
          },
        );
        final result = await _client(
          mb.client,
        ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
        expect(result.status, CreditsStatus.notFound, reason: '$hit');
        expect(mb.calls, hasLength(1));
      }
    });

    test('the first hit that matches wins, the rest are skipped', () async {
      final mb = _mb(
        search: {
          'recordings': [_hit(id: _other, length: 320000), _hit()],
        },
      );
      await _client(
        mb.client,
      ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 199);
      expect(mb.calls[1].path, '/ws/2/recording/$_rec');
    });

    test('no duration known: only a near-certain hit', () async {
      final unsure = _mb(
        search: {
          'recordings': [_hit(score: 90)],
        },
      );
      expect(
        (await _client(
          unsure.client,
        ).find(title: 'Sakura Night', artist: 'Hikari Ensemble')).status,
        CreditsStatus.notFound,
      );
      final sure = _mb(
        search: {
          'recordings': [_hit()],
        },
      );
      expect(
        (await _client(
          sure.client,
        ).find(title: 'Sakura Night', artist: 'Hikari Ensemble')).status,
        CreditsStatus.found,
      );
    });

    test('bad data never crashes', () async {
      for (final search in <Object?>[
        'text',
        [1, 2],
        {'recordings': 'x'},
        {
          'recordings': [
            1,
            {'id': 'not-an-id', 'title': 'Sakura Night'},
            {'id': _rec, 'title': 3},
            {'id': _rec, 'title': 'Sakura Night', 'artist-credit': 'x'},
          ],
        },
      ]) {
        final mb = _mb(search: search);
        final result = await _client(
          mb.client,
        ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
        expect(result.status, CreditsStatus.notFound);
      }
      // A recording lookup with odd relations still gives what is valid.
      final mb = _mb(
        search: {
          'recordings': [_hit()],
        },
        lookup: {
          'id': _rec,
          'first-release-date': 'yesterday',
          'relations': [
            1,
            {'type': 'producer', 'target-type': 'artist'},
            _rel('producer', '\u202Eevil\u0000 name'),
            _rel('producer', 'x' * 500),
          ],
        },
        release: {'label-info': 'x'},
      );
      final result = await _client(
        mb.client,
      ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
      expect(result.status, CreditsStatus.found);
      // The album's release (the search hit's), not the remix single's.
      expect(result.credits!.releaseDate, '2017-05-17');
      expect(result.credits!.producers.first.name, 'evil name');
      expect(result.credits!.producers.last.name.length, creditsMaxName);
      expect(result.credits!.label, isNull);
    });

    test('503 / 429 (slow down) and timeouts: unavailable', () async {
      for (final status in [503, 429, 500]) {
        final mb = _mb(status: status);
        final result = await _client(
          mb.client,
        ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
        expect(result.status, CreditsStatus.unavailable);
        expect(mb.calls, hasLength(1), reason: 'no retry storm');
      }
      final slow = MusicBrainzCredits(
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return http.Response('{}', 200);
        }),
        limiter: PoliteRateLimiter(Duration.zero),
        timeout: const Duration(milliseconds: 20),
      );
      expect(
        (await slow.find(
          title: 'Sakura Night',
          artist: 'Hikari Ensemble',
        )).status,
        CreditsStatus.unavailable,
      );
    });

    test('a huge answer is refused', () async {
      final client = MockClient(
        (_) async => http.Response.bytes(
          List.filled(MusicBrainzCredits.maxBytes + 1, 32),
          200,
        ),
      );
      final result = await _client(
        client,
      ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
      expect(result.status, CreditsStatus.unavailable);
    });

    test('the label request failing keeps the rest', () async {
      var n = 0;
      final client = MockClient((request) async {
        n++;
        final path = request.url.path;
        if (path.startsWith('/ws/2/release/')) {
          return http.Response('busy', 503);
        }
        if (path == '/ws/2/recording') {
          return http.Response(
            jsonEncode({
              'recordings': [_hit()],
            }),
            200,
          );
        }
        return http.Response(jsonEncode(_lookup), 200);
      });
      final result = await _client(
        client,
      ).find(title: 'Sakura Night', artist: 'Hikari Ensemble', duration: 200);
      expect(n, 3);
      expect(result.status, CreditsStatus.found);
      expect(result.credits!.label, isNull);
      expect(result.credits!.writers, isNotEmpty);
    });

    test('the rate limiter spaces requests by a second', () async {
      final times = <DateTime>[];
      final client = MusicBrainzCredits(
        client: MockClient((request) async {
          times.add(DateTime.now());
          if (request.url.path == '/ws/2/recording') {
            return http.Response(
              jsonEncode({
                'recordings': [_hit()],
              }),
              200,
            );
          }
          return http.Response(jsonEncode(_lookup), 200);
        }),
      );
      await client.find(title: 'Sakura Night', artist: 'Hikari Ensemble');
      expect(times.length, 3);
      for (var i = 1; i < times.length; i++) {
        expect(
          times[i].difference(times[i - 1]),
          greaterThanOrEqualTo(const Duration(milliseconds: 1000)),
        );
      }
    }, timeout: const Timeout(Duration(seconds: 20)));
  });

  group('service and cache', () {
    const query = CreditsQuery(
      title: 'Sakura Night',
      artist: 'Hikari Ensemble',
      duration: 200,
      album: 'Paper Lanterns',
    );

    test('found credits are cached; offline reads the cache', () async {
      final mb = _mb(
        search: {
          'recordings': [_hit()],
        },
      );
      final store = MemoryCreditsStore();
      var now = DateTime(2026, 12, 10);
      final service = OndeaCredits(
        musicBrainz: _client(mb.client),
        store: store,
        now: () => now,
      );
      expect((await service.load(query)).status, CreditsStatus.found);
      expect(mb.calls, hasLength(3));
      final again = await service.load(query, online: false);
      expect(again.status, CreditsStatus.found);
      expect(again.credits!.label, 'Lantern Records');
      expect(mb.calls, hasLength(3));
      // A month later it is asked again.
      now = now.add(const Duration(days: 31));
      await service.load(query);
      expect(mb.calls, hasLength(6));
    });

    test('a miss is remembered for a shorter time', () async {
      final mb = _mb();
      var now = DateTime(2026, 12, 10);
      final service = OndeaCredits(
        musicBrainz: _client(mb.client),
        store: MemoryCreditsStore(),
        now: () => now,
      );
      expect((await service.load(query)).status, CreditsStatus.notFound);
      expect((await service.load(query)).status, CreditsStatus.notFound);
      expect(mb.calls, hasLength(1));
      now = now.add(const Duration(days: 4));
      await service.load(query);
      expect(mb.calls, hasLength(2));
    });

    test(
      'unavailable is not cached; offline without cache asks nothing',
      () async {
        final mb = _mb(status: 503);
        final store = MemoryCreditsStore();
        final service = OndeaCredits(
          musicBrainz: _client(mb.client),
          store: store,
        );
        expect((await service.load(query)).status, CreditsStatus.unavailable);
        expect(store.values, isEmpty);
        final offline = _mb();
        final service2 = OndeaCredits(
          musicBrainz: _client(offline.client),
          store: MemoryCreditsStore(),
        );
        expect(
          (await service2.load(query, online: false)).status,
          CreditsStatus.unavailable,
        );
        expect(offline.calls, isEmpty);
      },
    );

    test('a phone file: its tags first, no network', () async {
      final mb = _mb();
      final service = OndeaCredits(
        musicBrainz: _client(mb.client),
        store: MemoryCreditsStore(),
        readTags: (path) => const SongCredits(
          writers: [
            CreditPerson('Yuki Tanaka', [CreditRole.composer]),
          ],
          source: 'tags',
        ),
      );
      final result = await service.load(
        CreditsQuery.fromSong({
          'title': 'Sakura Night',
          'artist': 'Hikari Ensemble',
          'isLocal': true,
          'audioPath': '/music/sakura.mp3',
          'album': 'null',
          'duration': 200,
        }),
      );
      expect(result.status, CreditsStatus.found);
      expect(result.credits!.source, 'tags');
      expect(result.credits!.album, isNull);
      expect(result.credits!.artists, ['Hikari Ensemble']);
      expect(mb.calls, isEmpty);
    });

    test('the Hive store keeps credits and misses in the cache box', () async {
      final store = HiveCreditsStore();
      final key = OndeaCredits.keyFor(query);
      expect(key, startsWith('breezeCredits_'));
      expect(key.length, lessThan(255));
      final at = DateTime(2026, 12, 10);
      await store.write(
        key,
        const SongCredits(
          producers: [
            CreditPerson('Mika Sato', [CreditRole.producer]),
          ],
          releaseDate: '2017',
        ),
        at,
      );
      final read = store.read(key)!;
      expect(read.at, at);
      expect(read.credits!.producers.single.name, 'Mika Sato');
      expect(Hive.box('cache').get('${key}_date'), at);
      await store.write('${key}x', null, at);
      expect(store.read('${key}x')!.credits, isNull);
      await Hive.box('cache').put('${key}y', 'not json');
      await Hive.box('cache').put('${key}y_date', at);
      expect(store.read('${key}y'), isNull);
    });

    test('same song, slightly other duration: the same key', () {
      expect(
        OndeaCredits.keyFor(query),
        OndeaCredits.keyFor(
          const CreditsQuery(
            title: 'Sakura Night (Official Audio)',
            artist: 'Hikari Ensemble',
            duration: 201,
          ),
        ),
      );
    });
  });

  group('formats', () {
    test('dates and durations', () {
      expect(formatCreditsDate('2017-05-17', 'fr'), '17 mai 2017');
      expect(formatCreditsDate('2017-05', 'fr'), 'mai 2017');
      expect(formatCreditsDate('2017', 'fr'), '2017');
      expect(formatCreditsDate('2017-05-17', 'en'), 'May 17, 2017');
      expect(formatCreditsDuration(200), '3:20');
      expect(formatCreditsDuration(3725), '1:02:05');
      expect(creditsDate('2017-5-1'), isNull);
      expect(creditsDate('1200'), isNull);
    });
  });

  group('the menus', () {
    test('« Crédits » is offered for songs and phone files, not radios', () {
      final song = {'ytid': 'dQw4w9WgXcQ', 'title': 'A', 'artist': 'B'};
      expect(
        ondeaSongMenuValues(song, offline: false, downloaded: false),
        contains(OndeaSongAction.credits),
      );
      expect(
        ondeaSongMenuValues(
          {...song, 'isLocal': true},
          offline: true,
          downloaded: false,
        ),
        contains(OndeaSongAction.credits),
      );
      expect(
        ondeaSongMenuValues(
          {...song, 'isLive': true},
          offline: false,
          downloaded: false,
        ),
        isNot(contains(OndeaSongAction.credits)),
      );
    });
  });

  group('the sheet', () {
    const song = {
      'ytid': 'dQw4w9WgXcQ',
      'title': 'Sakura Night',
      'artist': 'Hikari Ensemble',
      'duration': 200,
    };

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('in French, names tap to search (text ${scale * 100} %)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 780) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final mb = _mb(
          search: {
            'recordings': [_hit()],
          },
        );
        final searched = <String>[];
        await tester.pumpWidget(
          _app(
            MediaQuery.withClampedTextScaling(
              minScaleFactor: scale,
              maxScaleFactor: scale,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: OndeaCreditsView(
                    song: song,
                    service: OndeaCredits(
                      musicBrainz: _client(mb.client),
                      store: MemoryCreditsStore(),
                    ),
                    onSearch: searched.add,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('Recherche des crédits…'), findsOneWidget);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Crédits'), findsOneWidget);
        expect(find.text('Écrit par'), findsOneWidget);
        expect(find.text('Produit par'), findsOneWidget);
        expect(find.text('Musiciens'), findsOneWidget);
        expect(find.text('Compositeur, Auteur-compositeur'), findsOneWidget);
        expect(find.text('Guitare, Basse'), findsOneWidget);
        expect(find.text('17 mai 2017'), findsOneWidget);
        expect(find.text('Lantern Records'), findsOneWidget);
        expect(find.text('3:20'), findsOneWidget);
        expect(find.text('Source : MusicBrainz'), findsOneWidget);
        await tester.ensureVisible(find.text('Yuki Tanaka'));
        await tester.tap(find.text('Yuki Tanaka'));
        expect(searched, ['Yuki Tanaka']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('« Crédits introuvables », calmly, with the song\'s own info', (
      tester,
    ) async {
      final mb = _mb();
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: OndeaCreditsView(
              song: {...song, 'album': 'Paper Lanterns'},
              service: OndeaCredits(
                musicBrainz: _client(mb.client),
                store: MemoryCreditsStore(),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Crédits introuvables'), findsOneWidget);
      expect(find.text('Paper Lanterns'), findsOneWidget);
      expect(find.text('Réessayer'), findsNothing);
    });

    testWidgets('unavailable: « Réessayer » asks again', (tester) async {
      var status = 503;
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (status != 200) return http.Response('busy', status);
        return http.Response(jsonEncode({'recordings': []}), 200);
      });
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: OndeaCreditsView(
              song: song,
              service: OndeaCredits(
                musicBrainz: _client(client),
                store: MemoryCreditsStore(),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Les crédits sont injoignables pour le moment.'),
        findsOneWidget,
      );
      status = 200;
      await tester.tap(find.text('Réessayer'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(
        find.text('Aucun crédit ne correspond assez à ce titre.'),
        findsOneWidget,
      );
    });
  });

  group('« À propos et aide », one page', () {
    tearDown(() {
      OngakuAboutLinkRow.debugOpen = null;
      ondeaSettingsSelection.value = null;
    });

    /// The page at 344 dp (a small phone, the Fold's cover screen) with the
    /// text at [scale]; tall enough that every part is laid out.
    Future<void> pumpAbout(
      WidgetTester tester, {
      double scale = 1.3,
      Locale locale = const Locale('fr'),
    }) async {
      tester.view.physicalSize = const Size(344, 3000) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: const SettingsPage(section: 'about'),
          ),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final scale in [1.0, 1.3]) {
      testWidgets('in French at 344 dp, text ${scale * 100} %: no overflow', (
        tester,
      ) async {
        await pumpAbout(tester, scale: scale);
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(
            of: find.byType(OngakuLargeTitle),
            matching: find.text('À propos et aide'),
          ),
          findsOneWidget,
        );
        // No « À propos » row opening another page.
        expect(find.text('À propos'), findsNothing);
        expect(find.text('v$ongakuVersion'), findsOneWidget);
        expect(
          find.text('Une app de musique légère, sans pub ni compte.'),
          findsOneWidget,
        );
        const fork =
            'Breeze est un fork de Musify 10.7.2, de Valeri Gokadze, '
            'sous licence GPL-3.0.';
        final order = [
          'Une app de musique légère, sans pub ni compte.',
          'MISES À JOUR',
          'Quoi de neuf',
          'AIDE',
          'Code source',
          'Toutes les versions',
          'Signaler un problème',
          'Licences',
          'CRÉDITS',
          'Orikami',
          fork,
          'Valeri Gokadze',
          'SOUTENIR LE PROJET',
        ];
        for (final text in order) {
          expect(find.text(text), findsWidgets, reason: text);
        }
        expect(find.textContaining('Exporter les journaux'), findsOneWidget);
        expect(find.text('Créateur de Breeze'), findsWidgets);
        // Top to bottom, in that order.
        final ys = [
          for (final text in order) tester.getTopLeft(find.text(text).first).dy,
        ];
        for (var i = 1; i < ys.length; i++) {
          expect(ys[i] > ys[i - 1], isTrue, reason: order[i]);
        }
        final logs = tester
            .getTopLeft(find.textContaining('Exporter les journaux'))
            .dy;
        expect(
          logs > tester.getTopLeft(find.text('Signaler un problème')).dy &&
              logs < tester.getTopLeft(find.text('Licences')).dy,
          isTrue,
        );
        // Nothing from before the app was public.
        expect(
          find.textContaining(RegExp('bient[ôo]t', caseSensitive: false)),
          findsNothing,
        );
        expect(find.textContaining('Anciennement'), findsNothing);
        expect(find.textContaining('ORIKAMI'), findsNothing);
      });
    }

    testWidgets('offline: no sponsor section', (tester) async {
      offlineMode.value = true;
      addTearDown(() => offlineMode.value = false);
      await pumpAbout(tester, scale: 1);
      expect(find.text('SOUTENIR LE PROJET'), findsNothing);
      expect(find.text('Valeri Gokadze'), findsOneWidget);
    });

    testWidgets('Musify\'s author: « Site web » in French', (tester) async {
      await pumpAbout(tester, scale: 1);
      expect(find.byTooltip('Site web'), findsOneWidget);
      expect(find.byTooltip('Website'), findsNothing);
    });

    testWidgets('in English too', (tester) async {
      await pumpAbout(tester, scale: 1, locale: const Locale('en'));
      expect(tester.takeException(), isNull);
      for (final text in [
        'About and help',
        'A light music app. No ads, no account.',
        'UPDATES',
        "What's new",
        'HELP',
        'Source code',
        'All versions',
        'Report a problem',
        'CREDITS',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Breeze creator'), findsWidgets);
    });

    testWidgets('the links open the public repository', (tester) async {
      final opened = <Uri>[];
      OngakuAboutLinkRow.debugOpen = opened.add;
      await pumpAbout(tester, scale: 1);
      for (final row in [
        'Code source',
        'Toutes les versions',
        'Signaler un problème',
      ]) {
        await tester.tap(find.text(row));
      }
      expect(opened.map((u) => '$u'), [
        'https://github.com/orikami-dev/breeze',
        'https://github.com/orikami-dev/breeze/releases',
        'https://github.com/orikami-dev/breeze/issues/new/choose',
      ]);
      expect(ongakuRepoUrl, 'https://github.com/orikami-dev/breeze');
      expect(ongakuAuthorUrl, 'https://github.com/orikami-dev');
    });

    testWidgets('« Quoi de neuf » opens this version\'s notes', (tester) async {
      await pumpAbout(tester, scale: 1);
      await tester.tap(find.text('Quoi de neuf'));
      await tester.pumpAndSettle();
      expect(find.byType(BreezeWhatsNew), findsOneWidget);
      expect(find.text('Quoi de neuf dans la $ongakuVersion'), findsOneWidget);
      expect(breezeBundledNotesVersion, ongakuVersion);
      await tester.tap(find.byKey(const ValueKey('breeze-whats-new-ok')));
      await tester.pumpAndSettle();
      expect(find.byType(BreezeWhatsNew), findsNothing);
    });

    testWidgets('the old About page is this page', (tester) async {
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const AboutPage()));
      await tester.pumpAndSettle();
      expect(find.text('À propos et aide'), findsOneWidget);
      expect(find.text('v$ongakuVersion'), findsOneWidget);
    });

    Future<void> search(WidgetTester tester, String words) async {
      await tester.enterText(find.byType(TextField), words);
      await tester.pumpAndSettle();
    }

    for (final words in [
      'À propos',
      'GitHub',
      'version',
      'licences',
      'journaux',
      'Orikami',
      'Musify',
    ]) {
      testWidgets('the search finds the page with « $words »', (tester) async {
        tester.view.physicalSize = const Size(400, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_app(const SettingsPage()));
        await tester.pumpAndSettle();
        await search(tester, words);
        // The hit « Breeze » opens « À propos et aide ».
        final hit = find.byKey(const ValueKey('aboutPage'));
        expect(hit, findsOneWidget);
        expect(find.text('Version $ongakuVersion'), findsOneWidget);
        await tester.tap(hit);
        await tester.pumpAndSettle();
        expect(find.byType(OngakuAboutHeader), findsOneWidget);
        expect(find.byType(OngakuAboutCredits), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(OngakuLargeTitle).last,
            matching: find.text('À propos et aide'),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('two panes: the page on the right, the search cleared', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const SettingsPage()));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-category-about')),
      );
      await tester.pumpAndSettle();
      final right = find.byKey(const ValueKey('ondea-settings-pane-rows'));
      Finder inRight(Finder finder) =>
          find.descendant(of: right, matching: finder);
      expect(inRight(find.byType(OngakuAboutHeader)), findsOneWidget);
      expect(inRight(find.text('Quoi de neuf')), findsOneWidget);
      expect(inRight(find.byType(OngakuAboutCredits)), findsOneWidget);
      expect(tester.takeException(), isNull);

      // From another category, a search for Orikami comes back here.
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-category-sound')),
      );
      await tester.pumpAndSettle();
      expect(inRight(find.byType(OngakuAboutHeader)), findsNothing);
      await search(tester, 'orikami');
      await tester.tap(inRight(find.byKey(const ValueKey('aboutPage'))));
      await tester.pumpAndSettle();
      expect(inRight(find.byType(OngakuAboutHeader)), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('« Soutenir le projet »: no « bientôt » card', (tester) async {
      await tester.pumpWidget(_app(const Scaffold(body: OngakuSponsorCards())));
      expect(find.textContaining('bientôt'), findsNothing);
      expect(find.text('Valeri Gokadze'), findsOneWidget);
      // Orikami's card waits for a real page.
      expect(
        find.text('Orikami'),
        ongakuSponsorUrl == null ? findsNothing : findsOneWidget,
      );
    });
  });
}
