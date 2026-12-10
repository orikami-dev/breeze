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

import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/offline_radio_service.dart';
import 'package:musify/services/audio_service.dart' show MusifyAudioHandler;

/// Breeze 2.3: called with the taste recorder (`ondeaWatchListening`) when
/// the audio handler is built: opens the box of « Ne plus proposer » and
/// lets the offline radio follow the player.
void ondeaWatchFiltres(MusifyAudioHandler handler) {
  unawaited(OndeaFiltres.open());
  OfflineRadio.attach(handler);
}
