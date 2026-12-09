/*
 *     Ondéa — based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener;
import 'package:musify/ongaku/podcasts/podcast_playback.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;

bool _wired = false;

/// Links the 2.0 zones to each other, once, at start:
/// * the car's Radios tab shows the world radio favourites;
/// * a restored backup reloads the storage settings;
/// * podcasts: places in episodes, feeds refreshed (Breeze 2.1).
void ondeaWireZones() {
  if (_wired) return;
  _wired = true;

  radioStationsProvider = () async =>
      favoriteStations().map((station) => station.toRadioStation()).toList();
  userLikedRadioStations.addListener(notifyRadioStationsChanged);

  addOndeaRestoreListener(() {
    for (final setting in ondeaStorageSettings) {
      setting.reload();
    }
  });

  // Breeze 2.1: where podcast episodes were left, feeds read every few
  // hours while the app runs.
  ondeaStartPodcasts(audioHandler);
}
