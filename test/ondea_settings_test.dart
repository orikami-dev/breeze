// Ondéa: the Settings page, its search field and its back chevron when it is
// pushed above another page. Breeze 2.3: the root lists the six categories,
// each opens its own page (small titled groups), two panes when wide.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/marque/settings_search.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart';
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

  setUp(() => ondeaSettingsSelection.value = null);

  Widget app(Widget home) => MaterialApp(
    locale: const Locale('fr'),
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpSettings(
    WidgetTester tester, {
    Size size = const Size(400, 3000),
  }) async {
    setSize(tester, size);
    await tester.pumpWidget(app(const SettingsPage()));
    await tester.pumpAndSettle();
  }

  Finder category(String id) =>
      find.byKey(ValueKey('ondea-settings-category-$id'));

  const ids = [
    'playback',
    'sound',
    'storage',
    'appearance',
    'sources',
    'about',
  ];

  group('search words', () {
    test('accents and case do not matter', () {
      expect(ondeaFold('Thème RÉGLAGES Œuvre çà'), 'theme reglages ouvre ca');
      expect(ondeaSearchWords('  Mode   sombre '), ['mode', 'sombre']);
      expect(ondeaSearchWords('   '), isEmpty);
    });

    test('every word must match the row, its group or its section', () {
      final item = OndeaSettingsItem(
        id: 'a',
        terms: const ['Vider le cache', null],
        builder: (_) => const SizedBox(),
        group: 'Espace',
      );
      expect(item.matches(ondeaSearchWords('cache'), 'Stockage'), isTrue);
      expect(
        item.matches(ondeaSearchWords('stockage vider'), 'Stockage'),
        isTrue,
      );
      expect(item.matches(ondeaSearchWords('espace'), 'Stockage'), isTrue);
      expect(item.matches(ondeaSearchWords('cache son'), 'Stockage'), isFalse);
      expect(item.matches(const [], 'Stockage'), isTrue);
    });
  });

  group('groups of a category', () {
    OndeaSettingsItem row(String id, [String? group]) => OndeaSettingsItem(
      id: id,
      terms: [id],
      builder: (_) => Text(id),
      group: group,
    );

    test('one group without a caption when no row names one', () {
      final section = OndeaSettingsSection(
        title: 'Son',
        tint: Colors.red,
        items: [row('a'), row('b')],
      );
      final groups = section.groups();
      expect(groups, hasLength(1));
      expect(groups.single.$1, '');
      expect(groups.single.$2.map((i) => i.id), ['a', 'b']);
      expect(section.key, 'Son');
    });

    test('rows without a group come first, under the section title', () {
      final section = OndeaSettingsSection(
        id: 'playback',
        title: 'Lecture',
        tint: Colors.red,
        items: [
          row('taste', 'Goûts'),
          row('auto'),
          row('tap', 'Gestes'),
          row('added later'),
          row('shake', 'Gestes'),
        ],
      );
      final groups = section.groups();
      expect(groups.map((g) => g.$1), ['Lecture', 'Goûts', 'Gestes']);
      expect(groups.first.$2.map((i) => i.id), ['auto', 'added later']);
      expect(groups.last.$2.map((i) => i.id), ['tap', 'shake']);
      expect(section.key, 'playback');
    });
  });

  testWidgets('the root lists the six categories, in order', (tester) async {
    await pumpSettings(tester);
    const titles = [
      'Lecture',
      'Son',
      'Stockage',
      'Apparence',
      'Sources',
      'À propos et aide',
    ];
    final tops = [for (final id in ids) tester.getTopLeft(category(id)).dy];
    for (var i = 1; i < tops.length; i++) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: ids[i]);
    }
    for (final title in titles) {
      expect(find.text(title), findsOneWidget);
    }
    // A short line says what is inside.
    expect(find.text('Qualité, égaliseur'), findsOneWidget);
    expect(find.text('Rechercher dans les réglages'), findsOneWidget);
    // The rows themselves wait on their category's page.
    expect(find.text('Qualité audio'), findsNothing);
    expect(find.text('Langue'), findsNothing);
    // A root page: no back chevron.
    expect(find.byType(OngakuBackButton), findsNothing);
  });

  testWidgets('a category opens its page, back returns', (tester) async {
    await pumpSettings(tester);
    await tester.tap(category('sound'));
    await tester.pumpAndSettle();
    expect(find.text('Qualité audio'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(OngakuLargeTitle),
        matching: find.text('Son'),
      ),
      findsOneWidget,
    );
    expect(find.byType(OngakuBackButton), findsOneWidget);
    expect(ondeaSettingsSelection.value, 'sound');

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Qualité audio'), findsNothing);
    expect(category('sound'), findsOneWidget);
  });

  testWidgets('Lecture shows its rows in small titled groups', (tester) async {
    await pumpSettings(tester);
    await tester.tap(category('playback'));
    await tester.pumpAndSettle();
    expect(find.text('LECTURE'), findsOneWidget);
    expect(find.text('GESTES'), findsOneWidget);
    expect(find.text('RECOMMANDATIONS'), findsOneWidget);
    expect(find.text('SponsorBlock'), findsOneWidget);
  });

  testWidgets('the search finds rows of every category', (tester) async {
    await pumpSettings(tester);
    await tester.enterText(find.byType(TextField), 'cache');
    await tester.pumpAndSettle();
    // Ondéa: the cache lives on the Stockage page, whose row matches; it
    // shows at once, under its category's title.
    expect(find.text('STOCKAGE'), findsOneWidget);
    expect(find.text('Qualité audio'), findsNothing);
    expect(find.text('APPARENCE'), findsNothing);
    expect(category('storage'), findsNothing);

    // A category's name shows all its rows.
    await tester.enterText(find.byType(TextField), 'apparence');
    await tester.pumpAndSettle();
    expect(find.text('Langue'), findsOneWidget);
    expect(find.text('Mode de thème'), findsOneWidget);

    // A group's name too.
    await tester.enterText(find.byType(TextField), 'gestes');
    await tester.pumpAndSettle();
    expect(find.text('LECTURE'), findsOneWidget);
    expect(find.text('Langue'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.byType(CustomBar), findsNothing);
    expect(find.textContaining('Aucun réglage'), findsOneWidget);

    // Clearing the field brings the categories back.
    await tester.tap(find.byTooltip('Effacer'));
    await tester.pumpAndSettle();
    for (final id in ids) {
      expect(category(id), findsOneWidget);
    }
  });

  testWidgets('wide: categories on the left, rows on the right', (
    tester,
  ) async {
    await pumpSettings(tester, size: const Size(1200, 2000));
    final left = find.byKey(const ValueKey('ondea-settings-pane-categories'));
    final right = find.byKey(const ValueKey('ondea-settings-pane-rows'));
    expect(left, findsOneWidget);
    expect(right, findsOneWidget);
    // The first category is open.
    expect(
      find.descendant(of: right, matching: find.text('SponsorBlock')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: left, matching: category('appearance')),
      findsOneWidget,
    );

    await tester.tap(category('appearance'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: right, matching: find.text('Langue')),
      findsOneWidget,
    );
    expect(find.text('SponsorBlock'), findsNothing);
    // Nothing was pushed.
    expect(find.byType(OngakuBackButton), findsNothing);

    // The search shows its results on the right.
    await tester.enterText(find.byType(TextField), 'cache');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: right, matching: find.text('Résultats')),
      findsOneWidget,
    );
    expect(find.text('STOCKAGE'), findsOneWidget);
    expect(find.text('Langue'), findsNothing);
  });

  testWidgets('unfolding on a category page shows both panes', (tester) async {
    await pumpSettings(tester, size: const Size(400, 3000));
    await tester.tap(category('storage'));
    await tester.pumpAndSettle();
    expect(find.byType(OngakuBackButton), findsOneWidget);

    tester.view.physicalSize = const Size(900, 2000);
    await tester.pumpAndSettle();
    expect(find.byType(OngakuBackButton), findsNothing);
    final right = find.byKey(const ValueKey('ondea-settings-pane-rows'));
    expect(
      find.descendant(of: right, matching: find.text('Stockage')),
      findsWidgets,
    );

    // Folding again keeps the root.
    tester.view.physicalSize = const Size(400, 3000);
    await tester.pumpAndSettle();
    expect(category('storage'), findsOneWidget);
  });

  testWidgets('a row added without a group still shows', (tester) async {
    setSize(tester, const Size(400, 2000));
    OndeaSettingsSection section(List<OndeaSettingsItem> extra) =>
        OndeaSettingsSection(
          id: 'sources',
          title: 'Sources',
          tint: Colors.blue,
          items: [
            OndeaSettingsItem(
              id: 'proxy',
              terms: const ['Proxy'],
              group: 'Connexion',
              builder: (_) => CustomBar('Proxy', Icons.shield),
            ),
            ...extra,
          ],
        );
    final sections = [
      section([
        OndeaSettingsItem(
          id: 'new',
          terms: const ['Nouveau réglage'],
          builder: (_) => CustomBar('Nouveau réglage', Icons.star),
        ),
      ]),
    ];
    await tester.pumpWidget(
      app(
        Scaffold(
          body: OndeaSettingsBrowser(
            title: 'Réglages',
            showBack: false,
            sections: sections,
            sectionId: 'sources',
            query: '',
            searchField: const SizedBox(),
            searchResults: const SizedBox(),
            onOpenSection: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nouveau réglage'), findsOneWidget);
    expect(find.text('SOURCES'), findsOneWidget);
    expect(find.text('CONNEXION'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Nouveau réglage')).dy,
      lessThan(tester.getTopLeft(find.text('Proxy')).dy),
    );
  });

  testWidgets('pushed above Home, it has a back chevron', (tester) async {
    setSize(tester, const Size(400, 2400));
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
