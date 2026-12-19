/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: shake the phone to play the next song.
///
/// The accelerometer is only listened to while the setting is on, music
/// plays AND the app is in the foreground (on screen): no sensor in the
/// background, so no battery cost and no surprise skip in a pocket.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/gestes/gesture_settings.dart';
import 'package:musify/ongaku/gestes/shake_detector.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// One accelerometer sample, gravity left out (m/s²).
typedef ShakeSample = ({double x, double y, double z});

class OndeaShakeToSkip with WidgetsBindingObserver {
  OndeaShakeToSkip({
    required this.enabled,
    required this.playing,
    required this.samples,
    required this.onShake,
    ShakeDetector? detector,
    Duration Function()? clock,
  }) : detector = detector ?? ShakeDetector(),
       _clock = clock ?? _stopwatchClock();

  final ValueListenable<bool> enabled;
  final Stream<bool> playing;
  final Stream<ShakeSample> Function() samples;
  final VoidCallback onShake;
  final ShakeDetector detector;
  final Duration Function() _clock;

  bool _playing = false;
  bool _foreground = true;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<ShakeSample>? _sensor;

  /// Whether the accelerometer is listened to now.
  bool get listening => _sensor != null;

  static Duration Function() _stopwatchClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  void start() {
    enabled.addListener(_update);
    _playingSub = playing.listen((value) {
      _playing = value;
      _update();
    });
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _update();
  }

  void dispose() {
    enabled.removeListener(_update);
    unawaited(_playingSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _stopSensor();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _update();
  }

  void _update() {
    // Breeze 3.1.1: never on a TV (a setting restored from a phone's
    // backup would read a sensor the TV does not have).
    final want =
        enabled.value && _playing && _foreground && !BreezeTv.active.value;
    if (want && _sensor == null) {
      detector.reset();
      _sensor = samples().listen(
        (s) {
          if (detector.add(s.x, s.y, s.z, _clock())) onShake();
        },
        onError: (Object e) {
          // No accelerometer on this device: nothing to do.
          logger.log('Breeze shake: sensor unavailable', error: e);
          _stopSensor();
        },
        cancelOnError: true,
      );
    } else if (!want) {
      _stopSensor();
    }
  }

  void _stopSensor() {
    unawaited(_sensor?.cancel());
    _sensor = null;
    detector.reset();
  }
}

OndeaShakeToSkip? _app;

/// Starts listening for shakes (Android and iOS only), once.
void ondeaStartShakeToSkip() {
  if (_app != null) return;
  _app = OndeaShakeToSkip(
    enabled: ondeaShakeToSkip,
    playing: audioHandler.playbackState
        .map((state) => state.playing)
        .distinct(),
    samples: () => userAccelerometerEventStream(
      samplingPeriod: SensorInterval.gameInterval,
    ).map((e) => (x: e.x, y: e.y, z: e.z)),
    onShake: () {
      unawaited(HapticFeedback.mediumImpact());
      unawaited(audioHandler.skipToNext());
    },
  )..start();
}
