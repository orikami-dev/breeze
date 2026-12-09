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

import 'package:audio_service/audio_service.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';
import 'package:musify/ongaku/storage/optimiser/download_usage.dart';
import 'package:musify/ongaku/storage/optimiser/lighten_downloads.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/playlists_manager.dart' show pinnedPlaylistIds;

/// Breeze 2.2 « Optimiser »: the size cap, the automatic cleanup and
/// « Libérer de la place ». The choices come from the pure functions of
/// `download_selection.dart`; removing a song goes through Musify's own
/// removal ([OfflinePlaylistService.removeSongFromOfflineAndResync]), so
/// the library and the downloaded playlists stay right.
class StorageOptimiser {
  StorageOptimiser._();

  static final instance = StorageOptimiser._();

  /// Last automatic cleanup, in `userNoBackup` (with the downloads).
  static const lastCleanupKey = 'ondeaLastAutoCleanup';

  Future<void> _chain = Future.value();
  Timer? _capTimer;
  bool _started = false;

  /// Songs never removed now: the one playing and those downloading.
  Set<String> protectedIds() {
    final storage = OndeaStorage.instance;
    String? playing;
    try {
      playing = storage.currentSongId?.call();
    } catch (_) {}
    return {
      ?playing,
      for (final song in storage.tracker?.waiting ?? const <Map>[])
        if (song['ytid'] != null) song['ytid'].toString(),
    };
  }

  /// Every download with its size and what is known of its use.
  Future<List<DownloadEntry>> entries({DateTime? now}) async {
    final songs = [
      for (final song in userOfflineSongs.value)
        if (song is Map) song,
    ];
    final sizes = <String, int>{
      for (final song in songs)
        if (song['ytid'] != null)
          song['ytid'].toString(): await downloadedBytes(song),
    };
    var stats = const <Map<String, dynamic>>[];
    try {
      stats = listeningStatsService.yearTopSongs(limit: 100000);
    } catch (_) {}
    var kept = const <String>{};
    try {
      kept = keptSongIds(
        offlinePlaylists: offlinePlaylistService.offlinePlaylists.value,
        pinnedPlaylistIds: pinnedPlaylistIds.value,
      );
    } catch (_) {}
    return buildDownloadEntries(
      offlineSongs: songs,
      sizes: sizes,
      playSources: [
        DownloadPlays.read(),
        playInfoFromSongs(userRecentlyPlayed.value),
        playInfoFromSongs(stats),
      ],
      likedIds: {
        for (final song in userLikedSongsList.value)
          if (song is Map && song['ytid'] != null) song['ytid'].toString(),
      },
      keptIds: kept,
      now: now ?? DateTime.now(),
    );
  }

  /// What a cap of [capBytes] would remove now.
  Future<List<DownloadEntry>> capPreview(int capBytes) async {
    final now = DateTime.now();
    return planCapRemoval(
      entries: await entries(now: now),
      capBytes: capBytes,
      now: now,
      protectedIds: protectedIds(),
    );
  }

  /// What a cleanup after [months] months would remove now.
  Future<List<DownloadEntry>> cleanupPreview(int months) async {
    final now = DateTime.now();
    return staleDownloads(
      entries: await entries(now: now),
      now: now,
      months: months,
      protectedIds: protectedIds(),
    );
  }

  /// The groups of « Libérer de la place ».
  Future<FreeSpacePlan> freeSpacePlan() async {
    final now = DateTime.now();
    return planFreeSpace(
      entries: await entries(now: now),
      now: now,
      protectedIds: protectedIds(),
    );
  }

  /// Songs « Alléger les téléchargements » would download again, and
  /// about how much it would save.
  Future<({List<DownloadEntry> songs, int saving})> lightenPlan() async {
    final songs = lightenCandidates(await entries());
    return (songs: songs, saving: estimateLightenSaving(songs));
  }

  /// Removes [songs] through Musify's removal, one after the other, never
  /// the song playing nor one downloading. Returns the bytes freed.
  Future<int> remove(Iterable<DownloadEntry> songs) {
    final list = songs.toList();
    final done = _chain.then((_) => _remove(list));
    _chain = done.then((_) {}, onError: (_) {});
    return done;
  }

  Future<int> _remove(List<DownloadEntry> songs) async {
    if (songs.isEmpty) return 0;
    final protect = protectedIds();
    var freed = 0;
    for (final song in songs) {
      if (protect.contains(song.id) || song.isLocal) continue;
      try {
        final ok = await offlinePlaylistService.removeSongFromOfflineAndResync(
          song.id,
        );
        if (ok) freed += song.bytes;
      } catch (e) {
        logger.log('Optimiser: a download could not be removed', error: e);
      }
    }
    await DownloadPlays.keepOnly({
      for (final song in userOfflineSongs.value)
        if (song is Map && song['ytid'] != null) song['ytid'].toString(),
    });
    unawaited(OndeaStorage.instance.refresh());
    return freed;
  }

  /// Applies the cap the user set, if any.
  Future<int> enforceCap() async {
    final cap = ondeaDownloadCap.value;
    if (cap <= 0) return 0;
    final plan = await capPreview(cap);
    if (plan.isEmpty) return 0;
    logger.log('Optimiser: cap removes ${plan.length} downloads');
    return remove(plan);
  }

  /// The automatic cleanup, when the user turned it on, once a day at
  /// most ([force]: now, after the user chose it).
  Future<int> autoCleanup({bool force = false}) async {
    final months = ondeaAutoCleanupMonths.value;
    if (months <= 0) return 0;
    final now = DateTime.now();
    final box = Hive.isBoxOpen('userNoBackup')
        ? Hive.box('userNoBackup')
        : null;
    final last = readStoredDate(box?.get(lastCleanupKey));
    if (!force && !shouldRunDailyCleanup(lastRun: last, now: now)) return 0;
    await box?.put(lastCleanupKey, now.millisecondsSinceEpoch);
    final plan = await cleanupPreview(months);
    if (plan.isEmpty) return 0;
    logger.log('Optimiser: cleanup removes ${plan.length} downloads');
    return remove(plan);
  }

  /// Starts recording plays of downloads, the daily cleanup, the cap after
  /// each download and an unfinished « Alléger ». Called once at start.
  void start(Stream<MediaItem?> items) {
    if (_started) return;
    _started = true;
    String? current;
    items.listen((item) {
      final id = item?.extras?['ytid']?.toString();
      if (id == null || id == current) return;
      current = id;
      if (isSongAlreadyOffline(id)) unawaited(DownloadPlays.record(id));
    });
    userOfflineSongs.addListener(_scheduleCap);
    ondeaDownloadCap.addListener(_scheduleCap);
    Timer(const Duration(seconds: 30), () {
      unawaited(
        autoCleanup().then((_) => enforceCap()).catchError((Object e) {
          logger.log('Optimiser: start pass failed', error: e);
          return 0;
        }),
      );
    });
    LightenDownloads.instance.resumeSoon();
  }

  void _scheduleCap() {
    if (ondeaDownloadCap.value <= 0) return;
    _capTimer?.cancel();
    _capTimer = Timer(const Duration(seconds: 20), () {
      unawaited(
        enforceCap().catchError((Object e) {
          logger.log('Optimiser: cap pass failed', error: e);
          return 0;
        }),
      );
    });
  }
}
