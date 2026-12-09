/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: what the app knows of each download's use, gathered from
/// what it already records, plus plays of downloads recorded from now on.
///
/// Sources, the highest count and the latest date win:
/// * the listening history (`recentlyPlayedSongs`, 100 songs: play count
///   and last play);
/// * this year's listening statistics (`wrappedListeningStats`: play count
///   and last play per song and month);
/// * [DownloadPlays]: each play of a downloaded song from Breeze 2.2 on,
///   in `userNoBackup` (with the downloads, out of backups).
/// A song never heard counts from its download date (`dateAdded`).
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/storage/optimiser/download_selection.dart';

/// Reads a date as the app stores them: a [DateTime], milliseconds, or an
/// ISO text. Null when it is none of these.
DateTime? readStoredDate(Object? value) {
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
  return int.tryParse('$value') ?? 0;
}

/// Plays and last play of one song.
typedef PlayInfo = ({int plays, DateTime? lastPlayed});

/// Play info by song id from song maps carrying a count under one of
/// [countKeys] and a `lastPlayed` date.
Map<String, PlayInfo> playInfoFromSongs(
  Iterable songs, {
  List<String> countKeys = const ['playCount', 'listeningCount'],
}) {
  final result = <String, PlayInfo>{};
  for (final song in songs) {
    if (song is! Map) continue;
    final id = song['ytid']?.toString();
    if (id == null || id.isEmpty) continue;
    var count = 0;
    for (final key in countKeys) {
      count = math.max(count, _readInt(song[key]));
    }
    result[id] = mergePlayInfo(result[id], (
      plays: count,
      lastPlayed: readStoredDate(song['lastPlayed']),
    ));
  }
  return result;
}

/// The highest count and the latest date of [a] and [b].
PlayInfo mergePlayInfo(PlayInfo? a, PlayInfo? b) {
  if (a == null) return b ?? (plays: 0, lastPlayed: null);
  if (b == null) return a;
  final la = a.lastPlayed;
  final lb = b.lastPlayed;
  return (
    plays: math.max(a.plays, b.plays),
    lastPlayed: la == null
        ? lb
        : lb == null
        ? la
        : (la.isAfter(lb) ? la : lb),
  );
}

/// The downloads as [DownloadEntry]s, from Musify's `offlineSongs` maps.
/// [sizes] gives each song's bytes on the phone; [playSources] are merged
/// with [mergePlayInfo]; songs without a download date get [now].
List<DownloadEntry> buildDownloadEntries({
  required Iterable offlineSongs,
  required Map<String, int> sizes,
  required List<Map<String, PlayInfo>> playSources,
  required Set<String> likedIds,
  required Set<String> keptIds,
  required DateTime now,
}) {
  final entries = <DownloadEntry>[];
  final seen = <String>{};
  for (final song in offlineSongs) {
    if (song is! Map) continue;
    final id = song['ytid']?.toString();
    if (id == null || id.isEmpty || !seen.add(id)) continue;
    PlayInfo? info;
    for (final source in playSources) {
      info = mergePlayInfo(info, source[id]);
    }
    final duration = _readInt(song['duration']);
    final bitrate = _readInt(song['audioBitrateKbps']);
    entries.add(
      DownloadEntry(
        id: id,
        title: song['title']?.toString() ?? '',
        artist: song['artist']?.toString() ?? '',
        durationSeconds: duration > 0 && duration < 24 * 3600 ? duration : 0,
        bytes: sizes[id] ?? 0,
        plays: info?.plays ?? 0,
        lastPlayed: info?.lastPlayed,
        downloadedAt: readStoredDate(song['dateAdded']) ?? now,
        bitrateKbps: bitrate > 0 ? bitrate : null,
        liked: likedIds.contains(id),
        kept: keptIds.contains(id),
        isLocal: song['isLocal'] == true || isLocalSongId(id),
      ),
    );
  }
  return entries;
}

/// Songs of the downloaded playlists the user pinned: kept by the rules.
/// (Breeze has no separate "keep" mark: liked songs and pinned downloaded
/// playlists stand for it.)
Set<String> keptSongIds({
  required Iterable offlinePlaylists,
  required Iterable<String> pinnedPlaylistIds,
}) {
  final pinned = pinnedPlaylistIds.toSet();
  return {
    for (final playlist in offlinePlaylists)
      if (playlist is Map && pinned.contains(playlist['ytid']?.toString()))
        for (final song in playlist['list'] as List? ?? const [])
          if (song is Map && song['ytid'] != null) song['ytid'].toString(),
  };
}

/// Bytes of a downloaded song on the phone: its audio and artwork files.
Future<int> downloadedBytes(Map song) async {
  var total = 0;
  for (final key in const ['audioPath', 'artworkPath']) {
    final path = song[key]?.toString();
    if (path == null || path.isEmpty) continue;
    try {
      total += await File(path).length();
    } catch (_) {}
  }
  return total;
}

/// Plays of downloaded songs, recorded from Breeze 2.2 on (the listening
/// history only keeps 100 songs). Kept in `userNoBackup` under [key]:
/// `{id: {'c': count, 'l': last play in ms}}`.
class DownloadPlays {
  DownloadPlays._();

  static const key = 'ondeaDownloadPlays';

  static Box? get _box =>
      Hive.isBoxOpen('userNoBackup') ? Hive.box('userNoBackup') : null;

  static Map<String, PlayInfo> read() {
    final raw = _box?.get(key);
    if (raw is! Map) return {};
    return {
      for (final MapEntry(:key, :value) in raw.entries)
        if (value is Map)
          key.toString(): (
            plays: _readInt(value['c']),
            lastPlayed: readStoredDate(value['l']),
          ),
    };
  }

  /// One more play of [id] at [at].
  static Future<void> record(String id, {DateTime? at}) async {
    final box = _box;
    if (box == null || id.isEmpty) return;
    final raw = box.get(key);
    final map = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final previous = map[id];
    final count = previous is Map ? _readInt(previous['c']) : 0;
    map[id] = {
      'c': count + 1,
      'l': (at ?? DateTime.now()).millisecondsSinceEpoch,
    };
    await box.put(key, map);
  }

  /// Forgets songs no longer downloaded.
  static Future<void> keepOnly(Set<String> ids) async {
    final box = _box;
    final raw = box?.get(key);
    if (box == null || raw is! Map) return;
    if (raw.keys.every((k) => ids.contains(k.toString()))) return;
    await box.put(key, {
      for (final MapEntry(:key, :value) in raw.entries)
        if (ids.contains(key.toString())) key.toString(): value,
    });
  }
}
