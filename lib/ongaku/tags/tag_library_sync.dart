/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:audio_service/audio_service.dart';
import 'package:musify/main.dart' show audioHandler, logger;
import 'package:musify/ongaku/local/local_library.dart';
import 'package:musify/services/common_services.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/mediaitem.dart';

/// Breeze 2.5: after « Modifier les infos », every copy of an edited song
/// shows the new tags at once.
///
/// A phone file's id comes from its path (local_ids.dart,
/// `localSongIdForPath`), which writing tags never changes: favourites,
/// playlists, statistics and the history keep pointing at the same song.
/// Only the copies of the song's map they hold (title, artist, album,
/// cover) are refreshed here.

/// The keys of a song map that come from its tags.
const _tagKeys = ['title', 'artist', 'album', 'artworkPath', 'duration'];

/// [songs] with the songs of [updated] (by `ytid`) refreshed; null when
/// none of them is there. Other keys of each copy (date liked...) stay.
List? withUpdatedSongs(List songs, Map<String, Map> updated) {
  var changed = false;
  final out = [];
  for (final song in songs) {
    final fresh = song is Map ? updated[song['ytid']?.toString()] : null;
    if (song is Map && fresh != null) {
      changed = true;
      out.add({
        ...song,
        for (final key in _tagKeys)
          if (fresh.containsKey(key)) key: fresh[key],
      });
    } else {
      out.add(song);
    }
  }
  return changed ? out : null;
}

/// Refreshes the library entries of [paths], then the favourites, the
/// playlists, the history and the song playing.
Future<void> syncEditedLocalSongs(Iterable<String> paths) async {
  final updated = await refreshLocalSongs(paths);
  if (updated.isEmpty) return;
  try {
    final liked = withUpdatedSongs(userLikedSongsList.value, updated);
    if (liked != null) {
      userLikedSongsList.value = liked;
      await addOrUpdateData<List>('user', 'likedSongs', liked);
    }
    final recent = withUpdatedSongs(userRecentlyPlayed.value, updated);
    if (recent != null) {
      userRecentlyPlayed.value = recent;
      await addOrUpdateData<List>('user', 'recentlyPlayedSongs', recent);
    }
    var playlistsChanged = false;
    final playlists = <Map>[];
    for (final playlist in userCustomPlaylists.value) {
      final list = playlist['list'] is List
          ? withUpdatedSongs(playlist['list'] as List, updated)
          : null;
      if (list != null) playlistsChanged = true;
      playlists.add(list == null ? playlist : {...playlist, 'list': list});
    }
    if (playlistsChanged) {
      userCustomPlaylists.value = playlists;
      await addOrUpdateData<List>('user', 'customPlaylists', playlists);
    }
    _refreshPlaying(updated);
  } catch (error) {
    logger.log('Tag sync failed', error: error);
  }
}

/// The song playing, its notification, the widgets and the car follow
/// the player's current item.
void _refreshPlaying(Map<String, Map> updated) {
  try {
    final current = audioHandler.mediaItem.valueOrNull;
    if (current == null) return;
    final fresh = updated[current.extras?['ytid']?.toString() ?? current.id];
    if (fresh == null) return;
    final next = mapToMediaItem(fresh);
    audioHandler.mediaItem.add(
      MediaItem(
        id: current.id,
        title: next.title,
        artist: next.artist,
        album: next.album,
        artUri: next.artUri ?? current.artUri,
        duration: current.duration ?? next.duration,
        extras: {...?current.extras, ...?next.extras},
      ),
    );
  } catch (_) {
    // The player is not running (tests, another engine).
  }
}
