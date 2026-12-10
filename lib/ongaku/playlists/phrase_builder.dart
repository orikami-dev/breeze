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
import 'dart:math';

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/mix/song_mix.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/phrase_parser.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Breeze 2.3 « Playlist par phrase »: the songs of a [PhraseRequest].
/// Several YouTube Music searches made from its parts (and, for « comme
/// X », a mix of X's songs), merged in turn, without duplicates (same
/// song under another upload too), live versions and covers left out
/// unless asked, ranked by the taste profile, cut at the length asked.
/// « ma bibliothèque » picks from the listener's songs instead.
///
/// The network goes through a [SongMixSource] (a fake in tests).

/// Time given to each search.
const phraseRequestTimeout = Duration(seconds: 12);

/// Songs of one artist, at most (unless the phrase names the artist).
const phrasePerArtist = 3;

/// Length counted for a song whose length is unknown.
const _unknownSeconds = 210;

final _versionWords = RegExp(
  r'\b(live|en concert|in concert|concert|cover|covers|reprise|karaok[eé]|'
  'tribute|nightcore|sped up|slowed|8d audio|full album|album complet|'
  r'playlist|compilation|non[- ]?stop|mix 20\d\d|hour|heure)\b',
  caseSensitive: false,
);
final _liveWords = RegExp(
  r'\b(live|en concert|in concert|concert)\b',
  caseSensitive: false,
);
final _coverWords = RegExp(
  r'\b(cover|covers|reprise|tribute)\b',
  caseSensitive: false,
);

/// Whether [song] is a version the request did not ask for (live, cover,
/// karaoke, sped up, an hour-long compilation...).
bool unwantedVersion(Map song, PhraseRequest request) {
  final title = '${song['title'] ?? ''}';
  for (final match in _versionWords.allMatches(title)) {
    final word = match.group(0)!;
    if (request.live && _liveWords.hasMatch(word)) continue;
    if (request.covers && _coverWords.hasMatch(word)) continue;
    return true;
  }
  return false;
}

/// Same song for the playlist: same main artist and same cleaned title.
String phraseSongKey(Map song) {
  final raw = song['title']?.toString().trim() ?? '';
  final artist = song['artist']?.toString() ?? '';
  final clean = cleanTrackTitle(raw, artist: artist).title.trim();
  final title = normalizeForMatch(clean.isEmpty ? raw : clean);
  if (title.isEmpty) return '';
  return '${songArtistOf(song)}|$title';
}

/// [lists] taken in turn (first of each, then the second of each...),
/// without the same id or the same song twice.
List<Map<String, dynamic>> mergeSongLists(
  List<List<Map<String, dynamic>>> lists,
) {
  final result = <Map<String, dynamic>>[];
  final ids = <String>{};
  final keys = <String>{};
  final longest = lists.fold(0, (n, l) => max(n, l.length));
  for (var i = 0; i < longest; i++) {
    for (final list in lists) {
      if (i >= list.length) continue;
      final song = list[i];
      final id = song['ytid']?.toString() ?? '';
      if (id.isEmpty || !ids.add(id)) continue;
      final key = phraseSongKey(song);
      if (key.isNotEmpty && !keys.add(key)) continue;
      result.add(song);
    }
  }
  return result;
}

/// The first songs of [songs] that fill the request: its number of songs,
/// or its minutes.
List<Map<String, dynamic>> cutToLength(
  List<Map<String, dynamic>> songs,
  PhraseRequest request,
) {
  final minutes = request.minutes;
  if (request.songCount != null || minutes == null) {
    return songs.take(request.targetSongs).toList();
  }
  final result = <Map<String, dynamic>>[];
  var seconds = 0;
  for (final song in songs) {
    if (seconds >= minutes * 60 || result.length >= phraseMaxSongs) break;
    result.add(song);
    final d = song['duration'];
    final s = d is num ? d.toInt() : int.tryParse('$d') ?? 0;
    seconds += s > 0 ? s : _unknownSeconds;
  }
  return result;
}

/// At most [perArtist] songs of each artist (none when null), never two
/// in a row when it can be helped.
List<Map<String, dynamic>> capArtists(
  List<Map<String, dynamic>> songs, {
  int? perArtist = phrasePerArtist,
}) {
  final counts = <String, int>{};
  final kept = <Map<String, dynamic>>[];
  for (final song in songs) {
    final artist = songArtistOf(song);
    if (perArtist != null && artist.isNotEmpty) {
      final n = counts[artist] ?? 0;
      if (n >= perArtist) continue;
      counts[artist] = n + 1;
    }
    kept.add(song);
  }
  final spread = spreadArtists(kept, songArtistOf, maxRun: 1);
  // What could not be spread goes at the end rather than away.
  final placed = spread.toSet();
  return [...spread, ...kept.where((s) => !placed.contains(s))];
}

/// The songs for [request].
///
/// [library] is used for « ma bibliothèque »; [random] reshuffles the
/// candidates (« Régénérer »), and songs of [avoid] (the previous result)
/// then come last. Network trouble gives fewer songs, never an exception.
Future<List<Map<String, dynamic>>> buildPhrasePlaylist(
  PhraseRequest request, {
  SongMixSource? source,
  List<LibrarySong> library = const [],
  TasteProfile? profile,
  Random? random,
  Set<String> avoid = const {},
  bool online = true,
  Duration timeout = phraseRequestTimeout,
}) async {
  final from = source ?? songMixSource;
  final taste = profile ?? TasteProfile.empty();

  Future<List<Map<String, dynamic>>> search(String query) async {
    try {
      final found = await from.search(query).timeout(timeout);
      return [
        for (final raw in found)
          if (songMixSong(raw) case final song?
              when !unwantedVersion(song, request))
            song,
      ];
    } catch (e) {
      logger.log('Breeze phrase: search failed', error: e);
      return const [];
    }
  }

  if (request.libraryOnly) {
    return _fromLibrary(
      request,
      library,
      online ? search : null,
      random: random,
      avoid: avoid,
    );
  }
  if (!online) return const [];

  final lists = <List<Map<String, dynamic>>>[];
  // « comme X »: a mix grown from X's best known song.
  for (final artist in request.similarTo.take(2)) {
    final found = await search(artist);
    if (found.isEmpty) continue;
    final wanted = normalizeForMatch(artist);
    final seed =
        found.where((s) => _artistMatches(s, wanted)).firstOrNull ??
        found.first;
    try {
      final mix = await buildSongMix(
        seed,
        source: from,
        profile: taste,
        timeout: timeout,
        limit: request.targetSongs + 10,
      );
      lists.add([
        for (final song in mix.songs)
          if (songMixSong(song) case final s? when !unwantedVersion(s, request))
            s,
      ]);
    } catch (e) {
      logger.log('Breeze phrase: mix failed', error: e);
    }
  }
  final queries = request.searchQueries();
  final answers = await Future.wait([for (final q in queries) search(q)]);
  // « du X »: X's songs first.
  for (final artist in request.byArtists) {
    final wanted = normalizeForMatch(artist);
    for (var i = 0; i < answers.length; i++) {
      final own = answers[i].where((s) => _artistMatches(s, wanted)).toList();
      if (own.length >= 5) answers[i] = own;
    }
  }
  lists.addAll(answers);

  var songs = mergeSongLists(lists);
  if (random != null) songs.shuffle(random);
  if (avoid.isNotEmpty) {
    songs = [
      ...songs.where((s) => !avoid.contains(s['ytid'])),
      ...songs.where((s) => avoid.contains(s['ytid'])),
    ];
  }
  try {
    songs = rankRelated(songs, (s) => s, profile: taste);
  } catch (_) {}
  songs = capArtists(
    songs,
    perArtist: request.byArtists.isEmpty && request.similarTo.isEmpty
        ? phrasePerArtist
        : null,
  );
  return cutToLength(songs, request);
}

bool _artistMatches(Map song, String wanted) =>
    wanted.isNotEmpty &&
    normalizeForMatch('${song['artist'] ?? ''} ${song['videoAuthor'] ?? ''}')
        .contains(wanted);

/// « ma bibliothèque »: the listener's songs that fit the words of the
/// request (artist, genre or mood words in the title, artist or album),
/// and those the searches found; all of them when nothing fits.
Future<List<Map<String, dynamic>>> _fromLibrary(
  PhraseRequest request,
  List<LibrarySong> library,
  Future<List<Map<String, dynamic>>> Function(String query)? search, {
  Random? random,
  Set<String> avoid = const {},
}) async {
  if (library.isEmpty) return const [];
  final words = <String>{
    for (final w in [
      ...request.similarTo,
      ...request.byArtists,
      ...request.genres,
      ...request.rest,
    ])
      if (normalizeForMatch(w).length > 1) normalizeForMatch(w),
  };
  final found = <String>{};
  final hasStyle =
      request.genres.isNotEmpty ||
      request.moods.isNotEmpty ||
      request.language != null ||
      request.decade != null ||
      request.year != null;
  if (search != null && hasStyle) {
    final answers = await Future.wait([
      for (final q in request.searchQueries().take(3)) search(q),
    ]);
    for (final list in answers) {
      for (final song in list) {
        found
          ..add(song['ytid'].toString())
          ..add(phraseSongKey(song));
      }
    }
  }
  final scored = <(int, Map<String, dynamic>)>[];
  for (final entry in library) {
    final song = <String, dynamic>{
      for (final e in entry.song.entries) e.key.toString(): e.value,
    };
    final text = normalizeForMatch(
      '${entry.title} ${entry.artist} ${entry.album}',
    );
    var score = 0;
    for (final w in words) {
      if (text.contains(w)) score += 2;
    }
    if (found.contains(entry.id) || found.contains(phraseSongKey(song))) {
      score += 3;
    }
    scored.add((score, song));
  }
  final anyFit = scored.any((s) => s.$1 > 0);
  final kept = [
    for (final s in scored)
      if (!anyFit || s.$1 > 0) s,
  ];
  if (random != null) {
    kept.shuffle(random);
  } else if (!anyFit) {
    // A different start each day rather than always the same songs.
    final now = DateTime.now();
    kept.shuffle(Random(now.year * 1000 + now.month * 50 + now.day));
  }
  kept.sort((a, b) => b.$1.compareTo(a.$1));
  var songs = [for (final s in kept) s.$2];
  if (avoid.isNotEmpty) {
    songs = [
      ...songs.where((s) => !avoid.contains(s['ytid'])),
      ...songs.where((s) => avoid.contains(s['ytid'])),
    ];
  }
  return cutToLength(capArtists(songs, perArtist: null), request);
}
