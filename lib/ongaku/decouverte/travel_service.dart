/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/daily_mix_service.dart';
import 'package:musify/ongaku/decouverte/decouverte_store.dart';
import 'package:musify/ongaku/decouverte/travel_planner.dart';
import 'package:musify/ongaku/home/home_feed.dart' show HomeFeedCache;
import 'package:musify/ongaku/storage/optimiser/download_selection.dart'
    show totalBytes;
import 'package:musify/ongaku/storage/optimiser/optimiser_service.dart';
import 'package:musify/ongaku/storage/smart_downloads.dart';
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart'
    show userCustomPlaylists;
import 'package:musify/services/settings_manager.dart'
    show audioQualitySetting, offlineMode;
import 'package:ondea_storage/ondea_storage.dart' show NetworkKind;

/// The space chosen last time.
final breezeTravelBudget = StoredSetting<int>(
  'breezeTravelBudget',
  defaultTravelBudget,
  isValid: travelBudgetChoices.contains,
);

/// « Autoriser les données mobiles »: off, Wi-Fi only.
final breezeTravelMobileData = StoredSetting<bool>(
  'breezeTravelMobileData',
  false,
);

/// Where the downloads stand.
@immutable
class TravelProgress {
  const TravelProgress({
    this.done = 0,
    this.failed = 0,
    this.total = 0,
    this.running = false,
    this.waitingWifi = false,
    this.cancelled = false,
  });

  final int done;
  final int failed;
  final int total;
  final bool running;
  final bool waitingWifi;
  final bool cancelled;

  bool get finished => !running && total > 0;

  TravelProgress copyWith({
    int? done,
    int? failed,
    bool? running,
    bool? waitingWifi,
    bool? cancelled,
  }) => TravelProgress(
    done: done ?? this.done,
    failed: failed ?? this.failed,
    total: total,
    running: running ?? this.running,
    waitingWifi: waitingWifi ?? this.waitingWifi,
    cancelled: cancelled ?? this.cancelled,
  );
}

/// Breeze 2.3 « Mode voyage »: gathers the groups, measures the room left
/// under « Limite des téléchargements », downloads the plan one song after
/// the other through Musify's download (the app's download queue: kept
/// across restarts, at the download quality), Wi-Fi only unless the user
/// allows mobile data, and removes after the trip only what it added.
abstract final class BreezeTravel {
  static const _addedKey = 'travelAdded';

  static final progress = ValueNotifier<TravelProgress>(const TravelProgress());

  // Replaced in tests.
  static DecouverteStore store = HiveDecouverteStore.instance;
  static Future<bool> Function(Map song) download = _download;
  static bool Function(String id) isDownloaded = isSongAlreadyOffline;
  static bool Function() networkReady = _networkReady;
  static Duration waitStep = const Duration(seconds: 3);

  static bool _cancel = false;

  static Future<bool> _download(Map song) =>
      makeSongOffline(Map<String, dynamic>.from(song));

  /// The quality downloads use now (« Économe » included).
  static String get quality =>
      ondeaDownloadQuality.value ?? audioQualitySetting.value;

  static bool _networkReady() {
    if (offlineMode.value) return false;
    final network = ondeaNetwork.value;
    if (network?.kind == NetworkKind.none) return false;
    return breezeTravelMobileData.value || !isMeteredNetwork(network);
  }

  /// The groups, in the order they are taken.
  static Future<List<TravelGroup>> groups() async {
    var dailyMix = const <Map>[];
    try {
      dailyMix = (await BreezeDailyMix.today().timeout(
        const Duration(seconds: 25),
      )).songs;
    } catch (_) {}
    var homeMixes = const <Map>[];
    try {
      homeMixes = [
        for (final mix in HomeFeedCache.read()?.mixes ?? const []) ...mix.songs,
      ];
    } catch (_) {}
    var mostPlayed = const <Map>[];
    try {
      mostPlayed = SmartDownloads.mostPlayed().take(100).toList();
    } catch (_) {}
    return [
      TravelGroup(
        source: TravelSource.liked,
        songs: userLikedSongsList.value.whereType<Map>().toList(),
      ),
      TravelGroup(source: TravelSource.dailyMix, songs: dailyMix),
      TravelGroup(source: TravelSource.homeMixes, songs: homeMixes),
      TravelGroup(source: TravelSource.mostPlayed, songs: mostPlayed),
      for (final playlist in userCustomPlaylists.value)
        if (playlist['ytid'] != null && playlist['list'] is List)
          TravelGroup(
            source: TravelSource.playlist,
            id: playlist['ytid'].toString(),
            title: playlist['title']?.toString() ?? '',
            songs: (playlist['list'] as List).whereType<Map>().toList(),
          ),
    ];
  }

  /// What the downloads take now (for the cap).
  static Future<int> downloadsBytes() async {
    try {
      return totalBytes(await StorageOptimiser.instance.entries());
    } catch (_) {
      return 0;
    }
  }

  static Set<String> _keptIds() => {
    for (final playlist in [
      ...userCustomPlaylists.value,
      ...offlinePlaylistService.offlinePlaylists.value,
    ])
      if (playlist is Map)
        for (final song in playlist['list'] as List? ?? const [])
          if (song is Map && song['ytid'] != null) song['ytid'].toString(),
  };

  static Set<String> _likedIds() => {
    for (final song in userLikedSongsList.value)
      if (song is Map && song['ytid'] != null) song['ytid'].toString(),
  };

  /// The songs travel mode added, with how they stood then.
  static Map<String, TravelSongState> added() {
    final hive = store;
    if (hive is HiveDecouverteStore) unawaited(hive.open());
    return readTravelAdded(store.read(_addedKey));
  }

  /// Downloads [plan], one song after the other; waits for Wi-Fi when
  /// mobile data is not allowed; [cancel] stops after the song under way.
  static Future<void> run(TravelPlan plan) async {
    if (progress.value.running || plan.isEmpty) return;
    final hive = store;
    if (hive is HiveDecouverteStore) await hive.open();
    _cancel = false;
    progress.value = TravelProgress(total: plan.songs.length, running: true);

    // Recorded before downloading, so a download resumed after a restart
    // still counts as the trip's.
    final liked = _likedIds();
    final kept = _keptIds();
    final record = added();
    for (final song in plan.songs) {
      final id = song['ytid']?.toString() ?? '';
      if (id.isEmpty || isDownloaded(id)) continue;
      record.putIfAbsent(
        id,
        () => (liked: liked.contains(id), kept: kept.contains(id)),
      );
    }
    await store.write(_addedKey, travelAddedToJson(record));

    var done = 0;
    var failed = 0;
    for (final song in plan.songs) {
      while (!_cancel && !networkReady()) {
        progress.value = progress.value.copyWith(waitingWifi: true);
        await Future<void>.delayed(waitStep);
      }
      if (_cancel) break;
      progress.value = progress.value.copyWith(waitingWifi: false);
      final id = song['ytid']?.toString() ?? '';
      var ok = isDownloaded(id);
      if (!ok) {
        try {
          ok = await download(song);
        } catch (e) {
          logger.log('Breeze travel: a download failed', error: e);
          ok = false;
        }
      }
      if (ok) {
        done++;
      } else {
        failed++;
      }
      progress.value = progress.value.copyWith(done: done, failed: failed);
    }
    progress.value = progress.value.copyWith(
      running: false,
      waitingWifi: false,
      cancelled: _cancel,
    );
  }

  static void cancel() {
    if (progress.value.running) _cancel = true;
  }

  /// What « Retirer les titres du voyage » would remove now.
  static List<String> removalPlan() {
    final protect = <String>{};
    try {
      protect.addAll(StorageOptimiser.instance.protectedIds());
    } catch (_) {}
    return planTravelRemoval(
      added: added(),
      likedIds: _likedIds(),
      keptIds: _keptIds(),
      isDownloaded: isDownloaded,
      protectedIds: protect,
    );
  }

  /// Removes the trip's songs (Musify's own removal, so downloaded
  /// playlists stay right); the songs kept are forgotten by travel mode.
  static Future<int> removeTravelSongs({
    Future<bool> Function(String id)? remove,
  }) async {
    final hive = store;
    if (hive is HiveDecouverteStore) await hive.open();
    final ids = removalPlan();
    var removed = 0;
    for (final id in ids) {
      try {
        final ok =
            await (remove ??
                offlinePlaylistService.removeSongFromOfflineAndResync)(id);
        if (ok) removed++;
      } catch (e) {
        logger.log('Breeze travel: a song could not be removed', error: e);
      }
    }
    // The trip's songs are settled (removed, or kept by the user), except
    // those left because they were playing or downloading.
    final protect = <String>{};
    try {
      protect.addAll(StorageOptimiser.instance.protectedIds());
    } catch (_) {}
    final left = {
      for (final entry in added().entries)
        if (protect.contains(entry.key) && isDownloaded(entry.key))
          entry.key: entry.value,
    };
    await store.write(_addedKey, left.isEmpty ? null : travelAddedToJson(left));
    progress.value = const TravelProgress();
    return removed;
  }
}
