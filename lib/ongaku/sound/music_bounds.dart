/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

/// Loudness of a part of a song: one level (dBFS, RMS) per [window],
/// from [start]. Measured natively on the start or the end of a song.
class AudioEnvelope {
  const AudioEnvelope({
    required this.start,
    required this.window,
    required this.levels,
  });

  /// From the native answer, or null when it is not usable.
  static AudioEnvelope? fromMap(Object? map) {
    if (map is! Map) return null;
    final start = map['startMs'];
    final window = map['windowMs'];
    final levels = map['levels'];
    if (start is! num || window is! num || window <= 0 || levels is! List) {
      return null;
    }
    final values = <double>[
      for (final l in levels)
        if (l is num && l.isFinite) l.toDouble().clamp(-120.0, 6.0),
    ];
    if (values.length != levels.length || values.isEmpty) return null;
    return AudioEnvelope(
      start: Duration(milliseconds: start.round()),
      window: Duration(milliseconds: window.round()),
      levels: values,
    );
  }

  final Duration start;
  final Duration window;
  final List<double> levels;

  Duration timeOf(int index) => start + window * index;
  Duration get end => timeOf(levels.length);

  /// The loud part of the music here (85th percentile), in dBFS.
  double get reference {
    final sorted = [...levels]..sort();
    return sorted[((sorted.length - 1) * 0.85).round()];
  }
}

/// Below this level (dBFS) a part is silence, whatever the song.
const double _absoluteSilence = -60;

/// Level under which a window counts as silence, for music whose loud
/// parts are at [reference] dBFS: 30 dB below, but never above -40 dBFS
/// (a quiet song is not silence) nor below -60 dBFS.
double silenceThreshold(double reference) =>
    math.max(_absoluteSilence, math.min(reference - 30, -40));

/// Number of windows in a row that make music (not a click).
const _run = 3;

/// Where the music starts in the first seconds of a song ([head]), or
/// null when it starts right away (or nothing can be said).
Duration? musicStartIn(AudioEnvelope head) {
  final reference = head.reference;
  if (reference < _absoluteSilence) return null;
  final threshold = silenceThreshold(reference);
  var run = 0;
  for (var i = 0; i < head.levels.length; i++) {
    if (head.levels[i] >= threshold) {
      run++;
      if (run == _run) {
        final start = head.timeOf(i - _run + 1);
        return start - head.start < const Duration(milliseconds: 300)
            ? null
            : start;
      }
    } else {
      run = 0;
    }
  }
  return null;
}

/// Where the music ends in the last seconds of a song ([tail]) that lasts
/// [length]: null when it plays to the end. When the whole tail is silent,
/// the music ended before it: its start.
Duration? musicEndIn(AudioEnvelope tail, Duration length) {
  final reference = tail.reference;
  if (reference < _absoluteSilence) return tail.start;
  final threshold = silenceThreshold(reference);
  var run = 0;
  for (var i = tail.levels.length - 1; i >= 0; i--) {
    if (tail.levels[i] >= threshold) {
      run++;
      if (run == _run) {
        final end = tail.timeOf(i + _run);
        return length - end < const Duration(milliseconds: 500) ? null : end;
      }
    } else {
      run = 0;
    }
  }
  return tail.start;
}

/// Where a song that fades out on its own starts to fade: the music stays
/// 10 dB or more below its usual level from there to [musicEnd]. Null when
/// it ends at full level (or fades in under two seconds).
Duration? fadeOutStartIn(AudioEnvelope tail, Duration musicEnd) {
  final reference = tail.reference;
  if (reference < _absoluteSilence) return null;
  final quiet = reference - 10;
  final last = math.min(
    tail.levels.length,
    ((musicEnd - tail.start).inMilliseconds / tail.window.inMilliseconds)
        .floor(),
  );
  if (last <= 0) return null;
  // Average over one second, so a single loud beat does not count.
  final span = math.max(
    1,
    (1000 / tail.window.inMilliseconds).round(),
  );
  var from = last;
  for (var i = last - 1; i >= 0; i--) {
    final lo = math.max(0, i - span + 1);
    var sum = 0.0;
    for (var j = lo; j <= i; j++) {
      sum += tail.levels[j];
    }
    if (sum / (i - lo + 1) >= quiet) break;
    from = i;
  }
  final start = tail.timeOf(from);
  return musicEnd - start >= const Duration(seconds: 2) ? start : null;
}

/// Where the music of a song really is.
class MusicBounds {
  const MusicBounds({this.start, this.end, this.fadeOutFrom});

  /// From the envelopes of the start and the end of a song of [length].
  factory MusicBounds.measure({
    AudioEnvelope? head,
    AudioEnvelope? tail,
    required Duration length,
  }) {
    final start = head == null ? null : musicStartIn(head);
    final end = tail == null ? null : musicEndIn(tail, length);
    final fade = tail == null ? null : fadeOutStartIn(tail, end ?? length);
    return MusicBounds(start: start, end: end, fadeOutFrom: fade);
  }

  /// The first sound, when the song opens on silence.
  final Duration? start;

  /// The last sound, when the song closes on silence.
  final Duration? end;

  /// Where the song starts fading out on its own.
  final Duration? fadeOutFrom;
}

/// When and how the two songs cross.
class FadePlan {
  const FadePlan({
    required this.fadeAt,
    required this.fadeEnd,
    required this.nextStart,
  });

  /// The ending song starts to fade out.
  final Duration fadeAt;

  /// The ending song is silent from here (its music ends).
  final Duration fadeEnd;

  /// Where the next song starts (after its silent opening).
  final Duration nextStart;

  double get seconds => (fadeEnd - fadeAt).inMilliseconds / 1000;
}

/// The crossfade between a song of [length] and the next one, for a fade
/// of [fadeSeconds]. With the bounds of the songs, the fade ends when the
/// music ends (not after the silence that follows), the next song starts
/// on its first sound, and in [auto] a song that already fades out on its
/// own starts the transition there (12 seconds at most).
FadePlan planCrossfade({
  required Duration length,
  required double fadeSeconds,
  required bool auto,
  MusicBounds? current,
  MusicBounds? next,
}) {
  var end = current?.end ?? length;
  if (end > length) end = length;
  // Never fade less than half the song.
  if (end < length * 0.5) end = length * 0.5;
  final fade = Duration(milliseconds: (fadeSeconds * 1000).round());
  var fadeAt = end - fade;
  final natural = current?.fadeOutFrom;
  if (auto &&
      natural != null &&
      natural < fadeAt &&
      end - natural <= const Duration(seconds: 12)) {
    fadeAt = natural;
  }
  if (fadeAt < length * 0.5) fadeAt = length * 0.5;
  var nextStart = next?.start ?? Duration.zero;
  // Start a little before the first sound, and never skip a long intro.
  nextStart -= const Duration(milliseconds: 80);
  if (nextStart < Duration.zero ||
      nextStart > const Duration(seconds: 10)) {
    nextStart = Duration.zero;
  }
  return FadePlan(fadeAt: fadeAt, fadeEnd: end, nextStart: nextStart);
}
