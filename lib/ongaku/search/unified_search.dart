/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:material_ui/material_ui.dart' show BuildContext;
import 'package:musify/ongaku/catalogues/catalogue_models.dart';
import 'package:musify/ongaku/catalogues/catalogue_settings.dart';
import 'package:musify/ongaku/catalogues/free_music.dart';
import 'package:musify/ongaku/l10n/catalogue_strings.dart';
import 'package:musify/ongaku/l10n/karaoke_strings.dart';
import 'package:musify/ongaku/l10n/serveurs_strings.dart';
import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/radio/radio_library.dart' show searchStations;
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/ongaku/search/search_text.dart';
import 'package:musify/ongaku/serveurs/server_source.dart'
    show searchServerSongs;
import 'package:musify/ongaku/serveurs/server_store.dart';
import 'package:musify/services/common_services.dart'
    show fetchSongsList, getSearchSuggestions;
import 'package:musify/services/playlists_manager.dart'
    show getPlaylists, searchArtists;

/// The search filter chips under the search field. Breeze 2.1:
/// `free` (Musique libre), `podcasts` (Apple's directory, asked only when
/// the chip is chosen) and `servers` (shown once a server is added).
enum SearchFilter {
  all,
  songs,
  artists,
  albums,
  playlists,
  radios,
  phone,
  // Breeze 2.1: Musique libre (Audius, Jamendo).
  free,
  // Breeze 2.1: podcasts (Apple's directory).
  podcasts,
  // Breeze 2.1: Jellyfin / Navidrome servers.
  servers,
  // Breeze 2.4: songs found from their lyrics (lib/ongaku/lyrics/); the
  // chip shows, after « Tout », when the query reads like a phrase.
  lyrics,
}

/// One kind of result, in the order of the chips.
enum SearchKind {
  songs,
  artists,
  albums,
  playlists,
  radios,
  phone,
  free,
  servers,
}

extension SearchFilterKind on SearchFilter {
  SearchKind? get kind => switch (this) {
    SearchFilter.all => null,
    SearchFilter.songs => SearchKind.songs,
    SearchFilter.artists => SearchKind.artists,
    SearchFilter.albums => SearchKind.albums,
    SearchFilter.playlists => SearchKind.playlists,
    SearchFilter.radios => SearchKind.radios,
    SearchFilter.phone => SearchKind.phone,
    SearchFilter.free => SearchKind.free,
    SearchFilter.podcasts => null,
    SearchFilter.servers => SearchKind.servers,
    SearchFilter.lyrics => null,
  };

  /// [catalogue] names the « Musique libre » chip (English without it).
  String label(SourcesStrings strings, [CatalogueStrings? catalogue]) =>
      switch (this) {
        SearchFilter.all => strings.filterAll,
        SearchFilter.songs => strings.filterSongs,
        SearchFilter.artists => strings.filterArtists,
        SearchFilter.albums => strings.filterAlbums,
        SearchFilter.playlists => strings.filterPlaylists,
        SearchFilter.radios => strings.filterRadios,
        SearchFilter.phone => strings.filterPhone,
        SearchFilter.free =>
          (catalogue ?? CatalogueStrings.forLanguage('en')).freeMusic,
        // Same word in English, French and Spanish.
        SearchFilter.podcasts => 'Podcasts',
        // Breeze 2.1: the servers' own strings ([labelIn] gives the language).
        SearchFilter.servers => ServeursStrings.forLanguage('en').servers,
        // Breeze 2.4: its own strings ([labelIn] gives the language).
        SearchFilter.lyrics => KaraokeStrings.forLanguage('en').lyricsFilter,
      };

  /// The chip's label in the app's language.
  String labelIn(BuildContext context) => switch (this) {
    SearchFilter.servers => ServeursStrings.of(context).servers,
    SearchFilter.lyrics => KaraokeStrings.of(context).lyricsFilter,
    _ => label(SourcesStrings.of(context), CatalogueStrings.of(context)),
  };
}

/// Where each kind of result comes from. [OndeaSearchSources.live] asks
/// YouTube Music (as Musify did), the Radio Browser directory and the
/// files imported from the phone; tests pass fake ones.
class OndeaSearchSources {
  const OndeaSearchSources({
    required this.songs,
    required this.artists,
    required this.albums,
    required this.playlists,
    required this.radios,
    required this.phone,
    required this.suggestions,
    this.free,
    this.servers,
    this.serversAvailable = _noServers,
  });

  static bool _noServers() => false;

  final Future<List<Map>> Function(String query) songs;
  final Future<List<Map>> Function(String query) artists;
  final Future<List<Map>> Function(String query) albums;
  final Future<List<Map>> Function(String query) playlists;

  /// With `online` false: only stations the app already knows.
  final Future<List<WorldStation>> Function(String query, {bool online}) radios;

  /// Songs imported from the phone (synchronous: they are in memory).
  final List<Map> Function(String query) phone;
  final Future<List<String>> Function(String query) suggestions;

  /// Breeze 2.1: the free catalogues switched on (none: no chip).
  final Future<CatalogueSearchResult> Function(String query)? free;

  /// Whether the « Musique libre » chip and results show.
  bool get hasFree => free != null && FreeMusicSettings.enabled.isNotEmpty;

  /// Breeze 2.1: songs of the listener's Jellyfin / Navidrome servers.
  final Future<List<Map>> Function(String query)? servers;
  final bool Function() serversAvailable;

  static final live = OndeaSearchSources(
    songs: _liveSongs,
    artists: (q) async => (await searchArtists(q)).cast<Map>(),
    albums: (q) async =>
        (await getPlaylists(query: q, type: 'album')).whereType<Map>().toList(),
    playlists: (q) async => (await getPlaylists(
      query: q,
      type: 'playlist',
    )).whereType<Map>().toList(),
    radios: searchStations,
    phone: (q) => searchPhoneSongs(q, localSongs.value),
    suggestions: getSearchSuggestions,
    free: (q) => FreeMusic.instance.search(q),
    servers: searchServerSongs,
    serversAvailable: () => ServerStore.instance.hasServers,
  );
}

/// YouTube Music songs; when a name only finds an artist (e.g. a band whose
/// name is also a common word), that artist's songs.
Future<List<Map>> _liveSongs(String query) async {
  final songs = (await fetchSongsList(query)).whereType<Map>().toList();
  if (songs.isNotEmpty) return songs;
  final artists = await searchArtists(query);
  final name = artists.firstOrNull?['title']?.toString().trim();
  if (name == null || name.isEmpty) return const [];
  for (final fallback in {
    if (name.toLowerCase() != query.trim().toLowerCase()) name,
    '$name songs',
    '$name music',
  }) {
    final found = (await fetchSongsList(fallback)).whereType<Map>().toList();
    if (found.isNotEmpty) return found;
  }
  return const [];
}

/// Songs imported from the phone whose title, artist or album contains
/// every word of [query] (accents and case ignored), titles first.
List<Map> searchPhoneSongs(String query, List<Map> songs, {int limit = 100}) {
  final words = foldForSearch(query)
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return const [];
  final byTitle = <Map>[];
  final others = <Map>[];
  for (final song in songs) {
    final title = foldForSearch(song['title']?.toString() ?? '');
    final all =
        '$title ${foldForSearch(song['artist']?.toString() ?? '')} '
        '${foldForSearch(song['album']?.toString() ?? '')}';
    if (!words.every(all.contains)) continue;
    (words.every(title.contains) ? byTitle : others).add(song);
  }
  return [...byTitle, ...others].take(limit).toList();
}

/// The best match of a search, shown as a large card above the sections.
class TopResult {
  const TopResult(this.kind, this.item);

  final SearchKind kind;

  /// A song, artist, album or playlist map, or a [WorldStation].
  final Object item;
}

/// How well [name] matches [query]: 3 exact, 2 starts with it, 1 contains
/// it, 0 otherwise.
int matchScore(String query, String name) {
  final q = foldForSearch(query);
  final n = foldForSearch(name);
  if (q.isEmpty || n.isEmpty) return 0;
  if (n == q) return 3;
  if (n.startsWith(q)) return 2;
  return n.contains(q) ? 1 : 0;
}

/// Picks the top result among the first result of each kind: the best
/// [matchScore], ties going to artists, then songs, albums, files on the
/// phone, radios and playlists. Without any match, the first song.
TopResult? pickTopResult(
  String query, {
  List<Map> songs = const [],
  List<Map> artists = const [],
  List<Map> albums = const [],
  List<Map> playlists = const [],
  List<WorldStation> radios = const [],
  List<Map> phone = const [],
}) {
  final candidates = <(SearchKind, Object, String)>[
    if (artists.isNotEmpty)
      (SearchKind.artists, artists.first, '${artists.first['title'] ?? ''}'),
    if (songs.isNotEmpty)
      (SearchKind.songs, songs.first, '${songs.first['title'] ?? ''}'),
    if (albums.isNotEmpty)
      (SearchKind.albums, albums.first, '${albums.first['title'] ?? ''}'),
    if (phone.isNotEmpty)
      (SearchKind.phone, phone.first, '${phone.first['title'] ?? ''}'),
    if (radios.isNotEmpty) (SearchKind.radios, radios.first, radios.first.name),
    if (playlists.isNotEmpty)
      (
        SearchKind.playlists,
        playlists.first,
        '${playlists.first['title'] ?? ''}',
      ),
  ];
  if (candidates.isEmpty) return null;
  var best = candidates.first;
  var bestScore = matchScore(query, best.$3);
  for (final candidate in candidates.skip(1)) {
    final score = matchScore(query, candidate.$3);
    if (score > bestScore) {
      best = candidate;
      bestScore = score;
    }
  }
  if (bestScore == 0) {
    final song = candidates.where((c) => c.$1 == SearchKind.songs).firstOrNull;
    if (song != null) best = song;
  }
  return TopResult(best.$1, best.$2);
}
