/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Covers of Subsonic servers, served on 127.0.0.1.
///
/// Subsonic's `getCoverArt` needs the login in its address. A song's
/// picture address is stored with it (liked songs, playlists, the app's
/// backups) and handed to the media session (other apps read it), so it
/// must not hold a token. Songs keep
/// `http://127.0.0.1:41397/art/<key>/<server>/<cover>/<size>` instead, and
/// this small server, bound to the loopback interface only, fetches the
/// cover with fresh credentials. It answers covers only, for the servers
/// added, behind a random key: other apps on the phone can ask for nothing
/// else. It only runs while a Subsonic server is set up.
library;

import 'dart:async';
import 'dart:io';

import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/serveurs/subsonic_client.dart';

/// What a request path asks for, or null when it is not a valid cover
/// request for [artKey].
({String serverId, String coverId, int size})? parseArtPath(
  String path,
  String artKey,
) {
  final parts = path.split('/');
  // '', 'art', key, server, cover, size
  if (parts.length != 6 || parts[0].isNotEmpty || parts[1] != 'art') {
    return null;
  }
  if (!_sameText(parts[2], artKey)) return null;
  final serverId = parts[3];
  final coverId = Uri.decodeComponent(parts[4]);
  final size = int.tryParse(parts[5]);
  if (!serverIdPattern.hasMatch(serverId) || !isSafeServerItemId(coverId)) {
    return null;
  }
  if (size == null || size < 32 || size > 1500) return null;
  return (serverId: serverId, coverId: coverId, size: size);
}

/// Compares in constant time (the key is a secret of sorts).
bool _sameText(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

class ServerArtProxy {
  ServerArtProxy(this.store);

  static ServerArtProxy? _instance;

  /// Starts the proxy for [store] once (nothing happens without a Subsonic
  /// server; call again after one is added).
  static Future<void> ensureStarted(ServerStore store) async {
    store.load();
    if (!store.servers.value.any((s) => s.kind == ServerKind.subsonic)) {
      return;
    }
    final proxy = _instance ??= ServerArtProxy(store);
    await proxy.start();
  }

  final ServerStore store;
  HttpServer? _server;
  Future<void>? _starting;

  Future<void> start() => _starting ??= _bind();

  Future<void> _bind() async {
    try {
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        serverArtPort,
      );
      _server = server;
      server.listen(
        (request) => unawaited(_handle(request)),
        onError: (Object _) {},
      );
    } catch (_) {
      // Port taken: covers of Subsonic servers stay blank, nothing else.
      _starting = null;
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final target = parseArtPath(request.uri.path, store.artKey);
      final server = target == null ? null : store.byId(target.serverId);
      final catalog = server == null ? null : store.catalogFor(server);
      if (target == null || catalog is! SubsonicCatalog) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      final answer = await store.newHttp().get(
        catalog.coverUri(target.coverId, target.size),
        accept: 'image/*',
      );
      final type = answer.contentType.toLowerCase();
      if (answer.statusCode != 200 || !type.startsWith('image/')) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      response
        ..statusCode = HttpStatus.ok
        ..headers.set(HttpHeaders.contentTypeHeader, type)
        ..headers.set(HttpHeaders.cacheControlHeader, 'max-age=604800');
      if (request.method == 'GET') response.add(answer.bytes);
    } catch (_) {
      try {
        response.statusCode = HttpStatus.notFound;
      } catch (_) {}
    } finally {
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    _starting = null;
  }
}
