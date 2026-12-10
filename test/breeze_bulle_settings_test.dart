// Breeze 2.4: the two rows of Paramètres > Lecture > Paroles, the glass
// dialog before Android's « Afficher par-dessus les autres applis » page,
// and the text size sheet.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/bulle/bulle_channel.dart';
import 'package:musify/ongaku/bulle/bulle_settings.dart';
import 'package:musify/ongaku/bulle/bulle_settings_rows.dart';

class _FakeChannel implements BulleChannel {
  bool allowed = false;
  bool grantOnReturn = false;
  int opened = 0;

  @override
  Future<bool> canDrawOverlays() async => allowed;

  @override
  Future<bool> openOverlaySettings() async {
    opened++;
    if (grantOnReturn) allowed = true;
    return true;
  }

  @override
  Future<void> showBubble(BubblePayload p, Map<String, String> l) async {}

  @override
  Future<void> hideBubble() async {}

  @override
  Future<void> setLockLine(String mediaId, String line) async {}

  @override
  Future<void> clearLockLine() async {}

  @override
  void listen({
    required void Function(String mediaId) onClosed,
    required void Function() onOpenPlayer,
  }) {}
}

void main() {
  // No Hive box: the settings stay in memory (StoredSetting skips the
  // write), so no write is left pending in the test's fake time.
  late _FakeChannel channel;

  setUp(() {
    channel = _FakeChannel();
    breezeBulleChannel = channel;
    breezeWaitForAppReturn = () async {};
    breezeFloatingLyrics.value = false;
    breezeLockScreenLyrics.value = false;
    breezeFloatingLyricsSize.value = 'medium';
  });

  Future<void> pumpRows(WidgetTester tester, {String language = 'fr'}) =>
      tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ListView(
                children: [
                  breezeFloatingLyricsEntry(context),
                  breezeLockScreenLyricsEntry(context),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('both rows, off by default', (tester) async {
    await pumpRows(tester);
    expect(find.text('Paroles flottantes'), findsOneWidget);
    expect(find.text("Paroles sur l'écran verrouillé"), findsOneWidget);
    final switches = tester.widgetList<Switch>(find.byType(Switch));
    expect(switches.map((s) => s.value), [false, false]);
    // The text size shows only once the bubble is on.
    expect(find.text('Taille du texte'), findsNothing);
  });

  testWidgets('granted: dialog, Android page, on, text size', (tester) async {
    channel.grantOnReturn = true;
    await pumpRows(tester);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('autorisez Breeze'), findsOneWidget);
    await tester.tap(find.text('Continuer'));
    await tester.pumpAndSettle();
    expect(channel.opened, 1);
    expect(breezeFloatingLyrics.value, isTrue);
    expect(find.text('Taille du texte'), findsOneWidget);
    expect(find.text('Moyenne'), findsOneWidget);

    await tester.tap(find.text('Taille du texte'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('breeze-bubble-size-large')));
    await tester.pumpAndSettle();
    expect(breezeFloatingLyricsSize.value, 'large');
  });

  testWidgets('cancelled: the switch goes back off', (tester) async {
    await pumpRows(tester);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(channel.opened, 0);
    expect(breezeFloatingLyrics.value, isFalse);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('already allowed: no dialog', (tester) async {
    channel.allowed = true;
    await pumpRows(tester);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.text('Continuer'), findsNothing);
    expect(breezeFloatingLyrics.value, isTrue);
  });

  testWidgets('lock screen row needs no permission', (tester) async {
    await pumpRows(tester, language: 'en');
    expect(find.text('Lyrics on the lock screen'), findsOneWidget);
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    expect(breezeLockScreenLyrics.value, isTrue);
    expect(channel.opened, 0);
  });

  testWidgets('large text: no overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    channel.allowed = true;
    breezeFloatingLyrics.value = true;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Builder(
              builder: (context) => ListView(
                children: [
                  breezeFloatingLyricsEntry(context),
                  breezeLockScreenLyricsEntry(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
