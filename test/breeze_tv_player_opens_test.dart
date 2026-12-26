// Breeze 3.3 (Orikami, 2026-12-26: « ouvre automatiquement le lecteur
// lorsqu'un titre est sélectionné »): on a TV, what somebody chooses to play
// opens the player, with the app's own audio handler: a song of a list, a
// station. Back gives the remote back; the next song of the queue opens
// nothing; a phone keeps its mini player.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart';
import 'package:musify/ongaku/explore/explore_client.dart';
import 'package:musify/ongaku/explore/explore_models.dart';
import 'package:musify/ongaku/home/home_feed.dart';
import 'package:musify/ongaku/search/voice_search.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/tv/tv_player.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/io_service.dart' show applicationDirPath;
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';

final _list = <Map>[
  for (var i = 0; i < 4; i++)
    {'ytid': 'src:slow:$i', 'title': 'Titre $i', 'artist': 'Les Ondes'},
];

/// Songs whose address never comes: the player stays on the one asked.
class _Slow extends OndeaSource {
  const _Slow();

  @override
  String get id => 'slow';

  @override
  Future<String?> streamUrl(String itemId) => Completer<String?>().future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_tv_opens');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    languageSetting = const Locale('fr');
    applicationDirPath = directory.path;
    _mockPlatform(directory.path);
    ondeaExploreSource = _FakeExplore();
    ondeaHomeFeedSource = _NoConnection();
    shouldWeCheckUpdates.value = false;
    registerOndeaSource(const _Slow());
    NavigationManager.instance;
    audioHandler = MusifyAudioHandler();
    OndeaVoiceSearch.debugAvailable = false;
  });

  tearDownAll(() async {
    BreezeTv.debugSet(false);
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    // The real app closes Hive when it goes (end of a test).
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      if (!Hive.isBoxOpen(name)) await Hive.openBox(name);
    }
  });

  Future<void> start(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const Musify());
    NavigationManager.router.go('/home');
    await _pump(tester);
  }

  final player = find.byType(BreezeTvPlayerPage);

  testWidgets('a phone: the player stays closed', (tester) async {
    await tester.runAsync(() async {
      BreezeTv.debugSet(false);
      await start(tester, const Size(390, 844));
      unawaited(
        audioHandler.playPlaylistSong(
          playlist: {'title': 'Album', 'list': _list},
          songIndex: 1,
        ),
      );
      await _pump(tester, frames: 6);
      expect(audioHandler.mediaItem.value?.title, 'Titre 1');
      expect(player, findsNothing);
    });
  });

  testWidgets('a TV: the song chosen opens the player, once; Back gives the '
      'remote back; the next song opens nothing', (tester) async {
    await tester.runAsync(() async {
      BreezeTv.debugSet(true);
      await start(tester, const Size(960, 540));
      final before = FocusManager.instance.primaryFocus;
      expect(before, isNotNull);
      Future<void> choose(int index) async {
        unawaited(
          audioHandler.playPlaylistSong(
            playlist: {'title': 'Album', 'list': _list},
            songIndex: index,
          ),
        );
        await _pump(tester, frames: 6);
      }

      await choose(1);
      expect(player, findsOneWidget);
      expect(
        find.descendant(of: player, matching: find.text('Titre 1')),
        findsWidgets,
      );
      // Chosen again while it is open: still one player.
      await choose(2);
      expect(player, findsOneWidget);

      await tester.binding.handlePopRoute();
      await _pump(tester, frames: 6);
      expect(player, findsNothing);
      expect(FocusManager.instance.primaryFocus, before);

      unawaited(audioHandler.skipToNext());
      await _pump(tester, frames: 6);
      expect(player, findsNothing);

      // Added to the queue: nothing opens.
      unawaited(audioHandler.addPlaylistToQueue([_list.first]));
      await _pump(tester, frames: 6);
      expect(player, findsNothing);

      // In the background: nothing opens either.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await choose(0);
      expect(player, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  });

  testWidgets('a TV: a station opens the player', (tester) async {
    await tester.runAsync(() async {
      BreezeTv.debugSet(true);
      await start(tester, const Size(960, 540));
      expect(player, findsNothing);
      unawaited(
        audioHandler.playRadioStream(
          id: 'radio1',
          name: 'Radio Ondes',
          streamUrl: 'https://example.invalid/live',
          image: '',
        ),
      );
      await _pump(tester, frames: 6);
      expect(player, findsOneWidget);
      await tester.binding.handlePopRoute();
      await _pump(tester, frames: 4);
      expect(player, findsNothing);
    });
  });
}

Future<void> _pump(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 80));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _FakeExplore implements ExploreSource {
  static const _playlist = ExploreItem(
    kind: ExploreKind.playlist,
    id: 'PLfake0001',
    title: 'Fake playlist',
  );

  @override
  Future<List<ExploreSection>> category(String params, String hl) async => [
    const ExploreSection(title: 'Playlists', items: [_playlist]),
  ];

  @override
  Future<List<ExploreSection>> charts(String country, String hl) async => [
    const ExploreSection(title: 'Top', items: [_playlist]),
  ];

  @override
  Future<List<ExploreCategory>> moodsAndGenres(String hl) async => const [];

  @override
  Future<List<ExploreSection>> newReleases(String hl) async => const [];

  @override
  Future<List<ExploreSection>> searchPlaylists(String query) async => const [];
}

class _NoConnection implements HomeFeedSource {
  @override
  Future<Map?> artistProfile(String id, String name) =>
      Future.error(const SocketException('offline'));

  @override
  Future<List<Map>> recommendations(String key, List<Map> seeds) =>
      Future.error(const SocketException('offline'));
}

void _mockPlatform(String dir) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async => null)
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
