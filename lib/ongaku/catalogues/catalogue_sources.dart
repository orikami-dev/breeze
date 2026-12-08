/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/catalogues/audius_client.dart';
import 'package:musify/ongaku/catalogues/catalogue_cache.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/jamendo_client.dart';
import 'package:musify/ongaku/sources/ondea_source.dart';

/// Audius songs (`src:audius:<track id>`). The stream address is built
/// from the id alone (the API redirects to a content node), so liked songs
/// and playlists keep playing without a lookup and nothing goes stale.
class AudiusSource extends OndeaSource {
  const AudiusSource({this.apiKey = audiusApiKey});

  final String apiKey;

  @override
  String get id => FreeCatalogue.audius.id;

  @override
  Future<String?> streamUrl(String itemId) async {
    if (catalogueId(itemId) == null) return null;
    return audiusStreamUrl(itemId, apiKey: apiKey);
  }
}

/// Jamendo songs (`src:jamendo:<track id>`): the stream is the track's
/// `audio` field, looked up once and kept [ttl] (Jamendo's addresses are
/// stable; after [ttl] it is asked again, so a changed one is picked up).
class JamendoSource extends OndeaSource {
  JamendoSource({
    this.jamendoClient,
    this.urlCache,
    DateTime Function()? clock,
    this.ttl = const Duration(days: 1),
  }) : _clock = clock ?? DateTime.now;

  /// Tests pass their own; the app's shared client otherwise.
  final JamendoClient? jamendoClient;
  final CatalogueCache? urlCache;
  final DateTime Function() _clock;
  final Duration ttl;

  JamendoClient get client => jamendoClient ?? JamendoClient.shared;
  CatalogueCache get cache => urlCache ?? client.cache;

  @override
  String get id => FreeCatalogue.jamendo.id;

  @override
  Future<String?> streamUrl(String itemId) async {
    if (catalogueId(itemId) == null || !client.configured) return null;
    final key = 'jamendo:audio:$itemId';
    final now = _clock();
    final saved = await cache.read(key);
    if (saved != null && now.difference(saved.$1) < ttl && saved.$2 is String) {
      return saved.$2 as String;
    }
    try {
      final url = await client.trackAudio(itemId);
      if (url == null) {
        await cache.remove(key);
        return null;
      }
      await cache.write(key, url, now);
      return url;
    } catch (e) {
      logger.log('Jamendo: stream lookup failed', error: e);
      // Offline or quota reached: an older address may still play.
      return saved?.$2 is String ? saved!.$2 as String : null;
    }
  }
}
