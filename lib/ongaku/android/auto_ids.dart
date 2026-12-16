/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0.1: media ids of the car's song rows.
///
/// A row names its list and its song: `bz:<length>:<list><song>`, the
/// length of the list id first, so that neither may hold any character
/// (song ids of servers and podcasts are `src:<source>:<id>`, list ids hold
/// colons too). Until 3.0 a row named its position in the list
/// (`ongaku_all:12`) or the last colon split it (`song:liked_songs:<id>`):
/// a list that changed between browsing and the tap played another song,
/// and a `src:` song played nothing.
library;

const _prefix = 'bz:';

/// The id of the row of song [token] (its `ytid`, or the queue entry id)
/// in [container].
String autoSongId(String container, String token) =>
    '$_prefix${container.length}:$container$token';

/// The list and the song of a row id, or null when [id] is not one.
({String container, String token})? parseAutoSongId(String id) {
  if (!id.startsWith(_prefix)) return null;
  final separator = id.indexOf(':', _prefix.length);
  if (separator < 0) return null;
  final length = int.tryParse(id.substring(_prefix.length, separator));
  if (length == null || length <= 0) return null;
  final start = separator + 1;
  final end = start + length;
  if (end >= id.length) return null;
  return (container: id.substring(start, end), token: id.substring(end));
}

/// The text after [prefix] when [id] starts with it, else null.
String? autoIdAfter(String id, String prefix) =>
    id.startsWith(prefix) && id.length > prefix.length
    ? id.substring(prefix.length)
    : null;
