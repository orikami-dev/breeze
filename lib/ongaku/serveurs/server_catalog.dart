/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/sources/source_ids.dart';

/// How the app introduces itself to a server.
class ServerClientInfo {
  const ServerClientInfo({
    required this.deviceId,
    this.client = 'Breeze',
    this.device = 'Android',
    this.version = '2.1',
  });

  final String client;
  final String device;

  /// Random, made once per install, kept on the phone only.
  final String deviceId;
  final String version;
}

/// Albums sorted by name, or the newest first.
enum ServerAlbumSort { name, newest }

/// Pictures of a song, at three sizes, as Musify's song maps hold them.
class ServerArtwork {
  const ServerArtwork({this.small, this.medium, this.large});

  final String? small;
  final String? medium;
  final String? large;

  static const none = ServerArtwork();
}

/// The library of one server, the same for Jellyfin and Subsonic. Songs
/// are Musify song maps (see [serverSongMap]); everything else is typed.
/// Every call may throw a `ServerException`.
abstract class ServerCatalog {
  MusicServer get server;

  /// A light call that checks the address and the login.
  Future<void> ping();

  Future<List<ServerArtist>> artists({int offset = 0, int limit = 100});

  Future<List<ServerAlbum>> albums({
    int offset = 0,
    int limit = 100,
    ServerAlbumSort sort = ServerAlbumSort.name,
  });

  Future<List<ServerAlbum>> artistAlbums(String artistId);

  Future<List<Map<String, dynamic>>> albumSongs(String albumId);

  Future<List<ServerPlaylist>> playlists();

  Future<List<Map<String, dynamic>>> playlistSongs(String playlistId);

  Future<List<ServerGenre>> genres();

  Future<List<ServerAlbum>> genreAlbums(
    ServerGenre genre, {
    int offset = 0,
    int limit = 100,
  });

  Future<List<Map<String, dynamic>>> searchSongs(
    String query, {
    int limit = 30,
  });

  /// The song's audio, original quality when [maxKbps] is null, else
  /// transcoded by the server to at most [maxKbps] kbit/s. Holds the
  /// credentials: never logged, never stored.
  Uri streamUri(String itemId, {int? maxKbps});
}

/// Musify's song map for a song of [server] (see `source_ids.dart`).
Map<String, dynamic> serverSongMap({
  required MusicServer server,
  required String itemId,
  required String title,
  String artist = '',
  String album = '',
  int? duration,
  ServerArtwork artwork = ServerArtwork.none,
}) => {
  'ytid': ondeaSourceSongId(server.kind.sourceId, '${server.id}:$itemId'),
  'source': server.kind.sourceId,
  'title': title,
  'artist': artist,
  if (album.isNotEmpty) 'album': album,
  'image': artwork.medium ?? '',
  'lowResImage': artwork.small ?? artwork.medium ?? '',
  'highResImage': artwork.large ?? artwork.medium ?? '',
  if (duration != null && duration > 0 && duration < 24 * 3600)
    'duration': duration,
  'isLive': false,
};

/// The server id and item id of a server song's `ytid` item part
/// (`<serverId>:<itemId>`), or null.
(String, String)? splitServerItem(String item) {
  final i = item.indexOf(':');
  if (i <= 0 || i == item.length - 1) return null;
  final serverId = item.substring(0, i);
  final itemId = item.substring(i + 1);
  if (!serverIdPattern.hasMatch(serverId) || !isSafeServerItemId(itemId)) {
    return null;
  }
  return (serverId, itemId);
}
