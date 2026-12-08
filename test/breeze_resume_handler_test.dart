// Breeze 2.1, « Reprendre la lecture »: the hooks in Musify's audio handler.
// The saved queue comes back without playing, and its song loads paused at
// its position without being added to the recently played again.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/common_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late File audio;
  final seeks = <int>[];

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('breeze_resume_handler');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    audio = File('${directory.path}/song.mp3')..writeAsBytesSync([0, 1, 2]);
    _mockJustAudio(seeks);
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Map<String, dynamic> local(String id) => {
    'id': 'local_$id',
    'ytid': 'local_$id',
    'title': 'Song $id',
    'artist': 'Artist',
    'isLocal': true,
    'audioPath': audio.path,
    'highResImage': '',
    'lowResImage': '',
    'duration': 180,
    'queueEntryId': 'queue-$id',
  };

  test('the saved queue comes back paused, nothing plays', () async {
    final handler = MusifyAudioHandler()
      ..ondeaRestoreQueue([local('a'), local('b'), local('c')], [], 1);
    await Future<void>.delayed(Duration.zero);
    expect(handler.browserQueue, hasLength(3));
    expect(handler.currentQueueIndex, 1);
    expect(handler.currentSong?['ytid'], 'local_b');
    expect(handler.mediaItem.value?.id, 'queue-b');
    expect(handler.mediaItem.value?.title, 'Song b');
    expect(handler.queue.value, hasLength(3));
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.queueIndex, 1);
    expect(handler.audioPlayer.audioSource, isNull);
    expect(handler.hasNext, isTrue);
  });

  test('its song loads paused at its place, not counted again', () async {
    userRecentlyPlayed.value = [];
    seeks.clear();
    final handler = MusifyAudioHandler()
      ..ondeaRestoreQueue([local('a'), local('b')], [], 0);
    final loaded = await handler.ondeaLoadPaused(const Duration(seconds: 42));
    expect(loaded, isTrue);
    expect(handler.audioPlayer.audioSource, isNotNull);
    expect(handler.audioPlayer.playing, isFalse);
    expect(seeks, contains(42000000));
    expect(handler.ondeaIsLoading, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(userRecentlyPlayed.value, isEmpty);
  });

  test('a song that cannot be found fails quietly', () async {
    final handler = MusifyAudioHandler();
    final gone = {
      ...local('gone'),
      'audioPath': '${directory.path}/missing.mp3',
    };
    handler.ondeaRestoreQueue([gone], [], 0);
    final loaded = await handler.ondeaLoadPaused(const Duration(seconds: 5));
    expect(loaded, isFalse);
    expect(handler.audioPlayer.playing, isFalse);
    expect(handler.ondeaIsLoading, isFalse);
    expect(handler.mediaItem.value?.id, 'queue-gone');
  });
}

/// just_audio answers (load, seek), so the player builds without a device.
/// A load reports a ready player, as the plugin does.
void _mockJustAudio(List<int> seeks) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.just_audio.methods'),
    (call) async {
      if (call.method == 'init') {
        final id = (call.arguments as Map)['id'] as String;
        final events = _Events();
        messenger
          ..setMockMethodCallHandler(
            MethodChannel('com.ryanheise.just_audio.methods.$id'),
            (c) async {
              if (c.method == 'seek') {
                final position = (c.arguments as Map)['position'];
                if (position is int) seeks.add(position);
              }
              if (c.method == 'load') {
                events.sink?.success({
                  'processingState': 3,
                  'updateTime': DateTime.now().millisecondsSinceEpoch,
                  'updatePosition': 0,
                  'bufferedPosition': 0,
                  'duration': 180000000,
                  'currentIndex': 0,
                });
                return <String, dynamic>{'duration': 180000000};
              }
              return <String, dynamic>{};
            },
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.events.$id'),
            events,
          )
          ..setMockStreamHandler(
            EventChannel('com.ryanheise.just_audio.data.$id'),
            _Events(),
          );
      }
      return <String, dynamic>{};
    },
  );
}

class _Events extends MockStreamHandler {
  MockStreamHandlerEventSink? sink;

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) =>
      sink = events;

  @override
  void onCancel(Object? arguments) => sink = null;
}
