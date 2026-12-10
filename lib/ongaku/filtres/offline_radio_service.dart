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

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/filtres/offline_radio.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/reco/reco_service.dart'
    show OndeaReco, recoPersonalize;
import 'package:musify/ongaku/storage/storage_settings.dart' show ondeaNetwork;
import 'package:musify/services/audio_service.dart' show MusifyAudioHandler;
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs;
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;

/// Breeze 2.3: « Radio hors ligne »: starts it, keeps it going as it plays
/// and lends its picker to autoplay when there is no network.

/// No network for music: offline mode on, or the phone has no network.
bool ondeaIsOffline() {
  try {
    return offlineMode.value || ondeaNetwork.value?.kind == NetworkKind.none;
  } catch (_) {
    return false;
  }
}

/// Changes when [ondeaIsOffline] may change.
final Listenable ondeaOfflineChanges = Listenable.merge([
  offlineMode,
  ondeaNetwork,
]);

/// The songs that play without a network: downloads and phone files.
List<Map> offlineRadioSongs() {
  final seen = <String>{};
  return [
    for (final song in [...userOfflineSongs.value, ...localSongs.value])
      if (song is Map && seen.add(song['ytid']?.toString() ?? '')) song,
  ];
}

/// Whether [song] plays without a network (downloaded or a phone file).
bool playsOffline(Map song) {
  if (song['isLocal'] == true) return true;
  final id = song['ytid']?.toString() ?? '';
  if (id.isEmpty) return false;
  return userOfflineSongs.value.any((s) => s is Map && s['ytid'] == id);
}

/// What the phone knows of the listener's taste (no network).
OfflineRadioTaste offlineRadioTaste() {
  try {
    final profile = OndeaReco.profile();
    final personal = recoPersonalize.value;
    return OfflineRadioTaste(
      liked: {
        for (final song in userLikedSongsList.value)
          if (song is Map) song['ytid']?.toString() ?? '',
      },
      affinity: personal ? profile.affinity : null,
      lastPlayed: profile.lastPlayed,
      playWeight: profile.playWeight,
      now: profile.now,
    );
  } catch (_) {
    return OfflineRadioTaste.none;
  }
}

OfflineRadioPicker _newPicker({Map? seed}) => OfflineRadioPicker(
  songs: offlineRadioSongs(),
  taste: offlineRadioTaste(),
  seed: seed,
  randomSeed: DateTime.now().microsecondsSinceEpoch,
  hidden: OndeaFiltres.hides,
);

/// Songs of the first batch, then of each extension.
const offlineRadioBatch = 12;

/// The radio adds songs when fewer than this many are left after the
/// current one.
const offlineRadioLowWater = 4;

/// The offline radio playing now, if any.
abstract final class OfflineRadio {
  static MusifyAudioHandler? _handler;
  static OfflineRadioPicker? _picker;
  static final Set<String> _ids = {};
  static StreamSubscription<MediaItem?>? _watch;
  static bool _extending = false;

  /// True while the queue is the offline radio's.
  static final ValueNotifier<bool> active = ValueNotifier(false);

  /// Follows [handler] (called once with the taste recorder).
  static void attach(MusifyAudioHandler handler) {
    _handler = handler;
    unawaited(_watch?.cancel());
    _watch = handler.mediaItem.listen(_onItem, onError: (_) {});
  }

  /// Whether there is anything to play.
  static bool get canStart =>
      offlineRadioSongs().any((song) => !OndeaFiltres.hides(song));

  /// Starts the radio, from [seed] when given. False when nothing plays
  /// offline.
  static Future<bool> start({Map? seed}) async {
    final handler = _handler;
    if (handler == null) return false;
    final picker = _newPicker(seed: seed);
    if (picker.isEmpty) return false;
    final first = <Map>[];
    if (seed != null && playsOffline(seed)) {
      first.add(seed);
      picker.remember([seed]);
    }
    first.addAll(picker.next(offlineRadioBatch - first.length));
    if (first.isEmpty) return false;
    _picker = picker;
    _ids
      ..clear()
      ..addAll(first.map((s) => s['ytid'].toString()));
    active.value = true;
    try {
      await handler.addPlaylistToQueue(
        [for (final song in first) Map.of(song)],
        replace: true,
        startIndex: 0,
        shuffle: false,
      );
      return true;
    } catch (e) {
      logger.log('Breeze offline radio: start failed', error: e);
      stop();
      return false;
    }
  }

  static void stop() {
    _picker = null;
    _ids.clear();
    active.value = false;
  }

  static void _onItem(MediaItem? item) {
    if (_picker == null || item == null) return;
    final id = item.extras?['ytid']?.toString() ?? item.id;
    if (!_ids.contains(id)) {
      // Something else plays now: the radio ends.
      stop();
      return;
    }
    unawaited(_extendIfNeeded());
  }

  static Future<void> _extendIfNeeded() async {
    final handler = _handler;
    final picker = _picker;
    if (handler == null || picker == null || _extending) return;
    final left = handler.browserQueue.length - handler.currentQueueIndex - 1;
    if (left >= offlineRadioLowWater) return;
    _extending = true;
    try {
      final more = picker.next(offlineRadioBatch);
      if (more.isEmpty) return;
      _ids.addAll(more.map((s) => s['ytid'].toString()));
      await handler.addPlaylistToQueue([
        for (final song in more) Map.of(song),
      ], shuffle: false);
    } catch (e) {
      logger.log('Breeze offline radio: extend failed', error: e);
    } finally {
      _extending = false;
    }
  }

  @visibleForTesting
  static void resetForTests() {
    stop();
    unawaited(_watch?.cancel());
    _watch = null;
    _handler = null;
  }
}

/// Autoplay without a network (`_backgroundAddSongsToQueue` in Musify's
/// audio handler): the next song from downloads and phone files, away from
/// [queue] and the latest of [history] (most recent first). Null when
/// nothing plays offline.
Map? ondeaOfflineNextSong(List<Map> queue, List<Map> history) {
  try {
    final picker = _newPicker();
    if (picker.isEmpty) return null;
    picker
      ..remember(history.take(50).toList().reversed)
      ..remember(queue);
    final inQueue = {for (final song in queue) song['ytid']?.toString()};
    for (var i = 0; i < 4; i++) {
      final song = picker.pick();
      if (song == null) return null;
      if (!inQueue.contains(song['ytid']?.toString())) return Map.of(song);
    }
    return null;
  } catch (e) {
    logger.log('Breeze offline radio: autoplay pick failed', error: e);
    return null;
  }
}
