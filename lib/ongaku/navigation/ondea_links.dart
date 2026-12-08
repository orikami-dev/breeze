/*
 *     Ondéa — a music app based on Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/navigation/ondea_navigation.dart'
    show ondeaExplorePath;
import 'package:musify/ongaku/search/search_text.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// The artists of a song as written in its artist line: "A, B feat. C"
/// gives A, B and C. "&" is kept (duos such as "Simon & Garfunkel").
List<String> ondeaArtistNames(String artist) {
  final names = <String>[];
  for (final part in artist.split(
    RegExp(r',|\s+(?:feat\.?|ft\.?|featuring)\s+', caseSensitive: false),
  )) {
    final name = part.trim();
    if (name.isNotEmpty && !names.contains(name)) names.add(name);
  }
  return names;
}

/// Whether the artist and album of [metadata] can be opened: a song from
/// the catalogue, online.
bool ondeaCanOpenLinks(MediaItem metadata) =>
    metadata.extras?['isLive'] != true &&
    metadata.extras?['isLocal'] != true &&
    (metadata.artist ?? '').trim().isNotEmpty &&
    !offlineMode.value;

/// The tab the player was opened over: pages open inside it.
String _tabBase() {
  try {
    final path =
        NavigationManager.router.routeInformationProvider.value.uri.path;
    for (final base in [
      NavigationManager.searchPath,
      NavigationManager.libraryPath,
      ondeaExplorePath,
    ]) {
      if (path.startsWith(base)) return base;
    }
  } catch (_) {}
  return NavigationManager.homePath;
}

/// Closes the player (and whatever is open over it) and opens [location]
/// in the current tab.
void _openFromPlayer(BuildContext context, String location, Object? extra) {
  // Back to the shell: the player and any menu over it.
  Navigator.of(context, rootNavigator: true).popUntil((route) => route.isFirst);
  unawaited(NavigationManager.router.push(location, extra: extra));
}

/// Opens the page (discography) of [name], one of the artists of
/// [metadata]; the song's artist id is used for its main artist.
void ondeaOpenArtist(BuildContext context, MediaItem metadata, String name) {
  final names = ondeaArtistNames(metadata.artist ?? '');
  final artistId = metadata.extras?['artistId']?.toString().trim() ?? '';
  final main = names.isEmpty || names.first == name;
  final lookup = main && artistId.isNotEmpty ? artistId : name;
  if (lookup.isEmpty) return;
  final sourceSongId = metadata.extras?['ytid']?.toString().trim() ?? '';
  final videoAuthor = metadata.extras?['videoAuthor']?.toString().trim() ?? '';
  _openFromPlayer(
    context,
    '${_tabBase()}/artist/${Uri.encodeComponent(lookup)}',
    {
      'ytid': lookup,
      'title': name,
      if (main && sourceSongId.isNotEmpty) 'sourceSongId': sourceSongId,
      if (main && videoAuthor.isNotEmpty) 'videoAuthor': videoAuthor,
      'source': 'youtube-artist',
      'isArtist': true,
      'list': [],
    },
  );
}

/// The album that holds [metadata]: the albums found for its title and
/// artist, checked one by one until one lists the song. Null when none
/// does.
Future<Map?> ondeaFindAlbum(
  MediaItem metadata, {
  Future<List> Function(String query) search = _searchAlbums,
  Future<List> Function(String id) songsOf = _albumSongs,
}) async {
  final ytid = metadata.extras?['ytid']?.toString() ?? '';
  final title = foldForSearch(
    metadata.extras?['ondeaRawTitle']?.toString() ?? metadata.title,
  );
  final shownTitle = foldForSearch(metadata.title);
  final artist = ondeaArtistNames(metadata.artist ?? '').firstOrNull ?? '';
  try {
    final albums = await search('${metadata.title} $artist')
        .timeout(const Duration(seconds: 10));
    for (final album in albums.whereType<Map>().take(4)) {
      final id = album['ytid']?.toString() ?? '';
      if (id.isEmpty) continue;
      final songs = await songsOf(id).timeout(const Duration(seconds: 10));
      final holds = songs.whereType<Map>().any((song) {
        if (ytid.isNotEmpty && song['ytid']?.toString() == ytid) return true;
        final name = foldForSearch(song['title']?.toString() ?? '');
        return name.isNotEmpty && (name == title || name == shownTitle);
      });
      if (holds) return album;
    }
  } catch (e) {
    logger.log('Lumora: album of the song not found', error: e);
  }
  return null;
}

Future<List> _searchAlbums(String query) =>
    getPlaylists(query: query, type: 'album');

Future<List> _albumSongs(String id) => getSongsFromPlaylist(id);

/// Opens the album of [metadata]; [onSearching] runs while it is looked
/// for, [onNotFound] when there is none.
Future<void> ondeaOpenAlbum(
  BuildContext context,
  MediaItem metadata, {
  VoidCallback? onSearching,
  VoidCallback? onNotFound,
}) async {
  onSearching?.call();
  final album = await ondeaFindAlbum(metadata);
  if (!context.mounted) return;
  if (album == null) {
    onNotFound?.call();
    return;
  }
  final id = album['ytid'].toString();
  _openFromPlayer(
    context,
    '${_tabBase()}/album/${Uri.encodeComponent(id)}',
    Map<String, dynamic>.from(album),
  );
}
