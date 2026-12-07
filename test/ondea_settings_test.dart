// Ondéa: the Settings page in six sections, its search field and its back
// chevron when it is pushed above another page.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/widgets/ongaku_page_parts.dart';
import 'package:musify/screens/settings_page.dart';
import 'package:musify/widgets/custom_bar.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_settings');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Widget app(Widget home) => MaterialApp(
    locale: const Locale('fr'),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(const SettingsPage()));
    await tester.pumpAndSettle();
  }

  group('search words', () {
    test('accents and case do not matter', () {
      expect(ondeaFold('Thème RÉGLAGES Œuvre çà'), 'theme reglages ouvre ca');
      expect(ondeaSearchWords('  Mode   sombre '), ['mode', 'sombre']);
      expect(ondeaSearchWords('   '), isEmpty);
    });

    test('every word must match the row or its section', () {
      final item = OndeaSettingsItem(
        id: 'a',
        terms: const ['Vider le cache', null],
        builder: (_) => const SizedBox(),
      );
      expect(item.matches(ondeaSearchWords('cache'), 'Stockage'), isTrue);
      expect(
        item.matches(ondeaSearchWords('stockage vider'), 'Stockage'),
        isTrue,
      );
      expect(item.matches(ondeaSearchWords('cache son'), 'Stockage'), isFalse);
      expect(item.matches(const [], 'Stockage'), isTrue);
    });
  });

  testWidgets('six sections, in order', (tester) async {
    await pumpSettings(tester);
    const titles = [
      'LECTURE',
      'SON',
      'STOCKAGE',
      'APPARENCE',
      'SOURCES',
      'À PROPOS ET AIDE',
    ];
    final tops = [
      for (final title in titles) tester.getTopLeft(find.text(title)).dy,
    ];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: titles[i]);
    }
    expect(find.text('Rechercher dans les réglages'), findsOneWidget);
    // A root page: no back chevron.
    expect(find.byType(OngakuBackButton), findsNothing);
  });

  testWidgets('the search field filters the rows', (tester) async {
    await pumpSettings(tester);
    final rows = find.byType(CustomBar).evaluate().length;
    expect(rows, greaterThan(10));

    await tester.enterText(find.byType(TextField), 'cache');
    await tester.pumpAndSettle();
    // Ondéa: the cache now lives on the Stockage page, whose row matches.
    expect(find.text('Stockage'), findsOneWidget);
    expect(find.text('Qualité audio'), findsNothing);
    expect(find.text('APPARENCE'), findsNothing);
    expect(find.text('STOCKAGE'), findsOneWidget);

    // A section's name shows all its rows.
    await tester.enterText(find.byType(TextField), 'apparence');
    await tester.pumpAndSettle();
    expect(find.text('Langue'), findsOneWidget);
    expect(find.text('Mode de thème'), findsOneWidget);
    expect(find.text('Stockage'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.byType(CustomBar), findsNothing);
    expect(find.textContaining('Aucun réglage'), findsOneWidget);

    // Clearing the field brings every row back.
    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomBar).evaluate().length, rows);
  });

  testWidgets('pushed above Home, it has a back chevron', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(OngakuBackButton), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
