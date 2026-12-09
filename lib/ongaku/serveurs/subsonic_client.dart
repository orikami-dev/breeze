/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Subsonic API (subsonic.org/pages/api.jsp, opensubsonic.github.io):
/// Navidrome, Airsonic, Gonic... Token login: every call carries
/// `u`, `t = md5(password + salt)`, a fresh salt `s`, `v` and `c=Breeze`,
/// and asks for JSON. The password is never sent itself; it has to be kept
/// to make each token. API version 1.13.0: the first with tokens, so
/// older servers (Airsonic speaks 1.15) accept it too.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:musify/ongaku/serveurs/jellyfin_client.dart' show serverPath;
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';

const subsonicApiVersion = '1.13.0';
const subsonicClientName = 'Breeze';

final _random = Random.secure();

/// A random salt of 12 hexadecimal characters.
String subsonicSalt() =>
    List.generate(12, (_) => _random.nextInt(16).toRadixString(16)).join();

/// `md5(password + salt)` in lower-case hexadecimal (UTF-8).
String subsonicToken(String password, String salt) =>
    md5.convert(utf8.encode(password + salt)).toString();

/// The login parameters of one call. A new salt each time unless [salt].
Map<String, String> subsonicAuthParams(
  String username,
  String password, {
  String? salt,
}) {
  final s = salt ?? subsonicSalt();
  return {
    'u': username,
    't': subsonicToken(password, s),
    's': s,
    'v': subsonicApiVersion,
    'c': subsonicClientName,
    'f': 'json',
  };
}

/// `<base>/rest/<method>.view?...`.
Uri subsonicUri(Uri base, String method, Map<String, String> params) =>
    serverPath(base, ['rest', '$method.view'], params);

/// The `subsonic-response` object of an answer, or null when the answer
/// is not Subsonic.
Map? subsonicEnvelope(Object? json) {
  final envelope = field<Map>(json, 'subsonic-response');
  if (envelope == null || field<String>(envelope, 'status') == null) {
    return null;
  }
  return envelope;
}

/// [failed]'s error as a [ServerFailure]: 40 wrong credentials, 41 token
/// login refused (LDAP users), 50 not allowed; older or newer protocol and
/// unknown codes count as "not a server it can use".
ServerFailure subsonicFailure(Map failed) {
  final code = intField(field<Map>(failed, 'error'), 'code');
  return switch (code) {
    40 || 44 || 50 => ServerFailure.wrongPassword,
    41 || 42 || 43 => ServerFailure.tokenRefused,
    _ => ServerFailure.notServer,
  };
}

/// The answer's object, or throws the matching [ServerException].
Map parseSubsonic(ServerResponse response) {
  if (response.statusCode == 401 || response.statusCode == 403) {
    throw const ServerException(ServerFailure.wrongPassword);
  }
  if (response.statusCode >= 500) {
    throw const ServerException(ServerFailure.unreachable);
  }
  final envelope = subsonicEnvelope(response.json);
  if (envelope == null) throw const ServerException(ServerFailure.notServer);
  if (envelope['status'] != 'ok') {
    throw ServerException(subsonicFailure(envelope));
  }
  return envelope;
}

/// Lists in Subsonic JSON: an array, or a lone object for one element on
/// some servers.
List<Map> subsonicList(Object? value, {int max = 20000}) {
  if (value is Map) return [value];
  if (value is List) return value.whereType<Map>().take(max).toList();
  return const [];
}

/// Builds the address of a cover; the art proxy serves them, so no
/// credential ends up in a stored song.
typedef SubsonicCoverUrl = String? Function(String coverId, int size);

ServerArtwork _artwork(SubsonicCoverUrl cover, Object? id) {
  if (!isSafeServerItemId(id)) return ServerArtwork.none;
  final coverId = id! as String;
  return ServerArtwork(
    small: cover(coverId, 160),
    medium: cover(coverId, 500),
    large: cover(coverId, 1000),
  );
}

Map<String, dynamic>? subsonicSong(
  MusicServer server,
  Map item,
  SubsonicCoverUrl cover,
) {
  final id = field<String>(item, 'id');
  if (!isSafeServerItemId(id)) return null;
  if (item['isDir'] == true || item['isVideo'] == true) return null;
  final title = cleanServerText(field<String>(item, 'title'));
  if (title.isEmpty) return null;
  return serverSongMap(
    server: server,
    itemId: id!,
    title: title,
    artist: cleanServerText(
      field<String>(item, 'displayArtist') ?? field<String>(item, 'artist'),
    ),
    album: cleanServerText(field<String>(item, 'album')),
    duration: intField(item, 'duration'),
    artwork: _artwork(cover, item['coverArt']),
  );
}

ServerAlbum? subsonicAlbum(
  MusicServer server,
  Map item,
  SubsonicCoverUrl cover,
) {
  final id = field<String>(item, 'id');
  if (!isSafeServerItemId(id)) return null;
  final title = cleanServerText(
    field<String>(item, 'name') ?? field<String>(item, 'title'),
  );
  if (title.isEmpty) return null;
  final artistId = field<String>(item, 'artistId');
  final coverId = item['coverArt'];
  return ServerAlbum(
    serverId: server.id,
    id: id!,
    title: title,
    artist: cleanServerText(
      field<String>(item, 'displayArtist') ?? field<String>(item, 'artist'),
    ),
    artistId: isSafeServerItemId(artistId) ? artistId : null,
    year: intField(item, 'year'),
    image: isSafeServerItemId(coverId) ? cover(coverId! as String, 500) : null,
    songCount: intField(item, 'songCount'),
  );
}

ServerArtist? subsonicArtist(
  MusicServer server,
  Map item,
  SubsonicCoverUrl cover,
) {
  final id = field<String>(item, 'id');
  if (!isSafeServerItemId(id)) return null;
  final name = cleanServerText(field<String>(item, 'name'));
  if (name.isEmpty) return null;
  final coverId = item['coverArt'];
  return ServerArtist(
    serverId: server.id,
    id: id!,
    name: name,
    image: isSafeServerItemId(coverId) ? cover(coverId! as String, 400) : null,
    albumCount: intField(item, 'albumCount'),
  );
}

ServerPlaylist? subsonicPlaylist(
  MusicServer server,
  Map item,
  SubsonicCoverUrl cover,
) {
  final id = field<String>(item, 'id');
  if (!isSafeServerItemId(id)) return null;
  final name = cleanServerText(field<String>(item, 'name'));
  if (name.isEmpty) return null;
  final coverId = item['coverArt'];
  return ServerPlaylist(
    serverId: server.id,
    id: id!,
    name: name,
    image: isSafeServerItemId(coverId) ? cover(coverId! as String, 500) : null,
    songCount: intField(item, 'songCount'),
  );
}

ServerGenre? subsonicGenre(MusicServer server, Map item) {
  final name = cleanServerText(field<String>(item, 'value'), max: 80);
  if (name.isEmpty) return null;
  return ServerGenre(
    serverId: server.id,
    name: name,
    albumCount: intField(item, 'albumCount'),
  );
}

/// Whether [response] (of a `ping` without credentials) comes from a
/// Subsonic server: it answers with a `subsonic-response`, even an error.
bool looksLikeSubsonic(ServerResponse response) =>
    subsonicEnvelope(response.json) != null;

class SubsonicCatalog implements ServerCatalog {
  SubsonicCatalog({
    required this.server,
    required String password,
    required this.http,
    required this.cover,
  }) : _password = password; // ignore: prefer_initializing_formals

  @override
  final MusicServer server;
  final String _password;
  final ServerHttp http;
  final SubsonicCoverUrl cover;

  List<ServerArtist>? _allArtists;

  Map<String, String> _auth() => subsonicAuthParams(server.username, _password);

  Future<Map> _call(String method, [Map<String, String>? params]) async {
    final response = await http.get(
      subsonicUri(server.baseUri, method, {..._auth(), ...?params}),
    );
    return parseSubsonic(response);
  }

  List<T> _map<T>(
    Iterable<Map> items,
    T? Function(MusicServer, Map, SubsonicCoverUrl) parse,
  ) => [for (final item in items) ?parse(server, item, cover)];

  List<Map<String, dynamic>> _songs(Object? list) =>
      _map(subsonicList(list), subsonicSong);

  @override
  Future<void> ping() async {
    await _call('ping');
  }

  @override
  Future<List<ServerArtist>> artists({int offset = 0, int limit = 100}) async {
    var all = _allArtists;
    if (all == null) {
      final body = await _call('getArtists');
      final indexes = subsonicList(field<Map>(body, 'artists')?['index']);
      all = [
        for (final index in indexes)
          ..._map(subsonicList(index['artist']), subsonicArtist),
      ];
      _allArtists = all;
    }
    if (offset >= all.length) return const [];
    return all.sublist(offset, min(all.length, offset + limit));
  }

  @override
  Future<List<ServerAlbum>> albums({
    int offset = 0,
    int limit = 100,
    ServerAlbumSort sort = ServerAlbumSort.name,
  }) async {
    final body = await _call('getAlbumList2', {
      'type': sort == ServerAlbumSort.name ? 'alphabeticalByName' : 'newest',
      'size': '${limit.clamp(1, 500)}',
      'offset': '${offset.clamp(0, 1000000)}',
    });
    return _map(
      subsonicList(field<Map>(body, 'albumList2')?['album']),
      subsonicAlbum,
    );
  }

  @override
  Future<List<ServerAlbum>> artistAlbums(String artistId) async {
    final body = await _call('getArtist', {'id': artistId});
    return _map(
      subsonicList(field<Map>(body, 'artist')?['album']),
      subsonicAlbum,
    )..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
  }

  @override
  Future<List<Map<String, dynamic>>> albumSongs(String albumId) async {
    final body = await _call('getAlbum', {'id': albumId});
    return _songs(field<Map>(body, 'album')?['song']);
  }

  @override
  Future<List<ServerPlaylist>> playlists() async {
    final body = await _call('getPlaylists');
    return _map(
      subsonicList(field<Map>(body, 'playlists')?['playlist']),
      subsonicPlaylist,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> playlistSongs(String playlistId) async {
    final body = await _call('getPlaylist', {'id': playlistId});
    return _songs(field<Map>(body, 'playlist')?['entry']);
  }

  @override
  Future<List<ServerGenre>> genres() async {
    final body = await _call('getGenres');
    final genres = [
      for (final g in subsonicList(field<Map>(body, 'genres')?['genre']))
        ?subsonicGenre(server, g),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return genres;
  }

  @override
  Future<List<ServerAlbum>> genreAlbums(
    ServerGenre genre, {
    int offset = 0,
    int limit = 100,
  }) async {
    final body = await _call('getAlbumList2', {
      'type': 'byGenre',
      'genre': genre.name,
      'size': '${limit.clamp(1, 500)}',
      'offset': '${offset.clamp(0, 1000000)}',
    });
    return _map(
      subsonicList(field<Map>(body, 'albumList2')?['album']),
      subsonicAlbum,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> searchSongs(
    String query, {
    int limit = 30,
  }) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final body = await _call('search3', {
      'query': text.length > 200 ? text.substring(0, 200) : text,
      'songCount': '${limit.clamp(1, 100)}',
      'artistCount': '0',
      'albumCount': '0',
    });
    return _songs(field<Map>(body, 'searchResult3')?['song']);
  }

  /// Original file (`format=raw`) or transcoded to [maxKbps].
  @override
  Uri streamUri(String itemId, {int? maxKbps}) =>
      subsonicUri(server.baseUri, 'stream', {
        ..._auth(),
        'id': itemId,
        if (maxKbps != null && maxKbps > 0)
          'maxBitRate': '$maxKbps'
        else
          'format': 'raw',
      });

  /// The cover [coverId] at [size] pixels, with fresh credentials (for
  /// the art proxy only).
  Uri coverUri(String coverId, int size) => subsonicUri(
    server.baseUri,
    'getCoverArt',
    {..._auth(), 'id': coverId, 'size': '${size.clamp(32, 1500)}'},
  );
}
