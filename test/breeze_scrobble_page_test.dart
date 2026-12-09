import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/scrobble_strings.dart';
import 'package:musify/ongaku/scrobble/lastfm_client.dart';
import 'package:musify/ongaku/scrobble/listenbrainz_client.dart';
import 'package:musify/ongaku/scrobble/scrobble_binding.dart';
import 'package:musify/ongaku/scrobble/scrobble_page.dart';
import 'package:musify/ongaku/scrobble/scrobble_queue.dart';
import 'package:musify/ongaku/scrobble/scrobble_service.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

Widget _app(Widget home, {String language = 'fr'}) => MaterialApp(
  locale: Locale(language),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

const _goodToken = '6f1b9c0a-1234-4cde-8f00-abcdefabcdef';

http.Client _listenBrainzServer() => MockClient((request) async {
  if (request.url.path == '/1/validate-token') {
    final valid = request.headers['Authorization'] == 'Token $_goodToken';
    return http.Response(
      valid
          ? '{"code":200,"valid":true,"user_name":"orikami_lb"}'
          : '{"code":200,"valid":false}',
      200,
    );
  }
  throw http.ClientException('offline');
});

const _apiKey = '0123456789abcdef0123456789abcdef';
const _secret = 'fedcba9876543210fedcba9876543210';

/// Last.fm: checks the API key (10) and the signature made with its
/// secret (13), then the password.
http.Client _lastFmServer() => MockClient((request) async {
  final body = request.bodyFields;
  if (body['api_key'] != _apiKey) {
    return http.Response('{"error":10,"message":"Invalid API key"}', 403);
  }
  final signed = {...body}
    ..remove('api_sig')
    ..remove('format');
  if (body['api_sig'] != lastFmSignature(signed, _secret)) {
    return http.Response('{"error":13,"message":"Invalid signature"}', 403);
  }
  if (body['method'] == 'auth.getToken') {
    return http.Response('{"token":"cf45fe5a3e3cebe1"}', 200);
  }
  if (body['password'] != 'right') {
    return http.Response('{"error":4,"message":"Authentication Failed"}', 403);
  }
  return http.Response(
    '{"session":{"name":"orikami_fm","key":"abcdef0123456789abcdef0123456789"}}',
    200,
  );
});

/// [lastFm]: the user already saved their own Last.fm keys.
OndeaScrobbler _scrobbler({bool lastFm = false, MemoryScrobbleStore? store}) {
  final memory = store ?? MemoryScrobbleStore();
  if (lastFm) {
    memory.values[OndeaScrobbler.accountsKey] = {
      'lfmApiKey': _apiKey,
      'lfmSecret': _secret,
    };
  }
  return OndeaScrobbler(
    store: memory,
    listenBrainz: ListenBrainzClient(client: _listenBrainzServer()),
    lastFmHttp: _lastFmServer(),
    wait: (_) async {},
  );
}

Finder _inDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

void main() {
  final s = ScrobbleStrings.forLanguage('fr');

  testWidgets('without Last.fm keys: ListenBrainz connects, Last.fm asks '
      'for keys', (tester) async {
    tester.view.physicalSize = const Size(390, 1400) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scrobbler = _scrobbler();
    addTearDown(scrobbler.dispose);

    await tester.pumpWidget(_app(OndeaScrobblePage(scrobbler: scrobbler)));
    await tester.pump();

    expect(find.text('Scrobbling'), findsOneWidget);
    expect(find.text('ListenBrainz'), findsOneWidget);
    expect(find.text('Last.fm'), findsOneWidget);
    expect(find.text(s.keysHint), findsOneWidget);
    expect(find.byKey(const ValueKey('scrobbleKeysEditor')), findsOneWidget);
    expect(find.text(s.lastFmHint), findsNothing);
    expect(find.text(s.listenBrainzHint), findsOneWidget);
    expect(find.text(s.pause), findsOneWidget);
    expect(find.text(s.pending), findsOneWidget);
    expect(find.text(s.rule), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scrobblePending'))).data,
      '0',
    );

    // A wrong token: the dialog says so and stays.
    await tester.tap(find.text(s.listenBrainzHint));
    await tester.pumpAndSettle();
    expect(find.text(s.tokenLabel), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('scrobbleToken')),
      'aaaaaaaa-0000-0000-0000-000000000000',
    );
    await tester.tap(_inDialog(find.text(s.connect)));
    await tester.pumpAndSettle();
    expect(find.text(s.tokenRefused), findsOneWidget);

    // The right one: connected, the user name shows.
    await tester.enterText(
      find.byKey(const ValueKey('scrobbleToken')),
      _goodToken,
    );
    await tester.tap(_inDialog(find.text(s.connect)));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(s.connectedAs('orikami_lb')), findsOneWidget);
    expect(scrobbler.listenBrainzUser.value, 'orikami_lb');

    // A listen waits (offline): the count shows it.
    await tester.runAsync(
      () => scrobbler.scrobble(
        const ScrobbleTrack(
          artist: 'A',
          title: 'T',
          startedAt: 1765224000,
          duration: 200,
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scrobblePending'))).data,
      '1',
    );
    expect(find.text(s.pendingDescription), findsOneWidget);

    // Pause.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(scrobbler.paused.value, isTrue);

    // Disconnect, confirmed: account and waiting listens gone.
    await tester.tap(find.text(s.disconnect));
    await tester.pumpAndSettle();
    expect(find.text(s.disconnectQuestion('ListenBrainz')), findsOneWidget);
    expect(find.text(s.disconnectBody), findsOneWidget);
    await tester.tap(_inDialog(find.text(s.disconnect)));
    await tester.pumpAndSettle();
    expect(scrobbler.listenBrainzUser.value, isNull);
    expect(find.text(s.listenBrainzHint), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('scrobblePending'))).data,
      '0',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with keys: Last.fm signs in with name and password', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = MemoryScrobbleStore();
    final scrobbler = _scrobbler(lastFm: true, store: store);
    addTearDown(scrobbler.dispose);

    await tester.pumpWidget(_app(OndeaScrobblePage(scrobbler: scrobbler)));
    await tester.pump();
    expect(find.text('Last.fm'), findsOneWidget);

    await tester.tap(find.text(s.lastFmHint));
    await tester.pumpAndSettle();
    expect(find.text(s.passwordNote), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('scrobbleUser')),
      'orikami_fm',
    );
    await tester.enterText(
      find.byKey(const ValueKey('scrobblePassword')),
      'wrong',
    );
    await tester.tap(_inDialog(find.text(s.connect)));
    await tester.pumpAndSettle();
    expect(find.text(s.loginRefused), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('scrobblePassword')),
      'right',
    );
    await tester.tap(_inDialog(find.text(s.connect)));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(s.connectedAs('orikami_fm')), findsOneWidget);
    expect(store.values.toString(), isNot(contains('right')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Last.fm keys: format, refused, saved masked, sign-in, '
      'Modifier and Supprimer', (tester) async {
    tester.view.physicalSize = const Size(390, 1800) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = MemoryScrobbleStore();
    final scrobbler = _scrobbler(store: store);
    addTearDown(scrobbler.dispose);
    await tester.pumpWidget(_app(OndeaScrobblePage(scrobbler: scrobbler)));
    await tester.pump();

    final key = find.byKey(const ValueKey('ondea-key-lastfm-key'));
    final secret = find.byKey(const ValueKey('ondea-key-lastfm-secret'));
    final test = find.byKey(const ValueKey('ondea-key-test'));
    final save = find.byKey(const ValueKey('ondea-key-save'));
    expect(find.text(s.apiKey), findsOneWidget);
    expect(find.text(s.secret), findsOneWidget);
    expect(find.text(s.keysLink), findsOneWidget);
    // The secret is typed hidden.
    expect(tester.widget<TextField>(secret).obscureText, isTrue);

    Future<void> run(Finder button) async {
      await tester.runAsync(() async {
        await tester.tap(button);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    }

    await tester.enterText(key, 'abc');
    await tester.enterText(secret, _secret);
    await run(test);
    expect(find.text(s.keysFormat), findsOneWidget);

    await tester.enterText(key, _apiKey);
    await tester.enterText(secret, 'ffffffffffffffffffffffffffffffff');
    await run(save);
    expect(find.text(s.keysRefused), findsOneWidget);
    expect(scrobbler.lastFmAvailable, isFalse);

    await tester.enterText(secret, ' $_secret ');
    await run(test);
    expect(find.text(s.keysValid), findsOneWidget);
    expect(scrobbler.lastFmAvailable, isFalse);
    await run(save);

    // Saved: masked, never in full; the sign-in comes next.
    expect(find.byKey(const ValueKey('scrobbleKeysEditor')), findsNothing);
    expect(find.text('•••• cdef'), findsOneWidget);
    expect(find.textContaining(_apiKey), findsNothing);
    expect(find.textContaining(_secret), findsNothing);
    expect(find.text(s.keysEdit), findsOneWidget);
    expect(find.text(s.keysRemove), findsOneWidget);
    expect(find.text(s.lastFmHint), findsOneWidget);

    await tester.tap(find.text(s.lastFmHint));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('scrobbleUser')), 'me');
    await tester.enterText(
      find.byKey(const ValueKey('scrobblePassword')),
      'right',
    );
    await tester.runAsync(() async {
      await tester.tap(_inDialog(find.text(s.connect)));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text(s.connectedAs('orikami_fm')), findsOneWidget);
    final accounts = store.values[OndeaScrobbler.accountsKey]! as Map;
    expect(accounts['lfmApiKey'], _apiKey);
    expect(accounts['lfmSecret'], _secret);
    expect(accounts['lfmKey'], isNotNull);
    expect(store.values.toString(), isNot(contains('right')));

    // Modifier opens the editor again, Annuler closes it.
    await tester.tap(find.text(s.keysEdit));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scrobbleKeysEditor')), findsOneWidget);
    await tester.tap(find.text(s.cancel));
    await tester.pumpAndSettle();
    expect(find.text('•••• cdef'), findsOneWidget);

    // Supprimer, confirmed: keys and session gone, the editor is back.
    await tester.tap(find.text(s.keysRemove));
    await tester.pumpAndSettle();
    expect(find.text(s.keysRemoveQuestion), findsOneWidget);
    await tester.tap(_inDialog(find.text(s.keysRemove)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scrobbleKeysEditor')), findsOneWidget);
    expect(scrobbler.lastFmUser.value, isNull);
    expect(store.values.toString(), isNot(contains(_apiKey)));
    expect(store.values.toString(), isNot(contains(_secret)));
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow cover screen and English: no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 900) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scrobbler = _scrobbler(lastFm: true);
    addTearDown(scrobbler.dispose);
    await tester.pumpWidget(
      _app(OndeaScrobblePage(scrobbler: scrobbler), language: 'en'),
    );
    await tester.pump();
    expect(find.text('Scrobbling'), findsOneWidget);
    expect(find.text('Connect'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // And with the keys editor open.
    final bare = _scrobbler();
    addTearDown(bare.dispose);
    await tester.pumpWidget(
      _app(
        OndeaScrobblePage(key: const ValueKey(2), scrobbler: bare),
        language: 'en',
      ),
    );
    await tester.pump();
    expect(find.text('Create an API account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings row names the connected services', (tester) async {
    final scrobbler = _scrobbler()..load();
    addTearDown(scrobbler.dispose);
    OndeaScrobbler.instance = scrobbler;
    await tester.pumpWidget(
      _app(const Scaffold(body: Builder(builder: ondeaScrobbleSettingsEntry))),
    );
    expect(find.text(s.entryDescription), findsOneWidget);
    scrobbler.listenBrainzUser.value = 'x';
    await tester.pump();
    expect(find.text('ListenBrainz'), findsOneWidget);
    expect(ScrobbleService.values, hasLength(2));
  });

  bindingTests();
}

/// The player's events, as the audio handler sends them.
class _Player {
  final items = StreamController<MediaItem?>.broadcast();
  final states = StreamController<PlayerState>.broadcast();
  MediaItem? current;

  void song(MediaItem item) {
    current = item;
    items.add(item);
  }

  void state(bool playing, ProcessingState processing) =>
      states.add(PlayerState(playing, processing));
}

void bindingTests() {
  testWidgets('the binding scrobbles from the player events, on time', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 8, 21);
    final scrobbler = _scrobbler();
    addTearDown(scrobbler.dispose);
    await tester.runAsync(() => scrobbler.connectListenBrainz(_goodToken));
    final player = _Player();
    final binding = OndeaScrobbleBinding(
      items: player.items.stream,
      states: player.states.stream,
      currentItem: () => player.current,
      speed: () => 1,
      scrobbler: scrobbler,
      clock: () => now,
    );
    addTearDown(binding.dispose);

    Future<void> wait(Duration d) async {
      now = now.add(d);
      await tester.pump(d);
    }

    player
      ..song(
        const MediaItem(
          id: 'q1',
          title: 'Hello',
          artist: 'Adele',
          duration: Duration(seconds: 100),
          extras: {
            'ytid': 'YQHsXMglC9A',
            'ondeaRawTitle': 'Hello (Official Video)',
          },
        ),
      )
      ..state(true, ProcessingState.ready);
    await tester.pump();
    await wait(const Duration(seconds: 30));
    player.state(false, ProcessingState.ready); // paused
    await tester.pump();
    await wait(const Duration(minutes: 5));
    expect(scrobbler.queue.length, 0);
    player.state(true, ProcessingState.ready);
    await tester.pump();
    await wait(const Duration(seconds: 21));
    await tester.runAsync(scrobbler.flush);
    expect(scrobbler.queue.length, 1);
    final track = scrobbler.queue
        .waitingFor(ScrobbleService.listenBrainz, 1)
        .single
        .track;
    expect(track.title, 'Hello');
    expect(track.artist, 'Adele');

    // A radio: nothing.
    player.song(
      const MediaItem(
        id: 'radio',
        title: 'FIP',
        extras: {'ytid': 'radio-fip', 'isLive': true},
      ),
    );
    await tester.pump();
    await wait(const Duration(minutes: 10));
    expect(scrobbler.queue.length, 1);
    binding.dispose();
    await tester.pump(const Duration(minutes: 1));
  });
}
