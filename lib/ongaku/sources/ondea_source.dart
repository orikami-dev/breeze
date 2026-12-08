/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/sources/source_ids.dart';

export 'package:musify/ongaku/sources/source_ids.dart';

/// A music source other than YouTube (Breeze 2.1). Each one registers
/// itself in `sources_init.dart`; playback only asks it for a stream URL.
abstract class OndeaSource {
  const OndeaSource();

  /// The `<source>` part of its song ids ('jellyfin', 'podcast'...).
  String get id;

  /// A playable URL for [itemId] (the part after `src:<source>:`), fresh
  /// enough to start now, or null when it cannot be played.
  Future<String?> streamUrl(String itemId);
}

final Map<String, OndeaSource> _sources = {};

void registerOndeaSource(OndeaSource source) => _sources[source.id] = source;

/// Registered sources, for tests and settings.
Iterable<OndeaSource> get ondeaSources => _sources.values;

/// The stream URL of a `src:` song id, or null (unknown source, offline,
/// error). Called by Musify's `fetchSongStreamUrl` before YouTube.
Future<String?> ondeaSourceStreamUrl(String songId) async {
  final source = _sources[ondeaSourceOf(songId)];
  final item = ondeaSourceItemOf(songId);
  if (source == null || item == null || item.isEmpty) return null;
  try {
    final url = await source.streamUrl(item);
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    return url;
  } catch (_) {
    return null;
  }
}

/// Request headers for a source stream: a plain-HTTP one (a server on the
/// home network) goes through just_audio's proxy on 127.0.0.1, like the
/// radios, so the app itself stays HTTPS only towards Android.
Map<String, String>? ondeaSourceStreamHeaders(Map song, Uri uri) {
  if (!isOndeaSourceId(song['ytid']) || !uri.isScheme('http')) return null;
  return const {'User-Agent': 'Breeze'};
}
