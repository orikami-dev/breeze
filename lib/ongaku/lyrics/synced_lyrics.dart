/*
 *     Ongaku — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/lyrics/lyricsfile.dart';
import 'package:musify/ongaku/lyrics/offline_lyrics.dart';
import 'package:musify/ongaku/lyrics/word_timing.dart';
import 'package:musify/services/common_services.dart' show getSongLyricsResult;
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/lyrics/lyrics_models.dart' as musify;
import 'package:musify/services/settings_manager.dart' show offlineMode;

export 'package:musify/ongaku/lyrics/word_timing.dart'
    show LyricWord, WordSpan, lyricPauseText;

/// One line of lyrics and the moment it is sung.
class LyricLine {
  const LyricLine(this.time, this.text, {this.words, this.end});

  final Duration time;
  final String text;

  /// Breeze 2.4: when each word is sung, for lyrics timed word by word
  /// (enhanced LRC, LRCLIB's Lyricsfile); null otherwise.
  final List<LyricWord>? words;

  /// Breeze 2.4: when the line stops being sung, when the source says so.
  final Duration? end;
}

/// Lyrics with a time for every line.
///
/// [synced] is false when only plain text was found: the times are then
/// spread over the song so the lines still follow the music, roughly.
class TimedLyrics {
  const TimedLyrics(this.lines, {required this.synced});

  final List<LyricLine> lines;
  final bool synced;

  /// Breeze 2.4: whether some lines carry real word times.
  bool get wordSynced => lines.any((line) => line.words != null);

  /// Index of the line being sung at [position], or -1 before the first one.
  int indexAt(Duration position) {
    var low = 0, high = lines.length - 1, found = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].time <= position) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found;
  }
}

/// How early a line lights up: the highlight takes a moment to appear,
/// so it lands with the voice instead of after it.
const lyricLead = Duration(milliseconds: 180);

/// The line sung at [position], with the user's [offset] and [lead].
int lyricIndexAt(
  TimedLyrics lyrics,
  Duration position, {
  Duration offset = Duration.zero,
  Duration lead = lyricLead,
}) => lyrics.indexAt(position + lead + offset);

final _memory = <String, TimedLyrics?>{};
const _cacheCategory = 'cache';

/// The lyrics of [id] if already found in this session (null: not yet
/// looked up, or none), so they show without waiting.
({TimedLyrics? lyrics})? timedLyricsInMemory(String id) =>
    _memory.containsKey(id) ? (lyrics: _memory[id]) : null;

/// Finds lyrics for [item], best source first:
/// 1. a .lrc file next to a local audio file,
/// 2. the lyrics kept with a downloaded song (Ondéa: read without network),
/// 3. LRCLIB, a free database of time-synced lyrics,
/// 4. Musify's own lyrics (synced when its source has times, otherwise
///    plain text spread over the song).
///
/// Lyrics found for a downloaded or local song are kept with it. A miss is
/// only remembered when the network answered, so lyrics still come once
/// the phone is back online.
Future<TimedLyrics?> fetchTimedLyrics(MediaItem item) {
  final key = item.id;
  if (_memory.containsKey(key)) return Future.value(_memory[key]);
  // Ondéa: the player, its lyrics preview and the lyrics view ask at the
  // same time; one lookup answers them all.
  return _pending[key] ??= _fetchTimedLyrics(item).whenComplete(() {
    // A block: returning the removed future would make it wait on itself.
    _pending.remove(key);
  });
}

final _pending = <String, Future<TimedLyrics?>>{};

Future<TimedLyrics?> _fetchTimedLyrics(MediaItem item) async {
  final key = item.id;

  final duration = item.duration;
  final ytid = item.extras?['ytid']?.toString();
  TimedLyrics? result;
  var answered = false;

  final audioPath = item.extras?['audioPath']?.toString();
  if (audioPath != null && item.extras?['isLocal'] == true) {
    result = await ondeaSidecarLyrics(audioPath);
  }

  if (result == null && ytid != null && ytid.isNotEmpty) {
    result = await readKeptLyrics(ytid, duration);
  }

  if (result == null) {
    final stored = await getData(_cacheCategory, 'ongakuLrc_$key');
    if (stored is String && stored.isNotEmpty) result = parseLrc(stored);
  }

  final online = !offlineMode.value;
  if (result == null && online) {
    final lrclib = await lrclibLyrics(item);
    answered = lrclib.answered;
    final lrc = lrclib.lrc;
    if (lrc != null) {
      result = parseLrc(lrc);
      if (result != null) {
        await addOrUpdateData(_cacheCategory, 'ongakuLrc_$key', lrc);
      }
    }
  }

  if (result == null && online && answered) {
    final found = await getSongLyricsResult(
      item.artist,
      item.title,
      duration: duration,
      album: item.album,
    );
    if (found != null) result = timedFromMusify(found, duration);
  }

  if (result != null && ytid != null && keepsLyricsOffline(item)) {
    await keepLyrics(ytid, result);
  }
  if (result != null || answered) _memory[key] = result;
  return result;
}

/// Musify's lyrics as timed lyrics: its own times when it has them.
TimedLyrics? timedFromMusify(musify.Lyrics found, Duration? duration) {
  final synced = found.synced;
  if (synced != null && synced.isNotEmpty) {
    return TimedLyrics([
      for (final line in synced) LyricLine(line.start, line.text),
    ], synced: true);
  }
  final plain = found.text;
  if (plain.trim().isEmpty) return null;
  return spreadPlainLyrics(plain, duration);
}

/// Breeze 3.0.3: the largest `.lrc` file read (lyrics are a few
/// kilobytes). A file next to a song comes from anywhere: a huge one
/// was read whole into memory.
const ondeaLrcFileMaxBytes = 1024 * 1024;

/// The lyrics of the `.lrc` file next to [audioPath], if any.
@visibleForTesting
Future<TimedLyrics?> ondeaSidecarLyrics(String audioPath) async {
  try {
    final dot = audioPath.lastIndexOf('.');
    final base = dot > 0 ? audioPath.substring(0, dot) : audioPath;
    for (final ext in const ['.lrc', '.LRC']) {
      final file = File('$base$ext');
      if (!file.existsSync()) continue;
      if (file.lengthSync() > ondeaLrcFileMaxBytes) return null;
      return parseLrc(await file.readAsString());
    }
  } catch (_) {}
  return null;
}

/// LRCLIB's synced lyrics for [item]; `answered` is false when LRCLIB
/// could not be reached (no network), so a miss is not final.
Future<({String? lrc, bool answered})> lrclibLyrics(MediaItem item) async {
  try {
    return (lrc: await _fromLrclib(item), answered: true);
  } on FormatException {
    return (lrc: null, answered: true);
  } on Exception {
    return (lrc: null, answered: false);
  }
}

Future<String?> _fromLrclib(MediaItem item) async {
  final artist = _cleanArtist(item.artist ?? '');
  final title = _cleanTitle(item.title, artist);
  if (title.isEmpty) return null;
  final seconds = item.duration?.inSeconds;

  try {
    // 1. Exact match on title, artist and length.
    final exact = await _lrclibGet('/api/get', {
      'track_name': title,
      if (artist.isNotEmpty) 'artist_name': artist,
      if (seconds != null) 'duration': seconds.toString(),
    });
    final exactLrc = exact is Map ? lrclibRecordLrc(exact) : null;
    if (exactLrc != null) return exactLrc;

    // 2. Looser searches, YouTube titles rarely match to the letter.
    final queries = <Map<String, String>>[
      {'track_name': title, if (artist.isNotEmpty) 'artist_name': artist},
      {'q': '$title $artist'.trim()},
      {'track_name': title},
    ];
    for (final query in queries) {
      final found = await _lrclibGet('/api/search', query);
      if (found is! List) continue;
      final candidates = found
          .whereType<Map>()
          .where((r) => r['syncedLyrics'] is String || r['hasWordSync'] == true)
          .toList();
      if (candidates.isEmpty) continue;
      if (seconds != null) {
        // Closest length first: a version that runs 3 minutes against a
        // 4 minute video would drift. A gap of a few seconds is a clip's
        // intro or outro; more is another version.
        candidates.sort(
          (a, b) => lrclibGap(a, seconds).compareTo(lrclibGap(b, seconds)),
        );
        if (lrclibGap(candidates.first, seconds) > 8) continue;
      }
      // Breeze 2.4: the first one that really has lines.
      for (final candidate in candidates) {
        if (seconds != null && lrclibGap(candidate, seconds) > 8) break;
        final lrc = lrclibRecordLrc(candidate);
        if (lrc != null) return lrc;
      }
    }
  } on Exception {
    rethrow; // no network: not a miss (see lrclibLyrics)
  } catch (_) {
    // A malformed answer: a miss.
  }
  return null;
}

/// Breeze 2.4: the synced lyrics of an LRCLIB record as LRC text. When
/// the record is timed word by word (`hasWordSync`: its `lyricsfile` has
/// `lines[].words`), the LRC is the enhanced kind, with a `<mm:ss.xxx>`
/// tag before each word, so the times of the words are kept wherever the
/// LRC goes (cache, downloads).
String? lrclibRecordLrc(Map record) {
  final file = record['lyricsfile'];
  if (record['hasWordSync'] == true && file is String) {
    final timed = parseLyricsfile(file);
    if (timed != null && timed.wordSynced) return toLrc(timed);
  }
  final synced = record['syncedLyrics'];
  return synced is String && synced.trim().isNotEmpty ? synced : null;
}

/// Seconds between an LRCLIB entry's length and the song's.
int lrclibGap(Map entry, int seconds) =>
    ((entry['duration'] as num? ?? 0) - seconds).abs().round();

Future<Object?> _lrclibGet(String path, Map<String, String> params) async {
  final response = await http
      .get(
        Uri.https('lrclib.net', path, params),
        headers: const {
          'User-Agent':
              '$appName/$ongakuVersion (https://github.com/$releaseRepoOwner/$releaseRepoName)',
        },
      )
      .timeout(const Duration(seconds: 10));
  if (response.statusCode != 200) return null;
  return jsonDecode(utf8.decode(response.bodyBytes));
}

final _noise = RegExp(
  r'\s*[\(\[][^\)\]]*(official|video|audio|lyric|clip|visuali[sz]er|hd|4k|mv|remaster|live|explicit)[^\)\]]*[\)\]]',
  caseSensitive: false,
);

/// The same words without brackets at the end of a title ("SONG
/// VISUALIZER", "Song Clip officiel").
final _trailingNoise = RegExp(
  r'\s+(-\s+)?(official\s+(music\s+)?video|official\s+audio|lyric\s+video|'
  r'visuali[sz]er|clip\s+officiel|audio\s+officiel|music\s+video)\s*$',
  caseSensitive: false,
);

@visibleForTesting
String cleanLyricsTitle(String title, String artist) =>
    _cleanTitle(title, artist);

String _cleanTitle(String title, String artist) {
  var t = title
      .replaceAll(RegExp(r'[【\[][^】\]]*[】\]]'), '')
      .replaceAll(_noise, '');
  // YouTube titles are often "Artist - Title".
  final dash = t.indexOf(' - ');
  if (dash > 0) {
    final left = t.substring(0, dash).trim().toLowerCase();
    if (artist.isEmpty ||
        left.contains(artist.toLowerCase().split(' ').first)) {
      t = t.substring(dash + 3);
    }
  }
  return t
      .replaceAll(RegExp(r'\s*(ft\.|feat\.).*$', caseSensitive: false), '')
      .replaceAll(_trailingNoise, '')
      .trim();
}

String _cleanArtist(String artist) => artist
    .replaceAll(RegExp(r'\s*-\s*Topic$'), '')
    .replaceAll(RegExp(r'VEVO$'), '')
    .split(RegExp(r',|&| feat\.| ft\.| x ', caseSensitive: false))
    .first
    .trim();

final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Breeze 2.4: a word time of enhanced LRC (the A2 extension):
/// `[00:12.00]<00:12.00>Hello <00:12.50>world<00:13.20>`.
final _wordTag = RegExp(r'<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>');

Duration _tagTime(RegExpMatch tag) {
  final fraction = tag.group(3) ?? '0';
  return Duration(
    minutes: int.parse(tag.group(1)!),
    seconds: int.parse(tag.group(2)!),
    milliseconds: int.parse(fraction.padRight(3, '0').substring(0, 3)),
  );
}

/// Parses LRC text. Returns null when it has no time tags.
///
/// Breeze 2.4: enhanced LRC is read too; its lines carry the time of each
/// word ([LyricLine.words]) and their text comes without the word tags.
TimedLyrics? parseLrc(String lrc) {
  final lines = <LyricLine>[];
  var offset = Duration.zero;
  for (final raw in const LineSplitter().convert(lrc)) {
    final offsetMatch = RegExp(r'^\[offset:\s*([+-]?\d+)\]').firstMatch(raw);
    if (offsetMatch != null) {
      // LRCLIB's lyrics are written by anyone: an offset too large for an
      // int (or absurd) is ignored instead of failing the whole lookup.
      final millis = int.tryParse(offsetMatch.group(1)!);
      if (millis != null && millis.abs() <= 600000) {
        offset = Duration(milliseconds: millis);
      }
      continue;
    }
    final tags = _timeTag.allMatches(raw).toList();
    if (tags.isEmpty) continue;
    final rest = raw.substring(tags.last.end).trim();
    final enhanced = _wordTag.hasMatch(rest)
        ? _enhancedLine(rest, _tagTime(tags.first))
        : null;
    final text = enhanced?.text ?? rest;
    // Word times are moments of the song: a line written once for several
    // moments (a chorus) cannot use them.
    final timed = tags.length == 1 ? enhanced : null;
    for (final tag in tags) {
      final time = _tagTime(tag) - offset;
      final words = timed == null || timed.words.isEmpty
          ? null
          : [
              for (final word in timed.words)
                LyricWord(
                  offset: word.offset,
                  length: word.length,
                  start: word.start - offset,
                  end: word.end == null ? null : word.end! - offset,
                ),
            ];
      lines.add(LyricLine(time, text, words: words));
    }
  }
  if (lines.isEmpty) return null;
  lines.sort((a, b) => a.time.compareTo(b.time));
  return TimedLyrics(lines, synced: true);
}

/// The text of an enhanced LRC line without its word tags, and its words.
/// Each tag starts the word after it and ends the one before; text before
/// the first tag is sung from [lineStart].
({String text, List<LyricWord> words}) _enhancedLine(
  String rest,
  Duration lineStart,
) {
  final text = StringBuffer();
  final words = <LyricWord>[];
  var spaced = false;

  void add(String segment, Duration start) {
    final word = segment.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (word.isEmpty) {
      if (segment.isNotEmpty) spaced = true;
      return;
    }
    if (text.isNotEmpty && (spaced || segment.startsWith(RegExp(r'\s')))) {
      text.write(' ');
    }
    words.add(
      LyricWord(offset: text.length, length: word.length, start: start),
    );
    text.write(word);
    spaced = segment.endsWith(' ') || segment.endsWith('\t');
  }

  var cursor = 0;
  var start = lineStart;
  for (final tag in _wordTag.allMatches(rest)) {
    add(rest.substring(cursor, tag.start), start);
    final time = _tagTime(tag);
    if (words.isNotEmpty && words.last.end == null) {
      final last = words.last;
      if (time >= last.start) {
        words[words.length - 1] = LyricWord(
          offset: last.offset,
          length: last.length,
          start: last.start,
          end: time,
        );
      }
    }
    start = time;
    cursor = tag.end;
  }
  add(rest.substring(cursor), start);
  return (text: text.toString(), words: words);
}

/// Synced lyrics as LRC text. Breeze 2.4: lines timed word by word are
/// written as enhanced LRC, read back by [parseLrc].
String toLrc(TimedLyrics lyrics) {
  String two(int n) => n.toString().padLeft(2, '0');
  String stamp(Duration t) =>
      '${two(t.inMinutes)}:${two(t.inSeconds % 60)}.'
      '${two((t.inMilliseconds % 1000) ~/ 10)}';
  String fine(Duration t) =>
      '${two(t.inMinutes)}:${two(t.inSeconds % 60)}.'
      '${(t.inMilliseconds % 1000).toString().padLeft(3, '0')}';

  String body(LyricLine line) {
    final words = line.words;
    final text = line.text;
    if (words == null || words.isEmpty) return text;
    final out = StringBuffer();
    var cursor = 0;
    Duration? end;
    for (final word in words) {
      if (word.offset < cursor || word.offset + word.length > text.length) {
        return text; // not in reading order: written as a plain line
      }
      final between = text.substring(cursor, word.offset);
      // A word that stops before the next one starts keeps its own end.
      if (end != null && end < word.start) {
        out.write('<${fine(end)}>');
      }
      out
        ..write(between)
        ..write('<${fine(word.start)}>')
        ..write(text.substring(word.offset, word.offset + word.length));
      cursor = word.offset + word.length;
      end = word.end;
    }
    out.write(text.substring(cursor));
    if (end != null) out.write('<${fine(end)}>');
    return out.toString();
  }

  return [for (final line in lyrics.lines) '[${stamp(line.time)}]${body(line)}']
      .join('\n');
}

/// Breeze 2.4: when each word of line [index] is sung, in milliseconds of
/// the song: the source's own word times when it has them, otherwise the
/// line's time spread over its words ([estimateWordSpans]). A pause line
/// (no text) gives its three dots. Empty for lyrics without times.
List<WordSpan> lyricWordSpans(TimedLyrics lyrics, int index) {
  if (!lyrics.synced || index < 0 || index >= lyrics.lines.length) {
    return const [];
  }
  final line = lyrics.lines[index];
  final start = line.time.inMilliseconds;
  int? next;
  for (var i = index + 1; i < lyrics.lines.length; i++) {
    final time = lyrics.lines[i].time.inMilliseconds;
    if (time > start) {
      next = time;
      break;
    }
  }
  if (line.text.trim().isEmpty) {
    return pauseDotSpans(start, next ?? start + 3000);
  }
  final guessedEnd = estimateLineEndMs(line.text, start, next);
  final declared = line.end?.inMilliseconds;
  final end = declared != null && declared > start
      ? (next == null ? declared : declared.clamp(start, next))
      : guessedEnd;
  final words = line.words;
  if (words != null) {
    // The last word, when its source gives it no end, gets the time a
    // word of its size takes, not the whole silence after the line.
    final lastStart = words.last.start.inMilliseconds;
    final lastText = words.last.offset + words.last.length <= line.text.length
        ? line.text.substring(
            words.last.offset,
            words.last.offset + words.last.length,
          )
        : '';
    final lastEnd = declared != null && declared > lastStart
        ? end
        : estimateLineEndMs(lastText, lastStart, next);
    final real = resolveWordSpans(words, line.text.length, lastEnd);
    if (real != null) return real;
  }
  return estimateWordSpans(line.text, start, end);
}

/// Spreads plain lyrics over [duration], longer lines getting more time.
TimedLyrics spreadPlainLyrics(String text, Duration? duration) {
  final rows = const LineSplitter()
      .convert(text)
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('©'))
      .toList();
  final total = (duration ?? const Duration(minutes: 3)).inMilliseconds;
  // Songs rarely start singing right away or end on a word.
  final start = total * 0.06;
  final span = total * 0.86;
  final weights = [for (final r in rows) 8 + r.length];
  final sum = weights.fold<int>(0, (a, b) => a + b);
  var acc = 0;
  final lines = <LyricLine>[];
  for (var i = 0; i < rows.length; i++) {
    lines.add(
      LyricLine(
        Duration(milliseconds: (start + span * acc / sum).round()),
        rows[i],
      ),
    );
    acc += weights[i];
  }
  return TimedLyrics(lines, synced: false);
}
