import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/ensemble_page.dart';
import 'package:musify/ongaku/ensemble/ensemble_widgets.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/reseau/net_guards.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/playlists_manager.dart';

import 'fake_player.dart';

void main() {
  late Directory dir;
  final watch = Stopwatch()..start();

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_ensemble_page');
    Hive.init(dir.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    BreezeEnsemble.instance
      ..player = FakePlayer(() => watch.elapsedMilliseconds)
      ..addressLookup = () async => '192.168.1.20';
  });

  tearDownAll(() async {
    await BreezeEnsemble.instance.leave();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Future<void> show(
    WidgetTester tester, {
    required double text,
    required Size size,
    bool scroll = true,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    await tester.pumpWidget(
      MaterialApp(
        theme: getOngakuTheme(getOngakuColorScheme(null, null)),
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: const BreezeEnsemblePage(scan: false),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // The whole page, one screen at a time.
    for (var i = 0; i < (scroll ? 8 : 0); i++) {
      final scrollable = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      if (position.pixels >= position.maxScrollExtent) break;
      await tester.drag(scrollable, Offset(0, -size.height * 0.6));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<List<String>> pump(
    WidgetTester tester, {
    double text = 1.3,
    Size size = const Size(344, 740),
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final problems = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) =>
        problems.add(details.exceptionAsString().split('\n').first);
    try {
      await show(tester, text: text, size: size);
    } finally {
      FlutterError.onError = previous;
    }
    return problems;
  }

  /// The whole page at once on a tall screen, to read it.
  Future<void> top(WidgetTester tester) =>
      show(tester, text: 1, size: const Size(344, 2600), scroll: false);

  testWidgets('no session: French, 344 dp, 130 % and 200 % text', (
    tester,
  ) async {
    for (final text in [1.3, 2.0]) {
      final problems = await pump(tester, text: text);
      expect(problems, isEmpty, reason: '$text: $problems');
    }
    await top(tester);
    expect(find.text('Ensemble'), findsWidgets);
    expect(find.text('Écouter ensemble'), findsOneWidget);
    expect(find.text('Lancer une session'), findsOneWidget);
    expect(find.text('À PROXIMITÉ'), findsOneWidget);
  });

  testWidgets('hosting: QR code, guests, Party Mode and its queue', (
    tester,
  ) async {
    await tester.runAsync(() async {
      expect(await BreezeEnsemble.instance.startHosting(), isNull);
    });
    final session = BreezeEnsemble.instance.hostSession!;
    expect(session.link.value.toString(), startsWith('http://192.168.1.20:'));
    // Breeze 3.1: the key is in the QR code (after #, never sent by a
    // browser), not in the page's « Ouvrir dans Breeze » link nor in the
    // address shown under the code.
    final key = session.host.key;
    expect(session.link.value!.fragment, 'k=$key');
    expect(session.web.appLink!(), isNot(contains(key)));
    expect(session.web.appLink!(), contains('h=192.168.1.20'));
    for (final text in [1.3, 2.0]) {
      final problems = await pump(tester, text: text);
      expect(problems, isEmpty, reason: '$text: $problems');
    }
    await top(tester);
    expect(find.byType(EnsembleQrCode), findsOneWidget);
    expect(
      tester.widget<EnsembleQrCode>(find.byType(EnsembleQrCode)).data,
      endsWith('#k=$key'),
    );
    expect(find.textContaining(key), findsNothing);
    expect(find.text('Votre session'), findsOneWidget);
    expect(find.text('Personne pour l\'instant.'), findsOneWidget);

    session.setParty(true);
    session.party.add(
      const EnsembleSong(id: 'dQw4w9WgXcQ', title: 'Chanson de Léa'),
      client: '192.168.1.30',
      by: 'Léa',
    );
    final problems = await pump(tester, text: 2);
    expect(problems, isEmpty, reason: '$problems');
    await top(tester);
    expect(find.text('Chanson de Léa'), findsOneWidget);
    expect(find.text('Ajouté par Léa'), findsOneWidget);
    expect(find.text('Suspendre les ajouts'), findsOneWidget);
    // Breeze 3.1: the page friends open is plain HTTP.
    expect(find.text('À utiliser sur un Wi-Fi de confiance.'), findsOneWidget);

    await tester.runAsync(BreezeEnsemble.instance.stopHosting);
    await tester.pump(const Duration(milliseconds: 300));
    expect(BreezeEnsemble.instance.role.value, EnsembleRole.none);
  });

  testWidgets('guest: in sync, nothing recorded, calm ending', (tester) async {
    final host = EnsembleHost(hostName: 'Fold', allowLoopback: true);
    await tester.runAsync(() async {
      await host.start();
      host.broadcast(
        const StateMessage(
          seq: 1,
          song: EnsembleSong(id: 'dQw4w9WgXcQ', title: 'Ensemble'),
          playing: true,
          positionMs: 1000,
          atUs: 0,
        ),
      );
      await BreezeEnsemble.instance.join(
        EnsembleJoinTarget(host: '127.0.0.1', port: host.port!, key: host.key),
      );
      final guest = BreezeEnsemble.instance.guestSession!;
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (guest.state.value.phase != GuestPhase.live &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(OndeaGuestMode.borrowed.value, isTrue);
    expect(OndeaGuestMode.isGuest, isTrue);
    expect(OndeaGuestMode.active.value, isFalse);
    for (final text in [1.3, 2.0]) {
      final problems = await pump(tester, text: text);
      expect(problems, isEmpty, reason: '$text: $problems');
    }
    await top(tester);
    expect(find.text('Avec Fold'), findsOneWidget);
    expect(find.text('Synchronisé'), findsOneWidget);

    // The host ends the session: the guest says so and records again.
    await tester.runAsync(() async {
      await host.stop();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (BreezeEnsemble.instance.role.value != EnsembleRole.none &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(OndeaGuestMode.borrowed.value, isFalse);
    expect(BreezeEnsemble.instance.lastEnding.value, GuestEnding.hostEnded);
    await top(tester);
    expect(find.text('L\'hôte a terminé la session.'), findsOneWidget);
  });

  testWidgets('the options sheet, French, 200 % text', (tester) async {
    await pump(tester, text: 2);
    await top(tester);
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Les invités pilotent'), findsOneWidget);
    expect(find.text('Ajouts par personne'), findsOneWidget);
    expect(find.text('Décalage du son'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('shared playlists: live adds without duplicates, link marked', () {
    userCustomPlaylists.value = [
      {
        'ytid': 'customId-1-2',
        'title': 'Soirée',
        'source': 'user-created',
        'list': <dynamic>[
          {'ytid': 'aaaaaaaaaaa', 'title': 'A'},
          {'ytid': 'local:/music/b.mp3', 'title': 'B'},
        ],
      },
    ];
    const song = EnsembleSong(id: 'dQw4w9WgXcQ', title: 'Ensemble');
    // Not shared yet: guests cannot add.
    expect(CollabStore.add('customId-1-2', song), isFalse);
    CollabStore.setCollab('customId-1-2', true);
    expect(CollabStore.summaries().single.count, 2);
    expect(CollabStore.add('customId-1-2', song), isTrue);
    expect(CollabStore.add('customId-1-2', song), isFalse);
    expect(
      CollabStore.add(
        'customId-1-2',
        const EnsembleSong(id: 'local:/x.mp3', title: 'x'),
      ),
      isFalse,
    );
    expect(CollabStore.summaries().single.count, 3);
    final link = Uri.parse(
      CollabStore.shareLink(CollabStore.playlists().single),
    );
    expect(link.scheme, 'musify');
    expect(link.queryParameters['collab'], '1');
    final shared = ondeaSafeSharedPlaylist(
      jsonDecode(utf8.decode(base64Url.decode(link.pathSegments[1]))),
    )!;
    // Phone files are not shared.
    expect(shared['list'], ['aaaaaaaaaaa', 'dQw4w9WgXcQ']);
    CollabStore.setCollab('customId-1-2', false);
    expect(CollabStore.summaries(), isEmpty);
  });
}
