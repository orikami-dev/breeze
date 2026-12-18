// Breeze 2.3 (Orikami: « les paramètres en double »): every setting has one
// home. No two rows of the Settings share an id or a visible title, in any
// category (an id reused after a merge of branches would also mix up the
// rows' state).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/settings_page.dart';

/// The ids given to `OndeaSettingsItem`s and `OndeaSettingsSection`s in
/// [source], Android-only rows included (they do not show in tests).
List<String> _ids(String source) => [
  for (final match in RegExp(
    r"OndeaSettings(?:Item|Section)\(\s*(?:title:[^,]*,\s*)?id:\s*'([^']+)'",
  ).allMatches(source))
    match.group(1)!,
];

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_dupes');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('no two rows of _buildSections share an id', () {
    final ids = [
      for (final path in [
        'lib/screens/settings_page.dart',
        // The rows the Son category takes from the Son page.
        'lib/ongaku/sound/ondea_sound_page.dart',
        'lib/ongaku/storage/quality_settings.dart',
      ])
        ..._ids(File(path).readAsStringSync()),
    ];
    // The ids are found (the pattern still matches the code).
    expect(ids, containsAll(['playback', 'sound', 'about', 'qualityWifi']));
    expect(ids.length, greaterThan(30));
    final seen = <String>{};
    final twice = [
      for (final id in ids)
        if (!seen.add(id)) id,
    ];
    // Breeze 3.0.2: no « À propos » row any more (« À propos et aide » is
    // one page), so 'about' names the section only.
    expect(twice, isEmpty);
    expect(ids, containsAll(['whatsNew', 'sourceCode', 'aboutPage']));
  });

  for (final language in ['fr', 'en']) {
    testWidgets('no two rows share a visible title ($language)', (
      tester,
    ) async {
      ondeaSettingsSelection.value = null;
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsPage(),
        ),
      );
      await tester.pumpAndSettle();

      final right = find.byKey(const ValueKey('ondea-settings-pane-rows'));
      final where = <String, String>{};
      final twice = <String>[];
      var categories = 0;
      for (final id in [
        'playback',
        'sound',
        'storage',
        'appearance',
        'sources',
        'about',
      ]) {
        await tester.tap(find.byKey(ValueKey('ondea-settings-category-$id')));
        await tester.pumpAndSettle();
        categories++;
        final rows = tester.widgetList<OngakuSettingsRow>(
          find.descendant(of: right, matching: find.byType(OngakuSettingsRow)),
        );
        expect(rows, isNotEmpty, reason: id);
        for (final row in rows) {
          final title = row.title.replaceAll(RegExp(r' \(\d+\)$'), '');
          final before = where[title];
          if (before != null) twice.add('$title ($before, $id)');
          where[title] = id;
        }
      }
      expect(categories, 6);
      expect(twice, isEmpty, reason: 'the same title in two places');
      ondeaSettingsSelection.value = null;
    });
  }
}
