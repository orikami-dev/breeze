/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « mot à mot »: when each word of a lyric line is sung. Real
/// times when the lyrics carry them (enhanced LRC, LRCLIB's Lyricsfile),
/// otherwise a guess that spreads the line over its words. Pure Dart: no
/// widget, no clock, so everything here is tested as plain functions.
library;

import 'dart:math' as math;

/// One word (or sung segment) of a line, as its source timed it.
class LyricWord {
  const LyricWord({
    required this.offset,
    required this.length,
    required this.start,
    this.end,
  });

  /// Where the word starts in the line's text (UTF-16 index) and how many
  /// code units it covers, spaces around it left out.
  final int offset;
  final int length;

  final Duration start;

  /// Null: until the next word starts (or the line ends).
  final Duration? end;
}

/// A word ready to be lit: its place in the text and its time span, in
/// milliseconds of the song.
class WordSpan {
  const WordSpan({
    required this.offset,
    required this.length,
    required this.startMs,
    required this.endMs,
  });

  final int offset;
  final int length;
  final int startMs;
  final int endMs;

  @override
  String toString() => 'WordSpan($offset+$length, $startMs–$endMs)';
}

/// What a pause line (no text) shows; its three dots light up one by one.
const lyricPauseText = '• • •';

final _token = RegExp(r'\S+');

/// Vowels of the Latin, Greek and Cyrillic alphabets, accents included.
final _vowel = RegExp(
  '[aeiouyàáâãäåæèéêëìíîïòóôõöøùúûüýÿœāēīōūăĕĭŏŭ'
  'αεηιουωάέήίόύώаеёиоуыэюяіїє]',
  caseSensitive: false,
);

bool _isWide(int rune) =>
    (rune >= 0x3040 && rune <= 0x30FF) || // kana
    (rune >= 0x3400 && rune <= 0x9FFF) || // han
    (rune >= 0xAC00 && rune <= 0xD7AF) || // hangul
    (rune >= 0xF900 && rune <= 0xFAFF);

bool _isLetterOrDigit(int rune) {
  if (rune >= 0x30 && rune <= 0x39) return true;
  if (rune >= 0x41 && rune <= 0x5A) return true;
  if (rune >= 0x61 && rune <= 0x7A) return true;
  // Everything above Latin-1 punctuation counts, general punctuation
  // (dashes, quotes, ellipsis) excepted.
  return rune >= 0xC0 && !(rune >= 0x2000 && rune <= 0x206F);
}

/// How long [word] takes to sing, in beats: about one per syllable, a
/// little more for long words. Never under one.
double wordWeight(String word) {
  var syllables = 0;
  var letters = 0;
  var inVowels = false;
  for (final rune in word.runes) {
    if (_isWide(rune)) {
      // One sung unit per kana, hanzi or hangul block.
      syllables++;
      letters++;
      inVowels = false;
      continue;
    }
    if (!_isLetterOrDigit(rune)) {
      inVowels = false;
      continue;
    }
    letters++;
    final vowel = _vowel.hasMatch(String.fromCharCode(rune));
    if (vowel && !inVowels) syllables++;
    inVowels = vowel;
  }
  if (letters == 0) return 1;
  // No vowel found (digits, another alphabet): about three letters a beat.
  if (syllables == 0) syllables = math.max(1, (letters / 3).round());
  return syllables + 0.08 * math.min(letters, 14);
}

/// The breath after [word], in beats: a comma is a short one, the end of
/// a sentence a longer one.
double pauseAfter(String word) {
  if (word.isEmpty) return 0;
  final last = word[word.length - 1];
  if (',;:'.contains(last)) return 0.5;
  if ('.!?…'.contains(last)) return 0.8;
  if (word == '-' || word == '–' || word == '—') return 0.3;
  return 0;
}

/// Milliseconds a beat lasts at the slowest pace a line is spread at:
/// beyond it the singer has stopped and the music plays alone.
const _slowBeatMs = 430;

/// When a line starting at [startMs] with [text] stops being sung, for
/// lyrics that only say when lines start.
///
/// Up to the next line ([nextStartMs]) less a short breath; but a line
/// followed by a long gap (a solo, the end of the song) is not stretched
/// over it: it ends once its words have had a slow pace's worth of time.
int estimateLineEndMs(String text, int startMs, int? nextStartMs) {
  var beats = 0.0;
  String? last;
  for (final match in _token.allMatches(text)) {
    final word = match.group(0)!;
    if (last != null) beats += pauseAfter(last);
    beats += wordWeight(word);
    last = word;
  }
  final slow = math.max(900, (beats * _slowBeatMs).round());
  if (nextStartMs == null || nextStartMs <= startMs) return startMs + slow;
  final gap = nextStartMs - startMs;
  if (gap > slow) return startMs + slow;
  return startMs + gap - math.min(gap ~/ 12, 220);
}

/// Spreads [startMs]–[endMs] over the words of [text] by their weight,
/// with a short hold after punctuation. Words follow each other without a
/// gap otherwise, so the light moves at an even pace.
List<WordSpan> estimateWordSpans(String text, int startMs, int endMs) {
  final matches = _token.allMatches(text).toList();
  if (matches.isEmpty) return const [];
  final span = math.max(0, endMs - startMs);
  final weights = <double>[];
  final pauses = <double>[];
  var total = 0.0;
  for (var i = 0; i < matches.length; i++) {
    final word = matches[i].group(0)!;
    final weight = wordWeight(word);
    final pause = i == matches.length - 1 ? 0.0 : pauseAfter(word);
    weights.add(weight);
    pauses.add(pause);
    total += weight + pause;
  }
  final spans = <WordSpan>[];
  var acc = 0.0;
  for (var i = 0; i < matches.length; i++) {
    final from = startMs + (span * acc / total).round();
    acc += weights[i];
    final to = startMs + (span * acc / total).round();
    acc += pauses[i];
    spans.add(
      WordSpan(
        offset: matches[i].start,
        length: matches[i].end - matches[i].start,
        startMs: from,
        endMs: to,
      ),
    );
  }
  return spans;
}

/// The three dots of a pause line, lit evenly from [startMs] to [endMs].
List<WordSpan> pauseDotSpans(int startMs, int endMs) {
  final span = math.max(0, endMs - startMs);
  return [
    for (var i = 0; i < 3; i++)
      WordSpan(
        offset: i * 2,
        length: 1,
        startMs: startMs + span * i ~/ 3,
        endMs: startMs + span * (i + 1) ~/ 3,
      ),
  ];
}

/// The words of a line as its source timed them ([words], sorted here),
/// with an end for each: its own, or the next word's start, or [lineEndMs]
/// for the last one. Returns null when the times make no sense (then the
/// line is estimated like any other).
List<WordSpan>? resolveWordSpans(
  List<LyricWord> words,
  int textLength,
  int lineEndMs,
) {
  if (words.isEmpty) return null;
  final sorted = [...words]..sort((a, b) => a.start.compareTo(b.start));
  final spans = <WordSpan>[];
  for (var i = 0; i < sorted.length; i++) {
    final word = sorted[i];
    if (word.length <= 0 ||
        word.offset < 0 ||
        word.offset + word.length > textLength) {
      return null;
    }
    final start = word.start.inMilliseconds;
    final next = i + 1 < sorted.length
        ? sorted[i + 1].start.inMilliseconds
        : math.max(lineEndMs, start);
    var end = word.end?.inMilliseconds ?? next;
    // A word never runs into the next one, nor backwards.
    if (i + 1 < sorted.length && end > next) end = next;
    if (end < start) end = start;
    spans.add(
      WordSpan(
        offset: word.offset,
        length: word.length,
        startMs: start,
        endMs: end,
      ),
    );
  }
  // Read in the order of the text: a source whose words jump around the
  // line is not one the light can follow.
  for (var i = 1; i < spans.length; i++) {
    if (spans[i].offset < spans[i - 1].offset + spans[i - 1].length) {
      return null;
    }
  }
  return spans;
}

/// How far the light is in a line at [positionMs]: the number of words
/// fully sung plus the fraction of the one being sung, from 0 (nothing
/// yet) to `spans.length` (all of it). Between two words it waits at the
/// end of the first.
double wordProgressAt(List<WordSpan> spans, int positionMs) {
  if (spans.isEmpty) return 0;
  if (positionMs <= spans.first.startMs) return 0;
  if (positionMs >= spans.last.endMs) return spans.length.toDouble();
  // The last word started at or before the position.
  var low = 0, high = spans.length - 1, index = 0;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (spans[mid].startMs <= positionMs) {
      index = mid;
      low = mid + 1;
    } else {
      high = mid - 1;
    }
  }
  final word = spans[index];
  final length = word.endMs - word.startMs;
  if (length <= 0 || positionMs >= word.endMs) return index + 1.0;
  return index + (positionMs - word.startMs) / length;
}

/// The player's position, made even for drawing.
///
/// The player reports its position a few times a second and guesses in
/// between, so the value read each frame wobbles by some milliseconds,
/// sometimes backwards: a light following it would shiver. This follows
/// the real time between frames (times the playback speed) and only leans
/// towards the reported position; a jump (a seek, another song) is taken
/// at once.
class SmoothPlayhead {
  double? _ms;
  int? _reported;

  /// The value last returned, or null before the first [advance].
  int? get valueMs => _ms?.round();

  /// Forget the position (the next [advance] takes the reported one).
  void reset() {
    _ms = null;
    _reported = null;
  }

  /// Moves on by [frameMs] of real time at [rate] and returns the new
  /// position, given the player's [reportedMs]. With [playing] false the
  /// reported position is taken as is.
  int advance(
    int reportedMs, {
    required double frameMs,
    double rate = 1,
    bool playing = true,
  }) {
    final current = _ms;
    final speed = rate.isFinite && rate > 0 ? rate : 1.0;
    final stalled = reportedMs == _reported;
    _reported = reportedMs;
    if (current == null || !playing) {
      _ms = reportedMs.toDouble();
      return reportedMs;
    }
    final scale = math.max<double>(1, speed);
    // A long frame (the app was in the background) is not played through.
    // The same report twice: the player waits (it is loading), and so
    // does the light.
    final step = stalled ? 0.0 : frameMs.clamp(0, 100) * speed;
    final predicted = current + step;
    final error = reportedMs - predicted;
    // A jump: a seek or another song. Going back shows sooner than going
    // on, as the light never moves backwards on its own.
    if (error > 350 * scale || error < -200 * scale) {
      _ms = reportedMs.toDouble();
      return reportedMs;
    }
    // Lean a tenth of the way to the report, never moving backwards and
    // never faster than twice the pace: the light speeds up or slows
    // down a little instead of jumping.
    final next = (predicted + error * 0.1).clamp(current, current + step * 2);
    _ms = next;
    return next.round();
  }
}
