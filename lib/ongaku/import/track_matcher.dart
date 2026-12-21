/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/import/playlist_sources.dart';
import 'package:musify/ongaku/import/track_match_rules.dart';
import 'package:musify/services/artist_service.dart' show ytMusicClient;
import 'package:musify/services/proxy_manager.dart' show ytClient;
import 'package:musify/utilities/formatter.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Result of looking up imported songs on YouTube Music.
class MatchResult {
  const MatchResult(this.found, this.missing, {required this.rateLimited});

  /// Songs in the playlist's order, in Musify's song format.
  final List<Map<String, dynamic>> found;
  final List<ImportedTrack> missing;

  /// YouTube stopped answering: the remaining songs were not searched.
  final bool rateLimited;
}

/// Searches songs or videos for a query, in the service's order.
typedef ImportSearch = Future<List<Video>> Function(String query);

Future<List<Video>> _musicSongs(String query) =>
    ytMusicClient.music.searchSongs(query, limit: 10);

Future<List<Video>> _youtubeVideos(String query) async =>
    (await ytClient.search.search(query)).take(10).toList();

/// Looks up each song on YouTube Music, the same way as Musify's Spotify
/// import: batches of 12, a short pause between batches, one retry pass for
/// the songs whose search failed, and a stop as soon as YouTube rate-limits
/// the device. A song YouTube Music does not list is looked for among
/// YouTube's videos (see `track_match_rules.dart`).
Future<MatchResult> matchTracks(
  List<ImportedTrack> tracks, {
  required void Function(int done, int total) onProgress,
  ImportSearch? searchSongs,
  ImportSearch? searchVideos,
  Duration batchPause = const Duration(milliseconds: 150),
}) async {
  const batchSize = 12;
  final songs = searchSongs ?? _musicSongs;
  final videos = searchVideos ?? _youtubeVideos;
  final known = importKnownTogether(tracks.map((t) => t.artist));

  final found = <int, Map<String, dynamic>>{};
  final unknown = <int>{};
  var pending = [for (var i = 0; i < tracks.length; i++) i];
  var rateLimited = false;
  var done = 0;
  var total = tracks.length;

  for (var pass = 0; pass < 2 && pending.isNotEmpty && !rateLimited; pass++) {
    if (pass == 1) total += pending.length;
    final missing = <int>[];
    for (var i = 0; i < pending.length; i += batchSize) {
      final batch = pending.skip(i).take(batchSize).toList();
      final results = await Future.wait(
        batch.map((index) => _find(tracks[index], known, songs, videos)),
      );
      for (var j = 0; j < batch.length; j++) {
        final result = results[j];
        if (result.limited) rateLimited = true;
        if (result.song case final song?) {
          found[batch[j]] = song;
        } else if (result.answered) {
          // Searched and not there: asking again changes nothing.
          unknown.add(batch[j]);
        } else {
          missing.add(batch[j]);
        }
      }
      done += batch.length;
      onProgress(done, total);
      if (rateLimited) {
        missing.addAll(pending.skip(i + batchSize));
        break;
      }
      await Future<void>.delayed(batchPause);
    }
    pending = missing;
  }

  // Breeze 3.2: a song YouTube does not have (or was not asked for, when
  // it stopped answering) is played from its own service when that
  // service plays it to anyone.
  for (var i = 0; i < tracks.length; i++) {
    final fallback = tracks[i].fallback;
    if (!found.containsKey(i) && fallback != null) {
      found[i] = Map<String, dynamic>.from(fallback);
    }
  }
  final notFound = {...unknown, ...pending}..removeWhere(found.containsKey);
  return MatchResult(
    [
      for (var i = 0; i < tracks.length; i++)
        if (found[i] case final song?) song,
    ],
    [
      for (var i = 0; i < tracks.length; i++)
        if (notFound.contains(i)) tracks[i],
    ],
    rateLimited: rateLimited,
  );
}

MatchCandidate _candidate(Video video) => MatchCandidate(
  title: video.title,
  artist: video.author,
  seconds: video.duration?.inSeconds,
);

/// One search, tried twice. `limited`: YouTube refuses the device.
/// `results` null: the search failed.
Future<({List<Video>? results, bool limited})> _ask(
  ImportSearch search,
  String query,
) async {
  const attempts = 2;
  for (var attempt = 0; attempt < attempts; attempt++) {
    try {
      return (results: await search(query), limited: false);
    } on RequestLimitExceededException {
      if (attempt == attempts - 1) return (results: null, limited: true);
      await Future<void>.delayed(const Duration(seconds: 2));
    } catch (e, stackTrace) {
      if (attempt == attempts - 1) {
        // Not the song's title and artist: the journal can be exported,
        // and an imported playlist's songs are not in the library yet.
        logger.log(
          'Breeze import: a search failed',
          error: e,
          stackTrace: stackTrace,
        );
        return (results: null, limited: false);
      }
      await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
    }
  }
  return (results: null, limited: false);
}

/// The song of [track]: among YouTube Music's songs for its title and
/// artists as given, then for its bare title and first artist, then
/// among YouTube's videos (see [importVideoQueries]). `answered`: every search asked gave an answer.
Future<({Map<String, dynamic>? song, bool limited, bool answered})> _find(
  ImportedTrack track,
  Map<String, Set<String>> known,
  ImportSearch songs,
  ImportSearch videos,
) async {
  final title = track.title.trim();
  final artist = track.artist.trim();
  final alsoKnown = importAlsoKnown(artist, known);
  final asGiven = artist.isEmpty ? title : '$title $artist';
  final bare = [
    importTitleCore(title),
    if (artist.isNotEmpty) importPrimaryArtist(artist),
  ].join(' ');
  var answered = true;

  for (final query in {asGiven, bare}) {
    final asked = await _ask(songs, query);
    if (asked.limited) return (song: null, limited: true, answered: false);
    final results = asked.results;
    if (results == null) {
      answered = false;
      continue;
    }
    final index = pickImportSong(title, artist, [
      for (final video in results) _candidate(video),
    ], alsoKnown: alsoKnown);
    if (index != null) {
      return (
        song: Map<String, dynamic>.from(returnSongLayout(0, results[index])),
        limited: false,
        answered: true,
      );
    }
  }

  List<Video>? results;
  int? index;
  for (final query in importVideoQueries(title, artist, alsoKnown: alsoKnown)) {
    final asked = await _ask(videos, query);
    if (asked.limited) return (song: null, limited: true, answered: false);
    results = asked.results;
    if (results == null) {
      answered = false;
      continue;
    }
    index = pickImportVideo(title, artist, [
      for (final video in results) _candidate(video),
    ], alsoKnown: alsoKnown);
    if (index != null) break;
  }
  if (results == null || index == null) {
    return (song: null, limited: false, answered: answered);
  }
  // A plain video: its own title is the uploader's; the playlist's is the
  // song's.
  final song = Map<String, dynamic>.from(returnSongLayout(0, results[index]));
  song['title'] = importTitleCore(title);
  if (artist.isNotEmpty) song['artist'] = artist;
  return (song: song, limited: false, answered: true);
}
