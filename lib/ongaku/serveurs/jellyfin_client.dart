/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Jellyfin (https://api.jellyfin.org). The login sends the password once
/// to `/Users/AuthenticateByName` and keeps the access token only. Calls
/// carry `Authorization: MediaBrowser Client=..., Device=..., DeviceId=...,
/// Version=..., Token=...` (the only scheme kept from Jellyfin 12 on);
/// stream addresses carry the token as `ApiKey` (players cannot send a
/// header). Pictures need no token.
library;

import 'dart:convert';

import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';

/// The `Authorization` header value. Values are URL-encoded, so a comma or
/// a quote in a device name cannot break it.
String jellyfinAuthHeader(ServerClientInfo info, {String? token}) {
  String q(String value) => '"${Uri.encodeComponent(value)}"';
  final parts = [
    'Client=${q(info.client)}',
    'Device=${q(info.device)}',
    'DeviceId=${q(info.deviceId)}',
    'Version=${q(info.version)}',
    if (token != null && token.isNotEmpty) 'Token=${q(token)}',
  ];
  return 'MediaBrowser ${parts.join(', ')}';
}

/// [base] with [path] appended to its own path.
Uri serverPath(Uri base, List<String> path, [Map<String, String>? query]) =>
    Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      pathSegments: [...base.pathSegments.where((s) => s.isNotEmpty), ...path],
      queryParameters: query == null || query.isEmpty ? null : query,
    );

/// What `/System/Info/Public` says, or null when it is not Jellyfin.
({String name, String version})? parseJellyfinPublicInfo(Object? json) {
  if (json is! Map) return null;
  final product = field<String>(json, 'ProductName') ?? '';
  final version = field<String>(json, 'Version');
  final id = field<String>(json, 'Id');
  final looksLikeJellyfin =
      product.toLowerCase().contains('jellyfin') ||
      (version != null && id != null && json.containsKey('ServerName'));
  if (!looksLikeJellyfin) return null;
  return (
    name: cleanServerText(field<String>(json, 'ServerName'), max: 80),
    version: cleanServerText(version, max: 32),
  );
}

/// The access token and user id of a login answer.
({String token, String userId})? parseJellyfinLogin(Object? json) {
  final token = field<String>(json, 'AccessToken');
  final userId = field<String>(field<Map>(json, 'User'), 'Id');
  if (token == null ||
      token.isEmpty ||
      token.length > 512 ||
      !isSafeServerItemId(userId)) {
    return null;
  }
  return (token: token, userId: userId!);
}

/// Logs in; returns the token and user id. The password is not kept.
Future<({String token, String userId, String name})> jellyfinLogin(
  ServerHttp http,
  ServerClientInfo info,
  Uri base, {
  required String username,
  required String password,
}) async {
  final infoResponse = await http.get(
    serverPath(base, ['System', 'Info', 'Public']),
  );
  final public = infoResponse.statusCode == 200
      ? parseJellyfinPublicInfo(infoResponse.json)
      : null;
  if (public == null) throw const ServerException(ServerFailure.notServer);

  final response = await http.post(
    serverPath(base, ['Users', 'AuthenticateByName']),
    headers: {'Authorization': jellyfinAuthHeader(info)},
    body: jsonEncode({'Username': username, 'Pw': password}),
  );
  if (response.statusCode == 401 || response.statusCode == 403) {
    throw const ServerException(ServerFailure.wrongPassword);
  }
  if (response.statusCode != 200) {
    throw ServerException(
      response.statusCode >= 500
          ? ServerFailure.unreachable
          : ServerFailure.wrongPassword,
    );
  }
  final login = parseJellyfinLogin(response.json);
  if (login == null) throw const ServerException(ServerFailure.notServer);
  return (token: login.token, userId: login.userId, name: public.name);
}

/// Ends the session of [token] (the server forgets it). Best effort.
Future<void> jellyfinLogout(
  ServerHttp http,
  ServerClientInfo info,
  Uri base,
  String token,
) async {
  try {
    await http.post(
      serverPath(base, ['Sessions', 'Logout']),
      headers: {'Authorization': jellyfinAuthHeader(info, token: token)},
    );
  } catch (_) {}
}

/// Picture of a Jellyfin item, square, [size] pixels.
String jellyfinImageUrl(Uri base, String itemId, String? tag, int size) =>
    serverPath(
      base,
      ['Items', itemId, 'Images', 'Primary'],
      {
        'fillWidth': '$size',
        'fillHeight': '$size',
        'quality': '90',
        if (tag != null && tag.isNotEmpty) 'tag': tag,
      },
    ).toString();

/// Containers ExoPlayer plays as they are.
const _directContainers =
    'flac,mp3,m4a|aac,mp4|aac,aac,ogg|vorbis,ogg|opus,oga|vorbis,opus,'
    'webm|opus,wav';

/// The universal audio address: the file as it is when the player can read
/// it (FLAC included), else a lossless FLAC copy; with [maxKbps], MP3 at
/// that rate when the file is larger.
Uri jellyfinStreamUri(
  Uri base,
  String itemId, {
  required String token,
  required String userId,
  required String deviceId,
  int? maxKbps,
}) {
  final limited = maxKbps != null && maxKbps > 0;
  return serverPath(
    base,
    ['Audio', itemId, 'universal'],
    {
      'UserId': userId,
      'DeviceId': deviceId,
      'ApiKey': token,
      'Container': _directContainers,
      'TranscodingProtocol': 'http',
      if (limited) ...{
        'MaxStreamingBitrate': '${maxKbps * 1000}',
        'AudioBitRate': '${maxKbps * 1000}',
        'AudioCodec': 'mp3',
        'TranscodingContainer': 'mp3',
      } else ...{
        'MaxStreamingBitrate': '999999999',
        'AudioCodec': 'flac',
        'TranscodingContainer': 'flac',
      },
    },
  );
}

/// The items of a Jellyfin list answer (`{"Items": [...]}`), maps only,
/// at most [max].
List<Map> jellyfinItems(Object? json, {int max = 5000}) {
  final items = field<List>(json, 'Items') ?? (json is List ? json : null);
  if (items == null) return const [];
  return items.whereType<Map>().take(max).toList();
}

String? _primaryTag(Map item) {
  final tag = field<String>(field<Map>(item, 'ImageTags'), 'Primary');
  return tag != null && isSafeServerItemId(tag) ? tag : null;
}

ServerArtwork _artwork(Uri base, Map item) {
  String? id;
  String? tag;
  final own = _primaryTag(item);
  if (own != null) {
    id = field<String>(item, 'Id');
    tag = own;
  } else {
    final albumTag = field<String>(item, 'AlbumPrimaryImageTag');
    final albumId = field<String>(item, 'AlbumId');
    if (albumTag != null &&
        isSafeServerItemId(albumTag) &&
        isSafeServerItemId(albumId)) {
      id = albumId;
      tag = albumTag;
    }
  }
  if (id == null || !isSafeServerItemId(id)) return ServerArtwork.none;
  return ServerArtwork(
    small: jellyfinImageUrl(base, id, tag, 160),
    medium: jellyfinImageUrl(base, id, tag, 500),
    large: jellyfinImageUrl(base, id, tag, 1000),
  );
}

/// A song map from a Jellyfin `Audio` item, or null.
Map<String, dynamic>? jellyfinSong(MusicServer server, Map item) {
  final id = field<String>(item, 'Id');
  if (!isSafeServerItemId(id)) return null;
  final type = field<String>(item, 'Type');
  if (type != null && type != 'Audio') return null;
  final title = cleanServerText(field<String>(item, 'Name'));
  if (title.isEmpty) return null;
  final artists = (field<List>(item, 'Artists') ?? const [])
      .whereType<String>()
      .map((a) => cleanServerText(a, max: 120))
      .where((a) => a.isNotEmpty)
      .take(6)
      .toList();
  final artist = artists.isNotEmpty
      ? artists.join(', ')
      : cleanServerText(field<String>(item, 'AlbumArtist'));
  final ticks = intField(item, 'RunTimeTicks');
  return serverSongMap(
    server: server,
    itemId: id!,
    title: title,
    artist: artist,
    album: cleanServerText(field<String>(item, 'Album')),
    duration: ticks == null ? null : ticks ~/ 10000000,
    artwork: _artwork(server.baseUri, item),
  );
}

ServerAlbum? jellyfinAlbum(MusicServer server, Map item) {
  final id = field<String>(item, 'Id');
  if (!isSafeServerItemId(id)) return null;
  final title = cleanServerText(field<String>(item, 'Name'));
  if (title.isEmpty) return null;
  final artistItems = field<List>(item, 'AlbumArtists') ?? const [];
  final artistId = artistItems.whereType<Map>().map(
    (a) => field<String>(a, 'Id'),
  );
  final firstArtistId = artistId.isEmpty ? null : artistId.first;
  final tag = _primaryTag(item);
  return ServerAlbum(
    serverId: server.id,
    id: id!,
    title: title,
    artist: cleanServerText(field<String>(item, 'AlbumArtist')),
    artistId: isSafeServerItemId(firstArtistId) ? firstArtistId : null,
    year: intField(item, 'ProductionYear'),
    image: tag == null ? null : jellyfinImageUrl(server.baseUri, id, tag, 500),
    songCount: intField(item, 'ChildCount') ?? intField(item, 'SongCount'),
  );
}

ServerArtist? jellyfinArtist(MusicServer server, Map item) {
  final id = field<String>(item, 'Id');
  if (!isSafeServerItemId(id)) return null;
  final name = cleanServerText(field<String>(item, 'Name'));
  if (name.isEmpty) return null;
  final tag = _primaryTag(item);
  return ServerArtist(
    serverId: server.id,
    id: id!,
    name: name,
    image: tag == null ? null : jellyfinImageUrl(server.baseUri, id, tag, 400),
    albumCount: intField(item, 'AlbumCount'),
  );
}

ServerPlaylist? jellyfinPlaylist(MusicServer server, Map item) {
  final id = field<String>(item, 'Id');
  if (!isSafeServerItemId(id)) return null;
  final name = cleanServerText(field<String>(item, 'Name'));
  if (name.isEmpty) return null;
  final tag = _primaryTag(item);
  return ServerPlaylist(
    serverId: server.id,
    id: id!,
    name: name,
    image: tag == null ? null : jellyfinImageUrl(server.baseUri, id, tag, 500),
    songCount: intField(item, 'ChildCount'),
  );
}

ServerGenre? jellyfinGenre(MusicServer server, Map item) {
  final id = field<String>(item, 'Id');
  final name = cleanServerText(field<String>(item, 'Name'), max: 80);
  if (!isSafeServerItemId(id) || name.isEmpty) return null;
  return ServerGenre(
    serverId: server.id,
    id: id,
    name: name,
    albumCount: intField(item, 'AlbumCount'),
  );
}

class JellyfinCatalog implements ServerCatalog {
  JellyfinCatalog({
    required this.server,
    required String token,
    required this.http,
    required this.info,
  }) : _token = token; // ignore: prefer_initializing_formals

  @override
  final MusicServer server;
  final String _token;
  final ServerHttp http;
  final ServerClientInfo info;

  String get _userId => server.userId ?? '';

  Map<String, String> get _headers => {
    'Authorization': jellyfinAuthHeader(info, token: _token),
  };

  Future<Object?> _get(List<String> path, Map<String, String> query) async {
    final response = await http.get(
      serverPath(server.baseUri, path, query),
      headers: _headers,
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const ServerException(ServerFailure.wrongPassword);
    }
    if (response.statusCode != 200) {
      throw const ServerException(ServerFailure.unreachable);
    }
    final json = response.json;
    if (json == null) throw const ServerException(ServerFailure.notServer);
    return json;
  }

  Map<String, String> _list(int offset, int limit) => {
    'StartIndex': '${offset.clamp(0, 1000000)}',
    'Limit': '${limit.clamp(1, 500)}',
    'Recursive': 'true',
    'EnableImageTypes': 'Primary',
    'ImageTypeLimit': '1',
    if (_userId.isNotEmpty) 'userId': _userId,
  };

  List<T> _map<T>(Object? json, T? Function(MusicServer, Map) parse) => [
    for (final item in jellyfinItems(json)) ?parse(server, item),
  ];

  List<Map<String, dynamic>> _songs(Object? json) => _map(json, jellyfinSong);

  @override
  Future<void> ping() async {
    await _get(['System', 'Info'], const {});
  }

  @override
  Future<List<ServerArtist>> artists({int offset = 0, int limit = 100}) async =>
      _map(
        await _get(
          ['Artists', 'AlbumArtists'],
          {
            ..._list(offset, limit),
            'SortBy': 'SortName',
            'SortOrder': 'Ascending',
          },
        ),
        jellyfinArtist,
      );

  @override
  Future<List<ServerAlbum>> albums({
    int offset = 0,
    int limit = 100,
    ServerAlbumSort sort = ServerAlbumSort.name,
  }) async => _map(
    await _get(
      ['Items'],
      {
        ..._list(offset, limit),
        'IncludeItemTypes': 'MusicAlbum',
        'SortBy': sort == ServerAlbumSort.name ? 'SortName' : 'DateCreated',
        'SortOrder': sort == ServerAlbumSort.name ? 'Ascending' : 'Descending',
      },
    ),
    jellyfinAlbum,
  );

  @override
  Future<List<ServerAlbum>> artistAlbums(String artistId) async => _map(
    await _get(
      ['Items'],
      {
        ..._list(0, 200),
        'IncludeItemTypes': 'MusicAlbum',
        'AlbumArtistIds': artistId,
        'SortBy': 'ProductionYear,SortName',
        'SortOrder': 'Descending',
      },
    ),
    jellyfinAlbum,
  );

  @override
  Future<List<Map<String, dynamic>>> albumSongs(String albumId) async => _songs(
    await _get(
      ['Items'],
      {
        ..._list(0, 500),
        'ParentId': albumId,
        'IncludeItemTypes': 'Audio',
        'SortBy': 'ParentIndexNumber,IndexNumber,SortName',
      },
    ),
  );

  @override
  Future<List<ServerPlaylist>> playlists() async => _map(
    await _get(
      ['Items'],
      {
        ..._list(0, 300),
        'IncludeItemTypes': 'Playlist',
        'MediaTypes': 'Audio',
        'SortBy': 'SortName',
      },
    ),
    jellyfinPlaylist,
  );

  @override
  Future<List<Map<String, dynamic>>> playlistSongs(String playlistId) async =>
      _songs(
        await _get(
          ['Playlists', playlistId, 'Items'],
          {
            if (_userId.isNotEmpty) 'userId': _userId,
            'Limit': '1000',
            'EnableImageTypes': 'Primary',
            'ImageTypeLimit': '1',
          },
        ),
      );

  @override
  Future<List<ServerGenre>> genres() async => _map(
    await _get(['MusicGenres'], {..._list(0, 300), 'SortBy': 'SortName'}),
    jellyfinGenre,
  );

  @override
  Future<List<ServerAlbum>> genreAlbums(
    ServerGenre genre, {
    int offset = 0,
    int limit = 100,
  }) async {
    final id = genre.id;
    if (id == null) return const [];
    return _map(
      await _get(
        ['Items'],
        {
          ..._list(offset, limit),
          'IncludeItemTypes': 'MusicAlbum',
          'GenreIds': id,
          'SortBy': 'SortName',
        },
      ),
      jellyfinAlbum,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> searchSongs(
    String query, {
    int limit = 30,
  }) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    return _songs(
      await _get(
        ['Items'],
        {
          ..._list(0, limit),
          'searchTerm': text.length > 200 ? text.substring(0, 200) : text,
          'IncludeItemTypes': 'Audio',
        },
      ),
    );
  }

  @override
  Uri streamUri(String itemId, {int? maxKbps}) => jellyfinStreamUri(
    server.baseUri,
    itemId,
    token: _token,
    userId: _userId,
    deviceId: info.deviceId,
    maxKbps: maxKbps,
  );
}
