// Breeze 2.3 « Mix du jour »: made once a day and kept (the network is
// asked once), offline from the downloads only and not kept, the next
// day's mix avoids yesterday's songs; the page shows the mix with
// Enregistrer and Télécharger. Made-up songs, no network.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/decouverte/daily_mix_page.dart';
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/l10n/decouverte_strings.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';

String _id(String key) => key.padRight(11, '0').substring(0, 11);

Map<String, dynamic> _song(String key, {String? artist}) => {
  'ytid': _id(key),
  'title': 'Song $key',
  'artist': artist ?? 'Artist $key',
  'duration': 200,
};

List<Map<String, dynamic>> _many(String prefix, int n) => [
  for (var i = 0; i < n; i++) _song('$prefix$i'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DateTime now;
  var online = true;
  var asked = 0;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_daily');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => directory.path,
        );
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    now = DateTime(2026, 12, 10, 9);
    online = true;
    asked = 0;
    BreezeDailyMix.store = MemoryDecouverteStore();
    BreezeDailyMix.clock = () => now;
    BreezeDailyMix.online = () => online;
    BreezeDailyMix.inputs = () => DailyMixInputs(
      liked: _many('like', 30),
      topSongs: _many('top', 20),
      recent: _many('top', 5),
      downloads: [..._many('like', 3), ..._many('dl', 4)],
    );
    BreezeDailyMix.discover = (key, seeds) async {
      asked++;
      return _many('new$asked', 20);
    };
  });

  test('made once a day, kept, then avoided the next day', () async {
    final first = await BreezeDailyMix.today();
    expect(first.songs, hasLength(30));
    expect(first.offline, isFalse);
    expect(first.day, '2026-12-10');
    expect(asked, 1);

    // Later the same day, even offline: the same mix, no request.
    now = DateTime(2026, 12, 10, 22);
    online = false;
    final again = await BreezeDailyMix.today();
    expect(again.ids, first.ids);
    expect(asked, 1);

    // The next day: a new one, without yesterday's songs where possible.
    online = true;
    now = DateTime(2026, 12, 11, 8);
    final next = await BreezeDailyMix.today();
    expect(next.day, '2026-12-11');
    expect(asked, 2);
    expect(next.previous, first.ids);
    expect(next.ids.intersection(first.ids).length, lessThan(10));
  });

  test('offline with nothing kept: downloads only, not kept', () async {
    online = false;
    final mix = await BreezeDailyMix.today();
    final downloads = {
      ..._many('like', 3).map((s) => s['ytid']),
      ..._many('dl', 4).map((s) => s['ytid']),
    };
    expect(mix.offline, isTrue);
    expect(mix.songs, hasLength(7));
    expect(mix.ids.every(downloads.contains), isTrue);
    expect(asked, 0);
    expect(BreezeDailyMix.kept(), isNull);
  });

  testWidgets('page: the mix with Enregistrer and Télécharger', (tester) async {
    await tester.runAsync(() async {
      final strings = DecouverteStrings.forLanguage('fr');
      tester.view.physicalSize = const Size(390, 844) * 3;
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
          home: const BreezeDailyMixPage(),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(find.text(strings.dailyMix), findsWidgets);
      expect(find.text('10 déc. · 30 titres'), findsOneWidget);
      expect(find.byKey(const ValueKey('breeze-daily-save')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('breeze-daily-download')),
        findsOneWidget,
      );
    });
  });
}
