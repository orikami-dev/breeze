/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/catalogues/audius_client.dart';
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/jamendo_client.dart';

/// One door to the free catalogues, for the pages and the search. Only
/// the catalogues switched on (and Jamendo only with a client id) are
/// asked. Tests swap [FreeMusic.instance].
class FreeMusic {
  FreeMusic({this.audiusClient, this.jamendoClient});

  static FreeMusic instance = FreeMusic();

  /// Tests pass their own; the app's shared clients otherwise.
  final AudiusClient? audiusClient;
  final JamendoClient? jamendoClient;

  AudiusClient get audius => audiusClient ?? AudiusClient.shared;
  JamendoClient get jamendo => jamendoClient ?? JamendoClient.shared;

  /// Searches every catalogue switched on; one failing gives no results
  /// of its own, never an error.
  Future<CatalogueSearchResult> search(String query) async {
    final catalogues = FreeMusicSettings.enabled;
    if (catalogues.isEmpty || query.trim().isEmpty) {
      return CatalogueSearchResult.empty;
    }
    final results = await Future.wait([
      for (final c in catalogues)
        _searchOne(
          c,
          query,
        ).catchError((Object _) => CatalogueSearchResult.empty),
    ]);
    return CatalogueSearchResult.merge(results);
  }

  Future<CatalogueSearchResult> _searchOne(FreeCatalogue c, String query) =>
      switch (c) {
        FreeCatalogue.audius => audius.search(query),
        FreeCatalogue.jamendo => jamendo.search(query),
      };

  /// The catalogue page's main list: Audius' trending tracks (of [genre]),
  /// Jamendo's most listened of the week.
  Future<List<CatalogueTrack>> topTracks(
    FreeCatalogue catalogue, {
    String? genre,
  }) => switch (catalogue) {
    FreeCatalogue.audius => audius.trending(genre: genre),
    FreeCatalogue.jamendo => jamendo.popularTracks(),
  };

  /// The tracks of an artist, album or playlist.
  Future<List<CatalogueTrack>> tracksOf(CatalogueCollection collection) =>
      switch ((collection.catalogue, collection.kind)) {
        (FreeCatalogue.audius, CatalogueCollectionKind.artist) =>
          audius.artistTracks(collection.id),
        (FreeCatalogue.audius, _) => audius.playlistTracks(collection.id),
        (FreeCatalogue.jamendo, CatalogueCollectionKind.artist) =>
          jamendo.artistTracks(collection.id),
        (FreeCatalogue.jamendo, _) => jamendo.albumTracks(collection.id),
      };
}
