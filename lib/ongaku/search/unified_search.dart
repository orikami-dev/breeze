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

import 'package:musify/ongaku/l10n/sources_strings.dart';
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/radio/radio_browser.dart';
import 'package:musify/ongaku/radio/radio_genres.dart';
import 'package:musify/ongaku/radio/radio_library.dart';
import 'package:musify/ongaku/radio/radio_station.dart';
import 'package:musify/services/common_services.dart'
    show fetchSongsList, getSearchSuggestions;
import 'package:musify/services/playlists_manager.dart'
    show getPlaylists, searchArtists;

/// The search filter chips under the search field.
enum SearchFilter { all, songs, artists, albums, playlists, radios, phone }

/// One kind of result, in the order of the chips.
enum SearchKind { songs, artists, albums, playlists, radios, phone }

extension SearchFilterKind on SearchFilter {
  SearchKind? get kind => switch (this) {
    SearchFilter.all => null,
    SearchFilter.songs => SearchKind.songs,
    SearchFilter.artists => SearchKind.artists,
    SearchFilter.albums => SearchKind.albums,
    SearchFilter.playlists => SearchKind.playlists,
    SearchFilter.radios => SearchKind.radios,
    SearchFilter.phone => SearchKind.phone,
  };

  String label(SourcesStrings strings) => switch (this) {
    SearchFilter.all => strings.filterAll,
    SearchFilter.songs => strings.filterSongs,
    SearchFilter.artists => strings.filterArtists,
    SearchFilter.albums => strings.filterAlbums,
    SearchFilter.playlists => strings.filterPlaylists,
    SearchFilter.radios => strings.filterRadios,
    SearchFilter.phone => strings.filterPhone,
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
  });

  final Future<List<Map>> Function(String query) songs;
  final Future<List<Map>> Function(String query) artists;
  final Future<List<Map>> Function(String query) albums;
  final Future<List<Map>> Function(String query) playlists;

  /// With `online` false: only stations the app already knows.
  final Future<List<WorldStation>> Function(String query, {bool online}) radios;

  /// Songs imported from the phone (synchronous: they are in memory).
  final List<Map> Function(String query) phone;
  final Future<List<String>> Function(String query) suggestions;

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

/// Stations for a search: favourites, recently played and built-in ones
/// that match first, then the directory by name, plus the directory's
/// genre when the query names one ("jazz", "Classique").
Future<List<WorldStation>> searchStations(
  String query, {
  bool online = true,
}) async {
  final folded = foldForSearch(query);
  if (folded.isEmpty) return const [];
  bool matches(WorldStation s) =>
      foldForSearch(s.name).contains(folded) ||
      s.tags.any((t) => foldForSearch(t) == folded);
  final known = [
    ...favoriteStations(),
    ...recentStations(),
    ...builtInStations(),
  ].where(matches);

  final remote = <WorldStation>[];
  if (online) {
    final client = RadioBrowserClient.shared;
    final tag = genreTagForQuery(query);
    final results = await Future.wait([
      client.search(query).catchError((Object _) => <WorldStation>[]),
      if (tag != null)
        client.byTag(tag, limit: 20).catchError((Object _) => <WorldStation>[]),
    ]);
    for (final list in results) {
      remote.addAll(list);
    }
  }
  final seen = <String>{};
  return [...known, ...remote].where((s) => seen.add(s.id)).toList();
}

/// The directory tag of a genre named by [query], in any language the app
/// has ("Électro" → "electronic").
String? genreTagForQuery(String query) {
  final folded = foldForSearch(query);
  if (folded.isEmpty) return null;
  for (final genre in radioGenres) {
    if (foldForSearch(genre.tag) == folded) return genre.tag;
    for (final language in const ['en', 'fr']) {
      final label = SourcesStrings.forLanguage(language).genre(genre.tag);
      if (foldForSearch(label) == folded) return genre.tag;
    }
  }
  return null;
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

const _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'æ': 'ae', //
  'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', //
  'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', //
  'ö': 'o', 'ø': 'o', 'œ': 'oe', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', //
  'ý': 'y', 'ÿ': 'y', 'ß': 'ss',
};

final _separators = RegExp(r"[\s\-_'’.,!?()\[\]/&+:;]+");

/// Lower case, accents removed, punctuation turned into single spaces.
String foldForSearch(String text) {
  final buffer = StringBuffer();
  for (final char in text.toLowerCase().split('')) {
    buffer.write(_accents[char] ?? char);
  }
  return buffer.toString().replaceAll(_separators, ' ').trim();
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
