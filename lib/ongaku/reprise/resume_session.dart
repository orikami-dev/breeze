/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/utilities/media_duration.dart';

/// Breeze 2.1: the listening session kept for the next start (« Reprendre
/// la lecture »). Pure: built from the player's queue, written as two
/// plain maps, read back with every field checked.
///
/// Two records, so the one written every few seconds stays tiny:
/// * the queue record: the songs (a window of [resumeMaxSongs] around the
///   current one), the order before shuffle, and where the window starts
///   in the player's queue;
/// * the spot record: the current queue entry, its index and the position.

/// Format of both records.
const resumeFormat = 1;

/// Songs kept at most. A longer queue keeps a window around the current
/// song: [resumeSongsBefore] before it, the rest after.
const resumeMaxSongs = 300;
const resumeSongsBefore = 50;

/// Longest text kept in a song field, longest id.
const _maxText = 2000;
const _maxId = 300;

/// A song this close to its end comes back at its start.
const _nearEnd = Duration(seconds: 3);

/// Positions past this are not real (a broken record).
const _maxPosition = Duration(hours: 24);

/// The session read back: the songs to put in the queue, the order to
/// go back to when shuffle is turned off (empty without shuffle), the
/// current song and where it stopped.
class ResumeSession {
  const ResumeSession({
    required this.songs,
    required this.original,
    required this.index,
    required this.position,
  });

  final List<Map<String, dynamic>> songs;
  final List<Map<String, dynamic>> original;
  final int index;
  final Duration position;

  Map<String, dynamic> get current => songs[index];

  /// The current song's queue entry id, if it has one.
  String? get entryId => _entryId(current);

  /// Reads the two stored records. Null when either is missing, from
  /// another format, or does not hold a playable current song.
  static ResumeSession? fromRecords(Object? queueRecord, Object? spotRecord) {
    if (queueRecord is! Map || spotRecord is! Map) return null;
    if (queueRecord['v'] != resumeFormat || spotRecord['v'] != resumeFormat) {
      return null;
    }
    final songs = _songsOf(queueRecord['songs']);
    if (songs.isEmpty) return null;
    final original = _songsOf(queueRecord['original']);
    final offset = _intOf(queueRecord['offset']) ?? 0;

    final ytid = _idOf(spotRecord['ytid']);
    if (ytid == null) return null;
    final entry = _idOf(spotRecord['entry']);

    // The entry first (exact), then the index, then the first entry of
    // the same song.
    var index = -1;
    if (entry != null) {
      index = songs.indexWhere((song) => _entryId(song) == entry);
    }
    final spotIndex = _intOf(spotRecord['index']);
    if (index < 0 && spotIndex != null) {
      final local = spotIndex - offset;
      if (local >= 0 && local < songs.length && songs[local]['ytid'] == ytid) {
        index = local;
      }
    }
    if (index < 0) index = songs.indexWhere((song) => song['ytid'] == ytid);
    if (index < 0) return null;
    if (songs[index]['isLive'] == true) return null;

    var position = Duration(
      milliseconds: (_intOf(spotRecord['ms']) ?? 0).clamp(
        0,
        _maxPosition.inMilliseconds,
      ),
    );
    final duration = readMediaDuration(songs[index]['duration']);
    if (duration != null &&
        duration > Duration.zero &&
        position >= duration - _nearEnd) {
      position = Duration.zero;
    }

    return ResumeSession(
      songs: songs,
      // The order before shuffle only means something with every song of
      // the queue in it.
      original: original.length >= songs.length ? original : const [],
      index: index,
      position: position,
    );
  }
}

/// What gets written: built by [ResumeSnapshot.capture] from the player.
class ResumeSnapshot {
  const ResumeSnapshot._({
    required this.offset,
    required this.length,
    required this.queueRecord,
  });

  /// Where the window starts in the player's queue, and its length.
  final int offset;
  final int length;
  final Map<String, dynamic> queueRecord;

  /// Whether queue [index] lies inside this window.
  bool covers(int index) => index >= offset && index < offset + length;

  /// The queue record of [queue] around [index]. [original] is the order
  /// before shuffle (empty without shuffle). Null when there is nothing to
  /// keep (empty queue, no current song).
  static ResumeSnapshot? capture(
    List<Map> queue,
    List<Map> original,
    int index,
  ) {
    if (index < 0 || index >= queue.length) return null;
    var offset = 0;
    var end = queue.length;
    if (queue.length > resumeMaxSongs) {
      offset = (index - resumeSongsBefore).clamp(
        0,
        queue.length - resumeMaxSongs,
      );
      end = offset + resumeMaxSongs;
    }
    if (cleanSong(queue[index]) == null) return null;
    // An entry without a usable id is left out: the spot finds the
    // current song by its entry id, so indexes may shift.
    final songs = [for (var i = offset; i < end; i++) ?cleanSong(queue[i])];
    final keepOriginal =
        original.isNotEmpty &&
        original.length == queue.length &&
        queue.length <= resumeMaxSongs;
    return ResumeSnapshot._(
      offset: offset,
      length: end - offset,
      queueRecord: {
        'v': resumeFormat,
        'offset': offset,
        'songs': songs,
        'original': keepOriginal
            ? [for (final song in original) ?cleanSong(song)]
            : const <Map<String, dynamic>>[],
      },
    );
  }

  /// The spot record: [song] is the current queue entry at queue [index].
  static Map<String, dynamic>? spot(Map song, int index, Duration position) {
    final ytid = _idOf(song['ytid']);
    if (ytid == null) return null;
    return {
      'v': resumeFormat,
      'ytid': ytid,
      'entry': ?_entryId(song),
      'index': index,
      'ms': position.isNegative ? 0 : position.inMilliseconds,
    };
  }
}

/// A copy of [song] that Hive can store and that cannot carry anything
/// odd: text, numbers, booleans and small lists or maps of them. Null
/// without a usable `ytid`.
Map<String, dynamic>? cleanSong(Map song) {
  if (_idOf(song['ytid']) == null) return null;
  final clean = <String, dynamic>{};
  for (final entry in song.entries) {
    final key = entry.key;
    if (key is! String || key.isEmpty || key.length > 64) continue;
    final value = _cleanValue(entry.value, 0);
    if (value != null) clean[key] = value;
  }
  return clean;
}

Object? _cleanValue(Object? value, int depth) {
  switch (value) {
    case final String text:
      return text.length > _maxText ? text.substring(0, _maxText) : text;
    case final bool flag:
      return flag;
    case final num number:
      return number.isFinite ? number : null;
    case final Duration duration:
      return duration.inSeconds;
    case final List list when depth < 2:
      return [for (final item in list.take(50)) ?_cleanValue(item, depth + 1)];
    case final Map map when depth < 2:
      final clean = <String, dynamic>{};
      for (final entry in map.entries.take(50)) {
        final key = entry.key;
        if (key is! String) continue;
        final item = _cleanValue(entry.value, depth + 1);
        if (item != null) clean[key] = item;
      }
      return clean;
    default:
      return null;
  }
}

List<Map<String, dynamic>> _songsOf(Object? value) {
  if (value is! List) return const [];
  final songs = <Map<String, dynamic>>[];
  for (final item in value.take(resumeMaxSongs)) {
    if (item is! Map) continue;
    final song = cleanSong(item);
    if (song != null) songs.add(song);
  }
  return songs;
}

String? _idOf(Object? value) {
  if (value is! String) return null;
  final id = value.trim();
  return id.isEmpty || id.length > _maxId ? null : id;
}

String? _entryId(Map song) => _idOf(song['queueEntryId']);

int? _intOf(Object? value) => switch (value) {
  final int number => number,
  final double number when number.isFinite => number.round(),
  _ => null,
};
