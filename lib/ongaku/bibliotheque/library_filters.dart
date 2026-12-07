/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/local/local_ids.dart';

/// The filter chips at the top of the Library tab.
enum OndeaLibraryFilter { downloaded, onDevice, liked }

/// How playlists, albums and folders are laid out.
enum OndeaCollectionLayout { grid, list }

/// Settings key of [ondeaCollectionLayout] (in the backed-up `settings` box).
const ondeaLayoutKey = 'ondeaLibraryLayout';

/// Grid or list, remembered between launches.
final ValueNotifier<OndeaCollectionLayout> ondeaCollectionLayout =
    ValueNotifier(readOndeaCollectionLayout());

/// Reads the saved layout; grid when nothing is saved.
OndeaCollectionLayout readOndeaCollectionLayout() {
  try {
    final value = Hive.box('settings').get(ondeaLayoutKey);
    return value == OndeaCollectionLayout.list.name
        ? OndeaCollectionLayout.list
        : OndeaCollectionLayout.grid;
  } catch (_) {
    return OndeaCollectionLayout.grid;
  }
}

void setOndeaCollectionLayout(OndeaCollectionLayout layout) {
  ondeaCollectionLayout.value = layout;
  try {
    Hive.box('settings').put(ondeaLayoutKey, layout.name);
  } catch (_) {}
}

void toggleOndeaCollectionLayout() => setOndeaCollectionLayout(
  ondeaCollectionLayout.value == OndeaCollectionLayout.grid
      ? OndeaCollectionLayout.list
      : OndeaCollectionLayout.grid,
);

/// What a filter shows: playlists, albums or artists, then songs.
class OndeaFilteredLibrary {
  const OndeaFilteredLibrary({required this.collections, required this.songs});

  final List<Map> collections;
  final List<Map> songs;

  bool get isEmpty => collections.isEmpty && songs.isEmpty;
}

/// The part of the library a chip keeps: what is downloaded, what comes
/// from this phone's files, or what the listener liked. Duplicates (same
/// id) are dropped, order is kept.
OndeaFilteredLibrary ondeaFilterLibrary(
  OndeaLibraryFilter filter, {
  required List offlineSongs,
  required List offlinePlaylists,
  required List localSongs,
  required List likedSongs,
  required List likedCollections,
}) {
  final (collections, songs) = switch (filter) {
    OndeaLibraryFilter.downloaded => (offlinePlaylists, offlineSongs),
    OndeaLibraryFilter.onDevice => (const [], localSongs),
    OndeaLibraryFilter.liked => (likedCollections, likedSongs),
  };
  return OndeaFilteredLibrary(
    collections: _unique(collections),
    songs: _unique(songs),
  );
}

List<Map> _unique(List items) {
  final seen = <String>{};
  final result = <Map>[];
  for (final item in items) {
    if (item is! Map) continue;
    final id = item['ytid']?.toString() ?? '';
    final key = id.isNotEmpty ? id : '${item['title']}|${item['artist']}';
    if (seen.add(key)) result.add(item);
  }
  return result;
}

/// Whether a song comes from this phone's files rather than YouTube.
bool ondeaIsLocalSong(Map song) => isLocalSongId(song['ytid']);
