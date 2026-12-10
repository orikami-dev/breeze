/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:musify/ongaku/casque/casque_binding.dart';
import 'package:musify/ongaku/lecteur/playback_rate.dart';
import 'package:musify/ongaku/lecteur/playback_recovery_binding.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart';
import 'package:musify/ongaku/lecteur/smart_sleep.dart';
import 'package:musify/ongaku/lyrics/offline_lyrics.dart';
import 'package:musify/ongaku/services/ongaku_logs.dart';
import 'package:musify/ongaku/sound/crossfade.dart';
import 'package:musify/ongaku/sound/playback_effects.dart';
import 'package:musify/ongaku/sound/sound_engine.dart';
import 'package:musify/services/audio_service.dart';

/// Starts the calibrated sound and the smooth transitions (mobile).
void ongakuStartSound(MusifyAudioHandler handler) {
  // Ondéa 2.0: Musify's equalizer is back (Réglages > Son > Égaliseur), off
  // until the user turns it on; it was forced off at every start before.
  OngakuJournal.watch(handler);
  unawaited(OngakuSoundEngine.start(handler));
  OngakuCrossfade.start(handler);
  // Ondéa: even volume and skipped silences.
  OndeaPlaybackEffects.start(handler);
  // Ondéa: lyrics kept with downloaded songs.
  OndeaOfflineLyrics.start();
  // Ondéa: a song that cannot play never stops the music.
  OndeaPlaybackRecovery.start(handler);
  // Breeze 2.2: a gain a crash left lowered comes back, and the smart
  // sleep timer lives with the audio handler.
  unawaited(OndeaPlayerFader.restoreSaved(handler.audioPlayer));
  OndeaSmartSleep.start(handler);
  // Ondéa: the speed and pitch chosen last time.
  unawaited(ondeaRestorePlaybackRate(handler));
  // Breeze 2.5: pause when headphones leave, what plays when a device
  // connects, a profile per headphone model (lib/ongaku/casque/).
  BreezeCasque.start(handler);
}
