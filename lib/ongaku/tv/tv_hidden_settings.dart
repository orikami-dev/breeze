/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.1.1: the settings a TV does not show (Orikami: « Désactiver
/// les options inutiles lorsque l'app détecte une installation sur une
/// Android TV »). ONE place: the Settings rows (`OndeaSettingsItem.id`,
/// filtered by `OndeaSettingsSection.visibleItems`, so their category, their
/// group and their search hits go too) and a few rows inside settings pages
/// (ids below that are not settings items). Phones never hide anything
/// here. The list is checked by test/breeze_tv_settings_test.dart.
library;

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/sound/equalizer_availability.dart';
import 'package:musify/ongaku/tv/tv_capabilities.dart';
import 'package:musify/ongaku/tv/tv_mode.dart';

/// Always hidden on a TV: they need a phone (car, home screen, lock
/// screen, sensors, touch, mobile data, headphones that come and go) or
/// show something the TV player does not draw.
const breezeTvHiddenSettings = <String>{
  // Lecture.
  'androidAuto', // Android Auto: no car.
  'routines', // Voice shortcuts and routines: the phone's Assistant.
  'doubleTapLike', // A double tap: no touch screen.
  'shakeToSkip', // Shaking the phone.
  'floatingLyrics', // A bubble over other apps.
  'lockScreenLyrics', // No lock screen.
  'reveil', // An alarm clock on a TV.
  // Son.
  'calibratedSound', // Orikami, 2026-12-26: « Couche sonore » alone.
  'audioDevices', // Headphones and Bluetooth automations.
  'qualityMobile', // Mobile data.
  'dataSaver', // Mobile data.
  'clipVideos', // The TV player shows no music video.
  // Apparence.
  'animatedArtwork', // The TV player shows no animated cover.
  'widgets', // No home screen widgets.
  // Sources.
  'notifySorties', // Notifications: a TV shows none.
  // Inside Paramètres > Stockage.
  'travel', // « Mode voyage »: downloads for a trip.
};

/// Hidden on a TV that lacks what they open (asked from Android at run
/// time, BreezeTvCapabilities), or a feature it lacks.
bool _lacking(String id) => switch (id) {
  'equalizer' => !breezeEqualizerAvailable.value,
  // Paramètres > Stockage > Sauvegarde: its rows, and the page when none
  // of them is left.
  'backupExport' || 'backupImport' => !BreezeTvCapabilities.documents.value,
  'backupShare' => !BreezeTvCapabilities.share.value,
  'autoBackup' || 'syncCloud' => !BreezeTvCapabilities.folders.value,
  'backupPage' =>
    !BreezeTvCapabilities.documents.value &&
        !BreezeTvCapabilities.share.value &&
        !BreezeTvCapabilities.folders.value,
  // À propos: GitHub links.
  'sourceCode' ||
  'allReleases' ||
  'reportIssue' => !BreezeTvCapabilities.browser.value,
  _ => false,
};

/// Whether the setting (or settings row) [id] is hidden here: always false
/// on a phone, a tablet or a computer.
bool breezeSettingHiddenOnTv(String id) {
  if (!BreezeTv.active.value) return false;
  return breezeTvHiddenSettings.contains(id) || _lacking(id);
}

/// Changes of what [breezeSettingHiddenOnTv] answers.
final Listenable breezeTvHiddenSettingsChanges = Listenable.merge([
  BreezeTv.active,
  breezeEqualizerAvailable,
  BreezeTvCapabilities.changes,
]);
