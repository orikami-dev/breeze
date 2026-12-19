/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Playlist collaborative »: which of the listener's own
/// playlists are shared, adding to them (live, from guests on the same
/// Wi-Fi) and merging a copy that comes back as a link.
///
/// The link is Musify's own playlist link with `?collab=1` added: an older
/// Breeze or Musify opens it as an ordinary playlist. A link only carries
/// YouTube songs, so phone files and server songs are not shared.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/ensemble/collab_merge.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/playlist_sharing.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/utilities/playlist_utils.dart';

class CollabStore {
  CollabStore._();

  static const _key = 'breezeCollabPlaylists';

  /// Ids of the shared playlists (kept with the library, in `user`).
  static final ids = ValueNotifier<Set<String>>(_load());

  static Set<String> _load() {
    try {
      final raw = Hive.box('user').get(_key);
      if (raw is List) return {...raw.whereType<String>()};
    } catch (_) {}
    return {};
  }

  static void _save() {
    try {
      Hive.box('user').put(_key, ids.value.toList());
    } catch (_) {}
  }

  static bool isCollab(Object? playlistId) => ids.value.contains(playlistId);

  static void setCollab(String playlistId, bool shared) {
    final next = {...ids.value};
    shared ? next.add(playlistId) : next.remove(playlistId);
    ids.value = next;
    _save();
  }

  /// The listener's own playlists (not those in folders).
  static List<Map> ownPlaylists() => userCustomPlaylists.value
      .where((p) => p['source'] == 'user-created' && p['ytid'] is String)
      .toList();

  /// The shared ones that still exist.
  static List<Map> playlists() =>
      ownPlaylists().where((p) => isCollab(p['ytid'])).toList();

  static List<CollabSummary> summaries() => [
    for (final p in playlists().take(maxEnsembleCollabLists))
      if (isEnsembleListId(p['ytid']))
        CollabSummary(
          id: p['ytid'] as String,
          title: ensembleText(p['title'], max: 200) ?? '',
          count: p['list'] is List ? (p['list'] as List).length : 0,
        ),
  ];

  static Future<void> _store() async {
    userCustomPlaylists.value = List<Map>.from(userCustomPlaylists.value);
    await addOrUpdateData<List>(
      'user',
      'customPlaylists',
      userCustomPlaylists.value,
    );
  }

  /// Adds [song] to the shared playlist [listId]; false when it is not
  /// shared, not found, full, or already has the song.
  static bool add(String listId, EnsembleSong song) {
    if (!isCollab(listId) || !song.playable) return false;
    final playlist = playlists().where((p) => p['ytid'] == listId).firstOrNull;
    if (playlist == null) return false;
    final list = playlist['list'];
    if (list is! List || list.length >= maxCollabSongs) return false;
    if (list.any((s) => s is Map && s['ytid'] == song.id)) return false;
    list.add(song.toSongMap());
    unawaited(_store());
    return true;
  }

  /// `musify://playlist/custom/<data>?collab=1`.
  static String shareLink(Map playlist) {
    final shareable = {
      ...playlist,
      'list': [
        for (final s in (playlist['list'] as List? ?? const []))
          if (s is Map && isShareableSongId(s['ytid'])) s,
      ],
    };
    return 'musify://playlist/custom/'
        '${PlaylistSharingService.encodePlaylist(shareable)}?collab=1';
  }

  /// A link named [title] would go into a playlist shared here (the same
  /// name) instead of making a new one.
  static bool wouldMerge(String title) {
    final key = collabTitleKey(title);
    return playlists().any((p) => collabTitleKey(p['title']) == key);
  }

  /// A shared playlist link: merged into the shared playlist of the same
  /// name, or added as a new shared playlist. Returns the playlist's name
  /// and how many songs came in (-1 for a new playlist); null when the
  /// link could not be read.
  static Future<({String title, int added})?> receive(Uri uri) async {
    if (uri.pathSegments.length < 2) return null;
    final incoming = await PlaylistSharingService.decodeAndExpandPlaylist(
      uri.pathSegments[1],
    );
    if (incoming == null) return null;
    final title = incoming['title']?.toString() ?? '';
    final songs = [
      for (final s in (incoming['list'] as List? ?? const []))
        if (s is Map) s,
    ];
    final key = collabTitleKey(title);
    final match = playlists()
        .where((p) => collabTitleKey(p['title']) == key)
        .firstOrNull;
    if (match != null) {
      final merged = mergeCollabSongs([
        for (final s in (match['list'] as List? ?? const []))
          if (s is Map) s,
      ], songs);
      if (merged.added > 0) {
        match['list'] = merged.songs;
        await _store();
      }
      return (title: match['title'].toString(), added: merged.added);
    }
    final id = PlaylistUtils.generateCustomPlaylistId();
    userCustomPlaylists.value = [
      ...userCustomPlaylists.value,
      {
        ...incoming,
        'ytid': id,
        'source': 'user-created',
        'list': mergeCollabSongs(const [], songs).songs,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      },
    ];
    await addOrUpdateData<List>(
      'user',
      'customPlaylists',
      userCustomPlaylists.value,
    );
    setCollab(id, true);
    logger.log('Ensemble: shared playlist received');
    return (title: title, added: -1);
  }
}
