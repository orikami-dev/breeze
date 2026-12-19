// Breeze 3.1 « Ensemble »: captures of what changed. The question a join
// link or a shared playlist link asks, the « Wi-Fi de confiance » line of
// the hosting screen, and the endings a guest reads when the other phone
// has Breeze 3.0 or when the QR code is out of date. Skipped in a normal
// `flutter test`.
//
//   flutter test test/ensemble/ensemble_31_screenshots_test.dart \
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
import 'package:musify/ongaku/ensemble/collab_store.dart';
import 'package:musify/ongaku/ensemble/ensemble_controller.dart';
import 'package:musify/ongaku/ensemble/ensemble_page.dart';
import 'package:musify/ongaku/ensemble/ensemble_routes.dart';
import 'package:musify/ongaku/ensemble/link_confirm.dart';
import 'package:musify/ongaku/ensemble/session_state.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

import 'fake_player.dart';

const _enabled = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/ensemble-shots',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  final watch = Stopwatch()..start();
  final navigator = GlobalKey<NavigatorState>();

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ensemble_31_shots');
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
    breezeLinkContext = () => navigator.currentContext;
    breezeLinkJoin = (_) async {};
    breezeLinkCollab = (_) async => null;
  });

  tearDownAll(() async {
    await BreezeEnsemble.instance.leave();
    await Future.any<void>([
      Hive.close(),
      Future<void>.delayed(const Duration(seconds: 2)),
    ]);
    await directory.delete(recursive: true);
  });

  Future<void> page(
    WidgetTester tester, {
    required Size size,
    required ThemeMode mode,
    double text = 1,
    String language = 'fr',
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
    await tester.pumpWidget(
      RepaintBoundary(
        child: MaterialApp(
          navigatorKey: navigator,
          debugShowCheckedModeBanner: false,
          theme: theme,
          locale: Locale(language),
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
      ),
    );
    await _settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    final no = find.byKey(const ValueKey('breeze-link-no'));
    if (no.evaluate().isNotEmpty) {
      await tester.ensureVisible(no);
      await tester.tap(no);
      await _settle(tester);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester, frames: 3);
  }

  const sizes = [
    ('cover', Size(344, 760)),
    ('phone', Size(390, 844)),
    ('fold', Size(673, 841)),
  ];
  const modes = [ThemeMode.dark, ThemeMode.light];
  final join = Uri.parse(
    'musify://ensemble/join?h=192.168.1.20&p=40000'
    '&k=KKKKKKKKKKKKKKKKKKKKKK&n=Fold%20de%20Camille',
  );
  String playlist(String title, int songs) => base64Url.encode(
    utf8.encode(
      jsonEncode({
        'title': title,
        'list': [
          for (var i = 0; i < songs; i++)
            'aaaaaaaaa${i.toString().padLeft(2, '0')}',
        ],
      }),
    ),
  );

  group('Breeze 3.1 captures', () {
    testWidgets('a join link asks first', (tester) async {
      await tester.runAsync(() async {
        for (final (device, size) in sizes) {
          for (final mode in modes) {
            await page(tester, size: size, mode: mode);
            breezeEnsembleLink(join);
            await _settle(tester);
            await _capture(tester, 'lien-rejoindre-$device-${mode.name}');
            await close(tester);
          }
        }
        // Large text on the cover screen, and English.
        await page(tester, size: sizes.first.$2, mode: ThemeMode.dark, text: 2);
        breezeEnsembleLink(join);
        await _settle(tester);
        await _capture(tester, 'lien-rejoindre-cover-200');
        await close(tester);
        await page(
          tester,
          size: sizes[1].$2,
          mode: ThemeMode.dark,
          language: 'en',
        );
        breezeEnsembleLink(join);
        await _settle(tester);
        await _capture(tester, 'lien-rejoindre-phone-en');
        await close(tester);
      });
    });

    testWidgets('a playlist link asks first', (tester) async {
      await tester.runAsync(() async {
        final link = Uri.parse(
          'musify://playlist/custom/${playlist('Été à Biarritz', 24)}?collab=1',
        );
        for (final (device, size) in sizes) {
          for (final mode in modes) {
            await page(tester, size: size, mode: mode);
            breezeEnsembleLink(link);
            await _settle(tester);
            await _capture(tester, 'lien-playlist-$device-${mode.name}');
            await close(tester);
          }
        }
        // Into a playlist already shared here, large text.
        userCustomPlaylists.value = [
          {
            'ytid': 'customId-1',
            'title': 'Été à Biarritz',
            'source': 'user-created',
            'list': <Map>[],
          },
        ];
        CollabStore.ids.value = {'customId-1'};
        await page(tester, size: sizes.first.$2, mode: ThemeMode.dark, text: 2);
        breezeEnsembleLink(link);
        await _settle(tester);
        await _capture(tester, 'lien-playlist-fusion-cover-200');
        await close(tester);
        userCustomPlaylists.value = [];
        CollabStore.ids.value = {};
      });
    });

    testWidgets('hosting: the trusted Wi-Fi line', (tester) async {
      await tester.runAsync(() async {
        expect(await BreezeEnsemble.instance.startHosting(), isNull);
        BreezeEnsemble.instance.hostSession!.setParty(true);
        for (final (device, size) in sizes) {
          for (final mode in modes) {
            await page(tester, size: size, mode: mode);
            await _capture(tester, 'hote-$device-${mode.name}');
            // Mode soirée and the line under it.
            await tester.ensureVisible(
              find.byKey(const ValueKey('ensemble-trusted')),
            );
            await _settle(tester, frames: 3);
            await _capture(tester, 'hote-wifi-$device-${mode.name}');
            await close(tester);
          }
        }
        await page(tester, size: sizes.first.$2, mode: ThemeMode.dark, text: 2);
        await tester.ensureVisible(
          find.byKey(const ValueKey('ensemble-trusted')),
        );
        await _settle(tester, frames: 3);
        await _capture(tester, 'hote-wifi-cover-200');
        await close(tester);
        await BreezeEnsemble.instance.stopHosting();
      });
    });

    testWidgets('endings: Breeze 3.0 on the other phone, old QR code', (
      tester,
    ) async {
      await tester.runAsync(() async {
        for (final why in [GuestEnding.version, GuestEnding.code]) {
          BreezeEnsemble.instance.lastEnding.value = why;
          for (final (device, size) in [sizes.first, sizes[1]]) {
            await page(tester, size: size, mode: ThemeMode.dark);
            await _capture(tester, 'fin-${why.name}-$device');
            await close(tester);
          }
          await page(
            tester,
            size: sizes.first.$2,
            mode: ThemeMode.light,
            text: 2,
          );
          await _capture(tester, 'fin-${why.name}-cover-200');
          await close(tester);
        }
        BreezeEnsemble.instance.lastEnding.value = null;
      });
    });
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
