/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: which lyric line is sung now, and when the next one starts,
/// for the lyrics shown outside the app (the floating bubble and the lock
/// screen). No frame callback: one timer, set for the next line change.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/lyrics/synced_lyrics.dart';

/// How early a line shows, like the lyrics view: the eye is a little slower
/// than the ear.
const bulleLead = Duration(milliseconds: 180);

/// Shown for an instrumental gap, and before the first line.
const bulleMusicNote = '♪';

/// The line sung at one moment, and the one after.
@immutable
class LyricMoment {
  const LyricMoment({
    required this.index,
    required this.line,
    required this.next,
  });

  /// Index of the line in the lyrics; -1 before the first one.
  final int index;

  /// The line, or [bulleMusicNote] for a gap or before the first line.
  final String line;

  /// The next line with words, or empty at the end.
  final String next;

  @override
  bool operator ==(Object other) =>
      other is LyricMoment &&
      other.index == index &&
      other.line == line &&
      other.next == next;

  @override
  int get hashCode => Object.hash(index, line, next);

  @override
  String toString() => 'LyricMoment($index, $line / $next)';
}

String _display(String text) {
  final trimmed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return trimmed.isEmpty ? bulleMusicNote : trimmed;
}

/// The line of [lyrics] at [position] (song time).
LyricMoment lyricMomentAt(TimedLyrics lyrics, Duration position) {
  final lines = lyrics.lines;
  final index = lyrics.indexAt(position + bulleLead);
  var next = '';
  for (var i = index + 1; i < lines.length; i++) {
    final text = lines[i].text.trim();
    if (text.isNotEmpty) {
      next = _display(text);
      break;
    }
  }
  return LyricMoment(
    index: index,
    line: index < 0 ? bulleMusicNote : _display(lines[index].text),
    next: next,
  );
}

/// Real time until the line after the one at [position] starts, playing at
/// [speed]; null after the last line or when the song does not move.
Duration? untilNextLine(TimedLyrics lyrics, Duration position, double speed) {
  if (speed <= 0 || speed.isNaN) return null;
  final index = lyrics.indexAt(position + bulleLead);
  if (index + 1 >= lyrics.lines.length) return null;
  final songTime = lyrics.lines[index + 1].time - bulleLead - position;
  final micros = (songTime.inMicroseconds / speed).ceil();
  // Never a busy loop: at least one frame, even when a line is already due.
  return Duration(microseconds: micros < 16000 ? 16000 : micros);
}

/// The player's position at one moment, as audio_service gives it.
@immutable
class BulleClock {
  const BulleClock({
    required this.playing,
    required this.position,
    required this.updateTime,
    this.speed = 1,
  });

  final bool playing;

  /// Position at [updateTime].
  final Duration position;
  final DateTime updateTime;
  final double speed;

  /// Where the song is at [now]: it goes on at [speed] while it plays.
  Duration positionAt(DateTime now) {
    if (!playing) return position;
    final since = now.difference(updateTime);
    if (since.isNegative) return position;
    return position + since * speed;
  }
}

typedef BulleTimerFactory = Timer Function(
  Duration delay,
  void Function() callback,
);

/// Follows the lines of one song and calls [onChange] when the line
/// changes: after a seek, a speed change, or when the next line is due.
/// Never twice for the same line.
class LyricFollower {
  LyricFollower({
    required this.onChange,
    DateTime Function()? now,
    BulleTimerFactory? timer,
  }) : _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new;

  final void Function(LyricMoment moment) onChange;
  final DateTime Function() _now;
  final BulleTimerFactory _timer;

  TimedLyrics? _lyrics;
  BulleClock? _clock;
  LyricMoment? _last;
  Timer? _pending;

  /// The line last sent, if following.
  LyricMoment? get current => _last;

  bool get isFollowing => _lyrics != null;

  /// Starts following [lyrics] (a new song): the first line comes at once.
  void follow(TimedLyrics lyrics, BulleClock clock) {
    _lyrics = lyrics;
    _clock = clock;
    _last = null;
    _tick();
  }

  /// The player moved (seek, play, pause, speed): checks the line again.
  void update(BulleClock clock) {
    if (_lyrics == null) return;
    _clock = clock;
    _tick();
  }

  /// Stops all work (no lyrics, option off).
  void stop() {
    _pending?.cancel();
    _pending = null;
    _lyrics = null;
    _clock = null;
    _last = null;
  }

  void _tick() {
    _pending?.cancel();
    _pending = null;
    final lyrics = _lyrics;
    final clock = _clock;
    if (lyrics == null || clock == null) return;
    final position = clock.positionAt(_now());
    final moment = lyricMomentAt(lyrics, position);
    if (moment != _last) {
      _last = moment;
      onChange(moment);
    }
    if (!clock.playing) return;
    final wait = untilNextLine(lyrics, position, clock.speed);
    if (wait != null) _pending = _timer(wait, _tick);
  }
}
