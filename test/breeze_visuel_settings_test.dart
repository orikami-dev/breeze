// Breeze 2.4: « Couleurs de la pochette » and « Pochette animée » in
// Paramètres > Apparence, in French.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/l10n/visuel_strings.dart';
import 'package:musify/ongaku/reglages/settings_browser.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/visuel/animated_artwork_rules.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/ongaku/visuel/visuel_settings.dart';
import 'package:musify/ongaku/widgets/ongaku_settings_ui.dart';
import 'package:musify/screens/settings_page.dart';

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_visuel_set');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
  });

  tearDownAll(() async {
    // The rows wrote to the box inside widget tests (a fake clock): the
    // box may still wait for those writes.
    await Future.any<void>([
      Hive.close(),
      Future<void>.delayed(const Duration(seconds: 2)),
    ]);
    try {
      await directory.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> openAppearance(WidgetTester tester, {double scale = 1}) async {
    ondeaSettingsSelection.value = null;
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const SettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ondea-settings-category-appearance')),
    );
    await tester.pumpAndSettle();
  }

  test('defaults: colours off, animated artwork on Wi-Fi', () {
    expect(ondeaArtworkColorsOn.value, isFalse);
    expect(ondeaArtworkColorsOn.defaultValue, isFalse);
    expect(ondeaAnimatedArtwork.defaultValue, 'wifi');
    expect(
      animatedArtworkChoiceOf(ondeaAnimatedArtwork.value),
      AnimatedArtworkChoice.wifi,
    );
    // A value from elsewhere is refused.
    ondeaAnimatedArtwork.value = 'sometimes';
    expect(ondeaAnimatedArtwork.value, 'wifi');
  });

  test('short French labels', () {
    final fr = VisuelStrings.forLanguage('fr');
    expect(fr.artworkColors, 'Couleurs de la pochette');
    expect(fr.animatedArtwork, 'Pochette animée');
    expect([fr.never, fr.wifi, fr.always], ['Jamais', 'Wi-Fi', 'Toujours']);
    for (final label in [fr.never, fr.wifi, fr.always]) {
      expect(label.split(' ').length, 1);
    }
    for (final hint in [fr.artworkColorsHint, fr.animatedArtworkHint]) {
      expect(hint.length, lessThan(50));
      expect(hint.endsWith('.'), isTrue);
    }
    // Any other language falls back to English.
    expect(VisuelStrings.forLanguage('de').never, 'Never');
  });

  testWidgets('Apparence shows both rows, next to the theme choices', (
    tester,
  ) async {
    await openAppearance(tester);
    final rows = tester
        .widgetList<OngakuSettingsRow>(find.byType(OngakuSettingsRow))
        .map((row) => row.title)
        .toList();
    expect(rows, contains('Couleurs de la pochette'));
    expect(rows, contains('Pochette animée'));
    expect(rows.where((title) => title == 'Couleurs de la pochette').length, 1);
    expect(rows.where((title) => title == 'Pochette animée').length, 1);
    // Right after « Noir pur », before the rest.
    final colours = rows.indexOf('Couleurs de la pochette');
    expect(rows.indexOf('Pochette animée'), colours + 1);
    expect(colours, greaterThan(0));
    expect(find.text('L\'app prend la couleur du titre en cours.'), findsOne);
    expect(find.text('Un court extrait muet du clip, en boucle.'), findsOne);
    expect(find.text('Wi-Fi'), findsOneWidget);
  });

  testWidgets('the switch turns the cover\'s colours on and off', (
    tester,
  ) async {
    await openAppearance(tester);
    final toggle = find.descendant(
      of: find.ancestor(
        of: find.text('Couleurs de la pochette'),
        matching: find.byType(OngakuSettingsRow),
      ),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(ondeaArtworkColorsOn.value, isTrue);
    expect(Hive.box('settings').get('breezeArtworkColors'), isTrue);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(ondeaArtworkColorsOn.value, isFalse);
  });

  testWidgets('Pochette animée: Jamais, Wi-Fi, Toujours', (tester) async {
    await openAppearance(tester);
    await tester.tap(find.text('Pochette animée'));
    await tester.pumpAndSettle();
    expect(find.text('Jamais'), findsOneWidget);
    expect(find.text('Toujours'), findsOneWidget);
    expect(find.text('Wi-Fi'), findsNWidgets(2)); // the row and the choice

    await tester.tap(find.text('Jamais'));
    await tester.pumpAndSettle();
    expect(ondeaAnimatedArtwork.value, 'never');
    expect(Hive.box('settings').get('breezeAnimatedArtwork'), 'never');
    expect(find.text('Jamais'), findsOneWidget); // the row's value

    await tester.tap(find.text('Pochette animée'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Toujours'));
    await tester.pumpAndSettle();
    expect(ondeaAnimatedArtwork.value, 'always');
    ondeaAnimatedArtwork.value = 'wifi';
  });

  testWidgets('large text: no overflow', (tester) async {
    for (final scale in [1.3, 2.0]) {
      await openAppearance(tester, scale: scale);
      expect(tester.takeException(), isNull, reason: 'x$scale');
      expect(find.text('Pochette animée'), findsOneWidget);
    }
  });

  testWidgets('the settings search finds them', (tester) async {
    late List<String> ids;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            final items = breezeVisuelSettingsItems(context);
            ids = [
              for (final item in items)
                if (item.matches(['pochette'], 'Apparence')) item.id,
            ];
            expect(items[0].matches(['couleur'], 'Apparence'), isTrue);
            expect(items[1].matches(['clip'], 'Apparence'), isTrue);
            expect(items[1].matches(['couleur'], 'Apparence'), isFalse);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(ids, ['artworkColors', 'animatedArtwork']);
  });
}
