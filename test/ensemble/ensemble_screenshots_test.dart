// Breeze 3.0 « Ensemble »: captures of the page (no session, hosting with
// Mode soirée, guest in sync) on a phone and the open Fold, dark and light,
// and of the Mode soirée web page in headless Chrome. Skipped in a normal
// `flutter test`.
//
//   flutter test test/ensemble/ensemble_screenshots_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/shots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_host.dart';
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/ensemble_page.dart';
import 'package:musify/ongaku/ensemble/party_queue.dart';
import 'package:musify/ongaku/ensemble/party_server.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

import 'fake_player.dart';

const _enabled = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/ensemble-shots',
);

const _song = EnsembleSong(
  id: 'dQw4w9WgXcQ',
  title: 'Clair de lune',
  artist: 'Claude Debussy',
  durationSec: 300,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final watch = Stopwatch()..start();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ensemble_shots');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    await _loadFonts();
    languageSetting = const Locale('fr');
    await Directory(_outDir).create(recursive: true);
    BreezeEnsemble.instance
      ..player = FakePlayer(() => watch.elapsedMilliseconds)
      ..addressLookup = () async => '192.168.1.20';
  });

  tearDownAll(() async {
    await BreezeEnsemble.instance.leave();
    await Future.any<void>([
      Hive.close(),
      Future<void>.delayed(const Duration(seconds: 2)),
    ]);
    await directory.delete(recursive: true);
  });

  Future<void> shot(
    WidgetTester tester, {
    required String name,
    required Size size,
    required ThemeMode mode,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(top: 40 * 3, bottom: 20 * 3);
    addTearDown(tester.view.reset);
    themes.themeMode = mode;
    themes.brightness = mode == ThemeMode.dark
        ? Brightness.dark
        : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        RepaintBoundary(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            locale: const Locale('fr'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const BreezeEnsemblePage(scan: false),
          ),
        ),
      );
      await _settle(tester);
      await _capture(tester, name);
      // The rest of the page, a screen lower.
      final scrollable = find.byType(Scrollable).first;
      final position = tester.state<ScrollableState>(scrollable).position;
      if (position.maxScrollExtent > 40) {
        // The list's length is an estimate until it is built: jump again.
        for (var i = 0; i < 4; i++) {
          position.jumpTo(position.maxScrollExtent);
          await _settle(tester, frames: 2);
        }
        await _capture(tester, '$name-bas');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, frames: 3);
    });
  }

  const sizes = [('phone', Size(390, 844)), ('fold', Size(673, 841))];
  const modes = [ThemeMode.dark, ThemeMode.light];

  group('Breeze 3.0 captures', () {
    testWidgets('no session', (tester) async {
      for (final (device, size) in sizes) {
        for (final mode in modes) {
          await shot(
            tester,
            name: 'ensemble-start-$device-${mode.name}',
            size: size,
            mode: mode,
          );
        }
      }
    });

    testWidgets('hosting with Mode soirée', (tester) async {
      await tester.runAsync(() async {
        expect(await BreezeEnsemble.instance.startHosting(), isNull);
      });
      final session = BreezeEnsemble.instance.hostSession!..setParty(true);
      session.party
        ..add(
          const EnsembleSong(
            id: 'aaaaaaaaaaa',
            title: 'La Javanaise',
            artist: 'Serge Gainsbourg',
          ),
          client: '192.168.1.30',
          by: 'Léa',
        )
        ..add(
          const EnsembleSong(
            id: 'bbbbbbbbbbb',
            title: 'Formidable',
            artist: 'Stromae',
          ),
          client: '192.168.1.31',
          by: 'Hugo',
        );
      for (final (device, size) in sizes) {
        for (final mode in modes) {
          await shot(
            tester,
            name: 'ensemble-host-$device-${mode.name}',
            size: size,
            mode: mode,
          );
        }
      }
      await tester.runAsync(BreezeEnsemble.instance.stopHosting);
    });

    testWidgets('guest in sync', (tester) async {
      final host = EnsembleHost(
        hostName: 'Fold de Camille',
        allowLoopback: true,
      );
      await tester.runAsync(() async {
        await host.start();
        host.broadcast(
          const StateMessage(
            seq: 1,
            song: _song,
            playing: true,
            positionMs: 42000,
            atUs: 0,
          ),
        );
        await BreezeEnsemble.instance.join(
          EnsembleJoinTarget(
            host: '127.0.0.1',
            port: host.port!,
            key: host.key,
          ),
        );
        final guest = BreezeEnsemble.instance.guestSession!;
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (guest.state.value.phase != GuestPhase.live &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      for (final (device, size) in sizes) {
        for (final mode in modes) {
          await shot(
            tester,
            name: 'ensemble-guest-$device-${mode.name}',
            size: size,
            mode: mode,
          );
        }
      }
      await tester.runAsync(() async {
        await BreezeEnsemble.instance.leave();
        await host.stop();
      });
    });

    test('the Mode soirée web page in headless Chrome', () async {
      final queue = PartyQueue()
        ..add(
          const EnsembleSong(
            id: 'aaaaaaaaaaa',
            title: 'La Javanaise',
            artist: 'Serge Gainsbourg',
          ),
          client: '192.168.1.30',
          by: 'Léa',
        );
      final server = PartyServer(
        queue: queue,
        allowLoopback: true,
        hostName: () => 'Fold de Camille',
        appLink: () => 'intent://ensemble/join#Intent;end',
        search: (q) async => const [],
        nowPlaying: () =>
            (song: _song, next: [for (final item in queue.items) item.song]),
      );
      await server.start();
      try {
        for (final (lang, width) in [('fr', 390), ('en', 390), ('fr', 673)]) {
          final profile = await Directory.systemTemp.createTemp('chrome');
          await Process.run('google-chrome', [
            '--headless=new',
            '--no-sandbox',
            '--disable-gpu',
            '--hide-scrollbars',
            '--user-data-dir=${profile.path}',
            '--lang=$lang',
            '--accept-lang=$lang',
            '--force-device-scale-factor=2',
            '--window-size=$width,844',
            '--virtual-time-budget=4000',
            '--screenshot=$_outDir/ensemble-web-$lang-$width.png',
            'http://127.0.0.1:${server.port}/s/${server.token}/',
          ]).timeout(const Duration(seconds: 40));
          await profile.delete(recursive: true);
        }
      } finally {
        await server.stop();
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }, skip: !_enabled);
}

Future<void> _settle(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_enabled) return;
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}
