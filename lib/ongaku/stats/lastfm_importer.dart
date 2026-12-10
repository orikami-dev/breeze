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

import 'package:flutter/foundation.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/import/playlist_sources.dart' show ImportedTrack;
import 'package:musify/ongaku/import/track_matcher.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/stats/lastfm_import_client.dart';

/// Steps of an import, for the progress line.
enum LastFmImportStep { artists, tracks, loved }

/// Where an import or a playlist is.
enum LastFmJobState { idle, running, done, failed, cancelled }

/// Looks songs up on YouTube Music ([matchTracks] of the transfer
/// assistant).
typedef LastFmMatcher = Future<MatchResult> Function(
  List<ImportedTrack> tracks, {
  required void Function(int done, int total) onProgress,
});

/// Breeze 2.3: « Importer depuis Last.fm ». Reads the user's top artists,
/// top tracks (last 12 months first, then all time) and loved tracks, and
/// hands them over as an [ImportedTaste] to [save]. Then, on request, finds
/// the loved tracks on YouTube Music for a playlist. Never writes to
/// Last.fm.
class LastFmImporter extends ChangeNotifier {
  LastFmImporter({
    required this.client,
    required this.save,
    LastFmMatcher? matcher,
    DateTime Function()? clock,
  }) : _matcher = matcher ?? matchTracks,
       _clock = clock ?? DateTime.now;

  final LastFmImportClient client;

  /// Keeps the import (the taste profile's store).
  final void Function(ImportedTaste taste) save;
  final LastFmMatcher _matcher;
  final DateTime Function() _clock;

  LastFmJobState state = LastFmJobState.idle;
  LastFmImportStep? step;
  LastFmImportFailure? failure;
  ImportedTaste? result;

  bool _cancel = false;

  bool get running => state == LastFmJobState.running;

  void cancel() {
    if (!running) return;
    _cancel = true;
  }

  bool _cancelled() => _cancel;

  void _set(LastFmJobState next, {LastFmImportStep? at}) {
    state = next;
    step = at;
    notifyListeners();
  }

  /// Imports [user]'s history. Returns the import, or null when it failed
  /// or was cancelled ([failure], [state]).
  Future<ImportedTaste?> run(String user) async {
    if (running) return null;
    _cancel = false;
    failure = null;
    final name = cleanLastFmUser(user);
    if (name == null) {
      failure = LastFmImportFailure.user;
      _set(LastFmJobState.failed);
      return null;
    }
    try {
      _set(LastFmJobState.running, at: LastFmImportStep.artists);
      final artists = await client.topArtists(name, cancelled: _cancelled);
      _set(LastFmJobState.running, at: LastFmImportStep.tracks);
      final recent = await client.topTracks(
        name,
        period: LastFmPeriod.year,
        max: 200,
        cancelled: _cancelled,
      );
      final overall = await client.topTracks(name, cancelled: _cancelled);
      _set(LastFmJobState.running, at: LastFmImportStep.loved);
      final loved = await client.lovedTracks(name, cancelled: _cancelled);
      if (_cancel) {
        throw const LastFmImportException(LastFmImportFailure.cancelled);
      }
      final taste = ImportedTaste(
        source: 'lastfm',
        user: name,
        at: _clock(),
        artists: [
          for (final a in artists) ImportedArtist(a.name, plays: a.plays),
        ],
        tracks: mergeTopTracks(recent, overall),
        loved: [
          for (final t in loved) ImportedSong(t.title, t.artist, at: t.lovedAt),
        ],
      );
      save(taste);
      result = taste;
      logger.log(
        'Last.fm import: ${taste.artists.length} artists, '
        '${taste.tracks.length} tracks, ${taste.loved.length} loved',
      );
      _set(LastFmJobState.done);
      return taste;
    } on LastFmImportException catch (e) {
      failure = e.failure;
      _set(
        e.failure == LastFmImportFailure.cancelled
            ? LastFmJobState.cancelled
            : LastFmJobState.failed,
      );
      return null;
    } catch (e) {
      logger.log('Last.fm import failed (${e.runtimeType})');
      failure = LastFmImportFailure.network;
      _set(LastFmJobState.failed);
      return null;
    }
  }

  // ------------------------------------------------------------ playlist

  LastFmJobState playlistState = LastFmJobState.idle;
  int matchDone = 0;
  int matchTotal = 0;
  MatchResult? matched;

  bool get matching => playlistState == LastFmJobState.running;

  /// Songs searched at once between two checks for « Annuler ».
  static const matchChunk = 24;

  /// Finds [loved] on YouTube Music. Returns the result, or null when
  /// cancelled.
  Future<MatchResult?> matchLoved(List<ImportedSong> loved) async {
    if (matching) return null;
    _cancel = false;
    matched = null;
    matchDone = 0;
    matchTotal = loved.length;
    playlistState = LastFmJobState.running;
    notifyListeners();
    final tracks = [for (final s in loved) ImportedTrack(s.title, s.artist)];
    final found = <Map<String, dynamic>>[];
    final missing = <ImportedTrack>[];
    var limited = false;
    try {
      for (var i = 0; i < tracks.length; i += matchChunk) {
        if (_cancel) {
          playlistState = LastFmJobState.cancelled;
          notifyListeners();
          return null;
        }
        final chunk = tracks.skip(i).take(matchChunk).toList();
        final result = await _matcher(
          chunk,
          onProgress: (done, total) {
            // The matcher counts its retry pass too: progress by chunk.
            matchDone = i + (done * chunk.length ~/ (total == 0 ? 1 : total));
            notifyListeners();
          },
        );
        found.addAll(result.found);
        missing.addAll(result.missing);
        if (result.rateLimited) {
          limited = true;
          missing.addAll(tracks.skip(i + matchChunk));
          break;
        }
      }
    } catch (e) {
      logger.log('Last.fm import: matching failed (${e.runtimeType})');
      playlistState = LastFmJobState.failed;
      notifyListeners();
      return null;
    }
    matchDone = matchTotal;
    matched = MatchResult(found, missing, rateLimited: limited);
    playlistState = LastFmJobState.done;
    notifyListeners();
    return matched;
  }
}

/// [recent] then [overall], each song once (by title and artist), at most
/// [max].
List<ImportedSong> mergeTopTracks(
  List<LastFmTrack> recent,
  List<LastFmTrack> overall, {
  int max = maxImportedTracks,
}) {
  final seen = <String>{};
  final out = <ImportedSong>[];
  for (final track in [...recent, ...overall]) {
    final key = songMatchKey(track.title, track.artist);
    if (key.isEmpty || !seen.add(key)) continue;
    out.add(ImportedSong(track.title, track.artist, plays: track.plays));
    if (out.length >= max) break;
  }
  return out;
}
