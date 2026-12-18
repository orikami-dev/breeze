// Breeze 3.0.3 « grande révision », stabilité: one test per defect fixed in
// the audit that has no better home in an existing test file.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/screens/ongaku_all_songs_page.dart'
    show indexLetter, librarySongs, sortKey;
import 'package:musify/ongaku/video/clip_video_view.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';
import 'package:video_player/video_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_stabilite');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    _mockPlatform(directory.path);
    audioHandler = MusifyAudioHandler();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  group('getOfflineSongByYtid (downloads by id, no scan per row)', () {
    Map<String, dynamic> song(String id, [String path = '/music/x.m4a']) => {
      'ytid': id,
      'title': 'Titre $id',
      'audioPath': path,
    };

    setUp(() => userOfflineSongs.value = []);

    test('a download is found, as a copy; an unknown id gives an empty '
        'map', () {
      userOfflineSongs.value = [song('a'), song('b', '/music/b.m4a')];
      final found = getOfflineSongByYtid('b');
      expect(found['audioPath'], '/music/b.m4a');
      found['audioPath'] = 'changed';
      expect(getOfflineSongByYtid('b')['audioPath'], '/music/b.m4a');
      expect(getOfflineSongByYtid('zz'), isEmpty);
      expect(getOfflineSongByYtid(''), isEmpty);
    });

    test('the first of two entries with the same id, as before', () {
      userOfflineSongs.value = [
        song('a', '/music/first.m4a'),
        song('a', '/music/second.m4a'),
      ];
      expect(getOfflineSongByYtid('a')['audioPath'], '/music/first.m4a');
    });

    test('follows the list: a new download, a removed one, a changed '
        'field', () {
      userOfflineSongs.value = [song('a')];
      expect(getOfflineSongByYtid('b'), isEmpty);
      userOfflineSongs.value = [song('a'), song('b')];
      expect(getOfflineSongByYtid('b'), isNotEmpty);
      userOfflineSongs.value = [song('b')];
      expect(getOfflineSongByYtid('a'), isEmpty);
      // A field changed in place (lighter file, new cover) is read fresh.
      (userOfflineSongs.value.first as Map)['audioPath'] = '/music/new.m4a';
      expect(getOfflineSongByYtid('b')['audioPath'], '/music/new.m4a');
    });

    test('entries that are not songs are skipped, never a crash', () {
      userOfflineSongs.value = [
        'not a song',
        null,
        {'title': 'no id'},
        {'ytid': 42, 'title': 'a number as id'},
        song('ok'),
      ];
      expect(getOfflineSongByYtid('ok')['title'], 'Titre ok');
      expect(getOfflineSongByYtid('42'), isEmpty);
    });
  });

  group('librarySongs (titles folded once per sort)', () {
    test('A to Z without accents or leading punctuation, the artist on '
        'equal titles, other scripts last', () {
      final sorted = librarySongs(
        liked: [
          {'ytid': '1', 'title': 'Été', 'artist': 'B'},
          {'ytid': '2', 'title': '(Intro) Zèbre', 'artist': 'A'},
          {'ytid': '3', 'title': '夜に駆ける', 'artist': 'A'},
          {'ytid': '4', 'title': 'ete', 'artist': 'A'},
        ],
        offline: [
          {'ytid': '5', 'title': '  aube', 'artist': 'A'},
          {'ytid': '1', 'title': 'Été', 'artist': 'B'},
        ],
        playlists: [
          {
            'list': [
              {'ytid': '6', 'title': '99 Luftballons', 'artist': 'N'},
            ],
          },
        ],
        local: const [],
      );
      expect(sorted.map((s) => s['ytid']), ['5', '4', '1', '2', '6', '3']);
      expect(sortKey('  «Élan»'), 'elan»');
      expect(indexLetter('Élan'), 'E');
      expect(indexLetter('99 Luftballons'), '#');
      expect(indexLetter(null), '#');
    });
  });

  group('live video of a radio', () {
    testWidgets('closed while the video starts: the video is stopped, not '
        'left playing behind the app', (tester) async {
      final video = _FakeVideo();
      breezeLiveVideoController = (_) => video;
      addTearDown(
        () => breezeLiveVideoController = VideoPlayerController.networkUrl,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openLiveVideo(
                context,
                title: 'Radio',
                url: () async => Uri.parse('https://example.invalid/live'),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(video.playAsked, isTrue);

      // Back before the player answered play().
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      video.started.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(video.disposed, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}

/// A video player without a platform: `play()` answers when the test says.
class _FakeVideo extends VideoPlayerController {
  _FakeVideo() : super.networkUrl(Uri.parse('https://example.invalid/live'));

  final started = Completer<void>();
  bool playAsked = false;
  bool disposed = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> play() {
    playAsked = true;
    return started.future;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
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
