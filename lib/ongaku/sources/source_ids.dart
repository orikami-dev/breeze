/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/local/local_ids.dart';

/// Breeze 2.1: songs from a source other than YouTube (a Jellyfin or
/// Navidrome server, Audius, Jamendo, a podcast) keep Musify's song map but
/// their `ytid` is `src:<source>:<id>`, and they carry `'source': <source>`.
///
/// Dependency-free, so upstream services can skip YouTube with a one-line
/// guard, like local files (`local_ids.dart`).
const ondeaSourceIdPrefix = 'src:';

/// `src:<source>:<id>` for a song of [source] (no ':' in [source]).
String ondeaSourceSongId(String source, String id) =>
    '$ondeaSourceIdPrefix$source:$id';

bool isOndeaSourceId(Object? id) =>
    id is String && id.startsWith(ondeaSourceIdPrefix);

/// The source of a `src:` id ('jellyfin', 'podcast'...), or null.
String? ondeaSourceOf(Object? id) {
  if (!isOndeaSourceId(id)) return null;
  final rest = (id! as String).substring(ondeaSourceIdPrefix.length);
  final i = rest.indexOf(':');
  return i <= 0 ? null : rest.substring(0, i);
}

/// The source's own id inside a `src:` id, or null.
String? ondeaSourceItemOf(Object? id) {
  final source = ondeaSourceOf(id);
  if (source == null) return null;
  return (id! as String).substring(
    ondeaSourceIdPrefix.length + source.length + 1,
  );
}

/// True when the song must never be looked up on YouTube: phone files and
/// songs of the other sources.
bool isNotYoutubeSongId(Object? id) => isLocalSongId(id) || isOndeaSourceId(id);
