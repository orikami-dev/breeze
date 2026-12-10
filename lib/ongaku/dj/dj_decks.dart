/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:musify/ongaku/dj/dj_engine.dart';
import 'package:musify/services/settings_manager.dart'
    show equalizerBandGains, equalizerEnabled;

/// Breeze 3.0 « Mix DJ »: a just_audio player as a [DjDeck].
///
/// Speed: just_audio's speed keeps the pitch (Android's time stretch), so
/// a song played 3 % faster keeps its key.
///
/// Bass: through the player's own equalizer, only while the user's
/// equalizer is on (the bands under 300 Hz go down from the user's gains,
/// then back to them). When it is off, the mix is done with the volumes
/// only: switching an equalizer on and off during a song can click.
class JustAudioDjDeck implements DjDeck {
  JustAudioDjDeck(this.player, {this.equalizer});

  final AudioPlayer player;

  /// The player's equalizer parameters, when it has one.
  final Future<AndroidEqualizerParameters?> Function()? equalizer;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Duration get position => player.position;

  @override
  double get speed => player.speed;

  @override
  bool get running =>
      player.playing && player.processingState == ProcessingState.ready;

  @override
  bool get completed => player.processingState == ProcessingState.completed;

  @override
  Future<void> setVolume(double volume) async {
    try {
      await player.setVolume(volume.clamp(0.0, 1.0));
    } catch (_) {}
  }

  @override
  Future<void> setSpeed(double speed) async {
    try {
      await player.setSpeed(speed.clamp(0.25, 4.0));
    } catch (_) {}
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await player.seek(position);
    } catch (_) {}
  }

  @override
  bool get canCutBass =>
      _android && equalizer != null && equalizerEnabled.value;

  @override
  Future<void> setBassCut(double db) async {
    final source = equalizer;
    if (source == null || !_android) return;
    try {
      final params = await source().timeout(const Duration(seconds: 1));
      if (params == null) return;
      final gains = equalizerBandGains.value;
      for (final band in params.bands) {
        final centre = band.centerFrequency;
        if (centre >= 300) continue;
        // The lowest bands all the way, the next one a little.
        final cut = centre < 120 ? db : db * 0.6;
        final user = band.index < gains.length ? gains[band.index] : 0.0;
        await band.setGain(
          (user - cut).clamp(params.minDecibels, params.maxDecibels),
        );
      }
    } catch (_) {}
  }
}
