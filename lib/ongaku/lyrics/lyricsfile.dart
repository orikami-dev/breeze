/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: reads a Lyricsfile, the open YAML lyrics format LRCLIB
/// returns with every record (`lyricsfile`); it is the one place LRCLIB
/// keeps word times (`lines[].words`, `hasWordSync`).
/// Format: https://github.com/tranxuanthang/lyricsfile (draft 1.0).
library;

import 'package:musify/ongaku/lyrics/synced_lyrics.dart';
import 'package:yaml/yaml.dart';

/// Lyricsfiles are written by anyone: larger ones are not read.
const lyricsfileMaxLength = 400 * 1024;
const _maxLines = 2000;
const _maxWords = 200;
const _maxMs = 4 * 60 * 60 * 1000;

int? _ms(Object? value) {
  if (value is! int || value < 0 || value > _maxMs) return null;
  return value;
}

/// The synced lines of a Lyricsfile, with the time of each word when the
/// file has them. Null when it has no usable synced line, is marked
/// instrumental, is too large or is not a Lyricsfile at all.
TimedLyrics? parseLyricsfile(String source) {
  if (source.isEmpty || source.length > lyricsfileMaxLength) return null;
  final Object? root;
  try {
    root = loadYaml(source);
  } catch (_) {
    return null;
  }
  if (root is! Map) return null;
  final metadata = root['metadata'];
  if (metadata is Map && metadata['instrumental'] == true) return null;
  final rows = root['lines'];
  if (rows is! List || rows.isEmpty) return null;

  final lines = <LyricLine>[];
  for (final row in rows.take(_maxLines)) {
    if (row is! Map) continue;
    final start = _ms(row['start_ms']);
    final rawText = row['text'];
    if (start == null || rawText is! String) continue;
    final text = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final end = _ms(row['end_ms']);
    lines.add(
      LyricLine(
        Duration(milliseconds: start),
        text,
        words: _words(row['words'], text),
        end: end != null && end >= start ? Duration(milliseconds: end) : null,
      ),
    );
  }
  if (lines.isEmpty) return null;
  lines.sort((a, b) => a.time.compareTo(b.time));
  return TimedLyrics(lines, synced: true);
}

/// The words of one line, placed in [text]. Null when the line has none
/// or when they do not spell the line (it is then timed as a whole).
List<LyricWord>? _words(Object? rows, String text) {
  if (rows is! List || rows.isEmpty || text.isEmpty) return null;
  final words = <LyricWord>[];
  var cursor = 0;
  for (final row in rows.take(_maxWords)) {
    if (row is! Map) return null;
    final start = _ms(row['start_ms']);
    final rawText = row['text'];
    if (start == null || rawText is! String) return null;
    final word = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (word.isEmpty) continue;
    final offset = text.indexOf(word, cursor);
    if (offset < 0) return null;
    final end = _ms(row['end_ms']);
    words.add(
      LyricWord(
        offset: offset,
        length: word.length,
        start: Duration(milliseconds: start),
        end: end != null && end >= start ? Duration(milliseconds: end) : null,
      ),
    );
    cursor = offset + word.length;
  }
  return words.isEmpty ? null : words;
}
