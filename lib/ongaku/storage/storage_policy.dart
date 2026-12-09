/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Rules of the storage and data settings, as pure functions.
library;

import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:ondea_storage/ondea_storage.dart';

/// Maximum sizes offered for the listening cache (decimal, like Android).
const cacheSizeChoices = <int>[
  500 * 1000 * 1000,
  1000 * 1000 * 1000,
  2000 * 1000 * 1000,
  5000 * 1000 * 1000,
  10000 * 1000 * 1000,
];

const defaultCacheMaxBytes = 1000 * 1000 * 1000;

/// Audio qualities, as Musify names them.
const audioQualities = ['low', 'medium', 'high'];

/// Breeze 2.2: the download quality « Économe », the lightest good stream
/// (Opus ~50–70 kbit/s). Downloads only, never streaming.
const economyQuality = 'eco';

/// Whether data on [state] is counted: mobile data, or a network Android
/// marks as metered (a phone's hotspot). Unknown networks (desktop) are not.
bool isMeteredNetwork(NetworkState? state) {
  if (state == null) return false;
  return state.kind == NetworkKind.cellular ||
      (state.metered &&
          state.kind != NetworkKind.unknown &&
          state.kind != NetworkKind.none);
}

/// Whether the listening cache may fill and smart downloads may run.
bool isFreeNetwork(NetworkState? state) {
  if (state == null) return true;
  if (state.kind == NetworkKind.none) return false;
  return !isMeteredNetwork(state);
}

/// Streaming quality: Musify's own setting on Wi-Fi; on mobile data the
/// mobile choice (Musify's setting when none was made), or 'low' with the
/// data saver. [override] wins (downloads use their own quality).
String effectiveStreamQuality({
  required String wifiQuality,
  required String? mobileQuality,
  required bool metered,
  required bool dataSaver,
  String? override,
}) {
  String valid(String? q, String fallback) =>
      q != null && audioQualities.contains(q) ? q : fallback;
  final wifi = valid(wifiQuality, 'high');
  if (override != null) {
    return override == economyQuality ? override : valid(override, wifi);
  }
  if (!metered) return wifi;
  if (dataSaver) return 'low';
  return valid(mobileQuality, wifi);
}

/// Musify resolves the next songs of the queue in advance; on mobile data
/// with the data saver, it waits until they play.
bool shouldPreload({required bool metered, required bool dataSaver}) =>
    !(metered && dataSaver);

/// Rough size of a song at [quality], for smart download budgets: YouTube's
/// audio streams are around 50, 128 and 160 kbit/s.
int estimateSongBytes(Map song, {String quality = 'high'}) {
  final kbps = switch (quality) {
    economyQuality => 64,
    'low' => 56,
    'medium' => 128,
    _ => 160,
  };
  final duration = song['duration'];
  final seconds = duration is num
      ? duration.toInt()
      : int.tryParse('$duration') ?? 0;
  if (seconds <= 0 || seconds > 4 * 3600) return 4 * 1000 * 1000;
  return seconds * kbps * 1000 ~/ 8;
}

String? _id(Object? song) {
  if (song is! Map) return null;
  final id = song['ytid']?.toString();
  // Breeze 2.1: songs of other sources are not downloaded (yet).
  if (id == null || id.isEmpty || isNotYoutubeSongId(id)) return null;
  if (song['isLive'] == true) return null;
  return id;
}

/// Songs smart downloads should keep on the phone, in priority order:
/// liked songs (most recent first, as Musify stores them), then the
/// [topLimit] most played ones. Local files and live streams are left out.
List<Map> smartDownloadTargets({
  required List liked,
  required List mostPlayed,
  int topLimit = 50,
}) {
  final seen = <String>{};
  final result = <Map>[];
  for (final song in liked) {
    final id = _id(song);
    if (id != null && seen.add(id)) result.add(song as Map);
  }
  var top = 0;
  for (final song in mostPlayed) {
    if (top >= topLimit) break;
    final id = _id(song);
    if (id == null) continue;
    top++;
    if (seen.add(id)) result.add(song as Map);
  }
  return result;
}

/// The songs of [targets] to download now, so that the smart downloads
/// ([usedBytes] already) stay within [budgetBytes]. Songs already on the
/// phone are skipped; the plan stops at the first song that does not fit,
/// so the most wanted songs come first.
List<Map> planSmartDownloads({
  required List<Map> targets,
  required bool Function(String id) isOffline,
  required int usedBytes,
  required int budgetBytes,
  int Function(Map song)? estimate,
}) {
  final size = estimate ?? estimateSongBytes;
  var used = usedBytes;
  final plan = <Map>[];
  for (final song in targets) {
    final id = _id(song);
    if (id == null || isOffline(id)) continue;
    final bytes = size(song);
    if (used + bytes > budgetBytes) break;
    used += bytes;
    plan.add(song);
  }
  return plan;
}

/// Smart downloads to remove when they go over [budgetBytes]: songs no
/// longer liked nor among the most played, the oldest smart download
/// first. [smartIds] are in the order they were downloaded.
List<String> planSmartCleanup({
  required List<String> smartIds,
  required Set<String> targetIds,
  required Map<String, int> sizes,
  required int budgetBytes,
}) {
  var used = smartIds.fold<int>(0, (sum, id) => sum + (sizes[id] ?? 0));
  final remove = <String>[];
  for (final id in smartIds) {
    if (used <= budgetBytes) break;
    if (targetIds.contains(id)) continue;
    remove.add(id);
    used -= sizes[id] ?? 0;
  }
  return remove;
}
