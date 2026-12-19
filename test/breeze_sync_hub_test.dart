// Breeze 3.1 « Synchro »: one entry of Paramètres for Musify's Wi-Fi sync
// and Breeze's cloud folder sync. The page says when to use each and how
// each stands; both pages keep their links; the settings search finds the
// entry by either way's words. Captures (skipped in a normal run):
//
//   flutter test test/breeze_sync_hub_test.dart \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/sync-shots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/accueil_strings.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart';
import 'package:musify/ongaku/synchro/synchro_hub.dart';
import 'package:musify/ongaku/synchro/synchro_logic.dart';
import 'package:musify/ongaku/synchro/synchro_page.dart';
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/sync-shots',
);

Widget _app(
  Widget home, {
  Locale locale = const Locale('fr'),
  bool dark = true,
}) {
  themes.brightness = dark ? Brightness.dark : Brightness.light;
  final theme = getOngakuTheme(getOngakuColorScheme(null, null))
      .copyWith(platform: TargetPlatform.android);
  return RepaintBoundary(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    ),
  );
}

SynchroConfig _cloudOn() => SynchroConfig(
  enabled: true,
  tree: 'content://tree/drive',
  label: 'Breeze',
  profiles: {
    BreezeProfil.mainId: SynchroStatus(lastAt: DateTime(2026, 12, 18, 9, 30)),
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    if (_shots) await _loadFonts();
    directory = await Directory.systemTemp.createTemp('breeze_sync_hub');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    // As on a phone: both ways.
    breezeSyncWifiSupported = () => true;
    breezeSyncCloudSupported = () => true;
    BreezeSynchro.reset();
    await BreezeSynchro.load();
    BreezeSynchro.config.value = const SynchroConfig();
    localSyncEnabled.value = false;
    localSyncLastSyncedAt.value = null;
  });

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool dark = true,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_app(home, dark: dark));
    await tester.pumpAndSettle();
  }

  testWidgets('two ways, when to use each, both off', (tester) async {
    final s = AccueilStrings.forLanguage('fr');
    await show(tester, const BreezeSyncPage());
    expect(find.text('Synchro'), findsOneWidget);
    expect(find.text('En Wi-Fi'), findsOneWidget);
    expect(find.text('Par un dossier cloud'), findsOneWidget);
    expect(find.text('${s.wifiWhen}\n${s.off}'), findsOneWidget);
    expect(find.text('${s.cloudWhen}\n${s.off}'), findsOneWidget);
  });

  testWidgets('their states: on, and the last sync', (tester) async {
    localSyncEnabled.value = true;
    BreezeSynchro.config.value = _cloudOn();
    await show(tester, const BreezeSyncPage());
    final wifi = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('breeze-sync-wifi')),
        matching: find.textContaining('Même Wi-Fi'),
      ),
    );
    expect(wifi.data, endsWith('\nActivée'));
    final cloud = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('breeze-sync-cloud')),
        matching: find.textContaining('Google Drive'),
      ),
    );
    expect(cloud.data, contains('\nActivée · Dernière synchro : '));
    localSyncLastSyncedAt.value = DateTime(2026, 12, 18, 20);
    await tester.pump();
    expect(find.textContaining('Activée · Dernière synchro'), findsNWidgets(2));
  });

  testWidgets('each way opens its own page, as before', (tester) async {
    final opened = <String>[];
    final router = GoRouter(
      initialLocation: breezeSyncPath,
      routes: [
        GoRoute(
          path: '/settings/sync',
          builder: (_, _) => const BreezeSyncPage(),
        ),
        for (final path in ['/settings/local-sync', '/settings/synchro'])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened.add(state.uri.path);
              return const Scaffold();
            },
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-sync-wifi')));
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-sync-cloud')));
    await tester.pumpAndSettle();
    expect(opened, [breezeLocalSyncPath, breezeSynchroPath]);
  });

  testWidgets('one way only: the other is not offered', (tester) async {
    breezeSyncCloudSupported = () => false;
    await show(tester, const BreezeSyncPage());
    expect(find.byKey(const ValueKey('breeze-sync-wifi')), findsOneWidget);
    expect(find.byKey(const ValueKey('breeze-sync-cloud')), findsNothing);
  });

  testWidgets('large text and the cover screen: no overflow', (tester) async {
    localSyncEnabled.value = true;
    BreezeSynchro.config.value = _cloudOn();
    for (final scale in [1.3, 2.0]) {
      await show(
        tester,
        const BreezeSyncPage(),
        size: const Size(344, 882),
        scale: scale,
      );
      expect(tester.takeException(), isNull, reason: '$scale');
    }
  });

  group('Paramètres', () {
    Future<void> settings(WidgetTester tester) async {
      ondeaSettingsSelection.value = null;
      tester.view.physicalSize = const Size(400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(const SettingsPage()));
      await tester.pumpAndSettle();
    }

    testWidgets('one « Synchro » row says which ways are on', (tester) async {
      await settings(tester);
      await tester.enterText(find.byType(TextField), 'synchro');
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('breeze-sync-row'));
      expect(row, findsOneWidget);
      expect(find.text('Synchro en réseau local'), findsNothing);
      expect(find.text('Synchro entre appareils'), findsNothing);
      expect(
        find.descendant(
          of: row,
          matching: find.text(AccueilStrings.forLanguage('fr').syncOff),
        ),
        findsOneWidget,
      );
      localSyncEnabled.value = true;
      BreezeSynchro.config.value = _cloudOn();
      await tester.pump();
      expect(
        find.descendant(of: row, matching: find.text('Activée : Wi-Fi, cloud')),
        findsOneWidget,
      );
    });

    for (final words in [
      'Wi-Fi',
      'réseau local',
      'Google Drive',
      'cloud',
      'entre appareils',
    ]) {
      testWidgets('the search finds it by « $words »', (tester) async {
        await settings(tester);
        await tester.enterText(find.byType(TextField), words);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('breeze-sync-row')), findsOneWidget);
      });
    }
  });

  testWidgets('captures', (tester) async {
    Directory(_outDir).createSync(recursive: true);
    // Stockage measures its folders.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => directory.path,
    );
    for (final dark in [true, false]) {
      final mode = dark ? 'dark' : 'light';
      for (final (device, size) in [
        ('phone', const Size(390, 844)),
        ('cover', const Size(344, 882)),
        ('fold', const Size(884, 1104)),
      ]) {
        localSyncEnabled.value = false;
        BreezeSynchro.config.value = const SynchroConfig();
        await show(tester, const BreezeSyncPage(), size: size, dark: dark);
        await _capture(tester, 'synchro-off-$device-$mode');
        localSyncEnabled.value = true;
        localSyncLastSyncedAt.value = DateTime(2026, 12, 18, 20, 5);
        BreezeSynchro.config.value = _cloudOn();
        await show(tester, const BreezeSyncPage(), size: size, dark: dark);
        await _capture(tester, 'synchro-on-$device-$mode');
      }
      await show(
        tester,
        const BreezeSyncPage(),
        size: const Size(344, 882),
        scale: 2,
        dark: dark,
      );
      await _capture(tester, 'synchro-on-cover-200-$mode');
    }
    // Paramètres, phone and two panes (Stockage).
    for (final (name, size) in [
      ('settings-phone', const Size(390, 844)),
      ('settings-two-panes', const Size(1000, 760)),
    ]) {
      ondeaSettingsSelection.value = null;
      await show(tester, const SettingsPage(), size: size);
      await tester.tap(
        find.byKey(const ValueKey('ondea-settings-category-storage')),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('breeze-sync-row')),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await _capture(tester, name);
    }
    // On a TV the same rows: Stockage holds « Synchro ».
    ondeaSettingsSelection.value = 'storage';
    BreezeTv.active.value = true;
    await show(tester, const SettingsPage(), size: const Size(960, 540));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('breeze-sync-row')),
      200,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('breeze-tv-settings-rows-storage')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await _capture(tester, 'settings-tv');
    await show(tester, const BreezeSyncPage(), size: const Size(960, 540));
    await _capture(tester, 'synchro-tv');
    BreezeTv.active.value = false;
    ondeaSettingsSelection.value = null;
    await tester.pumpWidget(const SizedBox());
  }, skip: !_shots);
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.runAsync(() async {
    final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File('$_outDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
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
