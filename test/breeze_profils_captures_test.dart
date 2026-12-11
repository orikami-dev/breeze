// Breeze 3.0 « Profils » and « Synchro entre appareils »: captures of the
// profiles sheet, the editor and the synchro page (skipped in a normal
// run):
//
//   flutter test test/breeze_profils_captures_test.dart \
//     --dart-define=ONGAKU_SHOTS=true \
//     --dart-define=ONGAKU_SHOTS_DIR=/tmp/profils-shots
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/profils/profils_sheet.dart';
import 'package:musify/ongaku/synchro/synchro_logic.dart';
import 'package:musify/ongaku/synchro/synchro_page.dart';
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _outDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/profils-shots',
);

void main() {
  late Directory root;

  setUpAll(() async {
    if (_shots) await _loadFonts();
    root = await Directory.systemTemp.createTemp('breeze_profils_shots');
    Hive.init(root.path);
    for (final name in {
      ...profilLibraryBoxes,
      'settings',
      'userNoBackup',
      'cache',
      ProfilsEngine.registryBox,
    }) {
      await Hive.openBox(name);
    }
    BreezeProfils.engine = ProfilsEngine();
    await BreezeProfils.add(name: 'Léa', color: 2, emoji: '🎧');
    await BreezeProfils.add(name: 'Papi', color: 5, emoji: '🎻');
    await BreezeProfils.add(name: 'Sacha', color: 4);
  });

  tearDownAll(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    required Size size,
    required bool dark,
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_App(key: UniqueKey(), home: home, dark: dark));
    await tester.pumpAndSettle();
  }

  testWidgets('Breeze 3.0, profils captures', (tester) async {
    Directory(_outDir).createSync(recursive: true);
    BreezeSynchro.reset();
    await BreezeSynchro.load();
    for (final dark in [true, false]) {
      for (final (device, size) in [
        ('phone', const Size(390, 844)),
        ('cover', const Size(344, 882)),
        ('fold', const Size(884, 1104)),
      ]) {
        final mode = dark ? 'dark' : 'light';
        await show(tester, const _Host(), size: size, dark: dark);
        await tester.tap(find.byKey(const ValueKey('breeze-profil-button')));
        await tester.pumpAndSettle();
        await _capture(tester, 'profils-$device-$mode');

        await tester.tap(find.byKey(const ValueKey('breeze-profil-add')));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.enterText(
          find.byKey(const ValueKey('breeze-profil-name')),
          'Zoé',
        );
        await tester.tap(find.text('🌙'));
        await tester.pump(const Duration(milliseconds: 300));
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump(const Duration(milliseconds: 300));
        await _capture(tester, 'profil-ajout-$device-$mode');

        BreezeSynchro.config.value = SynchroConfig(
          enabled: true,
          tree: 'content://tree/drive',
          label: 'Breeze',
          profiles: {
            BreezeProfil.mainId: SynchroStatus(
              lastAt: DateTime(2026, 12, 10, 9, 30),
              devices: [
                SynchroDevice(
                  tag: 'b3f2aa00cc11',
                  writtenAt: DateTime(2026, 12, 10, 9, 28),
                ),
                SynchroDevice(
                  tag: '7d10ee55aa00',
                  writtenAt: DateTime(2026, 12, 9, 22, 4),
                ),
              ],
              merged: 1,
            ),
          },
        );
        await show(tester, const BreezeSynchroPage(), size: size, dark: dark);
        await _capture(tester, 'synchro-$device-$mode');
        BreezeSynchro.config.value = const SynchroConfig();
        await show(tester, const BreezeSynchroPage(), size: size, dark: dark);
        await _capture(tester, 'synchro-off-$device-$mode');
      }
    }
    await tester.pumpWidget(const SizedBox());
  }, skip: !_shots);
}

class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  'Bonsoir',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const BreezeProfilButton(),
            ],
          ),
        ),
      ),
    );
  }
}

class _App extends StatelessWidget {
  const _App({super.key, required this.home, this.dark = true});

  final Widget home;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    themes.brightness = dark ? Brightness.dark : Brightness.light;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: theme,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    );
  }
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
