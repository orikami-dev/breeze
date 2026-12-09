/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// The servers the listener added, and their secrets.
///
/// * The list (type, address, user name, server name) is in the `settings`
///   box: it follows the app's backups, so after a restore the servers are
///   there and only ask for the password again.
/// * The secrets (Jellyfin access token, Subsonic password) are in the
///   `userNoBackup` box, like Local Sync's pairing keys: inside the app's
///   private storage, left out of Android's cloud backup and device
///   transfer (`backup_rules.xml`, `data_extraction_rules.xml`) and of the
///   app's own backup export (`backup_service.dart` only saves `user` and
///   `settings`). A Keystore-backed plugin (flutter_secure_storage) would
///   add a native dependency for little gain here: a Subsonic password has
///   to be read back in clear for every token anyway, and Android already
///   keeps app storage away from other apps.
library;

import 'dart:async';
import 'dart:math';

import 'package:hive_ce/hive_ce.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/serveurs/jellyfin_client.dart';
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/subsonic_client.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// Whether a server can be used now.
enum ServerStatus { unknown, checking, online, unreachable, needsLogin }

const _listKey = 'breezeServers';
const _artKeyKey = 'breezeServerArtKey';
const _deviceIdKey = 'breezeServerDeviceId';
const _secretPrefix = 'breezeServerSecret_';
const _maxServers = 12;

/// Port of the cover proxy on 127.0.0.1 (see `server_art_proxy.dart`).
/// Fixed, because the addresses end up in liked songs and playlists.
const serverArtPort = 41397;

final _random = Random.secure();

String _randomHex(int length) =>
    List.generate(length, (_) => _random.nextInt(16).toRadixString(16)).join();

class ServerStore {
  ServerStore({
    ServerHttp Function()? http,
    this.settingsBox = 'settings',
    this.secretsBox = 'userNoBackup',
    bool Function()? offline,
    this.clientVersion = '2.1',
  }) : _http = http ?? ServerHttp.new,
       _offline = offline ?? (() => offlineMode.value);

  static ServerStore instance = ServerStore();

  final ServerHttp Function() _http;
  final String settingsBox;
  final String secretsBox;
  final bool Function() _offline;
  final String clientVersion;

  final servers = ValueNotifier<List<MusicServer>>(const []);
  final statuses = ValueNotifier<Map<String, ServerStatus>>(const {});
  final Map<String, ServerCatalog> _catalogs = {};
  bool _loaded = false;

  Box? _box(String name) => Hive.isBoxOpen(name) ? Hive.box(name) : null;

  /// Reads the stored list (once; again with [force], after a restore).
  void load({bool force = false}) {
    if (_loaded && !force) return;
    final box = _box(settingsBox);
    // Not open yet (very early at start): read it on the next call.
    if (box == null) return;
    _loaded = true;
    final raw = box.get(_listKey);
    final list = <MusicServer>[];
    if (raw is List) {
      for (final entry in raw.take(_maxServers)) {
        final server = MusicServer.fromJson(entry);
        if (server != null && list.every((s) => s.id != server.id)) {
          list.add(server);
        }
      }
    }
    _catalogs.clear();
    servers.value = List.unmodifiable(list);
  }

  bool get hasServers {
    load();
    return servers.value.isNotEmpty;
  }

  MusicServer? byId(String id) {
    load();
    for (final server in servers.value) {
      if (server.id == id) return server;
    }
    return null;
  }

  ServerStatus statusOf(String id) =>
      statuses.value[id] ?? ServerStatus.unknown;

  void _setStatus(String id, ServerStatus status) {
    if (statuses.value[id] == status) return;
    statuses.value = {...statuses.value, id: status};
  }

  /// This install's id for Jellyfin (its dashboard lists devices). Kept
  /// on the phone only: a restored copy on another phone gets its own.
  String get deviceId {
    final box = _box(secretsBox);
    final stored = box?.get(_deviceIdKey);
    if (stored is String && RegExp(r'^[0-9a-f]{32}$').hasMatch(stored)) {
      return stored;
    }
    final id = _randomHex(32);
    box?.put(_deviceIdKey, id);
    return id;
  }

  /// Part of every cover address: other apps cannot guess them.
  String get artKey {
    final box = _box(settingsBox);
    final stored = box?.get(_artKeyKey);
    if (stored is String && RegExp(r'^[0-9a-f]{24}$').hasMatch(stored)) {
      return stored;
    }
    final key = _randomHex(24);
    box?.put(_artKeyKey, key);
    return key;
  }

  /// A client for server calls (the art proxy's too).
  ServerHttp newHttp() => _http();

  ServerClientInfo get clientInfo =>
      ServerClientInfo(deviceId: deviceId, version: clientVersion);

  /// The address the art proxy serves cover [coverId] of [serverId] at.
  String coverUrl(String serverId, String coverId, int size) =>
      'http://127.0.0.1:$serverArtPort/art/$artKey/$serverId/'
      '${Uri.encodeComponent(coverId)}/$size';

  ServerSecret? secretOf(String id) {
    final value = _box(secretsBox)?.get('$_secretPrefix$id');
    return value is String && value.isNotEmpty ? ServerSecret(value) : null;
  }

  /// The library of [server], or null without a login.
  ServerCatalog? catalogFor(MusicServer server) {
    final cached = _catalogs[server.id];
    if (cached != null && cached.server == server) return cached;
    final secret = secretOf(server.id);
    if (secret == null) return null;
    final catalog = switch (server.kind) {
      ServerKind.jellyfin => JellyfinCatalog(
        server: server,
        token: secret.value,
        http: _http(),
        info: clientInfo,
      ),
      ServerKind.subsonic => SubsonicCatalog(
        server: server,
        password: secret.value,
        http: _http(),
        cover: (coverId, size) => coverUrl(server.id, coverId, size),
      ),
    };
    _catalogs[server.id] = catalog;
    return catalog;
  }

  /// Which kind of server answers at [base], or throws.
  Future<ServerKind> detect(Uri base) async {
    final http = _http();
    Future<(ServerKind?, ServerFailure?)> probe(
      ServerKind kind,
      Uri uri,
      bool Function(ServerResponse) matches,
    ) async {
      try {
        final response = await http.get(uri);
        return (matches(response) ? kind : null, ServerFailure.notServer);
      } on ServerException catch (e) {
        return (null, e.failure);
      } catch (_) {
        return (null, ServerFailure.unreachable);
      }
    }

    final results = await Future.wait([
      probe(
        ServerKind.jellyfin,
        serverPath(base, ['System', 'Info', 'Public']),
        (r) => r.statusCode == 200 && parseJellyfinPublicInfo(r.json) != null,
      ),
      probe(
        ServerKind.subsonic,
        subsonicUri(base, 'ping', {
          'v': subsonicApiVersion,
          'c': subsonicClientName,
          'f': 'json',
        }),
        looksLikeSubsonic,
      ),
    ]);
    for (final (kind, _) in results) {
      if (kind != null) return kind;
    }
    // The most useful reason: a certificate or an insecure address before
    // "no answer", and that before "not a server".
    const order = [
      ServerFailure.certificate,
      ServerFailure.insecure,
      ServerFailure.unreachable,
    ];
    for (final failure in order) {
      if (results.any((r) => r.$2 == failure)) throw ServerException(failure);
    }
    throw const ServerException(ServerFailure.notServer);
  }

  /// Logs in and saves the server. [kind] null: found from the address.
  /// [previous]: the server being edited (replaced). Throws a
  /// [ServerException] with a reason the page can show.
  Future<MusicServer> connect({
    ServerKind? kind,
    required String address,
    required String username,
    required String password,
    MusicServer? previous,
  }) async {
    try {
      return await _connect(kind, address, username, password, previous);
    } on ServerException catch (e) {
      // The reason only: no address, user name nor password.
      logger.log('Music server sign-in failed: ${e.failure.name}');
      rethrow;
    }
  }

  Future<MusicServer> _connect(
    ServerKind? kind,
    String address,
    String username,
    String password,
    MusicServer? previous,
  ) async {
    load();
    if (_offline()) throw const ServerException(ServerFailure.offline);
    final base = normalizeServerAddress(address);
    final user = username.trim();
    if (base == null || user.isEmpty || user.length > 256) {
      throw const ServerException(ServerFailure.badAddress);
    }
    if (password.length > 1024) {
      throw const ServerException(ServerFailure.wrongPassword);
    }
    if (!await serverHttpAllowed(base)) {
      throw const ServerException(ServerFailure.insecure);
    }
    final type = kind ?? await detect(base);
    final text = serverAddressText(base);
    final id = serverIdFor(type, text, user);
    final http = _http();

    MusicServer server;
    String secret;
    switch (type) {
      case ServerKind.jellyfin:
        final login = await jellyfinLogin(
          http,
          clientInfo,
          base,
          username: user,
          password: password,
        );
        server = MusicServer(
          id: id,
          kind: type,
          address: text,
          username: user,
          name: login.name,
          userId: login.userId,
        );
        secret = login.token;
      case ServerKind.subsonic:
        server = MusicServer(id: id, kind: type, address: text, username: user);
        await SubsonicCatalog(
          server: server,
          password: password,
          http: http,
          cover: (_, __) => null,
        ).ping();
        secret = password;
    }

    final oldSecret = previous == null ? null : secretOf(previous.id);
    await _box(secretsBox)?.put('$_secretPrefix$id', secret);
    final list = [
      for (final s in servers.value)
        if (s.id != id && s.id != previous?.id) s,
    ];
    final at = previous == null
        ? list.length
        : servers.value.indexWhere((s) => s.id == previous.id);
    list.insert(at < 0 || at > list.length ? list.length : at, server);
    await _save(list.take(_maxServers).toList());
    if (previous != null && previous.id != id) {
      await _forget(previous, oldSecret);
    }
    _setStatus(id, ServerStatus.online);
    return server;
  }

  /// Removes [server] and its secret; a Jellyfin session is closed.
  Future<void> remove(MusicServer server) async {
    load();
    final secret = secretOf(server.id);
    await _save([
      for (final s in servers.value)
        if (s.id != server.id) s,
    ]);
    await _forget(server, secret);
  }

  Future<void> _forget(MusicServer server, ServerSecret? secret) async {
    _catalogs.remove(server.id);
    await _box(secretsBox)?.delete('$_secretPrefix${server.id}');
    statuses.value = {...statuses.value}..remove(server.id);
    if (server.kind == ServerKind.jellyfin && secret != null && !_offline()) {
      unawaited(
        jellyfinLogout(_http(), clientInfo, server.baseUri, secret.value),
      );
    }
  }

  Future<void> _save(List<MusicServer> list) async {
    servers.value = List.unmodifiable(list);
    for (final id in _catalogs.keys.toList()) {
      if (list.every((s) => s.id != id)) _catalogs.remove(id);
    }
    await _box(settingsBox)?.put(_listKey, [for (final s in list) s.toJson()]);
  }

  /// Asks [server] whether it answers, and updates its status.
  Future<ServerStatus> check(MusicServer server) async {
    if (_offline()) return ServerStatus.unreachable;
    final catalog = catalogFor(server);
    if (catalog == null) {
      _setStatus(server.id, ServerStatus.needsLogin);
      return ServerStatus.needsLogin;
    }
    _setStatus(server.id, ServerStatus.checking);
    ServerStatus status;
    try {
      await catalog.ping();
      status = ServerStatus.online;
    } on ServerException catch (e) {
      status = e.failure == ServerFailure.wrongPassword
          ? ServerStatus.needsLogin
          : ServerStatus.unreachable;
    } catch (_) {
      status = ServerStatus.unreachable;
    }
    // The kind and the state only: no address, user name nor token.
    if (status != ServerStatus.online) {
      logger.log('Music server (${server.kind.name}): ${status.name}');
    }
    _setStatus(server.id, status);
    return status;
  }
}
