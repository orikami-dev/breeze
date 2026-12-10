/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:musify/ongaku/dj/beat_analysis.dart';
import 'package:musify/ongaku/sources/source_ids.dart';

/// Breeze 3.0 « Mix DJ »: when two songs can be beat-matched, and how.

/// Tempos further apart than this are not stretched (8 %).
const djMaxStretch = 0.08;

/// Below this confidence a song's beats are not trusted.
const djMinConfidence = 0.5;

/// What the mix knows about one song.
class DjSong {
  const DjSong({
    required this.length,
    this.grid,
    this.musicStart,
    this.musicEnd,
    this.fadeOutFrom,
  });

  final Duration length;

  /// Beats of its end (the song playing) or of its start (the next one).
  final BeatGrid? grid;

  /// First sound (next song) and last sound (song playing), when the song
  /// opens or closes on silence.
  final Duration? musicStart;
  final Duration? musicEnd;

  /// Where it starts fading out on its own.
  final Duration? fadeOutFrom;
}

/// Why two songs are not beat-matched.
enum DjRefusal {
  /// One of them is not measured (yet).
  unknown,

  /// Live, classical, speech, radio, very short or very long.
  excluded,

  /// No clear beat in one of them.
  noBeat,

  /// Tempos too far apart.
  tempo,

  /// Not enough music at the end for the mix.
  room,
}

/// The beat-matched transition between the song playing ("out") and the
/// next one ("in"). Times are song times; "beat" counts the outgoing
/// song's beats from [outAlign] (0), the downbeat where the incoming
/// song's first downbeat lands.
class DjTransition {
  const DjTransition({
    required this.rate,
    required this.beats,
    required this.preroll,
    required this.outAlign,
    required this.inAlign,
    required this.outBeat,
  });

  /// Speed of the incoming song while the two play together (1: none).
  final double rate;

  /// Length of the mix, in beats (8 or 16).
  final int beats;

  /// Beats of the incoming song before its first downbeat (its pickup).
  final int preroll;

  /// Downbeat of the outgoing song where the two downbeats meet.
  final Duration outAlign;

  /// First downbeat of the incoming song.
  final Duration inAlign;

  /// One beat of the outgoing song.
  final Duration outBeat;

  /// Beats taken to bring the incoming song back to its own speed.
  static const restoreBeats = 8;

  /// One beat of the incoming song, in its own time.
  Duration get inBeat => outBeat * rate;

  /// The incoming song starts (outgoing time).
  Duration get fadeAt => outAlign - outBeat * preroll;

  /// The incoming song starts from here.
  Duration get inStart {
    final start = inAlign - inBeat * preroll;
    return start < Duration.zero ? Duration.zero : start;
  }

  /// Bass swap: the middle of the mix.
  Duration get swapAt => outAlign + outBeat * (beats / 2);

  /// The outgoing song is silent from here.
  Duration get mixEnd => outAlign + outBeat * beats;

  /// Beat position of outgoing time [out] (0 at [outAlign]).
  double beatOf(Duration out) =>
      (out - outAlign).inMicroseconds / outBeat.inMicroseconds;

  /// Where the incoming song should be when the outgoing one is at [out].
  Duration expectedIn(Duration out) => inAlign + (out - outAlign) * rate;

  /// Volume of the incoming song at [beat] (0 to 1): rises from its first
  /// beat to the middle of the mix, then full.
  double incomingVolume(double beat, {required bool bassSwap}) {
    final half = beats / 2;
    final u = ((beat + preroll) / (half + preroll)).clamp(0.0, 1.0);
    // With its bass cut until the swap it can rise fully; without, it
    // stays under the outgoing song until the middle.
    final top = bassSwap ? 1.0 : 0.7;
    if (beat >= half) {
      if (bassSwap) return 1;
      // The last 0.3 over one beat after the middle.
      return top + (1 - top) * ((beat - half) / 1).clamp(0.0, 1.0);
    }
    return top * math.sin(u * math.pi / 2);
  }

  /// Volume of the outgoing song at [beat]: full until the middle, then
  /// down to silence at the end of the mix (never a cut).
  double outgoingVolume(double beat) {
    final half = beats / 2;
    if (beat <= half) return 1;
    final u = ((beat - half) / half).clamp(0.0, 1.0);
    return math.cos(u * math.pi / 2);
  }

  /// Bass cut (dB, positive) of the incoming song at [beat]: full cut until
  /// the swap, then none.
  double incomingBassCut(double beat) => beat < beats / 2 ? djBassCut : 0;

  /// Bass cut of the outgoing song: none until the swap.
  double outgoingBassCut(double beat) => beat < beats / 2 ? 0 : djBassCut;

  /// Speed of the incoming song (factor of the user's speed) [beat] after
  /// the start of the mix: [rate] during the mix, then back to 1 over
  /// [restoreBeats] beats.
  double speedAt(double beat) {
    if (beat <= beats) return rate;
    final u = ((beat - beats) / restoreBeats).clamp(0.0, 1.0);
    // Smooth start and end.
    final eased = u * u * (3 - 2 * u);
    return rate + (1 - rate) * eased;
  }

  @override
  String toString() =>
      'DjTransition(rate ${rate.toStringAsFixed(4)}, $beats beats, '
      'preroll $preroll, out ${outAlign.inMilliseconds} ms, '
      'in ${inAlign.inMilliseconds} ms)';
}

/// How much the bass is lowered during a bass swap, in dB.
const djBassCut = 12.0;

/// The decision for two songs: a transition, or why not.
class DjDecision {
  const DjDecision.mix(DjTransition this.transition) : refusal = null;
  const DjDecision.refuse(DjRefusal this.refusal) : transition = null;

  final DjTransition? transition;
  final DjRefusal? refusal;

  bool get mixes => transition != null;
}

/// The incoming grid seen at the outgoing tempo (its double or half when
/// that is closer), and the speed factor that matches them; null when no
/// match is within [maxStretch].
(BeatGrid, double)? djMatchTempo(
  BeatGrid out,
  BeatGrid into, {
  double maxStretch = djMaxStretch,
}) {
  (BeatGrid, double)? best;
  for (final candidate in [into, into.doubled(), into.halved()]) {
    final rate = out.bpm / candidate.bpm;
    if ((rate - 1).abs() > maxStretch) continue;
    if (best == null || (rate - 1).abs() < (best.$2 - 1).abs()) {
      best = (candidate, rate);
    }
  }
  if (best == null) return null;
  // Under 0.1 %: no stretch at all (the phase lock follows the drift).
  if ((best.$2 - 1).abs() < 0.001) return (best.$1, 1.0);
  return best;
}

/// The transition from [out] (the song playing) into [into] (the next one),
/// or why there is none.
DjDecision planDjTransition(DjSong out, DjSong into) {
  final outGrid = out.grid;
  final inGrid = into.grid;
  if (outGrid == null || inGrid == null) {
    return const DjDecision.refuse(DjRefusal.unknown);
  }
  if (outGrid.confidence < djMinConfidence ||
      inGrid.confidence < djMinConfidence) {
    return const DjDecision.refuse(DjRefusal.noBeat);
  }
  final match = djMatchTempo(outGrid, inGrid);
  if (match == null) return const DjDecision.refuse(DjRefusal.tempo);
  final (grid, rate) = match;

  final period = outGrid.periodMs;
  final length = out.length.inMilliseconds.toDouble();
  // Where the mix must be over: the end of the music, or a little into a
  // song's own fade out (it gets too quiet after).
  var end = math.min(
    length,
    (out.musicEnd?.inMilliseconds ?? length).toDouble(),
  );
  final fade = out.fadeOutFrom;
  if (fade != null) {
    end = math.min(end, fade.inMilliseconds + 8 * period);
  }

  // 16 beats when they last 14 s at most (a phrase), else 8.
  final beats = 16 * period <= 14000 ? 16 : 8;

  // The last downbeat of the outgoing song (bars of four from the measured
  // downbeat) from which the mix fits before the end.
  final lastBar = ((end - beats * period - outGrid.downbeatMs) / (4 * period))
      .floor();
  final align = outGrid.downbeatMs + lastBar * 4 * period;

  // The incoming song: its first downbeat at or after its first sound,
  // with the beats before it (at most three) as a pickup.
  final inPeriod = grid.periodMs;
  final start = (into.musicStart?.inMilliseconds ?? 0).toDouble();
  var inDown = grid.downbeatMs;
  // Back to the earliest downbeat after the first sound...
  while (inDown - 4 * inPeriod >= start - 30) {
    inDown -= 4 * inPeriod;
  }
  // ...or forward when the measured one is before it.
  while (inDown < start - 30) {
    inDown += 4 * inPeriod;
  }
  final preroll = ((inDown - start + 30) / inPeriod).floor().clamp(0, 3);

  final fadeAt = align - preroll * period;
  // Room: within the part measured, in the second half of the song, and
  // the mix not ending well before the music does (nothing important cut).
  if (fadeAt < outGrid.fromMs - 4 * period ||
      fadeAt < length / 2 ||
      align + beats * period > end + 1 ||
      end - (align + beats * period) > 4 * period + 1500) {
    return const DjDecision.refuse(DjRefusal.room);
  }
  // The incoming song's first downbeat within its first 30 s.
  if (inDown > 30000) return const DjDecision.refuse(DjRefusal.room);

  return DjDecision.mix(
    DjTransition(
      rate: rate,
      beats: beats,
      preroll: preroll,
      outAlign: Duration(microseconds: (align * 1000).round()),
      inAlign: Duration(microseconds: (inDown * 1000).round()),
      outBeat: Duration(microseconds: (period * 1000).round()),
    ),
  );
}

final _live = RegExp(
  r'([(\[\-–—]\s*(live|en direct|en concert|unplugged|concert)\b)'
  r'|\blive (at|from|in|on|à|au)\b'
  r'|\b(mtv unplugged|live session|session live)\b',
  caseSensitive: false,
);

final _classical = RegExp(
  r'\b(symphon(y|ie|ies)|concerto|sonat(a|e)|op\.\s*\d|opus \d|bwv\s*\d|'
  r'k\.\s*\d{2,3}|hob\.|nocturne|pr[eé]lude|requiem|adagio|allegro|'
  r'andante|largo|scherzo|quartet|quatuor|cantat(a|e)|oratori(o|um))\b',
  caseSensitive: false,
);

final _speech = RegExp(
  r'\b(podcast|episode|épisode|interview|audiobook|livre audio|chapter|'
  r'chapitre|lecture|conférence|conference|talk|speech|discours|asmr|'
  r'meditation|méditation|sleep sounds|white noise|bruit blanc)\b',
  caseSensitive: false,
);

/// Songs never beat-matched: radios and other live streams, podcasts,
/// live recordings, classical music, speech, under a minute or over
/// fifteen minutes. Reads Musify's song map or a media item's extras.
bool djExcluded({
  required String? id,
  required String title,
  String album = '',
  String artist = '',
  Duration? length,
  bool isLive = false,
}) {
  if (isLive) return true;
  final source = ondeaSourceOf(id);
  if (source == 'podcast' || source == 'radio') return true;
  if (length != null &&
      (length < const Duration(minutes: 1) ||
          length > const Duration(minutes: 15))) {
    return true;
  }
  final text = '$title $album';
  if (_live.hasMatch(text)) return true;
  if (_classical.hasMatch('$text $artist')) return true;
  if (_speech.hasMatch(text)) return true;
  return false;
}
