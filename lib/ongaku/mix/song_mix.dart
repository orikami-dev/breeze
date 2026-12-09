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

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/home/home_feed.dart' show cleanSong;
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/sources/source_ids.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart';
import 'package:musify/services/common_services.dart' show fetchSongsList;
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/utilities/formatter.dart' show returnSongLayout;

/// Breeze 2.1 « Créer un mix »: about 40 songs close to one song, that song
/// first. YouTube's related songs of the song (and of the first of them),
/// ranked by the taste profile, without duplicates, songs set aside or by
/// a blocked artist, and with at most a few songs per artist, never two in
/// a row. Phone files and songs of the other sources are never sent to
/// YouTube: their artist and title are searched instead.

/// Songs of a mix, the seed included.
const songMixSize = 40;

/// Songs of one artist in a mix, at most (the seed's artist included).
const songMixPerArtist = 4;

/// Time given to each YouTube request.
const songMixRequestTimeout = Duration(seconds: 12);

/// Related songs of the first related songs asked as well (second level).
const _secondLevelSeeds = 3;

/// Shortest and longest song kept (no jingles, no hour-long compilations).
const _minSeconds = 30;
const _maxSeconds = 10 * 60;

/// Where a mix's songs come from. Replaced by a fake in tests.
abstract class SongMixSource {
  const SongMixSource();

  /// Songs YouTube suggests after the video [videoId], best first.
  Future<List<Map<String, dynamic>>> related(String videoId);

  /// Songs found on YouTube for [query], best first.
  Future<List<Map<String, dynamic>>> search(String query);
}

/// YouTube through Musify's client.
class YoutubeSongMixSource extends SongMixSource {
  const YoutubeSongMixSource();

  @override
  Future<List<Map<String, dynamic>>> related(String videoId) async {
    if (!isYoutubeVideoId(videoId)) return const [];
    final video = await ytClient.videos.get(videoId);
    final related = await ytClient.videos.getRelatedVideos(video);
    if (related == null) return const [];
    return [
      for (final item in related)
        if (!item.isLive) ?songMixSong(returnSongLayout(0, item)),
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> search(String query) async => [
    for (final item in await fetchSongsList(query)) ?songMixSong(item),
  ];
}

/// The source used by the app (a fake in tests).
SongMixSource songMixSource = const YoutubeSongMixSource();

final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// Whether [id] is a YouTube video id (never a phone file nor a song of
/// another source).
bool isYoutubeVideoId(Object? id) =>
    id is String && _videoId.hasMatch(id) && !isNotYoutubeSongId(id);

/// A song of a YouTube answer, checked: a video id, a title, https
/// pictures, a length a song can have. Null otherwise.
Map<String, dynamic>? songMixSong(Object? raw) {
  final song = cleanSong(raw);
  if (song == null || !isYoutubeVideoId(song['ytid'])) return null;
  if (song['isLive'] == true) return null;
  final seconds = song['duration'];
  if (seconds is int &&
      seconds > 0 &&
      (seconds < _minSeconds || seconds > _maxSeconds)) {
    return null;
  }
  return song;
}

/// A mix made from [seed].
class SongMix {
  const SongMix({required this.seed, required this.songs});

  /// The song it was made from (as it came: a phone file stays one).
  final Map seed;

  /// [seed] first, then the songs close to it.
  final List<Map> songs;

  /// The seed's title for display.
  String get title {
    final raw = seed['title']?.toString().trim() ?? '';
    final clean = cleanTrackTitle(
      raw,
      artist: seed['artist']?.toString(),
    ).title.trim();
    return clean.isEmpty ? raw : clean;
  }

  /// Whether something close to the seed was found.
  bool get isEmpty => songs.length < 2;

  /// Up to [count] artists of the mix other than the seed's, most present
  /// first.
  List<String> artists({int count = 3}) {
    final seedKey = songArtistOf(seed);
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final song in songs.skip(1)) {
      final key = songArtistOf(song);
      final name = cleanArtistName(song['artist']?.toString() ?? '').trim();
      if (key.isEmpty || key == seedKey || name.isEmpty) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      names.putIfAbsent(key, () => name);
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [for (final key in keys.take(count)) names[key]!];
  }
}

/// Builds the mix of [seed]. Network errors and timeouts give fewer songs,
/// never an exception; with nothing found the mix holds only the seed.
Future<SongMix> buildSongMix(
  Map seed, {
  SongMixSource? source,
  TasteProfile? profile,
  DateTime? now,
  int limit = songMixSize,
  Duration timeout = songMixRequestTimeout,
}) async {
  final from = source ?? songMixSource;
  final taste = profile ?? _profile();
  final artist = _mainArtistName(seed);
  final title = _plainTitle(seed);

  Future<List<Map<String, dynamic>>> ask(
    String what,
    Future<List<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      return await request().timeout(timeout);
    } catch (e) {
      logger.log('Breeze mix: $what failed', error: e);
      return const [];
    }
  }

  // The YouTube song to start from: the seed itself, or the best answer
  // to its artist and title (phone files, other sources).
  var youtubeSeed = seed['ytid']?.toString() ?? '';
  final lists = <(List<Map<String, dynamic>>, double)>[];
  if (!isYoutubeVideoId(youtubeSeed)) {
    youtubeSeed = '';
    final query = [artist, title].where((s) => s.isNotEmpty).join(' ');
    if (title.isNotEmpty) {
      final found = await ask('search', () => from.search(query));
      final match = _bestMatch(found, title: title, artist: artist);
      if (match != null) youtubeSeed = match['ytid'] as String;
      lists.add((found, 0.3));
    }
  }

  if (youtubeSeed.isNotEmpty) {
    final first = await ask('related', () => from.related(youtubeSeed));
    lists.add((first, 1));
    // The related songs of the first few, by different artists.
    final nextSeeds = <String>[];
    final nextArtists = <String>{songArtistOf(seed)};
    for (final song in first) {
      if (nextSeeds.length >= _secondLevelSeeds) break;
      if (nextArtists.add(songArtistOf(song))) {
        nextSeeds.add(song['ytid'] as String);
      }
    }
    final second = await Future.wait([
      for (final id in nextSeeds) ask('related', () => from.related(id)),
    ]);
    for (final list in second) {
      lists.add((list, 0.55));
    }
  }

  // Too few songs (or no YouTube song to start from): the seed's artist.
  if (_distinct(lists) < limit && artist.isNotEmpty) {
    lists.add((await ask('artist', () => from.search(artist)), 0.35));
  }

  return SongMix(
    seed: seed,
    songs: arrangeSongMix(
      seed: seed,
      lists: lists,
      profile: taste,
      now: now,
      exclude: {if (youtubeSeed.isNotEmpty) youtubeSeed},
      limit: limit,
    ),
  );
}

/// The songs of a mix from the answers ([lists], each with its weight):
/// a song suggested often, or high in a list, comes first; the taste
/// profile then moves it up or down. Songs set aside, skipped often or by
/// a blocked artist are left out, as are the seed again (same id, same
/// title and artist, or in [exclude]) and duplicates; at most
/// [perArtist] songs of an artist, never two in a row. [seed] first.
List<Map> arrangeSongMix({
  required Map seed,
  required List<(List<Map<String, dynamic>>, double)> lists,
  required TasteProfile profile,
  DateTime? now,
  Set<String> exclude = const {},
  int limit = songMixSize,
  int perArtist = songMixPerArtist,
}) {
  final seedId = seed['ytid']?.toString() ?? '';
  final seen = <String>{seedId, ...exclude};
  final seenSongs = <String>{_songKey(seed)};
  final scores = <String, double>{};
  final songs = <String, Map<String, dynamic>>{};
  for (final (list, weight) in lists) {
    for (final (position, song) in list.indexed) {
      final id = song['ytid']?.toString() ?? '';
      if (id.isEmpty || seen.contains(id)) continue;
      final key = _songKey(song);
      if (!songs.containsKey(id)) {
        // Another upload of a song already there.
        if (key.isNotEmpty && seenSongs.contains(key)) continue;
        if (key.isNotEmpty) seenSongs.add(key);
        songs[id] = song;
      }
      scores[id] =
          (scores[id] ?? 0) + weight * (1 - 0.6 * position / list.length);
    }
  }
  final byScore = songs.keys.toList()
    ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
  final ranked = rankRelated<Map<String, dynamic>>(
    [for (final id in byScore) songs[id]!],
    (song) => song,
    profile: profile,
    now: now,
  );

  final perArtistCount = <String, int>{songArtistOf(seed): 1};
  final capped = <Map>[seed];
  for (final song in ranked) {
    final artist = songArtistOf(song);
    if (artist.isNotEmpty) {
      final count = perArtistCount[artist] ?? 0;
      if (count >= perArtist) continue;
      perArtistCount[artist] = count + 1;
    }
    capped.add(song);
  }
  return spreadArtists(capped, songArtistOf, maxRun: 1).take(limit).toList();
}

TasteProfile _profile() {
  try {
    return OndeaReco.profile();
  } catch (_) {
    return TasteProfile.empty();
  }
}

/// Number of different songs in [lists].
int _distinct(List<(List<Map<String, dynamic>>, double)> lists) => {
  for (final (list, _) in lists)
    for (final song in list) song['ytid'],
}.length;

String _mainArtistName(Map song) {
  final artist = song['artist']?.toString().trim() ?? '';
  if (artist.isEmpty) return '';
  final names = splitArtistNames(cleanArtistName(artist));
  return (names.isEmpty ? artist : names.first).trim();
}

String _plainTitle(Map song) {
  final raw = song['title']?.toString().trim() ?? '';
  if (raw.isEmpty) return '';
  final clean = cleanTrackTitle(raw, artist: song['artist']?.toString()).title;
  return clean.trim().isEmpty ? raw : clean.trim();
}

/// Same song for the mix: same main artist and same title, once cleaned.
String _songKey(Map song) {
  final title = normalizeForMatch(_plainTitle(song));
  if (title.isEmpty) return '';
  return '${songArtistOf(song)}|$title';
}

/// The answer that is [title] by [artist]: same title (one containing
/// the other) and, when known, the same artist; else the first answer
/// with the same title; null when none is.
Map<String, dynamic>? _bestMatch(
  List<Map<String, dynamic>> found, {
  required String title,
  required String artist,
}) {
  final wanted = normalizeForMatch(title);
  if (wanted.isEmpty) return null;
  final wantedArtist = artist.isEmpty
      ? ''
      : normalizeForMatch(cleanArtistName(artist));
  Map<String, dynamic>? sameTitle;
  for (final song in found.take(8)) {
    final got = normalizeForMatch(_plainTitle(song));
    if (got.isEmpty) continue;
    if (!got.contains(wanted) && !wanted.contains(got)) continue;
    final by = normalizeForMatch(
      '${song['artist'] ?? ''} ${song['videoAuthor'] ?? ''}',
    );
    if (wantedArtist.isEmpty || by.contains(wantedArtist)) return song;
    sameTitle ??= song;
  }
  return sameTitle;
}
