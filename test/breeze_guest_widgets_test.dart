import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/invite/guest_session.dart';
import 'package:musify/ongaku/invite/guest_widgets.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('breeze_guest_widgets');
    Hive.init(dir.path);
    await Hive.openBox('settings');
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  setUp(() async {
    await BreezeGuestSession.resetForTests();
    BreezeGuestSession.memoryOnly = true;
    BreezeGuestSession.clock = () => DateTime(2026, 12, 10, 20);
  });

  tearDown(BreezeGuestSession.resetForTests);

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    double text = 1,
  }) async {
    tester.view.physicalSize = size * 3;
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
              .copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Scaffold(
          body: SafeArea(
            child: ListView(
              children: [
                const Row(
                  children: [
                    Expanded(child: Text('Bonsoir')),
                    BreezeGuestChip(),
                  ],
                ),
                const Builder(builder: breezeGuestSettingsEntry),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('off: no chip; the row opens the sheet and turns it on', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('breeze-guest-chip')), findsNothing);
    expect(find.text('Mode invité'), findsOneWidget);
    expect(find.text("Ce qu'un invité écoute ne compte pas."), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('breeze-guest-row')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ce qui est écouté maintenant'), findsOneWidget);
    expect(
      find.text(
        'Les favoris, les playlists et les téléchargements restent actifs.',
      ),
      findsOneWidget,
    );
    expect(find.text('Dans 2 h'), findsOneWidget);
    expect(find.text('Dans 6 h'), findsOneWidget);
    expect(find.text("Jusqu'à l'arrêt"), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('breeze-guest-twoHours')));
    await tester.pumpAndSettle();
    expect(BreezeGuestSession.length.value, GuestLength.twoHours);
    await tester.tap(find.byKey(const ValueKey('breeze-guest-start')));
    await tester.pumpAndSettle();

    expect(OndeaGuestMode.isGuest, isTrue);
    expect(find.text('Invité'), findsOneWidget);
    expect(find.text("Jusqu'à 22:00"), findsOneWidget);
    await BreezeGuestSession.exit();
    await tester.pumpAndSettle();
  });

  testWidgets('on: the chip opens the sheet, « Quitter » ends it', (
    tester,
  ) async {
    await BreezeGuestSession.enter(chosen: GuestLength.sixHours);
    await pump(tester);
    expect(find.text('Invité'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('breeze-guest-chip')));
    await tester.pumpAndSettle();
    expect(find.text("Jusqu'à 02:00"), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('breeze-guest-leave')));
    await tester.pumpAndSettle();
    expect(OndeaGuestMode.isGuest, isFalse);
    expect(find.byKey(const ValueKey('breeze-guest-chip')), findsNothing);
  });

  for (final (name, size, text) in [
    ('130 % text', const Size(412, 915), 1.3),
    ('cover screen 344 dp', const Size(344, 882), 1.0),
    ('cover screen at 130 %', const Size(344, 882), 1.3),
  ]) {
    testWidgets('no overflow, chip and both sheets: $name', (tester) async {
      await pump(tester, size: size, text: text);
      await tester.tap(find.byKey(const ValueKey('breeze-guest-row')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('breeze-guest-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('breeze-guest-chip')));
      await tester.pumpAndSettle();
      expect(find.text('Quitter le mode invité'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('breeze-guest-leave')));
      await tester.pumpAndSettle();
    });
  }
}
