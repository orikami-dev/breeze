// The player's speed and pitch are kept across launches (Hive `settings`),
// and unreadable saved values never break the start.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/lecteur/playback_rate.dart';
import 'package:musify/services/audio_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('ondea_rate');
    Hive.init(directory.path);
    for (final name in ['settings', 'user', 'userNoBackup', 'cache']) {
      await Hive.openBox(name);
    }
    _mockJustAudio();
  });

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  setUp(() async {
    await Hive.box('settings').delete(ondeaSpeedKey);
    await Hive.box('settings').delete(ondeaPitchKey);
  });

  test('normal speed and pitch until something is chosen', () {
    expect(ondeaSavedPlaybackRate(), (speed: 1.0, semitones: 0));
  });

  test('the chosen speed and pitch are read back', () {
    ondeaSavePlaybackRate(speed: 1.25);
    ondeaSavePlaybackRate(semitones: -2);
    expect(ondeaSavedPlaybackRate(), (speed: 1.25, semitones: -2));
    ondeaSavePlaybackRate(speed: 1, semitones: 0);
    expect(ondeaSavedPlaybackRate(), (speed: 1.0, semitones: 0));
  });

  test('unreadable or out of range values fall back', () async {
    final box = Hive.box('settings');
    await box.put(ondeaSpeedKey, '1.5');
    await box.put(ondeaPitchKey, 2.5);
    expect(ondeaSavedPlaybackRate(), (speed: 1.0, semitones: 0));
    await box.put(ondeaSpeedKey, double.nan);
    expect(ondeaSavedPlaybackRate().speed, 1.0);
    await box.put(ondeaSpeedKey, 9);
    await box.put(ondeaPitchKey, -40);
    expect(ondeaSavedPlaybackRate(), (speed: 2.0, semitones: -6));
  });

  test('the next start plays at the saved speed and pitch', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    ondeaSavePlaybackRate(speed: 1.5, semitones: 3);
    final handler = MusifyAudioHandler();
    await ondeaRestorePlaybackRate(handler);
    expect(handler.audioPlayer.speed, 1.5);
    expect(handler.audioPlayer.pitch, closeTo(1.1892, 0.001));
  });
}

/// just_audio answers, so the player builds without a device.
void _mockJustAudio() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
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
