// Breeze 2.5 « Réveil » and « Concentration »: captures of the alarm list,
// the editor, the ringing screen and the focus page (phone and open Fold,
// dark and light), without a device. Skipped in a normal `flutter test`.
//
//   flutter test test/breeze_reveil_screenshots_test.dart \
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
import 'package:musify/ongaku/focus/focus_logic.dart';
import 'package:musify/ongaku/focus/focus_page.dart';
import 'package:musify/ongaku/focus/focus_service.dart';
import 'package:musify/ongaku/reveil/reveil_channel.dart';
import 'package:musify/ongaku/reveil/reveil_logic.dart';
import 'package:musify/ongaku/reveil/reveil_page.dart';
import 'package:musify/ongaku/reveil/reveil_ring_page.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _enabled = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/reveil-shots',
);

class _Channel extends NoReveilChannel {
  @override
  bool get supported => true;
  @override
  Future<ReveilStatus?> status() async => null;
  @override
  Future<ReveilStatus?> sync(
    String alarmsJson,
    Map<String, String> labels, {
    List<int> clearSpent = const [],
  }) async => null;
}

class _Player extends FocusPlayer {
  @override
  bool get playing => true;
  @override
  Future<bool> play(List<Map> songs) async => true;
  @override
  Future<bool> playRadio(String stationId) async => true;
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  void setLevel(double level) {}
}

class _Library extends FocusLibrary {
  @override
  List<Map> get pool => const [];
  @override
  List<({String id, String name})> get playlists => const [];
  @override
  List<({String id, String name})> get stations => const [];
  @override
  bool get online => true;
}

class _ReveilLibrary extends ReveilLibrary {
  @override
  List<Map> get favorites => const [
    {'ytid': 'a'},
  ];
  @override
  List<Map> get downloads => const [];
  @override
  List<({String id, String name})> get playlists => const [];
  @override
  List<({String id, String name})> get stations => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  // Thursday 10 December 2026, 22:40.
  final now = DateTime(2026, 12, 10, 22, 40);

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('reveil_shots');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    await _loadFonts();
    languageSetting = const Locale('fr');
    await Directory(_outDir).create(recursive: true);
  });

  tearDownAll(() async {
    await Future.any<void>([
      Hive.close(),
      Future<void>.delayed(const Duration(seconds: 2)),
    ]);
    await directory.delete(recursive: true);
  });

  setUp(() {
    BreezeReveil.resetForTests();
    BreezeFocus.resetForTests();
    BreezeReveil.channel = _Channel();
    BreezeReveil.library = _ReveilLibrary();
    BreezeReveil.clock = () => now;
    BreezeFocus.player = _Player();
    BreezeFocus.library = _Library();
    BreezeFocus.clock = () => now;
    BreezeReveil.alarms.value = const [
      ReveilAlarm(id: 1, hour: 6, minute: 45, days: ReveilDays.weekdays),
      ReveilAlarm(
        id: 2,
        hour: 9,
        minute: 30,
        days: ReveilDays.weekend,
        source: ReveilSource(ReveilSourceKind.radio, name: 'FIP'),
        rampSeconds: 180,
      ),
      ReveilAlarm(
        id: 3,
        hour: 7,
        minute: 15,
        enabled: false,
        source: ReveilSource.dailyMix,
      ),
    ];
  });

  tearDown(() {
    BreezeReveil.resetForTests();
    BreezeFocus.resetForTests();
  });

  Future<void> shot(
    WidgetTester tester, {
    required String name,
    required Size size,
    required ThemeMode mode,
    required Widget page,
    Future<void> Function()? then,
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
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(alwaysUse24HourFormat: true),
              child: child!,
            ),
            home: page,
          ),
        ),
      );
      await _settle(tester);
      if (then != null) {
        await then();
        await _settle(tester, frames: 14);
      }
      await _capture(tester, name);
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, frames: 3);
    });
  }

  group('Breeze 2.5 captures', () {
    for (final (device, size) in const [
      ('phone', Size(390, 844)),
      ('fold', Size(673, 841)),
    ]) {
      for (final mode in [ThemeMode.dark, ThemeMode.light]) {
        final tag = '$device-${mode.name}';
        testWidgets('Breeze 2.5, réveil: list $tag', (tester) async {
          await shot(
            tester,
            name: 'reveil-list-$tag',
            size: size,
            mode: mode,
            page: const ReveilPage(),
          );
        });

        testWidgets('Breeze 2.5, réveil: editor $tag', (tester) async {
          await shot(
            tester,
            name: 'reveil-editor-$tag',
            size: size,
            mode: mode,
            page: const ReveilPage(),
            then: () async {
              await tester.tap(find.text('06:45'));
            },
          );
        });

        testWidgets('Breeze 2.5, réveil: ringing $tag', (tester) async {
          BreezeReveil.ringing.value = const ReveilRing(
            id: 1,
            hour: 6,
            minute: 45,
            label: 'Favoris',
            snoozeMinutes: 5,
            phase: 'dart',
            title: 'Clair de lune',
            artist: 'Claude Debussy',
          );
          BreezeReveil.clock = () => DateTime(2026, 12, 11, 6, 45);
          await shot(
            tester,
            name: 'reveil-ringing-$tag',
            size: size,
            mode: mode,
            page: const ReveilRingPage(),
          );
        });

        testWidgets('Breeze 2.5, concentration: setup $tag', (tester) async {
          await shot(
            tester,
            name: 'focus-setup-$tag',
            size: size,
            mode: mode,
            page: const FocusPage(),
          );
        });

        testWidgets('Breeze 2.5, concentration: running $tag', (tester) async {
          final started = now.subtract(const Duration(minutes: 9, seconds: 20));
          BreezeFocus.session.value = FocusSession(
            plan: FocusPlan.classic,
            startedAt: started,
          );
          BreezeFocus.period.value = (FocusPhase.work, 1);
          await shot(
            tester,
            name: 'focus-running-$tag',
            size: size,
            mode: mode,
            page: const FocusPage(),
          );
        });
      }
    }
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
