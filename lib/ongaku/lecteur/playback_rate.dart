/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/services/audio_service.dart';

/// Speed and pitch chosen in the player's Vitesse panel, kept across
/// launches in Hive's `settings` box.
const ondeaSpeedKey = 'ondeaPlaybackSpeed';
const ondeaPitchKey = 'ondeaPlaybackSemitones';

/// The saved speed (0.5× to 2×) and pitch (−6 to +6 semitones); 1× and 0
/// when nothing was saved or the saved values are unreadable.
({double speed, int semitones}) ondeaSavedPlaybackRate() {
  try {
    final box = Hive.box('settings');
    final speed = box.get(ondeaSpeedKey);
    final semitones = box.get(ondeaPitchKey);
    return (
      speed: speed is num && speed.isFinite
          ? speed.toDouble().clamp(0.5, 2.0)
          : 1.0,
      semitones: semitones is int ? semitones.clamp(-6, 6) : 0,
    );
  } catch (_) {
    return (speed: 1.0, semitones: 0);
  }
}

/// Keeps the speed and/or pitch just chosen for the next launches.
void ondeaSavePlaybackRate({double? speed, int? semitones}) {
  try {
    final box = Hive.box('settings');
    if (speed != null) box.put(ondeaSpeedKey, speed);
    if (semitones != null) box.put(ondeaPitchKey, semitones);
  } catch (e) {
    logger.log('Lumora player: speed not saved', error: e);
  }
}

/// Gives Musify's player the saved speed and pitch, at start.
Future<void> ondeaRestorePlaybackRate(MusifyAudioHandler handler) async {
  final saved = ondeaSavedPlaybackRate();
  try {
    if (saved.speed != 1) await handler.setSpeed(saved.speed);
    if (saved.semitones != 0 &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      await handler.audioPlayer.setPitch(
        math.pow(2, saved.semitones / 12).toDouble(),
      );
    }
  } catch (e) {
    logger.log('Lumora player: saved speed not applied', error: e);
  }
}
