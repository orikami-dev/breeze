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
import 'dart:io';

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/storage/storage_policy.dart';
import 'package:musify/ongaku/storage/storage_service.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/playlist_download_service.dart';
import 'package:musify/services/settings_manager.dart';

const _smartZoneKey = #ondeaSmartDownload;

/// Whether the current download was started by smart downloads.
bool get isSmartDownloadZone => Zone.current[_smartZoneKey] == true;

/// Runs [download] as a smart download (resumed after a restart).
Future<bool> runAsSmartDownload(Future<bool> Function() download) =>
    runZoned(download, zoneValues: {_smartZoneKey: true});

/// A song the user downloaded by hand is no longer a smart download.
Future<void> forgetSmartDownload(String? id) async {
  if (id == null) return;
  final ids = smartDownloadIds();
  if (!ids.contains(id)) return;
  await saveSmartDownloadIds([
    for (final other in ids)
      if (other != id) other,
  ]);
}

/// Téléchargements intelligents: keeps the liked songs and the 50 most
/// played ones on the phone, on Wi-Fi only, within the listening cache's
/// maximum size. Songs it added and that are no longer wanted leave when
/// the space is needed.
class SmartDownloads {
  SmartDownloads._();

  static bool _running = false;
  static Timer? _debounce;

  /// Runs soon, once: several triggers in a row (a few likes, the network
  /// coming back) make one pass.
  static void schedule({Duration delay = const Duration(seconds: 20)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, () => unawaited(run()));
  }

  static bool get _allowed =>
      ondeaSmartDownloads.value && !offlineMode.value && ondeaOnFreeNetwork;

  /// The most played songs: this year's statistics, then the play counts
  /// of the listening history.
  static List<Map> mostPlayed() {
    final songs = <Map>[];
    try {
      songs.addAll(listeningStatsService.yearTopSongs(limit: 60));
    } catch (_) {}
    final history =
        [
          for (final song in userRecentlyPlayed.value)
            if (song is Map) song,
        ]..sort((a, b) {
          int count(Map s) =>
              s['listeningCount'] is int ? s['listeningCount'] as int : 0;
          return count(b) - count(a);
        });
    return [...songs, ...history];
  }

  static Future<void> run() async {
    if (_running || !_allowed) return;
    _running = true;
    try {
      final targets = smartDownloadTargets(
        liked: userLikedSongsList.value,
        mostPlayed: mostPlayed(),
      );
      final budget = ondeaCacheMaxBytes.value;
      var smartIds = smartDownloadIds().where(isSongAlreadyOffline).toList();

      // Make room: songs no longer liked nor played much go first.
      final sizes = <String, int>{
        for (final id in smartIds) id: await _downloadedBytes(id),
      };
      final targetIds = {for (final s in targets) s['ytid'].toString()};
      final inPlaylists = _songsInOfflinePlaylists();
      final remove = planSmartCleanup(
        smartIds: smartIds,
        targetIds: targetIds,
        sizes: sizes,
        budgetBytes: budget,
      ).where((id) => !inPlaylists.contains(id));
      for (final id in remove) {
        await offlinePlaylistService.removeSongFromOfflineAndResync(id);
        smartIds.remove(id);
      }
      await saveSmartDownloadIds(smartIds);

      final used = smartIds.fold<int>(0, (sum, id) => sum + (sizes[id] ?? 0));
      final quality = ondeaDownloadQuality.value ?? audioQualitySetting.value;
      final plan = planSmartDownloads(
        targets: targets,
        isOffline: isSongAlreadyOffline,
        usedBytes: used,
        budgetBytes: budget,
        estimate: (song) => estimateSongBytes(song, quality: quality),
      );
      for (final song in plan) {
        if (!_allowed) break;
        final ok = await runAsSmartDownload(
          () => makeSongOffline(Map<String, dynamic>.from(song)),
        );
        final id = song['ytid'].toString();
        if (ok && !smartIds.contains(id)) {
          smartIds = [...smartIds, id];
          await saveSmartDownloadIds(smartIds);
        }
      }
    } catch (e, stackTrace) {
      logger.log('Smart downloads stopped', error: e, stackTrace: stackTrace);
    } finally {
      _running = false;
    }
  }

  static Set<String> _songsInOfflinePlaylists() => {
    for (final playlist in offlinePlaylistService.offlinePlaylists.value)
      if (playlist is Map)
        for (final song in playlist['list'] as List? ?? const [])
          if (song is Map && song['ytid'] != null) song['ytid'].toString(),
  };

  static Future<int> _downloadedBytes(String id) async {
    final song = getOfflineSongByYtid(id);
    var total = 0;
    for (final key in const ['audioPath', 'artworkPath']) {
      final path = song[key]?.toString();
      if (path == null || path.isEmpty) continue;
      try {
        total += await File(path).length();
      } catch (_) {}
    }
    return total;
  }
}
