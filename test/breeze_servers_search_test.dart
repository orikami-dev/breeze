// Breeze 2.1: the « Serveurs » chip of the unified search, shown only once
// a server is added, with fake sources.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show nowPlayingStream;
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/screens/search_page.dart';

final _serverSong = <String, dynamic>{
  'ytid': 'src:subsonic:bbbbbbbbbbbb:tr-1',
  'source': 'subsonic',
  'title': 'So What (live)',
  'artist': 'Miles Davis',
  'image': '',
  'lowResImage': '',
  'highResImage': '',
  'duration': 545,
  'isLive': false,
};

OndeaSearchSources _sources({
  required bool servers,
  required List<String> asked,
}) => OndeaSearchSources(
  songs: (q) async => const [],
  artists: (q) async => const [],
  albums: (q) async => const [],
  playlists: (q) async => const [],
  radios: (q, {online = true}) async => const [],
  phone: (q) => const [],
  suggestions: (q) async => const [],
  servers: (q) async {
    asked.add(q);
    return [_serverSong];
  },
  serversAvailable: () => servers,
);

Widget _app(OndeaSearchSources sources) => MaterialApp(
  locale: const Locale('fr'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: [
    AppLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: SearchPage(sources: sources),
);

void main() {
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_servers_search');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name, bytes: Uint8List(0));
    }
    nowPlayingStream = () => const Stream.empty();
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

  setUp(() => OndeaVoiceSearch.debugAvailable = null);

  Future<void> search(WidgetTester tester, OndeaSearchSources sources) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(sources));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'so what');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder chip(String label) => find.descendant(
    of: find.byKey(const ValueKey('ondea-search-filters')),
    matching: find.text(label),
  );

  testWidgets('no server: no chip, the servers are not asked', (tester) async {
    final asked = <String>[];
    await search(tester, _sources(servers: false, asked: asked));
    expect(chip('Tout'), findsOneWidget);
    expect(chip('Serveurs'), findsNothing);
    expect(asked, isEmpty);
    expect(find.text('So What (live)'), findsNothing);
  });

  testWidgets('a server: its songs, and a chip that keeps only them', (
    tester,
  ) async {
    final asked = <String>[];
    await search(tester, _sources(servers: true, asked: asked));
    expect(asked, ['so what']);
    expect(find.text('So What (live)'), findsWidgets);

    await tester.ensureVisible(chip('Serveurs'));
    await tester.pump();
    await tester.tap(chip('Serveurs'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('So What (live)'), findsWidgets);
    expect(find.byKey(const ValueKey('ondea-top-result')), findsNothing);
  });
}
