/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/lecteur/gain_ramp.dart';
import 'package:musify/ongaku/sound/crossfade.dart';

/// Breeze 2.2: « Fondu pause/reprise » — pause fades out in a quarter of a
/// second, play fades in. On by default.
final ValueNotifier<bool> ondeaPauseFades = ValueNotifier<bool>(_readFades())
  ..addListener(() => _put(_fadesKey, ondeaPauseFades.value));

const _fadesKey = 'breezePauseFades';

/// The player's gain before a fade, kept while it is lowered.
const _restingKey = 'breezeGainResting';

const ondeaPauseFadeLength = Duration(milliseconds: 250);

bool _readFades() {
  try {
    final v = Hive.box('settings').get(_fadesKey);
    return v is! bool || v;
  } catch (_) {
    return true;
  }
}

void _put(String key, Object? value) {
  try {
    final box = Hive.box('settings');
    value == null ? box.delete(key) : box.put(key, value);
  } catch (_) {}
}

/// Fades on Musify's player, through its own gain (never the phone's
/// volume). Musify's `pause()` and `play()` call it; the sleep timer sets
/// its level; the crossfade takes the gain back before it starts.
///
/// Pauses that Android asks for (another app takes the sound, headphones
/// unplugged) are done by just_audio itself, at once, as they must be.
class OndeaPlayerFader {
  OndeaPlayerFader._(this.player)
    : control = OndeaGainControl(
        read: () => player.volume,
        write: (v) => player.setVolume(v).ignore(),
        now: DateTime.now,
        persist: (resting) => _put(_restingKey, resting),
      );

  static OndeaPlayerFader? _instance;

  /// The fader of [player] (one player: Musify's).
  static OndeaPlayerFader of(AudioPlayer player) {
    final current = _instance;
    if (current != null && identical(current.player, player)) return current;
    return _instance = OndeaPlayerFader._(player);
  }

  /// The fader in use, if any.
  static OndeaPlayerFader? get current => _instance;

  final AudioPlayer player;
  final OndeaGainControl control;
  Timer? _timer;
  Completer<void>? _settled;

  /// Puts back the gain a crash or a kill left lowered (start of the app).
  static Future<void> restoreSaved(AudioPlayer player) async {
    try {
      final box = Hive.box('settings');
      final saved = box.get(_restingKey);
      if (saved is num) {
        await player.setVolume(saved.toDouble().clamp(0.0, 1.0));
        logger.log('Breeze fader: player gain restored after a restart');
      }
      await box.delete(_restingKey);
    } catch (_) {}
  }

  bool get _crossfading => OngakuCrossfade.busy;

  void _pump() {
    _timer ??= Timer.periodic(const Duration(milliseconds: 15), (_) {
      control.tick();
      if (!control.rampRunning) _stop();
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    final settled = _settled;
    _settled = null;
    if (settled != null && !settled.isCompleted) settled.complete();
  }

  Future<void> _rampDone() {
    if (!control.rampRunning) return Future.value();
    return (_settled ??= Completer<void>()).future;
  }

  /// Musify's pause: fades out, then [pause]. Straight to [pause] when
  /// the fades are off, nothing plays, the crossfade runs, or a fade is
  /// already moving (quick taps).
  Future<void> pause(Future<void> Function() pause) async {
    if (!ondeaPauseFades.value ||
        !player.playing ||
        _crossfading ||
        control.rampRunning) {
      // A fade still moving stops where it is (quick taps).
      _stop();
      await pause();
      // Paused first, then the gain back: no burst before the pause.
      control.cancelRamp();
      return;
    }
    final token = control.fadeOut(ondeaPauseFadeLength);
    _pump();
    await _rampDone();
    // Play was pressed during the fade: no pause.
    if (control.generation != token) return;
    try {
      await pause();
    } finally {
      control.cancelRamp();
    }
  }

  /// Musify's play, before the player starts: fades in from silence when
  /// paused; a fade out still running is cancelled (no pause).
  void beforePlay() {
    if (control.fadingOut) {
      control.cancelRamp();
      _stop();
      return;
    }
    if (!ondeaPauseFades.value || player.playing || _crossfading) return;
    control.fadeIn(ondeaPauseFadeLength, fromSilence: true);
    _pump();
  }

  /// The sleep timer's level (1: full).
  void setSleepLevel(double level) => control.setSleepLevel(level);

  /// The sleep timer's level back to full (timer done or cancelled).
  void restore() {
    control.restore();
    if (!control.rampRunning) _stop();
  }

  /// The crossfade starts: it gets the gain back and the gain to use.
  static double handBack(AudioPlayer player) {
    final fader = _instance;
    if (fader == null || !identical(fader.player, player)) {
      return player.volume;
    }
    final resting = fader.control.restingOrCurrent;
    fader.control.reset();
    fader._stop();
    return resting;
  }
}
