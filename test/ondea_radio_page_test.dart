// Radio page, station page and Explorer shelf against a fake directory.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_cache.dart';
import 'package:musify/ongaku/radio/radio_page.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;

Map<String, Object?> _station(String uuid, String name, String tag) => {
  'stationuuid': uuid,
  'name': name,
  'url_resolved': 'https://stream.example.org/$tag',
  'favicon': '',
  'tags': tag,
  'country': 'United States',
  'countrycode': 'US',
  'codec': 'MP3',
  'bitrate': 192,
  'clickcount': 50,
  'lastcheckok': 1,
};

RadioBrowserClient _fakeDirectory({required bool online}) => RadioBrowserClient(
  client: MockClient((request) async {
    if (!online) throw http.ClientException('offline');
    final tag = request.url.queryParameters['tag'] ?? 'pop';
    return http.Response(
      jsonEncode([
        _station('11111111-1111-4111-8111-111111111111', 'KEXP', tag),
        _station('22222222-2222-4222-8222-222222222222', 'WNYC $tag', tag),
      ]),
      200,
    );
  }),
  discoverHosts: () async => const [],
  cache: MemoryRadioCache(),
  requestTimeout: const Duration(milliseconds: 100),
);

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_radio');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    nowPlayingStream = () => const Stream.empty();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<void> pumpPage(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(page));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('sections, favourite star and station page', (tester) async {
    RadioBrowserClient.shared = _fakeDirectory(online: true);
    userLikedRadioStations.value = [];
    await pumpPage(tester, const OndeaRadioPage());

    expect(find.text('Radio'), findsWidgets);
    expect(find.text('Genres'), findsOneWidget);
    expect(find.text('KEXP'), findsWidgets);
    expect(find.text('Classique'), findsOneWidget, reason: 'genre chip');

    // Star a station: it joins the favourites (Musify's list of ids).
    await tester.tap(find.byTooltip('Ajouter aux favoris').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(userLikedRadioStations.value, hasLength(1));
    expect(userLikedRadioStations.value.single, startsWith('rb_'));
    expect(find.text('Favoris'), findsOneWidget);

    // Station page.
    await tester.tap(find.byTooltip('Fiche de la station').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Écouter'), findsOneWidget);
    expect(find.text('192 kbit/s'), findsOneWidget);
    expect(find.text('MP3'), findsOneWidget);
  });

  testWidgets('without the directory: the built-in stations', (tester) async {
    RadioBrowserClient.shared = _fakeDirectory(online: false);
    await pumpPage(tester, const OndeaRadioPage());
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Stations intégrées'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Capital London'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Capital London'), findsOneWidget);
  });

  testWidgets('small phone with large text, and a tablet', (tester) async {
    RadioBrowserClient.shared = _fakeDirectory(online: true);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final size in [const Size(320, 640), const Size(1280, 800)]) {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      await tester.pumpWidget(_app(const OndeaRadioPage()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('KEXP'), findsWidgets);
      expect(tester.takeException(), isNull);
    }
    tester.view.reset();
  });

  testWidgets('Explorer shelf', (tester) async {
    RadioBrowserClient.shared = _fakeDirectory(online: true);
    await pumpPage(
      tester,
      const Scaffold(body: SingleChildScrollView(child: OndeaRadioShelf())),
    );
    expect(find.text('KEXP'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
  });
}
