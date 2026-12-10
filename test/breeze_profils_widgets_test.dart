import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/profils/profil.dart';
import 'package:musify/ongaku/profils/profils_data.dart';
import 'package:musify/ongaku/profils/profils_engine.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/profils/profils_sheet.dart';
import 'package:musify/ongaku/synchro/synchro_logic.dart';
import 'package:musify/ongaku/synchro/synchro_page.dart';
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

/// Breeze 3.0: the profiles sheet, the editor and the synchro page, in
/// French, on the cover screen (344 dp) with text at 130 %.
void main() {
  late Directory root;
  const boxes = {
    ...profilLibraryBoxes,
    'settings',
    'userNoBackup',
    'cache',
    ProfilsEngine.registryBox,
  };

  setUp(() async {
    root = await Directory.systemTemp.createTemp('breeze_profils_widgets');
    Hive.init(root.path);
    for (final name in boxes) {
      await Hive.openBox(name);
    }
    BreezeProfils.engine = ProfilsEngine();
    await BreezeProfils.add(name: 'Léa', color: 2, emoji: '🎧');
    await BreezeProfils.add(name: 'Grand-père Jean-Baptiste', color: 5);
    OndeaGuestMode.active.value = false;
    BreezeSynchro.reset();
  });

  tearDown(() async {
    OndeaGuestMode.active.value = false;
    BreezeProfils.registry.value = null;
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(344, 882) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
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
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget host() => Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BreezeProfilButton(),
            TextButton(
              key: const ValueKey('open'),
              onPressed: () => showBreezeProfilsSheet(context),
              child: const Text('open'),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> steps(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Lets the writes started by the sheets finish before the boxes close.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
    for (final name in boxes) {
      await tester.runAsync(() => Hive.box(name).flush());
    }
  }

  testWidgets('the sheet lists the profiles, the one in use first', (
    tester,
  ) async {
    await pump(tester, host());
    // The avatar of the profile in use (« Moi »: its initial).
    expect(find.text('M'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('breeze-profil-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('breeze-profils-sheet')), findsOneWidget);
    expect(find.text('Profils'), findsWidgets);
    expect(find.text('Moi'), findsOneWidget);
    expect(find.text('En cours'), findsOneWidget);
    expect(find.text('Léa'), findsOneWidget);
    expect(find.text('Grand-père Jean-Baptiste'), findsOneWidget);
    expect(find.text('Ajouter un profil'), findsOneWidget);
    expect(find.text("Statistiques d'écoute"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('guest mode on: the switch waits, with one sentence', (
    tester,
  ) async {
    OndeaGuestMode.active.value = true;
    await pump(tester, host());
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    final lea = BreezeProfils.registry.value!.profiles[1];
    await tester.tap(find.byKey(ValueKey('breeze-profil-${lea.id}')));
    await tester.pump();
    expect(find.text("Quittez d'abord le mode invité."), findsOneWidget);
    expect(BreezeProfils.registry.value!.active, BreezeProfil.mainId);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('add a profile: name, colour, picture', (tester) async {
    await pump(tester, host());
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-profil-add')));
    // The name field has the focus: its cursor blinks for ever.
    await steps(tester);

    expect(find.byKey(const ValueKey('breeze-profil-editor')), findsOneWidget);
    expect(find.text('Couleur'), findsOneWidget);
    expect(find.text('Initiale'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.byKey(const ValueKey('breeze-profil-name')),
      '  Zoé  ',
    );
    await tester.tap(find.byKey(const ValueKey('breeze-profil-color-3')));
    await tester.ensureVisible(find.text('🌙'));
    await tester.tap(find.text('🌙'));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('breeze-profil-save')),
    );
    await tester.tap(find.byKey(const ValueKey('breeze-profil-save')));
    await settle(tester);

    final added = BreezeProfils.registry.value!.profiles.last;
    expect(added.name, 'Zoé');
    expect(added.color, 3);
    expect(added.emoji, '🌙');
    await finish(tester);
  });

  testWidgets('delete another profile after a question', (tester) async {
    await pump(tester, host());
    final lea = BreezeProfils.registry.value!.profiles[1];
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('breeze-profil-edit-${lea.id}')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('breeze-profil-delete')),
    );
    await tester.tap(find.byKey(const ValueKey('breeze-profil-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Supprimer « Léa » ?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.byKey(const ValueKey('breeze-profil-delete-confirm')),
    );
    await settle(tester);
    expect(
      BreezeProfils.registry.value!.profiles.map((p) => p.name),
      isNot(contains('Léa')),
    );
    await finish(tester);
  });

  testWidgets('the profile in use cannot be deleted', (tester) async {
    await pump(tester, host());
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-profil-edit-main')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('breeze-profil-delete')), findsNothing);
    expect(
      find.text('Changez de profil pour supprimer celui-ci.'),
      findsOneWidget,
    );
  });

  testWidgets('synchro page: off, then on with a device seen', (tester) async {
    await pump(tester, const BreezeSynchroPage());
    expect(find.text('Synchro entre appareils'), findsOneWidget);
    expect(find.textContaining('dossier de votre cloud'), findsOneWidget);
    expect(find.textContaining('quelques minutes'), findsOneWidget);
    expect(tester.takeException(), isNull);

    BreezeSynchro.config.value = SynchroConfig(
      enabled: true,
      tree: 'content://tree/drive',
      label: 'Breeze',
      profiles: {
        BreezeProfil.mainId: SynchroStatus(
          lastAt: DateTime(2026, 12, 10, 9, 30),
          devices: [
            SynchroDevice(
              tag: 'bbbbbbbbbbbb',
              writtenAt: DateTime(2026, 12, 10, 9, 28),
            ),
          ],
          merged: 1,
          ignored: 2,
        ),
      },
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Synchronise le profil « Moi »'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(find.text('Appareil BBBB'), 200);
    expect(find.text('APPAREILS VUS'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('fusionnés seuls'),
      200,
    );
    expect(find.textContaining('2 fichiers mis de côté'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
