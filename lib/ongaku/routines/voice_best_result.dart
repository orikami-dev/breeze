/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5: « Mets X sur Breeze » when X is not a playlist, an album,
/// an artist or a radio of the library (`resolveVoicePlan` gave a
/// `VoiceSearch`): the songs the unified search finds (library and files
/// of the phone, the listener's servers, YouTube Music with its artist
/// fallback), the best match first, as the search page's top result.
library;

import 'dart:async';

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/search/unified_search.dart';

/// Songs queued at most for a voice request.
const breezeVoiceMaxSongs = 50;

/// How long the online sources may take before the library answers alone.
const breezeVoiceTimeout = Duration(seconds: 10);

/// Replaced in tests (no network there).
OndeaSearchSources breezeVoiceSources = OndeaSearchSources.live;

/// How well [song] answers [query]: the best [matchScore] of its title,
/// its artist, "title artist" and "artist title".
int breezeVoiceScore(String query, Map song) {
  final title = song['title']?.toString() ?? '';
  final artist = song['artist']?.toString() ?? '';
  var best = 0;
  for (final name in [title, artist, '$title $artist', '$artist $title']) {
    final score = matchScore(query, name);
    if (score > best) best = score;
  }
  return best;
}

/// The songs to play for [query], best first; empty when nothing matches.
///
/// [library]: every song of the library (liked, downloaded, playlists,
/// files of the phone). With [online] false (offline mode) only the library
/// is searched. The online sources are skipped when the library already has
/// the exact song. A source that fails or is slow is left out.
Future<List<Map>> breezeVoiceSongs(
  String query, {
  required List<Map> library,
  required bool online,
  OndeaSearchSources? sources,
}) async {
  final wanted = query.trim();
  if (wanted.isEmpty) return const [];
  final search = sources ?? breezeVoiceSources;

  List<Map> safeLocal(List<Map> Function() run) {
    try {
      return run();
    } catch (error) {
      logger.log('Voice search: a local source failed', error: error);
      return const [];
    }
  }

  // Ties go to the earlier group: the listener's own songs first.
  final groups = <List<Map>>[
    safeLocal(() => searchPhoneSongs(wanted, library)),
    safeLocal(() => search.phone(wanted)),
  ];
  int bestOf(List<Map> songs) =>
      songs.isEmpty ? -1 : breezeVoiceScore(wanted, songs.first);
  final localBest = groups.map(bestOf).fold(-1, (a, b) => a > b ? a : b);

  if (online && localBest < 3) {
    Future<List<Map>> safe(Future<List<Map>> Function() run) async {
      try {
        return await run().timeout(breezeVoiceTimeout);
      } catch (error) {
        logger.log('Voice search: a source failed', error: error);
        return const [];
      }
    }

    final servers = search.servers;
    var hasServers = false;
    try {
      hasServers = servers != null && search.serversAvailable();
    } catch (_) {}
    final found = await Future.wait([
      if (hasServers) safe(() => servers!(wanted)),
      safe(() => search.songs(wanted)),
    ]);
    groups.addAll(found);
  }

  List<Map>? best;
  var bestScore = 0;
  for (final group in groups) {
    final score = bestOf(group);
    if (score > bestScore) {
      best = group;
      bestScore = score;
    }
  }
  // No title or artist matches well: the online search's own order (its
  // relevance), else the library's.
  best ??= groups.reversed.firstWhere(
    (group) => group.isNotEmpty,
    orElse: () => const [],
  );

  final seen = <String>{};
  return [
    for (final song in best)
      if ((song['ytid']?.toString() ?? '').isNotEmpty &&
          seen.add(song['ytid'].toString()))
        song,
  ].take(breezeVoiceMaxSongs).toList();
}
