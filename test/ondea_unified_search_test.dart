// Unified search page with fake sources: history and Browse while empty,
// every source at once, the top result, filter chips, files on the phone.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/ongaku/radio/radio_library.dart' show genreTagForQuery;
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/radio/radio_widgets.dart' show nowPlayingStream;
import 'package:musify/ongaku/search/unified_search.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/transfert/transfer_apps.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';
import 'package:musify/ongaku/transfert/transfer_queue.dart';
import 'package:musify/ongaku/transfert/transfer_readers.dart';
import 'package:musify/ongaku/transfert/transfer_service.dart';
import 'package:musify/ongaku/transfert/transfer_store.dart';
import 'package:musify/screens/search_page.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

const _station = WorldStation(
  id: 'rb_96062a7b-0601-11e8-ae97-52543be04c81',
  uuid: '96062a7b-0601-11e8-ae97-52543be04c81',
  name: 'Daft Radio',
  streamUrl: 'https://stream.example.org/daft',
  country: 'France',
  countryCode: 'FR',
  tags: ['electronic'],
  bitrate: 128,
);

final _localSong = <String, dynamic>{
  'id': 'local_1',
  'ytid': 'local_1',
  'title': 'Harder Better (demo)',
  'artist': 'Daft Punk',
  'album': 'Home Tapes',
  'audioPath': '/music/demo.mp3',
  'highResImage': '',
  'lowResImage': '',
  'isLive': false,
  'isLocal': true,
};

OndeaSearchSources _fakeSources(List<String> asked) => OndeaSearchSources(
  songs: (q) async {
    asked.add('songs:$q');
    return q == 'nothing'
        ? const []
        : [
            {
              'ytid': 'song1',
              'title': 'One More Time',
              'artist': 'Daft Punk',
              'highResImage': '',
              'lowResImage': '',
              'duration': 320,
              'isLive': false,
            },
          ];
  },
  artists: (q) async {
    asked.add('artists:$q');
    return q == 'nothing'
        ? const []
        : [
            {'ytid': 'UCdaft', 'title': 'Daft Punk', 'image': ''},
          ];
  },
  albums: (q) async => q == 'nothing'
      ? const []
      : [
          {'ytid': 'MPREdiscovery', 'title': 'Discovery', 'image': ''},
        ],
  playlists: (q) async => q == 'nothing'
      ? const []
      : [
          {'ytid': 'PLfrench', 'title': 'French Touch', 'image': ''},
        ],
  radios: (q, {online = true}) async =>
      q == 'nothing' ? const [] : const [_station],
  phone: (q) => searchPhoneSongs(q, [_localSong]),
  suggestions: (q) async => ['$q punk', '$q punk live'],
);

/// Reads nothing: an import stays at « Lecture de la playlist… ».
class _SilentReader implements TransferReader {
  @override
  Future<PlaylistLink> resolve(PlaylistLink link) async => link;

  @override
  Future<TransferSource> read(PlaylistLink link) =>
      Completer<TransferSource>().future;
}

class _NoLibrary implements TransferLibrary {
  @override
  String create(String name, String? image, List<Map<String, dynamic>> songs) =>
      'p1';

  @override
  int addSongs(String playlistId, List<Map<String, dynamic>> songs) => 0;

  @override
  bool exists(String playlistId) => false;
}

OndeaTransfer _fakeTransfer() => OndeaTransfer(
  store: MemoryTransferStore(),
  detector: MusicAppDetector(supportedOverride: false),
  readClipboard: () async => null,
  queue: (store) => TransferQueue(
    reader: _SilentReader(),
    matcher: (tracks, {required onProgress}) => throw UnimplementedError(),
    library: _NoLibrary(),
    store: store,
    fallbackName: (link) => link.service.label,
  ),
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
    directory = await Directory.systemTemp.createTemp('ondea_search');
    Hive.init(directory.path);
    // In memory: writes made inside a widget test's fake clock never wait
    // on the disk.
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

  setUp(() {
    searchHistoryNotifier.value = ['city pop', 'joe hisaishi'];
    OndeaVoiceSearch.debugAvailable = null;
  });

  Future<void> pumpPhone(WidgetTester tester, Widget app) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pump();
  }

  testWidgets('empty field: recent searches, Browse, no microphone', (
    tester,
  ) async {
    await pumpPhone(tester, _app(_fakeSources([])));

    expect(find.text('Recherches récentes'), findsOneWidget);
    expect(find.text('city pop'), findsOneWidget);
    expect(find.text('Parcourir'), findsOneWidget);
    expect(find.text('Jazz'), findsOneWidget);
    expect(find.byKey(const ValueKey('ondea-voice-search')), findsNothing);
    expect(find.byKey(const ValueKey('ondea-search-filters')), findsNothing);
  });

  testWidgets('microphone shows when a recognition service exists', (
    tester,
  ) async {
    OndeaVoiceSearch.debugAvailable = true;
    await pumpPhone(tester, _app(_fakeSources([])));
    await tester.pump();
    expect(find.byKey(const ValueKey('ondea-voice-search')), findsOneWidget);
  });

  testWidgets('one search asks every source, then filters narrow it', (
    tester,
  ) async {
    final asked = <String>[];
    await pumpPhone(tester, _app(_fakeSources(asked)));

    await tester.enterText(find.byType(TextField), 'daft punk');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(asked, containsAll(['songs:daft punk', 'artists:daft punk']));
    expect(searchHistoryNotifier.value.first, 'daft punk');

    // Chips under the field.
    for (final label in [
      'Tout',
      'Titres',
      'Artistes',
      'Albums',
      'Playlists',
      'Radios',
      'Sur le téléphone',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }

    // The artist's name is exactly the query: it is the top result.
    final top = find.byKey(const ValueKey('ondea-top-result'));
    expect(top, findsOneWidget);
    expect(
      find.descendant(of: top, matching: find.text('Daft Punk')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: top, matching: find.text('Artiste')),
      findsOneWidget,
    );

    // Sections of every source.
    expect(find.text('One More Time'), findsOneWidget);
    expect(find.text('Discovery'), findsOneWidget);
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Daft Radio'),
      300,
      scrollable: page,
    );
    expect(find.text('Daft Radio'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Harder Better (demo)'),
      300,
      scrollable: page,
    );
    expect(find.text('Harder Better (demo)'), findsOneWidget);

    // Radios only.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pump(const Duration(milliseconds: 400));
    Finder chip(String label) => find.descendant(
      of: find.byKey(const ValueKey('ondea-search-filters')),
      matching: find.text(label),
    );
    await tester.ensureVisible(chip('Radios'));
    await tester.pump();
    await tester.tap(chip('Radios'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Daft Radio'), findsOneWidget);
    expect(find.text('One More Time'), findsNothing);
    expect(find.byKey(const ValueKey('ondea-top-result')), findsNothing);

    // Files on the phone only.
    await tester.ensureVisible(chip('Sur le téléphone'));
    await tester.pump();
    await tester.tap(chip('Sur le téléphone'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Harder Better (demo)'), findsOneWidget);
    expect(find.text('Daft Radio'), findsNothing);
  });

  testWidgets('tablet with large text lays out without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 820) * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_app(_fakeSources([])));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'daft punk');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('ondea-top-result')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('nothing found says so', (tester) async {
    await pumpPhone(tester, _app(_fakeSources([])));
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Aucun résultat pour « nothing »'), findsOneWidget);
  });

  testWidgets('typing shows suggestions, a tap searches it', (tester) async {
    final asked = <String>[];
    await pumpPhone(tester, _app(_fakeSources(asked)));
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'daft');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(find.text('daft punk live'), findsOneWidget);
    await tester.tap(find.text('daft punk live'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(asked, contains('songs:daft punk live'));
  });

  group('a playlist link in the field', () {
    const spotify = 'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M';
    late OndeaTransfer transfer;

    setUp(() => OndeaTransfer.instance = transfer = _fakeTransfer());

    testWidgets('is offered for import, not searched', (tester) async {
      final asked = <String>[];
      final sources = _fakeSources(asked);
      await pumpPhone(tester, _app(sources));
      await tester.enterText(find.byType(TextField), '$spotify?si=abc');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      expect(find.text('Importer cette playlist ?'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      // The link went to no source, no suggestion, no history.
      expect(find.textContaining('punk'), findsNothing);
      expect(find.text('Parcourir'), findsNothing);
      expect(asked, isEmpty);

      await tester.tap(find.widgetWithText(FilledButton, 'Importer'));
      await tester.pump();
      expect(transfer.queue.jobs.single.link.url, spotify);
      expect(find.text('Importer cette playlist ?'), findsNothing);
      expect(find.text('Parcourir'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(searchHistoryNotifier.value, ['city pop', 'joe hisaishi']);
    });

    testWidgets('an album, imported from the keyboard', (tester) async {
      final asked = <String>[];
      await pumpPhone(tester, _app(_fakeSources(asked)));
      await tester.enterText(
        find.byType(TextField),
        'https://www.deezer.com/fr/album/302127',
      );
      await tester.pump();
      expect(find.text('Importer cet album ?'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(transfer.queue.jobs.single.link.key, 'deezer:album:302127');
      expect(asked, isEmpty);
    });

    testWidgets('results leave for the card, and come back', (tester) async {
      final asked = <String>[];
      await pumpPhone(tester, _app(_fakeSources(asked)));
      await tester.enterText(find.byType(TextField), 'daft');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('One More Time'), findsOneWidget);

      await tester.enterText(find.byType(TextField), spotify);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('One More Time'), findsNothing);
      expect(find.text('Importer cette playlist ?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'daft');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Importer cette playlist ?'), findsNothing);
      expect(find.text('One More Time'), findsOneWidget);
      expect(transfer.queue.jobs, isEmpty);
    });

    testWidgets("a song's link is still searched; nothing offline", (
      tester,
    ) async {
      final asked = <String>[];
      await pumpPhone(tester, _app(_fakeSources(asked)));
      const song = 'https://youtube.com/watch?v=dQw4w9WgXcQ&list=PLabcdefghijk';
      await tester.enterText(find.byType(TextField), song);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(asked, contains('songs:$song'));

      offlineMode.value = true;
      addTearDown(() => offlineMode.value = false);
      await tester.enterText(find.byType(TextField), spotify);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Importer cette playlist ?'), findsNothing);
    });
  });

  test('phone search ignores case, accents and word order', () {
    final songs = [
      {'title': 'Été indien', 'artist': 'Joe Dassin', 'album': ''},
      {'title': 'Other', 'artist': 'Été', 'album': ''},
      {'title': 'Nope', 'artist': 'X', 'album': ''},
    ];
    expect(searchPhoneSongs('indien ete', songs).map((s) => s['title']), [
      'Été indien',
    ]);
    expect(searchPhoneSongs('ETE', songs).map((s) => s['title']), [
      'Été indien',
      'Other',
    ], reason: 'title matches first');
    expect(searchPhoneSongs('  ', songs), isEmpty);
  });

  test('top result: best match, ties to artists, else the first song', () {
    const station = _station;
    expect(
      pickTopResult(
        'daft radio',
        songs: [
          {'title': 'Daft'},
        ],
        radios: [station],
      )?.kind,
      SearchKind.radios,
    );
    expect(
      pickTopResult(
        'daft punk',
        songs: [
          {'title': 'Daft Punk'},
        ],
        artists: [
          {'title': 'Daft Punk'},
        ],
      )?.kind,
      SearchKind.artists,
    );
    expect(
      pickTopResult(
        'zzz',
        artists: [
          {'title': 'A'},
        ],
        songs: [
          {'title': 'B'},
        ],
      )?.kind,
      SearchKind.songs,
    );
    expect(pickTopResult('x'), isNull);
    expect(genreTagForQuery('Électro'), 'electronic');
    expect(genreTagForQuery('jazz'), 'jazz');
    expect(genreTagForQuery('daft punk'), isNull);
  });
}
