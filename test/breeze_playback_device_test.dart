import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musify/ongaku/lecteur/playback_device.dart';
import 'package:musify/ongaku/lecteur/playback_recovery.dart';
import 'package:musify/ongaku/lecteur/playback_recovery_binding.dart';
import 'package:musify/ongaku/lecteur/stream_resolve.dart';
import 'package:musify/ongaku/sound/equalizer_availability.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';

ResolveFailure _lookup(ResolveFailureKind kind) => ResolveFailure(
  kind: kind,
  at: DateTime(2026, 12, 19),
  cause: 'X',
  elapsed: Duration.zero,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    BreezePlaybackDevice.debugReset();
    BreezeTv.debugSet(false);
  });

  group('BreezePlaybackDevice', () {
    test('unknown until asked: the app keeps trying the equalizer', () {
      BreezePlaybackDevice.debugReset();
      expect(BreezePlaybackDevice.equalizerAvailable.value, isNull);
      expect(BreezePlaybackDevice.equalizerMissing, isFalse);
    });

    test('a TV or a low-RAM device is slow', () {
      BreezePlaybackDevice.debugSet(equalizer: true);
      expect(BreezePlaybackDevice.slow, isFalse);
      BreezeTv.debugSet(true);
      expect(BreezePlaybackDevice.slow, isTrue);
      BreezeTv.debugSet(false);
      BreezePlaybackDevice.debugSet(equalizer: true, lowRam: true);
      expect(BreezePlaybackDevice.slow, isTrue);
    });

    test('a TV without equalizer: missing, and the lookups follow', () {
      BreezePlaybackDevice.debugSet(equalizer: false);
      BreezeTv.debugSet(true);
      expect(BreezePlaybackDevice.equalizerMissing, isTrue);
      expect(breezePreloadLookahead(3), 1);
      expect(
        breezeTransitionTimeout(const Duration(seconds: 30)),
        const Duration(seconds: 45),
      );
      BreezeTv.debugSet(false);
      expect(breezePreloadLookahead(3), 3);
      expect(
        breezeTransitionTimeout(const Duration(seconds: 30)),
        const Duration(seconds: 30),
      );
    });

    test('asks ongaku_sound on Android, once', () async {
      const channel = MethodChannel('ongaku_sound');
      final asked = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async {
              asked.add(call.method);
              return switch (call.method) {
                'equalizerAvailable' => false,
                'isLowRamDevice' => true,
                _ => null,
              };
            });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      BreezePlaybackDevice.debugReset();
      await BreezePlaybackDevice.start(android: true);
      await BreezePlaybackDevice.start(android: true);
      expect(asked, ['isLowRamDevice', 'equalizerAvailable']);
      expect(BreezePlaybackDevice.equalizerAvailable.value, isFalse);
      expect(BreezePlaybackDevice.equalizerMissing, isTrue);
      expect(BreezePlaybackDevice.slow, isTrue);
    });

    test('off Android nothing is asked', () async {
      BreezePlaybackDevice.debugReset();
      await BreezePlaybackDevice.start(android: false);
      expect(BreezePlaybackDevice.equalizerAvailable.value, isNull);
    });
  });

  group('breezeLoadFailureKind', () {
    test('the lookup\'s verdict wins', () {
      expect(
        breezeLoadFailureKind(
          'Failed to get song URL',
          _lookup(ResolveFailureKind.slow),
        ),
        LoadFailureKind.slow,
      );
      expect(
        breezeLoadFailureKind(null, _lookup(ResolveFailureKind.blocked)),
        LoadFailureKind.refused,
      );
      expect(
        breezeLoadFailureKind(null, _lookup(ResolveFailureKind.unplayable)),
        LoadFailureKind.unplayable,
      );
    });

    test('else Musify\'s error text', () {
      expect(
        breezeLoadFailureKind(TimeoutException('load'), null),
        LoadFailureKind.slow,
      );
      expect(
        breezeLoadFailureKind('TimeoutException after 0:00:30', null),
        LoadFailureKind.slow,
      );
      expect(
        breezeLoadFailureKind(
          'ClientException with SocketException: reset',
          null,
        ),
        LoadFailureKind.network,
      );
      expect(
        breezeLoadFailureKind('Failed to get song URL', null),
        LoadFailureKind.unplayable,
      );
    });
  });

  test('Settings follow the player when the equalizer is missing', () {
    BreezePlaybackDevice.debugReset();
    expect(breezeEqualizerAvailable.value, isTrue);
    BreezePlaybackDevice.debugSet(equalizer: false);
    expect(breezeEqualizerAvailable.value, isFalse);
    BreezePlaybackDevice.debugSet(equalizer: true);
    expect(breezeEqualizerAvailable.value, isTrue);
    BreezePlaybackDevice.debugReset();
    expect(breezeEqualizerAvailable.value, isTrue);
  });
}
