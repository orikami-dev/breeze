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

import 'package:audio_service/audio_service.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/local/local_ids.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:musify/services/common_services.dart'
    show isSongAlreadyOffline, userOfflineSongs;
import 'package:musify/services/lyrics_manager.dart';
import 'package:musify/services/settings_manager.dart' show offlineMode;
import 'package:musify/utilities/mediaitem.dart' show mapToMediaItem;

/// Lyrics kept with downloaded songs, so they show without network.
///
/// Stored in the `userNoBackup` box (never cleared with the cache, not in
/// backups), one entry per song: `ondeaLyrics_<ytid>` →
/// `{kind: lrc|plain|none, text, at}`. "none" remembers that nothing was
/// found, to look again only after a month.

const _boxName = 'userNoBackup';
String _key(String ytid) => 'ondeaLyrics_$ytid';
const _retryMissAfter = Duration(days: 30);

Box? get _box => Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : null;

/// Whether lyrics found for [item] are kept: downloaded and local songs.
bool keepsLyricsOffline(MediaItem item) {
  final ytid = item.extras?['ytid']?.toString();
  if (ytid == null || ytid.isEmpty) return false;
  return item.extras?['isLocal'] == true ||
      isLocalSongId(ytid) ||
      isSongAlreadyOffline(ytid);
}

/// The lyrics kept for [ytid], timed for a song of [duration].
Future<TimedLyrics?> readKeptLyrics(String ytid, Duration? duration) async {
  final entry = _box?.get(_key(ytid));
  if (entry is! Map) return null;
  final text = entry['text'];
  if (text is! String || text.trim().isEmpty) return null;
  return switch (entry['kind']) {
    'lrc' => parseLrc(text),
    'plain' => spreadPlainLyrics(text, duration),
    _ => null,
  };
}

/// Keeps [lyrics] for [ytid].
Future<void> keepLyrics(String ytid, TimedLyrics lyrics) async {
  final box = _box;
  if (box == null || lyrics.lines.isEmpty) return;
  await box.put(_key(ytid), {
    'kind': lyrics.synced ? 'lrc' : 'plain',
    'text': lyrics.synced
        ? toLrc(lyrics)
        : lyrics.lines.map((l) => l.text).join('\n'),
    'at': DateTime.now().toIso8601String(),
  });
}

Future<void> _keepMiss(String ytid) async => _box?.put(_key(ytid), {
  'kind': 'none',
  'at': DateTime.now().toIso8601String(),
});

Future<void> forgetLyrics(String ytid) async => _box?.delete(_key(ytid));

/// Whether lyrics should be looked up for [ytid]: none kept, or a miss
/// older than a month.
bool needsLyrics(String ytid, {DateTime? now}) {
  final entry = _box?.get(_key(ytid));
  if (entry is! Map) return true;
  if (entry['kind'] != 'none') return false;
  final at = DateTime.tryParse(entry['at']?.toString() ?? '');
  return at == null || (now ?? DateTime.now()).difference(at) > _retryMissAfter;
}

/// Synced lyrics as LRC text.
String toLrc(TimedLyrics lyrics) {
  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(Duration t) =>
      '${two(t.inMinutes)}:${two(t.inSeconds % 60)}.'
      '${two((t.inMilliseconds % 1000) ~/ 10)}';
  return [
    for (final line in lyrics.lines) '[${stamp(line.time)}]${line.text}',
  ].join('\n');
}

/// Fetches and keeps the lyrics of songs when they are downloaded (and,
/// once, of songs downloaded before), one song at a time; forgets them
/// when the download is removed.
class OndeaOfflineLyrics {
  OndeaOfflineLyrics._();

  static bool _started = false;
  static Set<String> _known = {};
  static final _queue = <Map>[];
  static bool _working = false;
  static const _backfillPerSession = 20;

  static void start() {
    if (_started) return;
    _started = true;
    _known = _ytids(userOfflineSongs.value);
    userOfflineSongs.addListener(_onDownloadsChanged);
    // Songs downloaded before lyrics were kept: a few per session, the
    // latest first, to stay light on mobile data.
    var backfill = 0;
    for (final song in userOfflineSongs.value.reversed) {
      if (backfill >= _backfillPerSession) break;
      if (song is Map && _enqueue(song)) backfill++;
    }
  }

  static Set<String> _ytids(List songs) => {
    for (final song in songs)
      if (song is Map && song['ytid'] != null) song['ytid'].toString(),
  };

  static void _onDownloadsChanged() {
    final now = _ytids(userOfflineSongs.value);
    for (final removed in _known.difference(now)) {
      unawaited(forgetLyrics(removed));
    }
    final added = now.difference(_known);
    _known = now;
    for (final song in userOfflineSongs.value) {
      if (song is Map && added.contains(song['ytid']?.toString())) {
        _enqueue(song);
      }
    }
  }

  static bool _enqueue(Map song) {
    final ytid = song['ytid']?.toString();
    if (ytid == null || ytid.isEmpty || !needsLyrics(ytid)) return false;
    _queue.add(song);
    unawaited(_work());
    return true;
  }

  static Future<void> _work() async {
    if (_working) return;
    _working = true;
    try {
      while (_queue.isNotEmpty) {
        if (offlineMode.value) return;
        final song = _queue.removeAt(0);
        await _fetchFor(song);
        // Gentle on the free lyrics services.
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    } finally {
      _working = false;
    }
  }

  static Future<void> _fetchFor(Map song) async {
    final ytid = song['ytid'].toString();
    if (!needsLyrics(ytid)) return;
    try {
      final item = mapToMediaItem(song);
      final lrclib = await lrclibLyrics(item);
      if (!lrclib.answered) return; // no network: try another time
      final lrc = lrclib.lrc;
      var lyrics = lrc == null ? null : parseLrc(lrc);
      if (lyrics == null) {
        // Musify's sources, without touching the lyrics of the song
        // playing now.
        final found = await LyricsManager().fetchLyricsResult(
          TrackInfo(
            title: item.title,
            artist: item.artist ?? '',
            album: item.album,
            duration: item.duration,
          ),
        );
        if (found != null) lyrics = timedFromMusify(found, item.duration);
      }
      if (lyrics != null) {
        await keepLyrics(ytid, lyrics);
      } else {
        await _keepMiss(ytid);
      }
    } catch (e) {
      logger.log('Ondéa lyrics: download lyrics failed for $ytid', error: e);
    }
  }
}
