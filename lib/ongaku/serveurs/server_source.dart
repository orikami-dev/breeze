/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener;
import 'package:musify/ongaku/serveurs/server_art_proxy.dart';
import 'package:musify/ongaku/serveurs/server_catalog.dart';
import 'package:musify/ongaku/serveurs/server_models.dart';
import 'package:musify/ongaku/serveurs/server_net.dart';
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';
import 'package:musify/ongaku/storage/storage_hooks.dart';
import 'package:musify/ongaku/storage/storage_settings.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;

/// The bit rate to ask a server for: none (the original file, FLAC kept)
/// on Wi-Fi or Ethernet; on mobile data, Breeze's quality setting (the
/// data saver gives 'low').
int? serverStreamKbps({required bool metered, required String quality}) {
  if (!metered) return null;
  return switch (quality) {
    'low' => 96,
    'medium' => 160,
    _ => 320,
  };
}

int? _currentKbps() => serverStreamKbps(
  metered: ondeaOnMeteredNetwork,
  quality: ondeaAudioQuality(),
);

/// Songs of Jellyfin or Subsonic servers: `src:jellyfin:<server>:<item>`,
/// `src:subsonic:<server>:<item>`.
class ServerSource extends OndeaSource {
  ServerSource(
    this.kind, {
    ServerStore? store,
    int? Function()? maxKbps,
    bool Function()? offline,
  }) : _store = store, // ignore: prefer_initializing_formals
       _maxKbps = maxKbps ?? _currentKbps,
       _offline = offline ?? (() => offlineMode.value);

  final ServerKind kind;
  final ServerStore? _store;
  final int? Function() _maxKbps;
  final bool Function() _offline;

  ServerStore get store => _store ?? ServerStore.instance;

  @override
  String get id => kind.sourceId;

  @override
  Future<String?> streamUrl(String itemId) async {
    if (_offline()) return null;
    final parts = splitServerItem(itemId);
    if (parts == null) return null;
    final server = store.byId(parts.$1);
    if (server == null || server.kind != kind) return null;
    final catalog = store.catalogFor(server);
    if (catalog == null) return null;
    final uri = catalog.streamUri(parts.$2, maxKbps: _maxKbps());
    // Plain HTTP only on the home network (the proxy plays it).
    if (!await serverHttpAllowed(uri)) return null;
    return uri.toString();
  }
}

/// Registers the two server sources and starts the cover proxy when a
/// Subsonic server is set up. Called once at start.
void registerServerSources() {
  registerOndeaSource(ServerSource(ServerKind.jellyfin));
  registerOndeaSource(ServerSource(ServerKind.subsonic));
  // An imported backup brings its own list of servers (their passwords
  // stay behind: each one asks to sign in again).
  addOndeaRestoreListener(() {
    ServerStore.instance.load(force: true);
    unawaited(
      ServerArtProxy.ensureStarted(ServerStore.instance).catchError((_) {}),
    );
  });
  try {
    unawaited(
      ServerArtProxy.ensureStarted(ServerStore.instance).catchError((_) {}),
    );
  } catch (_) {}
}

/// Songs of every server matching [query] (Breeze 2.1, unified search):
/// the servers are asked at once, each for a few seconds at most; one that
/// fails or does not answer is left out.
Future<List<Map>> searchServerSongs(
  String query, {
  ServerStore? store,
  Duration timeout = const Duration(seconds: 8),
  int perServer = 20,
}) async {
  final s = store ?? ServerStore.instance;
  if (offlineMode.value) return const [];
  s.load();
  final catalogs = [
    for (final server in s.servers.value)
      if (s.statusOf(server.id) != ServerStatus.needsLogin)
        ?s.catalogFor(server),
  ];
  final results = await Future.wait(
    catalogs.map(
      (c) => c
          .searchSongs(query, limit: perServer)
          .timeout(timeout)
          .then<List<Map>>((songs) => songs, onError: (Object _) => <Map>[]),
    ),
  );
  return [for (final list in results) ...list].take(100).toList();
}
