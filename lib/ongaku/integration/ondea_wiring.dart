/*
 *     Ondéa — based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:musify/main.dart' show audioHandler;
import 'package:musify/ongaku/android/auto_radios.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener;
import 'package:musify/ongaku/casque/casque_store.dart' show casqueReload;
import 'package:musify/ongaku/decouverte/decouverte_start.dart';
import 'package:musify/ongaku/decouverte/sorties_notifications.dart'
    show AndroidSortiesNotifier;
import 'package:musify/ongaku/focus/focus_page.dart' show breezeFocusPath;
import 'package:musify/ongaku/focus/focus_service.dart';
import 'package:musify/ongaku/gestes/gesture_settings.dart';
import 'package:musify/ongaku/gestes/shake_to_skip.dart';
import 'package:musify/ongaku/invite/guest_start.dart';
import 'package:musify/ongaku/playlists/playlists_store.dart'
    show startBreezePlaylists;
import 'package:musify/ongaku/podcasts/podcast_playback.dart';
import 'package:musify/ongaku/profils/profils_service.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/reveil/reveil_ring_page.dart';
import 'package:musify/ongaku/reveil/reveil_service.dart';
import 'package:musify/ongaku/sauvegarde/sauvegarde_start.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/ongaku/synchro/synchro_service.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';
import 'package:musify/ongaku/visuel/animated_artwork.dart';
import 'package:musify/ongaku/visuel/artwork_colors.dart';
import 'package:musify/services/common_services.dart'
    show userLikedRadioStations;
import 'package:musify/services/router_service.dart' show NavigationManager;
import 'package:musify/utilities/platform_utils.dart' show isMobilePlatform;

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
    // Breeze 2.2: player gestures.
    ondeaDoubleTapLike.reload();
    ondeaShakeToSkip.reload();
    // Breeze 2.4: « Couleurs de la pochette », « Pochette animée ».
    ondeaArtworkColorsOn.reload();
    ondeaAnimatedArtwork.reload();
  });

  // Breeze 2.1: where podcast episodes were left, feeds read every few
  // hours while the app runs.
  ondeaStartPodcasts(audioHandler);

  // Breeze 2.2: shake to skip (off by default, foreground only).
  if (isMobilePlatform) ondeaStartShakeToSkip();

  // Breeze 2.3: smart playlists follow the library; folder places and
  // smart playlists come back with a restored backup.
  startBreezePlaylists();
  // Breeze 2.3: Sorties (check at start), Mix du jour, Mode voyage.
  breezeStartDecouverte();
  // Breeze 2.5: Sauvegarde automatique (when due, a little after start).
  breezeStartSauvegarde();
  // Breeze 2.5: Mode invité (a session within its time comes back).
  breezeStartGuestMode();

  // Breeze 2.5: « Réveil »: the alarms go to Android (they ring with the
  // app closed), the ringing screen shows while one rings, and a restored
  // backup brings its alarms back.
  // Breeze 3.1.1: not on a TV (an alarm clock there makes no sense, and
  // alarms restored from a phone's backup must not ring on it).
  unawaited(
    BreezeTv.detect().then((_) {
      if (BreezeTv.active.value) return;
      unawaited(BreezeReveil.start());
      ReveilRingPresenter.attach();
      addOndeaRestoreListener(() {
        BreezeReveil.load();
        unawaited(BreezeReveil.sync());
      });
    }),
  );
  // Breeze 2.5: « Appareils audio »: a restored backup brings its devices
  // and headphone profiles back.
  addOndeaRestoreListener(casqueReload);
  // Breeze 2.5: « Concentration »: a session under way comes back, its
  // notification opens its page.
  BreezeFocus.start();
  AndroidSortiesNotifier.payloadActions[AndroidFocusNotifier.payload] = () =>
      unawaited(NavigationManager.router.push<void>(breezeFocusPath));
  // Breeze 3.0: on a TV, the 10-foot layout (lib/ongaku/tv/).
  unawaited(BreezeTv.detect());
  // Breeze 3.0: « Profils » follow a backup import; « Synchro entre
  // appareils » runs at start and when the app leaves the screen.
  BreezeProfils.wire();
  BreezeSynchro.start();
}
