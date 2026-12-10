/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/sources/source_ids.dart';

/// Breeze 2.3: the listener's own songs (likes, playlists, downloads, phone
/// files, listening history), one entry per song, with what is known about
/// each. Smart playlists pick from it. Pure: the app's data comes in as
/// plain lists and maps ([buildLibraryPool]).

/// Where a song comes from, for the « Source » rule.
enum SongOrigin { youtube, phone, server, free, other }

/// Sources of other servers and free catalogues (see `lib/ongaku/sources/`).
const _serverSources = {'jellyfin', 'subsonic'};
const _freeSources = {'audius', 'jamendo'};

/// The origin of a song id.
SongOrigin songOriginOf(Object? id) {
  if (isLocalSongId(id)) return SongOrigin.phone;
  final source = ondeaSourceOf(id);
  if (source == null) return SongOrigin.youtube;
  if (_serverSources.contains(source)) return SongOrigin.server;
  if (_freeSources.contains(source)) return SongOrigin.free;
  return SongOrigin.other;
}

/// One song of the library and what is known about it.
class LibrarySong {
  const LibrarySong({
    required this.song,
    required this.id,
    this.liked = false,
    this.downloaded = false,
    this.addedAt,
    this.plays = 0,
    this.lastPlayed,
  });

  /// Musify's song map, as found first.
  final Map song;
  final String id;
  final bool liked;
  final bool downloaded;

  /// When it entered the library, when known.
  final DateTime? addedAt;
  final int plays;
  final DateTime? lastPlayed;

  String get title => song['title']?.toString() ?? '';
  String get artist => song['artist']?.toString() ?? '';
  String get album => song['album']?.toString() ?? '';
  SongOrigin get origin => songOriginOf(id);

  /// Length in seconds, or null when unknown.
  int? get seconds {
    final value = song['duration'];
    final n = value is num ? value.toInt() : int.tryParse('$value');
    return (n == null || n <= 0) ? null : n;
  }
}

/// Plays of a song from one place of the app.
typedef PlayFacts = ({int plays, DateTime? lastPlayed});

/// Reads a date kept as a [DateTime], milliseconds or ISO text.
DateTime? readPoolDate(Object? value) {
  if (value is DateTime) return value;
  if (value is int && value > 0) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}

int _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? 0;
}

/// Merges the app's lists into one entry per song id. Podcast episodes,
/// radios and entries without an id are left out.
///
/// * [liked]: liked songs; [playlists]: songs of the user's playlists;
/// * [downloaded]: downloaded songs (`dateAdded` in ms);
/// * [phone]: phone files (`dateAdded` in ms);
/// * [history]: recently played (`listeningCount`, `lastPlayed`) and the
///   year's statistics (`playCount`, `lastPlayed`);
/// * [plays]: other play counts by id (plays of downloads);
/// * [seen]: when Breeze first saw each id in the library.
List<LibrarySong> buildLibraryPool({
  Iterable<Object?> liked = const [],
  Iterable<Iterable<Object?>> playlists = const [],
  Iterable<Object?> downloaded = const [],
  Iterable<Object?> phone = const [],
  Iterable<Object?> history = const [],
  Map<String, PlayFacts> plays = const {},
  Map<String, DateTime> seen = const {},
}) {
  final songs = <String, Map>{};
  final likedIds = <String>{};
  final downloadedIds = <String>{};
  final added = <String, DateTime>{};
  final counts = <String, int>{};
  final last = <String, DateTime>{};

  String? take(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['ytid']?.toString().trim() ?? '';
    if (id.isEmpty || id == 'null') return null;
    if (ondeaSourceOf(id) == 'podcast' || raw['isLive'] == true) return null;
    if ((raw['title']?.toString().trim() ?? '').isEmpty) return null;
    songs.putIfAbsent(id, () => raw);
    return id;
  }

  void addedOn(String id, DateTime? date) {
    if (date == null) return;
    final before = added[id];
    if (before == null || date.isBefore(before)) added[id] = date;
  }

  void played(String id, int count, DateTime? date) {
    if (count > (counts[id] ?? 0)) counts[id] = count;
    if (date != null) {
      final before = last[id];
      if (before == null || date.isAfter(before)) last[id] = date;
    }
  }

  for (final raw in liked) {
    final id = take(raw);
    if (id != null) likedIds.add(id);
  }
  for (final list in playlists) {
    for (final raw in list) {
      take(raw);
    }
  }
  for (final raw in downloaded) {
    final id = take(raw);
    if (id == null) continue;
    downloadedIds.add(id);
    addedOn(id, readPoolDate((raw! as Map)['dateAdded']));
  }
  for (final raw in phone) {
    final id = take(raw);
    if (id == null) continue;
    addedOn(id, readPoolDate((raw! as Map)['dateAdded']));
  }
  for (final raw in history) {
    final id = take(raw);
    if (id == null) continue;
    final map = raw! as Map;
    final count = _readInt(map['playCount'] ?? map['listeningCount']);
    played(id, count, readPoolDate(map['lastPlayed']));
  }
  for (final MapEntry(:key, :value) in plays.entries) {
    if (songs.containsKey(key)) played(key, value.plays, value.lastPlayed);
  }
  for (final MapEntry(:key, :value) in seen.entries) {
    if (songs.containsKey(key)) addedOn(key, value);
  }

  return [
    for (final MapEntry(key: id, value: song) in songs.entries)
      LibrarySong(
        song: song,
        id: id,
        liked: likedIds.contains(id),
        downloaded: downloadedIds.contains(id),
        addedAt: added[id],
        // A song played at least once has a date: count it once at least.
        plays: (counts[id] ?? 0) == 0 && last.containsKey(id)
            ? 1
            : counts[id] ?? 0,
        lastPlayed: last[id],
      ),
  ];
}
