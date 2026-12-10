/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.3 « Mode voyage »: the pure plan. What fits in the space the
/// user chose, in which order, what is already on the phone, how big it
/// is, and which songs leave after the trip. No Flutter, no Hive.
library;

import 'dart:math' as math;

import 'package:musify/ongaku/storage/optimiser/download_selection.dart'
    show qualityKbps;
import 'package:musify/ongaku/storage/storage_policy.dart'
    show estimateSongBytes;

/// Space choices (decimal, like Android): 500 Mo, 1, 2 and 5 Go.
const travelBudgetChoices = <int>[
  500 * 1000 * 1000,
  1000 * 1000 * 1000,
  2000 * 1000 * 1000,
  5000 * 1000 * 1000,
];

const defaultTravelBudget = 1000 * 1000 * 1000;

/// Where songs come from, in the order they are taken.
enum TravelSource { liked, dailyMix, homeMixes, mostPlayed, playlist }

/// One group of the preview: a source, or one playlist the user may tick.
class TravelGroup {
  const TravelGroup({
    required this.source,
    required this.songs,
    this.id = '',
    this.title = '',
  });

  final TravelSource source;

  /// The playlist's id (empty for the other sources).
  final String id;

  /// The playlist's name (the other sources are named by the page).
  final String title;
  final List<Map> songs;

  /// `liked`, `dailyMix`... or `playlist:<id>`.
  String get key =>
      source == TravelSource.playlist ? 'playlist:$id' : source.name;
}

/// What a group gives once planned.
class TravelGroupPlan {
  const TravelGroupPlan({
    this.songs = 0,
    this.bytes = 0,
    this.already = 0,
    this.leftOut = 0,
  });

  /// Songs to download for this group.
  final int songs;
  final int bytes;

  /// Songs of the group already on the phone.
  final int already;

  /// Songs of the group that did not fit.
  final int leftOut;

  TravelGroupPlan add({
    int songs = 0,
    int bytes = 0,
    int already = 0,
    int leftOut = 0,
  }) => TravelGroupPlan(
    songs: this.songs + songs,
    bytes: this.bytes + bytes,
    already: this.already + already,
    leftOut: this.leftOut + leftOut,
  );
}

/// The songs to download, in order, and the totals.
class TravelPlan {
  const TravelPlan({
    required this.songs,
    required this.bytes,
    required this.budget,
    required this.groups,
  });

  /// To download, most wanted first.
  final List<Map> songs;

  /// Their estimated size.
  final int bytes;

  /// The space the plan had (the choice, or less under the cap).
  final int budget;

  /// Per group key ([TravelGroup.key]).
  final Map<String, TravelGroupPlan> groups;

  int get already => groups.values.fold(0, (sum, g) => sum + g.already);
  int get leftOut => groups.values.fold(0, (sum, g) => sum + g.leftOut);
  bool get isEmpty => songs.isEmpty;
}

String _id(Map song) => song['ytid']?.toString() ?? '';

/// Whether [song] can be downloaded: a song of the catalogue (not a phone
/// file, not another source, not a live stream).
bool isTravelDownloadable(Map song) {
  final id = _id(song);
  if (id.isEmpty || id.startsWith('local_') || id.contains(':')) return false;
  return song['isLive'] != true;
}

/// The space travel mode may use: the choice, or less when « Limite des
/// téléchargements » ([cap], 0 is off) leaves less room above what the
/// downloads take now ([used]). `capLower` says the cap is the smaller.
({int budget, bool capLower}) travelEffectiveBudget({
  required int chosen,
  required int cap,
  required int used,
}) {
  if (cap <= 0) return (budget: chosen, capLower: false);
  final room = math.max(0, cap - used);
  return room < chosen
      ? (budget: room, capLower: true)
      : (budget: chosen, capLower: false);
}

/// About how many hours of music [bytes] hold at [quality].
double travelHours(int bytes, String quality) {
  final bytesPerSecond = qualityKbps(quality) * 1000 / 8;
  return bytes / bytesPerSecond / 3600;
}

/// The plan: [groups] in their order (liked songs, the day's mix, Home's
/// mixes, the most played, then the playlists ticked), only those whose
/// key is in [enabled]. A song comes once (its first group); songs already
/// on the phone are counted, not downloaded; songs that cannot be
/// downloaded are skipped. Songs are added while they fit in [budget]: one
/// that does not fit is left out and the next ones still get their chance,
/// so the total never goes over the budget.
TravelPlan planTravel({
  required List<TravelGroup> groups,
  required Set<String> enabled,
  required bool Function(String id) isDownloaded,
  required int budget,
  required String quality,
  int Function(Map song, String quality)? estimate,
}) {
  final size = estimate ?? ((song, q) => estimateSongBytes(song, quality: q));
  final seen = <String>{};
  final songs = <Map>[];
  final perGroup = <String, TravelGroupPlan>{};
  var used = 0;
  for (final group in groups) {
    if (!enabled.contains(group.key)) continue;
    var plan = perGroup[group.key] ?? const TravelGroupPlan();
    for (final song in group.songs) {
      if (!isTravelDownloadable(song)) continue;
      final id = _id(song);
      if (!seen.add(id)) continue;
      if (isDownloaded(id)) {
        plan = plan.add(already: 1);
        continue;
      }
      final bytes = size(song, quality);
      if (used + bytes > budget) {
        plan = plan.add(leftOut: 1);
        continue;
      }
      used += bytes;
      songs.add(song);
      plan = plan.add(songs: 1, bytes: bytes);
    }
    perGroup[group.key] = plan;
  }
  return TravelPlan(
    songs: songs,
    bytes: used,
    budget: budget,
    groups: perGroup,
  );
}

/// How a song stood when travel mode downloaded it.
typedef TravelSongState = ({bool liked, bool kept});

/// The songs « Retirer les titres du voyage » removes: those travel mode
/// downloaded ([added], with how they stood then) that the user has not
/// liked or kept since (liked now and not then; or now in one of their
/// playlists or a downloaded playlist, [keptIds], and not then), still on
/// the phone and not playing or downloading ([protectedIds]).
List<String> planTravelRemoval({
  required Map<String, TravelSongState> added,
  required Set<String> likedIds,
  required Set<String> keptIds,
  required bool Function(String id) isDownloaded,
  Set<String> protectedIds = const {},
}) => [
  for (final MapEntry(key: id, value: then) in added.entries)
    if (!(likedIds.contains(id) && !then.liked) &&
        !(keptIds.contains(id) && !then.kept) &&
        !protectedIds.contains(id) &&
        isDownloaded(id))
      id,
];

/// Reads the songs travel mode added, as kept in the store.
Map<String, TravelSongState> readTravelAdded(Object? raw) {
  if (raw is! Map) return {};
  return {
    for (final MapEntry(:key, :value) in raw.entries)
      if (key is String && key.isNotEmpty && key.length < 200)
        key: (
          liked: value is Map && value['liked'] == true,
          kept: value is Map && value['kept'] == true,
        ),
  };
}

Map<String, Object> travelAddedToJson(Map<String, TravelSongState> added) => {
  for (final MapEntry(:key, :value) in added.entries)
    key: {'liked': value.liked, 'kept': value.kept},
};
