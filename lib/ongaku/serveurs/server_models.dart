/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Personal music servers (Breeze 2.1): Jellyfin, and the servers that
/// speak the Subsonic API (Navidrome, Airsonic, Gonic...).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// The two server families. Their [sourceId] is the `<source>` part of the
/// song ids (`src:jellyfin:...`, `src:subsonic:...`).
enum ServerKind {
  jellyfin('jellyfin'),
  subsonic('subsonic');

  const ServerKind(this.sourceId);

  final String sourceId;

  static ServerKind? fromName(Object? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// A server the listener added. Holds no secret: the Jellyfin access token
/// or the Subsonic password live apart ([ServerSecret], in the box that
/// never leaves the phone), so this can go into the app's backups.
class MusicServer {
  const MusicServer({
    required this.id,
    required this.kind,
    required this.address,
    required this.username,
    this.name = '',
    this.userId,
  });

  /// Short and stable: the same server and user always give the same id,
  /// so songs liked before a reinstall play again once it is added back.
  final String id;
  final ServerKind kind;

  /// Base address without a trailing slash (`https://music.example.org`,
  /// `http://192.168.1.20:8096`, `https://example.org/jellyfin`).
  final String address;
  final String username;

  /// The name the server gives itself (Jellyfin), or empty.
  final String name;

  /// Jellyfin's user id (needed by its library calls).
  final String? userId;

  Uri get baseUri => Uri.parse(address);

  /// Plain HTTP: readable by anyone on the network path.
  bool get isPlainHttp => baseUri.isScheme('http');

  /// What the list shows: the server's own name, else its host.
  String get displayName => name.trim().isNotEmpty ? name.trim() : baseUri.host;

  MusicServer copyWith({String? name, String? userId}) => MusicServer(
    id: id,
    kind: kind,
    address: address,
    username: username,
    name: name ?? this.name,
    userId: userId ?? this.userId,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'address': address,
    'username': username,
    if (name.isNotEmpty) 'name': name,
    if (userId != null) 'userId': userId,
  };

  /// Null when [json] is not a valid server (stored data is checked too).
  static MusicServer? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ServerKind.fromName(json['kind']);
    final id = json['id'];
    final address = json['address'];
    final username = json['username'];
    if (kind == null || id is! String || !serverIdPattern.hasMatch(id)) {
      return null;
    }
    if (address is! String || address.length > 512) return null;
    final uri = Uri.tryParse(address);
    if (uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https')) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    if (username is! String || username.isEmpty || username.length > 256) {
      return null;
    }
    final name = json['name'];
    final userId = json['userId'];
    return MusicServer(
      id: id,
      kind: kind,
      address: address,
      username: username,
      name: name is String ? cleanServerText(name, max: 80) : '',
      userId: userId is String && _safeId.hasMatch(userId) ? userId : null,
    );
  }

  // No address nor user name: this may end up in a log.
  @override
  String toString() => 'MusicServer(${kind.name}, $id)';

  @override
  bool operator ==(Object other) =>
      other is MusicServer &&
      other.id == id &&
      other.kind == kind &&
      other.address == address &&
      other.username == username &&
      other.name == name &&
      other.userId == userId;

  @override
  int get hashCode => Object.hash(id, kind, address, username, name, userId);
}

/// A Jellyfin access token or a Subsonic password. Never printed.
class ServerSecret {
  const ServerSecret(this.value);

  final String value;

  @override
  String toString() => 'ServerSecret(hidden)';
}

final serverIdPattern = RegExp(r'^[0-9a-f]{12}$');

final _safeId = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

/// Ids read from a server (items, cover art): letters, digits and a few
/// marks, so they stay one path segment and one Hive key.
bool isSafeServerItemId(Object? id) => id is String && _safeId.hasMatch(id);

/// The id of [kind] at [address] for [username].
String serverIdFor(ServerKind kind, String address, String username) {
  final key = '${kind.name}|${address.toLowerCase()}|${username.toLowerCase()}';
  return sha1.convert(utf8.encode(key)).toString().substring(0, 12);
}

final _controlChars = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);

/// A name read from a server, without control or direction characters,
/// cut to [max] characters.
String cleanServerText(Object? value, {int max = 300}) {
  if (value is! String) return '';
  final text = value.replaceAll(_controlChars, '').trim();
  if (text.runes.length <= max) return text;
  return String.fromCharCodes(text.runes.take(max)).trimRight();
}

/// An album of a server.
class ServerAlbum {
  const ServerAlbum({
    required this.serverId,
    required this.id,
    required this.title,
    this.artist = '',
    this.artistId,
    this.year,
    this.image,
    this.songCount,
  });

  final String serverId;
  final String id;
  final String title;
  final String artist;
  final String? artistId;
  final int? year;
  final String? image;
  final int? songCount;
}

/// An artist of a server.
class ServerArtist {
  const ServerArtist({
    required this.serverId,
    required this.id,
    required this.name,
    this.image,
    this.albumCount,
  });

  final String serverId;
  final String id;
  final String name;
  final String? image;
  final int? albumCount;
}

/// A playlist of a server.
class ServerPlaylist {
  const ServerPlaylist({
    required this.serverId,
    required this.id,
    required this.name,
    this.image,
    this.songCount,
  });

  final String serverId;
  final String id;
  final String name;
  final String? image;
  final int? songCount;
}

/// A genre of a server. Jellyfin knows genres by id, Subsonic by name.
class ServerGenre {
  const ServerGenre({
    required this.serverId,
    required this.name,
    this.id,
    this.albumCount,
  });

  final String serverId;
  final String name;
  final String? id;
  final int? albumCount;
}
