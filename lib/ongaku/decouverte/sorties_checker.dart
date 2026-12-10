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

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/decouverte/sorties_logic.dart';
import 'package:musify/services/artist_service.dart' show getArtistProfile;

/// Where the releases of an artist come from. Replaced by a fake in tests.
abstract class SortiesFetcher {
  const SortiesFetcher();

  /// The `releases` of the artist page of [artist] (raw maps), or null
  /// when the page could not be read.
  Future<List?> releasesOf(FollowedArtist artist);
}

/// Musify's YouTube Music artist page: one browse request per artist,
/// read fresh (not from the page cache).
class YoutubeSortiesFetcher extends SortiesFetcher {
  const YoutubeSortiesFetcher();

  @override
  Future<List?> releasesOf(FollowedArtist artist) async {
    final profile = await getArtistProfile(
      artist.id,
      forceRefresh: true,
      preferredName: artist.name.isEmpty ? null : artist.name,
    );
    final releases = profile?['releases'];
    return releases is List ? releases : null;
  }
}

/// One artist's request at most this long.
const sortiesArtistTimeout = Duration(seconds: 15);

/// The whole pass at most this long: artists not reached wait for the next.
const sortiesTotalTimeout = Duration(seconds: 90);

/// Artists asked at the same time.
const sortiesParallel = 4;

/// What a pass found and the state to save.
typedef SortiesCheck = ({
  List<SortieRelease> fresh,
  SortiesState state,
  int checked,
});

/// Checks the releases of [followed] against [state]: up to
/// [sortiesArtistsPerCheck] artists (rotating when there are more), a few
/// at a time, each within [artistTimeout], all within [totalTimeout].
/// An artist whose page could not be read keeps what was seen before; the
/// first check of an artist only records its releases. Never throws.
Future<SortiesCheck> checkSorties({
  required List<FollowedArtist> followed,
  required SortiesState state,
  required SortiesFetcher fetcher,
  required DateTime now,
  Duration artistTimeout = sortiesArtistTimeout,
  Duration totalTimeout = sortiesTotalTimeout,
  int parallel = sortiesParallel,
  bool Function()? canContinue,
}) async {
  final pick = artistsToCheck(followed, offset: state.offset);
  final followedIds = {for (final a in followed) a.id};
  // Artists no longer followed are forgotten.
  final seen = <String, List<String>>{
    for (final entry in state.seen.entries)
      if (followedIds.contains(entry.key)) entry.key: entry.value,
  };
  final fresh = <SortieRelease>[];
  final clock = Stopwatch()..start();
  var checked = 0;
  // Answers that arrive after the pass ended are dropped.
  var finished = false;

  Future<void> one(FollowedArtist artist) async {
    List? raw;
    try {
      raw = await fetcher.releasesOf(artist).timeout(artistTimeout);
    } catch (e) {
      logger.log('Breeze sorties: an artist page could not be read', error: e);
      return;
    }
    if (raw == null || finished) return;
    final releases = [
      for (final item in raw.take(100))
        ?SortieRelease.fromArtistPage(item, artist: artist, now: now),
    ];
    // An empty page says nothing (a hiccup would make everything new).
    if (releases.isEmpty) return;
    final diff = diffArtistReleases(
      seen: seen[artist.id],
      fetched: releases,
      now: now,
    );
    seen[artist.id] = diff.seen;
    fresh.addAll(diff.fresh);
    checked++;
  }

  final queue = [...pick.artists];
  var reached = 0;
  while (queue.isNotEmpty) {
    if (clock.elapsed >= totalTimeout) break;
    if (canContinue != null && !canContinue()) break;
    final batch = [
      for (var i = 0; i < parallel && queue.isNotEmpty; i++) queue.removeAt(0),
    ];
    final left = totalTimeout - clock.elapsed;
    try {
      await Future.wait([for (final a in batch) one(a)]).timeout(left);
    } catch (_) {
      // Over the total time: what came back is kept.
    }
    reached += batch.length;
  }
  finished = true;

  // Next pass: from the first artist not reached.
  final nextOffset = followed.length <= sortiesArtistsPerCheck
      ? 0
      : (state.offset + reached) % followed.length;
  // Newest first, one entry per release even if two artists share it.
  final unique = <String, SortieRelease>{};
  for (final release in fresh) {
    unique.putIfAbsent(release.id, () => release);
  }
  final freshList = unique.values.toList()..sort(compareSorties);
  return (
    fresh: freshList,
    checked: checked,
    state: state.copyWith(
      seen: seen,
      releases: mergeSorties(state.releases, freshList),
      lastCheck: now,
      offset: reached == pick.artists.length ? pick.nextOffset : nextOffset,
    ),
  );
}
