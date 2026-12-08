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
import 'package:just_audio/just_audio.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/sound/sound_settings.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/settings_manager.dart'
    show equalizerBandGains, equalizerEnabled;

/// Even volume and skipped silences, on Musify's player and on the second
/// player of the smooth transitions (so the ending song keeps its sound
/// when it moves there).
///
/// Even volume: Android's LoudnessEnhancer, an adaptive compressor with a
/// target gain. Quiet songs are lifted by up to [evenVolumeGain] and loud
/// ones held back by the compressor, so songs end up close in loudness.
/// Chosen over a gain per song because none can be had reliably here: the
/// extraction library does not expose YouTube's loudness value, downloads
/// and local files carry no ReplayGain, and measuring the music needs the
/// microphone permission (Visualizer). It works on every source, offline
/// too, without any permission.
class OndeaPlaybackEffects {
  const OndeaPlaybackEffects._();

  /// Lift of the quietest songs, in dB.
  static const evenVolumeGain = 6.0;

  static final AndroidLoudnessEnhancer? _main = _android
      ? AndroidLoudnessEnhancer()
      : null;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Added to Musify's player pipeline (one `Ondéa:` line in its handler).
  static List<AndroidAudioEffect> forMainPlayer() => [?_main];

  static bool _started = false;

  /// Applies the settings now and whenever they change (mobile start).
  static void start(MusifyAudioHandler handler) {
    if (_started) return;
    _started = true;
    Future<void> apply() async {
      try {
        await _applyLoudness(_main);
        await handler.audioPlayer.setSkipSilenceEnabled(
          _android && skipSilence.value,
        );
      } catch (e) {
        logger.log('Lumora sound: playback effects failed', error: e);
      }
    }

    skipSilence.addListener(apply);
    evenVolume.addListener(apply);
    unawaited(apply());
  }

  static Future<void> _applyLoudness(AndroidLoudnessEnhancer? enhancer) async {
    if (enhancer == null) return;
    await enhancer.setTargetGain(evenVolume.value ? evenVolumeGain : 0);
    await enhancer.setEnabled(evenVolume.value);
  }

  /// A pipeline for another player that mirrors Musify's sound: even
  /// volume and Musify's equalizer. Null off Android.
  ///
  /// The equalizer only when it is on (Ondéa: on some phones its native
  /// effect is not ready when the player loads, and the load failed with
  /// a null Equalizer; [withEqualizer] false is the second try).
  static ExtraPlayerEffects? forExtraPlayer({bool withEqualizer = true}) {
    if (!_android) return null;
    final loudness = AndroidLoudnessEnhancer();
    final equalizer = withEqualizer && equalizerEnabled.value
        ? AndroidEqualizer()
        : null;
    return ExtraPlayerEffects._(
      AudioPipeline(androidAudioEffects: [?equalizer, loudness]),
      loudness,
      equalizer,
    );
  }

  /// Gives [player] (with [effects]) the same settings as Musify's player
  /// [from], once its audio is loaded: speed and pitch too.
  static Future<void> mirrorOn(
    AudioPlayer player,
    ExtraPlayerEffects? effects, {
    AudioPlayer? from,
  }) async {
    try {
      await player.setSkipSilenceEnabled(_android && skipSilence.value);
      if (from != null) {
        await player.setSpeed(from.speed);
        if (_android) await player.setPitch(from.pitch);
      }
      if (effects == null) return;
      await _applyLoudness(effects.loudness);
      final equalizer = effects.equalizer;
      if (equalizer == null || !equalizerEnabled.value) return;
      final params = await equalizer.parameters.timeout(
        const Duration(seconds: 2),
      );
      final gains = equalizerBandGains.value;
      for (var i = 0; i < params.bands.length && i < gains.length; i++) {
        await params.bands[i].setGain(
          gains[i].clamp(params.minDecibels, params.maxDecibels),
        );
      }
      await equalizer.setEnabled(true);
    } catch (e) {
      logger.log('Lumora sound: second player effects failed', error: e);
    }
  }
}

/// The effects of the smooth transitions' second player.
class ExtraPlayerEffects {
  const ExtraPlayerEffects._(this.pipeline, this.loudness, this.equalizer);

  final AudioPipeline pipeline;
  final AndroidLoudnessEnhancer loudness;
  final AndroidEqualizer? equalizer;
}
