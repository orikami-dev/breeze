/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Playlist collaborative »: merging a copy that comes back.
///
/// With no server, a playlist travels as Musify's own share link. When a
/// friend sends it back, the songs they added join the original, in their
/// order, after the songs it already has; a song already there is never
/// added twice. A link only carries songs, so a song a friend removed stays
/// (the page says so): removing is done by the owner.
library;

import 'package:musify/ongaku/reseau/net_guards.dart';

/// Songs a collaborative playlist may hold.
const maxCollabSongs = 5000;

/// The songs of [current] followed by those of [incoming] it lacks (same
/// `ytid`), without duplicates, at most [maxCollabSongs].
({List<Map> songs, int added}) mergeCollabSongs(
  List<Map> current,
  List<Map> incoming,
) {
  final seen = <String>{};
  final songs = <Map>[];
  for (final song in current) {
    final id = song['ytid'];
    if (id is! String || id.isEmpty) continue;
    if (seen.add(id)) songs.add(song);
  }
  var added = 0;
  for (final song in incoming) {
    if (songs.length >= maxCollabSongs) break;
    final id = song['ytid'];
    if (id is! String || id.isEmpty) continue;
    if (seen.add(id)) {
      songs.add(song);
      added++;
    }
  }
  return (songs: songs, added: added);
}

/// Names compared without case, accents left as they are, spaces trimmed:
/// « Soirée » and « soirée » are the same playlist.
String collabTitleKey(Object? title) => title is String
    ? title.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase()
    : '';

/// A song id a share link may carry (YouTube videos only).
bool isShareableSongId(Object? id) =>
    id is String && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);

/// Keeps only what a link may bring in: a name and https cover.
String? collabSafeCover(Object? image) =>
    ondeaSafeCoverUrl(image is String ? image : null);
