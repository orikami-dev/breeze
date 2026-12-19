// Breeze 3.1, lot tv: the pages opened from the TV pages are TV pages too
// (a playlist, an album, a mix, the favourites, an artist, Explore's browse
// pages, the library's lists). The real app (router, shell, pages) in TV
// mode: the remote starts on « Lire », OK on « Lire » and on a song asks the
// player for the right songs (a recording transport, never the real
// handler), Up/Down/Left/Right reach every control and Left reaches the
// rail, a long list stays lazy with the focus in view, Back comes back to
// the card that opened the page, large text (130 %) fits at 960 x 540 and
// 1920 x 1080. A phone keeps its pages.
//
// Captures (1920 x 1080 pixels, dark and light):
//   flutter test test/breeze_tv_pages_test.dart \
//     --dart-define=ONGAKU_SHOTS=true --dart-define=ONGAKU_SHOTS_DIR=/tmp/tv31
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/rendering.dart'
    show
        RenderAnimatedOpacity,
        RenderOffstage,
        RenderOpacity,
        RenderParagraph,
        RenderRepaintBoundary,
        debugDisableShadows;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/theme/ongaku_theme.dart';
import 'package:musify/ongaku/tv/tv_artist.dart';
import 'package:musify/ongaku/tv/tv_collections.dart';
import 'package:musify/ongaku/tv/tv_focus.dart';
import 'package:musify/ongaku/tv/tv_grid.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/ongaku/tv/tv_routes.dart';
import 'package:musify/ongaku/tv/tv_shell.dart';
import 'package:musify/ongaku/tv/tv_widgets.dart';
import 'package:musify/screens/playlist_page.dart';
import 'package:musify/screens/user_songs_page.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/theme/app_themes.dart' as themes;

const _shots = bool.fromEnvironment('ONGAKU_SHOTS');
const _shotsDir = String.fromEnvironment(
  'ONGAKU_SHOTS_DIR',
  defaultValue: '/tmp/tv31-shots',
);

final _transport = _Transport();
final _platformCalls = <String>[];

/// Covers drawn for the captures (no network in tests); empty otherwise.
final _covers = <String>[];
String _cover(int i) => _covers.isEmpty ? '' : _covers[i % _covers.length];

const _titles = [
  ('Nuit sur la ville', 'Les Ondes'),
  ('Rue des Lilas', 'Clémence Arnaud'),
  ('Marée basse', 'Port-Neuf'),
  ('Les heures bleues', 'Élise Garnier'),
  ('Soleil de minuit', 'Atelier Nord'),
  ('Café des sables', 'Jules Marchal'),
  ('Dernier métro', 'Brume Lente'),
  ('Vent du large', 'Port-Neuf'),
  ('Pluie fine', 'Les Ondes'),
  ('Rive gauche', 'Clémence Arnaud'),
];

List<Map<String, dynamic>> _songs(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    {
      'ytid': '${prefix}id${i.toString().padLeft(7, '0')}',
      'title': _titles[i % _titles.length].$1,
      'artist': _titles[i % _titles.length].$2,
      'image': _cover(i),
      'lowResImage': _cover(i),
      'duration': 180 + i * 7,
    },
];

const _playlistId = 'customId-tv31';

Map<String, dynamic> _playlist(int count) => {
  'ytid': _playlistId,
  'title': 'Soirée vinyle',
  'source': 'user-created',
  'image': _cover(8),
  'list': _songs('pl', count),
};

/// An artist with its popular songs, albums, singles and related artists.
Map<String, dynamic> _artist() => {
  'ytid': 'UCtv31',
  'title': 'Les Ondes',
  'image': _cover(6),
  'monthlyListeners': '1,2 M auditeurs par mois',
  'topSongs': [
    for (final song in _songs('top', 5)) {'song': song, 'playCount': '1 M'},
  ],
  'releases': [
    for (var i = 0; i < 6; i++)
      {
        'ytid': 'MPREtv$i',
        'title': [
          'Lumières',
          'Marées',
          'Heures',
          'Boréal',
          'Escales',
          'Quais',
        ][i],
        'image': _cover(i),
        'year': '${2019 + i}',
        'releaseType': i < 4 ? 'album' : 'single',
      },
  ],
  'relatedArtists': [
    for (var i = 0; i < 5; i++)
      {'ytid': 'UCrel$i', 'title': _titles[i + 1].$2, 'image': _cover(i + 3)},
  ],
};

Future<Uint8List> _shotCover(int from, int to, int seed) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const size = Size(400, 400);
  const spots = [
    (Offset(260, 150), 90.0, Offset(120, 290), 60.0),
    (Offset(130, 130), 70.0, Offset(280, 280), 100.0),
    (Offset(200, 210), 120.0, Offset(320, 90), 40.0),
    (Offset(300, 300), 80.0, Offset(90, 110), 55.0),
  ];
  final (a, ra, b, rb) = spots[seed % spots.length];
  canvas
    ..drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
          seed.isEven ? Offset.zero : const Offset(400, 0),
          seed.isEven ? const Offset(400, 400) : const Offset(0, 400),
          [Color(from), Color(to)],
        ),
    )
    ..drawCircle(a, ra, Paint()..color = Colors.white.withValues(alpha: 0.25))
    ..drawCircle(b, rb, Paint()..color = Colors.black.withValues(alpha: 0.2));
  final image = await recorder.endRecording().toImage(400, 400);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

const _palette = [
  (0xFF3949AB, 0xFFE91E63),
  (0xFF00897B, 0xFF1A237E),
  (0xFFFF8F00, 0xFFC62828),
  (0xFF8E24AA, 0xFF00ACC1),
  (0xFF43A047, 0xFF0D47A1),
  (0xFFF06292, 0xFFFFB74D),
  (0xFF5E35B1, 0xFF26A69A),
  (0xFF0277BD, 0xFF80DEEA),
  (0xFFD84315, 0xFF4A148C),
  (0xFF2E7D32, 0xFFCDDC39),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tv31');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    OndeaVoiceSearch.debugAvailable = false;
    BreezeTvTransport.instance = _transport;
    breezeTvArtistLoader = (id, data) async => _artist();
    breezeTvArtistCatalog = (artist) async => _songs('cat', 12);
    if (_shots) {
      await _loadFonts();
      for (var i = 0; i < _palette.length; i++) {
        final (from, to) = _palette[i];
        final path = '${directory.path}/tv31-cover-$i.png';
        await File(path).writeAsBytes(await _shotCover(from, to, i));
        _covers.add(path);
      }
    }
  });

  tearDownAll(() async {
    BreezeTv.debugSet(false);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() {
    BreezeTv.debugSet(true);
    offlineMode.value = false;
    ondeaHomeFeedSource = _NoConnection();
    userRecentlyPlayed.value = _songs('rc', 8);
    userLikedSongsList.value = _songs('lk', 6);
    userOfflineSongs.value = [];
    userCustomPlaylists.value = [_playlist(40)];
    userLikedPlaylists.value = [];
    _transport.calls.clear();
    _platformCalls.clear();
  });

  Future<void> start(
    WidgetTester tester, {
    Size size = const Size(960, 540),
    ThemeMode mode = ThemeMode.dark,
    String path = '/home',
    double text = 1,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(_App(mode: mode));
    NavigationManager.router.go(path);
    await _pump(tester);
  }

  FocusNode? focused() => FocusManager.instance.primaryFocus;

  bool inRail() =>
      focused()?.context?.findAncestorWidgetOfExactType<BreezeTvShell>() !=
          null &&
      ((focused()?.debugLabel?.startsWith('Breeze TV tab') ?? false) ||
          (focused()?.debugLabel?.startsWith('Breeze TV rail') ?? false));

  Key? around<T extends Widget>() =>
      focused()?.context?.findAncestorWidgetOfExactType<T>()?.key;

  bool inside(Key key) {
    final context = focused()?.context;
    if (context == null) return false;
    if (context.widget.key == key) return true;
    var found = false;
    context.visitAncestorElements((e) {
      found = e.widget.key == key;
      return !found;
    });
    return found;
  }

  /// The key of the song row (or grid line) around the focus.
  String? rowKey() {
    final context = focused()?.context;
    String? key;
    context?.visitAncestorElements((e) {
      final k = e.widget.key;
      if (k is ValueKey<String> &&
          (k.value.startsWith('breeze-tv-song-') ||
              k.value.startsWith('breeze-tv-grid-'))) {
        key = k.value;
        return false;
      }
      return true;
    });
    return key;
  }

  int? item() {
    final label = focused()?.debugLabel ?? '';
    if (!label.startsWith('Breeze TV item ')) return null;
    return int.parse(label.substring('Breeze TV item '.length));
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await _pump(tester, frames: 5);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    // The page slides away before the one under it takes the remote.
    await _pump(tester, frames: 10);
  }

  Future<void> holdOk(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 750));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await _pump(tester, frames: 6);
  }

  /// The focused widget is on the screen, whole.
  void inView(WidgetTester tester, String reason) {
    final box = focused()!.context!.findRenderObject()! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final screen = Offset.zero & tester.view.physicalSize / 2;
    expect(screen.contains(rect.topLeft), isTrue, reason: reason);
    expect(
      screen.contains(rect.bottomRight - const Offset(1, 1)),
      isTrue,
      reason: reason,
    );
  }

  /// Opens [path] over the TV page of its tab, as a card would.
  Future<void> open(WidgetTester tester, String path, {Object? extra}) async {
    unawaited(NavigationManager.router.push(path, extra: extra));
    await _pump(tester);
  }

  /// Every control of the page is reached with the arrows; the focus is
  /// never lost; Left reaches the rail and Right comes back.
  Future<Set<String>> walk(WidgetTester tester, String page) async {
    final seen = <String>{};
    void note() {
      final node = focused();
      expect(node, isNotNull, reason: '$page: focus lost');
      expect(node, isNot(isA<FocusScopeNode>()), reason: '$page: no widget');
      expect(node!.context?.mounted, isTrue, reason: '$page: invisible');
      final k = node.context?.widget.key;
      seen.add(
        rowKey() ??
            (k is ValueKey ? k.value.toString() : null) ??
            node.debugLabel ??
            '',
      );
      for (final key in [
        'breeze-tv-list-play',
        'breeze-tv-list-shuffle',
        'breeze-tv-list-like',
        'breeze-tv-list-download',
        'breeze-tv-list-all',
      ]) {
        if (inside(ValueKey(key))) seen.add(key);
      }
      expect(tester.takeException(), isNull, reason: page);
    }

    note();
    // The header: Right along its buttons.
    for (var i = 0; i < 5; i++) {
      await key(tester, LogicalKeyboardKey.arrowRight);
      note();
    }
    // Down to the end, Right in each row on the way.
    for (var i = 0; i < 60; i++) {
      await key(tester, LogicalKeyboardKey.arrowDown);
      note();
      await key(tester, LogicalKeyboardKey.arrowRight);
      note();
      inView(tester, '$page: the focus stays in view');
    }
    for (var i = 0; i < 14 && !inRail(); i++) {
      await key(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(inRail(), isTrue, reason: '$page: Left reaches the rail');
    await key(tester, LogicalKeyboardKey.arrowRight);
    expect(inRail(), isFalse, reason: '$page: Right leaves the rail');
    return seen;
  }

  testWidgets('a playlist: the remote starts on Lire, Lire and a song play '
      'the right songs, OK held gives the actions, the list stays lazy and '
      'in view, Back comes back to the card', (tester) async {
    await tester.runAsync(() async {
      await start(tester, path: '/library');
      // Library > Playlists shelf: the playlist's card.
      for (
        var i = 0;
        i < 6 &&
            around<BreezeTvRow>() !=
                const ValueKey('breeze-tv-library-playlists');
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(
        around<BreezeTvRow>(),
        const ValueKey('breeze-tv-library-playlists'),
      );
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvPlaylistPage), findsOneWidget);
      expect(find.byType(PlaylistPage), findsNothing);
      expect(find.text('Soirée vinyle'), findsWidgets);
      // The remote is on « Lire ».
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'all plid0000000 40');
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-list-shuffle')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'shuffle 40');
      // Breeze 3.1.1: Right: « Télécharger » (Right goes on to the next
      // line); Down: the songs; OK plays the list from that song.
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(inside(const ValueKey('breeze-tv-list-download')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(rowKey(), 'breeze-tv-song-0');
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(rowKey(), 'breeze-tv-song-2');
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'song plid0000002 @2 of 40');
      // OK held: the action list, Back closes it, the remote stays.
      await holdOk(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      await back(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsNothing);
      expect(rowKey(), 'breeze-tv-song-2');
      // A long list: the rows far down are not built until reached.
      expect(find.byKey(const ValueKey('breeze-tv-song-39')), findsNothing);
      for (var i = 0; i < 40; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(rowKey(), 'breeze-tv-song-39');
      inView(tester, 'the last song is in view');
      expect(find.byKey(const ValueKey('breeze-tv-song-0')), findsNothing);
      // Up all the way: back on the header, on « Télécharger » (the button
      // it had, on the second line at this size); Up again: « Lire ».
      for (var i = 0; i < 40; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      // ignore: avoid_print
      expect(inside(const ValueKey('breeze-tv-list-download')), isTrue);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      // Back: the library again, the remote on the playlist's card.
      await back(tester);
      expect(find.byType(BreezeTvPlaylistPage), findsNothing);
      expect(
        around<BreezeTvRow>(),
        const ValueKey('breeze-tv-library-playlists'),
      );
      expect(item(), 0);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a playlist: every control is reached, Left reaches the '
      'rail', (tester) async {
    await tester.runAsync(() async {
      userCustomPlaylists.value = [_playlist(8)];
      await start(tester, path: '/library');
      await open(tester, '/library/userSongs/liked');
      expect(find.byType(BreezeTvUserSongsPage), findsOneWidget);
      expect(find.byType(UserSongsPage), findsNothing);
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      final seen = await walk(tester, 'favoris');
      for (final key in [
        'breeze-tv-list-play',
        'breeze-tv-list-shuffle',
        'breeze-tv-list-download',
        for (var i = 0; i < 6; i++) 'breeze-tv-song-$i',
      ]) {
        expect(seen, contains(key), reason: key);
      }
    });
  });

  testWidgets('an artist: Lire plays its catalogue, its popular songs, '
      'albums, singles and related artists are reached; Back comes back', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await start(tester, path: '/search');
      await open(
        tester,
        '/search/artist/UCtv31',
        extra: {'ytid': 'UCtv31', 'title': 'Les Ondes'},
      );
      expect(find.byType(BreezeTvArtistPage), findsOneWidget);
      expect(find.text('Les Ondes'), findsWidgets);
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester, frames: 3);
      expect(_transport.calls.last, 'all catid0000000 12');
      // Down: the header's second line of buttons, then the popular songs.
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(inside(const ValueKey('breeze-tv-list-header')), isTrue);
      for (var i = 0; i < 3 && rowKey() == null; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(rowKey(), 'breeze-tv-song-0');
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'song topid0000000 @0 of 5');
      for (var i = 0; i < 5; i++) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-artist-albums'));
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 1);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-artist-singles'));
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-artist-related'));
      // Up: the albums, on the card they had.
      await key(tester, LogicalKeyboardKey.arrowUp);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-artist-albums'));
      expect(item(), 1);
      // Back to the header: every button is there.
      for (var i = 0; i < 8; i++) {
        await key(tester, LogicalKeyboardKey.arrowUp);
      }
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      final seen = await walk(tester, 'artist');
      for (final key in [
        'breeze-tv-list-shuffle',
        'breeze-tv-list-like',
        'breeze-tv-list-all',
      ]) {
        expect(seen, contains(key), reason: key);
      }
      await back(tester);
      expect(find.byType(BreezeTvArtistPage), findsNothing);
    });
  });

  testWidgets('a chart: a grid whose lines keep the column, Lire plays its '
      'songs, Back comes back to the chart card', (tester) async {
    await tester.runAsync(() async {
      await start(tester, path: '/explore');
      // Explorer > Classements: the third card (US).
      for (
        var i = 0;
        i < 4 &&
            around<BreezeTvRow>() != const ValueKey('breeze-tv-explore-charts');
        i++
      ) {
        await key(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-explore-charts'));
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 2);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester);
      expect(find.byType(BreezeTvBrowsePage), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      await _pump(tester, frames: 3);
      expect(_transport.calls.last, 'all chid0000000 14');
      // The grid: Down, Right twice, Down: the same column.
      await key(tester, LogicalKeyboardKey.arrowDown);
      final first = rowKey();
      expect(first, startsWith('breeze-tv-grid-'));
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(item(), 2);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(rowKey(), isNot(first));
      expect(item(), 2);
      // OK on a song card plays the chart from it.
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, startsWith('song chid'));
      // Left to the first column, then the rail.
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(inRail(), isTrue);
      await key(tester, LogicalKeyboardKey.arrowRight);
      // Back: Explorer, the remote on the US chart card.
      await back(tester);
      expect(find.byType(BreezeTvBrowsePage), findsNothing);
      expect(around<BreezeTvRow>(), const ValueKey('breeze-tv-explore-charts'));
      expect(item(), 2);
    });
  });

  testWidgets('the library lists and a mix are TV pages', (tester) async {
    await tester.runAsync(() async {
      userLikedPlaylists.value = [
        for (var i = 0; i < 7; i++)
          {
            'ytid': 'MPREalb$i',
            'title': 'Album $i',
            'artist': 'Artiste',
            'isAlbum': true,
            'list': _songs('al$i', 3),
          },
      ];
      await start(tester, path: '/library');
      for (final (path, page) in [
        ('/library/albums', BreezeTvLibraryGridPage),
        ('/library/playlists', BreezeTvLibraryGridPage),
        ('/library/allSongs', BreezeTvAllSongsPage),
        ('/library/userSongs/offline', BreezeTvUserSongsPage),
        ('/library/userSongs/recents', BreezeTvUserSongsPage),
      ]) {
        await open(tester, path);
        expect(find.byType(page), findsOneWidget, reason: path);
        expect(focused()?.context?.mounted, isTrue, reason: path);
        expect(inRail(), isFalse, reason: path);
        expect(tester.takeException(), isNull, reason: path);
        await back(tester);
      }
      // A mix (OndeaSongListPage on the phone).
      NavigationManager.router.go('/home');
      await _pump(tester);
      await open(
        tester,
        '/home/mix/m1',
        extra: {'title': 'Mix 1', 'number': 1, 'songs': _songs('mx', 9)},
      );
      expect(find.byType(BreezeTvMixPage), findsOneWidget);
      expect(inside(const ValueKey('breeze-tv-list-play')), isTrue);
      await key(tester, LogicalKeyboardKey.select);
      expect(_transport.calls.last, 'all mxid0000000 9');
    });
  });

  for (final size in const [Size(960, 540), Size(1920, 1080)]) {
    testWidgets('large text (130 %) fits at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await tester.runAsync(() async {
        userLikedPlaylists.value = [
          {
            'ytid': 'MPREalb0',
            'title': 'Un album au titre assez long pour deux lignes',
            'artist': 'Artiste',
            'isAlbum': true,
          },
        ];
        await start(tester, size: size, path: '/library', text: 1.3);
        for (final (path, extra) in <(String, Object?)>[
          ('/home/playlist/$_playlistId', null),
          ('/library/userSongs/liked', null),
          ('/library/albums', null),
          ('/library/artist/UCtv31', {'ytid': 'UCtv31', 'title': 'Les Ondes'}),
          ('/explore/chart/FR', null),
          (
            '/home/mix/m1',
            {'title': 'Mix 1', 'number': 1, 'songs': _songs('mx', 9)},
          ),
        ]) {
          await open(tester, path, extra: extra);
          expect(tester.takeException(), isNull, reason: path);
          // Down through the page: nothing overflows on the way.
          for (var i = 0; i < 4; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
            expect(tester.takeException(), isNull, reason: path);
          }
          await back(tester);
        }
      });
    });
  }

  // Breeze 3.1.1: every TV page, the rail, the player and the action list
  // keep their text and their controls inside the safe area of a TV
  // (5 % on each side: 48 x 27 at 960 x 540); only backgrounds go to the
  // edges.
  testWidgets('every TV page keeps its text and controls in the safe area', (
    tester,
  ) async {
    await tester.runAsync(() async {
      audioHandler.mediaItem.add(
        const MediaItem(id: 'tv-safe', title: 'Titre', artist: 'Artiste'),
      );
      userLikedPlaylists.value = [
        {
          'ytid': 'MPREalb0',
          'title': 'Un album',
          'artist': 'Artiste',
          'isAlbum': true,
        },
      ];
      await start(tester);
      final safe = BreezeTvLayer.safeInsets(const Size(960, 540));
      expect(safe, const EdgeInsets.fromLTRB(48, 27, 48, 27));
      final area = safe.deflateRect(Offset.zero & const Size(960, 540));
      void check(String page) {
        final wrong = _outside(area);
        expect(wrong, isEmpty, reason: '$page: ${wrong.join('\n')}');
      }

      for (final path in ['/home', '/explore', '/library', '/search']) {
        NavigationManager.router.go(path);
        await _pump(tester);
        check(path);
        // Down the page: the rows that come up stay inside too.
        for (var i = 0; i < 3; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        check('$path, lower');
      }
      NavigationManager.router.go('/library');
      await _pump(tester);
      for (final (path, extra) in <(String, Object?)>[
        ('/home/playlist/$_playlistId', null),
        ('/library/userSongs/liked', null),
        ('/library/albums', null),
        ('/library/artist/UCtv31', {'ytid': 'UCtv31', 'title': 'Les Ondes'}),
        ('/explore/chart/FR', null),
      ]) {
        await open(tester, path, extra: extra);
        check(path);
        for (var i = 0; i < 4; i++) {
          await key(tester, LogicalKeyboardKey.arrowDown);
        }
        check('$path, lower');
        await back(tester);
      }
      // The rail, open.
      for (var i = 0; i < 6 && !inRail(); i++) {
        await key(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(inRail(), isTrue);
      check('the rail');
      await key(tester, LogicalKeyboardKey.arrowRight);
      // The action list of a song.
      await open(tester, '/home/playlist/$_playlistId');
      // « Lire », « Télécharger » on the line below, then the songs.
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(rowKey(), 'breeze-tv-song-0');
      await holdOk(tester);
      expect(find.byKey(const ValueKey('breeze-tv-actions')), findsOneWidget);
      check('the actions');
      await back(tester);
      await back(tester);
      // Settings.
      NavigationManager.router.go('/settings');
      await _pump(tester);
      check('settings');
      // The player.
      NavigationManager.router.go('/home');
      await _pump(tester);
      unawaited(openBreezeTvPlayer(tester.element(find.byType(BreezeTvShell))));
      await _pump(tester);
      expect(find.byType(BreezeTvPlayerPage), findsOneWidget);
      check('the player');
      await back(tester);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a phone keeps its pages', (tester) async {
    BreezeTv.debugSet(false);
    final page = breezeTvPushed(const UserSongsPage(page: 'liked'));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await tester.pump();
    expect(find.byType(UserSongsPage), findsOneWidget);
    expect(find.byType(BreezeTvUserSongsPage), findsNothing);
    // Pages without a TV version are returned as they are.
    const other = SizedBox();
    expect(breezeTvPushed(other), same(other));
    expect(breezeTvPageFor(const PlaylistPage()), isA<BreezeTvPlaylistPage>());
  });

  group('captures', () {
    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      testWidgets('TV pages ${mode.name}', (tester) async {
        debugDisableShadows = false;
        await tester.runAsync(() async {
          final m = mode.name;
          userCustomPlaylists.value = [_playlist(14)];
          userLikedPlaylists.value = [
            for (var i = 0; i < 9; i++)
              {
                'ytid': 'MPREshot$i',
                'title': [
                  'Lumières',
                  'Printemps',
                  'Marées',
                  'Heures',
                  'Boréal',
                  'Escales',
                  'Quais',
                  'Rivages',
                  'Lisières',
                ][i],
                'artist': _titles[i].$2,
                'image': _cover(i),
                'isAlbum': true,
              },
          ];
          await start(tester, mode: mode, path: '/library');
          await open(tester, '/home/playlist/$_playlistId');
          await _capture(tester, 'tv-playlist-$m');
          for (var i = 0; i < 4; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          await _pump(tester);
          await _capture(tester, 'tv-playlist-song-$m');
          await holdOk(tester);
          await _capture(tester, 'tv-playlist-actions-$m');
          await back(tester);
          await back(tester);
          await open(
            tester,
            '/library/artist/UCtv31',
            extra: {'ytid': 'UCtv31', 'title': 'Les Ondes'},
          );
          await _capture(tester, 'tv-artist-$m');
          for (var i = 0; i < 6; i++) {
            await key(tester, LogicalKeyboardKey.arrowDown);
          }
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-artist-albums-$m');
          await back(tester);
          await open(tester, '/library/albums');
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-library-albums-$m');
          await back(tester);
          await open(tester, '/library/userSongs/liked');
          await _capture(tester, 'tv-liked-$m');
          await back(tester);
          NavigationManager.router.go('/explore');
          await _pump(tester);
          await open(tester, '/explore/chart/FR');
          await key(tester, LogicalKeyboardKey.arrowDown);
          await key(tester, LogicalKeyboardKey.arrowRight);
          await _pump(tester);
          await _capture(tester, 'tv-chart-$m');
          await back(tester);
          NavigationManager.router.go('/home');
          await _pump(tester);
          await open(
            tester,
            '/home/mix/m1',
            extra: {
              'title': 'Mix 1',
              'subtitle': 'Les Ondes, Port-Neuf et plus',
              'number': 1,
              'songs': _songs('mx', 9),
            },
          );
          await _capture(tester, 'tv-mix-$m');
          await back(tester);
        });
        debugDisableShadows = true;
      });
    }
  }, skip: !_shots);
}

class _App extends StatelessWidget {
  const _App({this.mode = ThemeMode.dark});

  final ThemeMode mode;

  @override
  Widget build(BuildContext context) {
    themes.brightness = mode == ThemeMode.light
        ? Brightness.light
        : Brightness.dark;
    final theme = getOngakuTheme(getOngakuColorScheme(null, null))
        .copyWith(platform: TargetPlatform.android);
    return RepaintBoundary(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: theme,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: languageSetting,
        routerConfig: NavigationManager.router,
        builder: (context, child) => BreezeTvLayer(child: child!),
      ),
    );
  }
}

/// The text and the controls painted outside [area]: their visible part
/// (cut by the clips above them; nothing under an invisible fade or an
/// offstage page) must lie inside it.
List<String> _outside(Rect area) {
  final wrong = <String>[];
  Rect? visible(RenderBox box) {
    if (!box.attached || !box.hasSize) return null;
    var rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    RenderObject child = box;
    var parent = box.parent;
    while (parent != null) {
      if (parent is RenderOpacity && parent.opacity == 0) return null;
      if (parent is RenderAnimatedOpacity && parent.opacity.value == 0) {
        return null;
      }
      if (parent is RenderOffstage && parent.offstage) return null;
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        rect = rect.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), clip),
        );
      }
      if (rect.width <= 0.5 || rect.height <= 0.5) return null;
      child = parent;
      parent = parent.parent;
    }
    return rect;
  }

  bool inside(Rect rect) =>
      area.inflate(0.5).contains(rect.topLeft) &&
      area.inflate(0.5).contains(rect.bottomRight);

  void visit(RenderObject object) {
    if (object is RenderOffstage && object.offstage) return;
    if (object is RenderParagraph) {
      final rect = visible(object);
      if (rect != null && !inside(rect)) {
        wrong.add('text « ${object.text.toPlainText()} » at $rect');
      }
    }
    object.visitChildren(visit);
  }

  for (final view in WidgetsBinding.instance.renderViews) {
    visit(view);
  }
  for (final node in FocusManager.instance.rootScope.descendants) {
    // The controls themselves (a node without focusable nodes under it).
    if (!node.canRequestFocus ||
        node is FocusScopeNode ||
        node.descendants.isNotEmpty) {
      continue;
    }
    final context = node.context;
    if (context == null || !context.mounted) continue;
    final box = context.findRenderObject();
    if (box is! RenderBox) continue;
    final rect = visible(box);
    if (rect != null && !inside(rect)) {
      final path = <String>[];
      context.visitAncestorElements((e) {
        final t = e.widget.runtimeType.toString();
        if (!t.startsWith('_') && path.length < 60) path.add(t);
        return true;
      });
      wrong.add('control ${node.debugLabel ?? context.widget} at $rect $path');
    }
  }
  return wrong;
}

Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_shots) return;
  await Directory(_shotsDir).create(recursive: true);
  final boundary = tester.firstRenderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await File('$_shotsDir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
}

Future<void> _loadFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'));
  for (final font in manifest as List) {
    final loader = FontLoader(font['family'] as String);
    for (final asset in font['fonts'] as List) {
      loader.addFont(rootBundle.load(asset['asset'] as String));
    }
    await loader.load();
  }
}

class _NoConnection implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) =>
      Future.error(const SocketException('offline'));

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error(const SocketException('offline'));
}

/// Explore without the network: charts of 14 songs (a grid of lines).
class _FakeExplore implements ExploreSource {
  static List<ExploreItem> _chart() => [
    for (var i = 0; i < 14; i++)
      ExploreItem(
        kind: ExploreKind.song,
        id: 'chid${i.toString().padLeft(7, '0')}',
        title: _titles[i % _titles.length].$1,
        subtitle: _titles[i % _titles.length].$2,
        image: _cover(i),
      ),
  ];

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    ExploreSection(title: 'Top', items: _chart()),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    ExploreSection(title: 'Top', items: _chart()),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [
    ExploreCategory(title: 'Chill', params: 'ggMPOg1uX1', group: 'Moods'),
  ];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => const [];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => [
    ExploreSection(title: 'Top', items: _chart()),
  ];
}

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      _platformCalls.add(call.method);
      return null;
    })
    ..setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    )
    ..setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async {
        if (call.method == 'init') {
          final id = (call.arguments as Map)['id'] as String;
          messenger
            ..setMockMethodCallHandler(
              MethodChannel('com.ryanheise.just_audio.methods.$id'),
              (c) async => <String, dynamic>{},
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.events.$id'),
              _NoEvents(),
            )
            ..setMockStreamHandler(
              EventChannel('com.ryanheise.just_audio.data.$id'),
              _NoEvents(),
            );
        }
        return <String, dynamic>{};
      },
    );
}

class _NoEvents extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

/// Records what the remote asks of the player (never the real handler).
class _Transport extends BreezeTvTransport {
  final calls = <String>[];

  @override
  bool playing = false;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> seekBy(Duration by) async => calls.add('seek ${by.inSeconds}');

  @override
  Future<void> playSong(Map song, {List<Map>? list, int index = 0}) async =>
      calls.add('song ${song['ytid']} @$index of ${list?.length ?? 1}');

  @override
  Future<void> playAll(List<Map> songs, {bool shuffle = false}) async =>
      calls.add(
        shuffle
            ? 'shuffle ${songs.length}'
            : 'all ${songs.firstOrNull?['ytid']} ${songs.length}',
      );
}
