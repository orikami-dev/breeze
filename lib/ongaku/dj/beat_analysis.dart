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
import 'dart:typed_data';

/// Breeze 3.0 « Mix DJ »: tempo and beats of a part of a song, measured on
/// the phone from its loudness, pure Dart (no service, no model).
///
/// The native side (`OndeaPlayerBridge.kt`, `audioEnvelope`) decodes the
/// first or last 30 s of a song and returns its level every 10 ms, for the
/// whole band and for the bass (under ~150 Hz). From those levels:
///
/// 1. onset strength: how much the level jumps (log energy flux), bass
///    counted twice (kicks carry the beat);
/// 2. tempo: autocorrelation of the onsets between 60 and 180 BPM, the
///    shortest period that repeats as well as the best one (no half
///    tempo), refined to a fraction of a percent by a comb over the whole
///    part (60 beats in 30 s);
/// 3. beats: the phase of that comb;
/// 4. downbeat: which beat of four carries the most bass; when no beat
///    stands out, the first strong beat of a song (or the last one of its
///    end) is taken as a downbeat, as songs mostly start and end on one.
///
/// A confidence says how clearly the onsets repeat: noise, speech,
/// free-tempo music (classical, ambient) stay low and are not mixed.

/// Levels of a part of a song, one per [windowMs] from [startMs].
class BeatEnvelope {
  const BeatEnvelope({
    required this.startMs,
    required this.windowMs,
    required this.levels,
    this.low,
  });

  /// From the native answer (`startMs`, `windowMs`, `levels`, `low`), or
  /// null when it is not usable.
  static BeatEnvelope? fromMap(Object? map) {
    if (map is! Map) return null;
    final start = map['startMs'];
    final window = map['windowMs'];
    final levels = _levels(map['levels']);
    if (start is! num || window is! num || window < 5 || window > 100) {
      return null;
    }
    if (levels == null || levels.length < 2) return null;
    var low = _levels(map['low']);
    if (low != null && low.length != levels.length) low = null;
    return BeatEnvelope(
      startMs: start.round(),
      windowMs: window.round(),
      levels: levels,
      low: low,
    );
  }

  static List<double>? _levels(Object? raw) {
    if (raw is! List || raw.length > 20000) return null;
    final out = <double>[];
    for (final l in raw) {
      if (l is! num || !l.isFinite) return null;
      out.add(l.toDouble().clamp(-120.0, 6.0));
    }
    return out;
  }

  final int startMs;
  final int windowMs;

  /// Whole band, dBFS (RMS).
  final List<double> levels;

  /// Bass only, dBFS, when the native side measured it.
  final List<double>? low;

  int get endMs => startMs + windowMs * levels.length;

  Map<String, Object> toMap() => {
    'startMs': startMs,
    'windowMs': windowMs,
    'levels': levels,
    'low': ?low,
  };
}

/// Which part of the song: its start (the next song) or its end (the song
/// playing).
enum BeatEdge { head, tail }

/// The beats of a part of a song.
class BeatGrid {
  const BeatGrid({
    required this.bpm,
    required this.beatMs,
    required this.downbeatMs,
    required this.confidence,
    required this.fromMs,
    required this.toMs,
  });

  static BeatGrid? fromMap(Object? map) {
    if (map is! Map) return null;
    final bpm = map['bpm'];
    final beat = map['beat'];
    final down = map['down'];
    final conf = map['conf'];
    final from = map['from'];
    final to = map['to'];
    if (bpm is! num || beat is! num || down is! num || conf is! num) {
      return null;
    }
    if (from is! num || to is! num) return null;
    if (!bpm.isFinite || bpm < 30 || bpm > 300) return null;
    if (!beat.isFinite || !down.isFinite || !conf.isFinite) return null;
    return BeatGrid(
      bpm: bpm.toDouble(),
      beatMs: beat.toDouble(),
      downbeatMs: down.toDouble(),
      confidence: conf.toDouble().clamp(0.0, 1.0),
      fromMs: from.round(),
      toMs: to.round(),
    );
  }

  /// Beats per minute.
  final double bpm;

  /// Time of a beat (ms, song time), the first one of the part.
  final double beatMs;

  /// Time of a downbeat (first beat of a bar of four), the first one of
  /// the part.
  final double downbeatMs;

  /// 0 (no regular beat) to 1 (a click track).
  final double confidence;

  /// The part measured (ms, song time).
  final int fromMs;
  final int toMs;

  /// Length of one beat, in ms.
  double get periodMs => 60000 / bpm;

  /// Song time of beat [k] counted from [downbeatMs] (negative before).
  double beatAt(int k) => downbeatMs + k * periodMs;

  /// The beat index (from [downbeatMs]) at or before [ms].
  int beatIndexAtOrBefore(double ms) =>
      ((ms - downbeatMs) / periodMs + 1e-6).floor();

  /// The same beats seen at twice the tempo (one more between each).
  BeatGrid doubled() => BeatGrid(
    bpm: bpm * 2,
    beatMs: beatMs,
    downbeatMs: downbeatMs,
    confidence: confidence,
    fromMs: fromMs,
    toMs: toMs,
  );

  /// The same beats seen at half the tempo (every other one, from the
  /// downbeat).
  BeatGrid halved() => BeatGrid(
    bpm: bpm / 2,
    beatMs: downbeatMs,
    downbeatMs: downbeatMs,
    confidence: confidence,
    fromMs: fromMs,
    toMs: toMs,
  );

  Map<String, num> toMap() => {
    'bpm': bpm,
    'beat': beatMs,
    'down': downbeatMs,
    'conf': confidence,
    'from': fromMs,
    'to': toMs,
  };

  @override
  String toString() =>
      'BeatGrid(${bpm.toStringAsFixed(2)} BPM, beat ${beatMs.round()} ms, '
      'down ${downbeatMs.round()} ms, conf ${confidence.toStringAsFixed(2)})';
}

/// Slowest and fastest tempos looked for.
const djMinBpm = 58.0;
const djMaxBpm = 185.0;

/// The beats of [envelope], or null when it is silent, too short or has
/// no regular beat. Pure: run it in an isolate ([analyseBeatsMessage]).
BeatGrid? analyseBeats(BeatEnvelope envelope, {BeatEdge edge = BeatEdge.head}) {
  final w = envelope.windowMs.toDouble();
  final n = envelope.levels.length;
  if (n * w < 6000) return null;

  final full = _floored(envelope.levels);
  if (full == null) return null;
  final lowRaw = envelope.low;
  final low = lowRaw == null ? null : _floored(lowRaw);

  // 1. Onsets: rise of the level over the two windows before, the
  // whole band for the beats, the bass for the downbeats.
  final fullOnset = _flux(full);
  final lowOnset = low == null ? null : _flux(low);
  final onset = fullOnset;
  // Minus the local mean (half a second each side): steady loudness
  // changes are not beats.
  final half = math.max(1, (500 / w).round());
  final detrended = _detrend(onset, half);
  final smooth = _smooth(detrended);

  // 2. Tempo: autocorrelation.
  final minLag = 60000 / (djMaxBpm * w);
  final maxLag = 60000 / (djMinBpm * w);
  final top = math.min(n ~/ 2, (maxLag * 2).ceil() + 2);
  if (top <= minLag.ceil() + 2) return null;
  final ac = _autocorrelation(smooth, top);
  if (ac == null) return null;

  // Best peak in the tempo range, with a gentle preference for the usual
  // tempos (around 120 BPM) between equally good periods.
  var best = -1;
  var bestScore = -double.infinity;
  for (var lag = minLag.floor(); lag <= maxLag.ceil() && lag < top - 1; lag++) {
    if (lag < 2) continue;
    if (ac[lag] < ac[lag - 1] || ac[lag] < ac[lag + 1]) continue;
    final bpm = 60000 / (lag * w);
    final score = ac[lag] * _tempoPrior(bpm);
    if (score > bestScore) {
      bestScore = score;
      best = lag;
    }
  }
  if (best < 0 || ac[best] <= 0) return null;
  var period = _peak(ac, best);
  // A period longer than the range (60 BPM and slower): its half.
  while (period > maxLag) {
    period /= 2;
  }

  // 3. Fine tempo and phase: comb over the whole part.
  var comb = _bestComb(smooth, period);
  if (comb == null) return null;
  // Onsets halfway between the beats found (a snare between two kicks)
  // mean the beat is twice as fast: no half tempo.
  while (comb!.period / 2 >= minLag * 0.98) {
    final mid = _combAt(smooth, comb.period, comb.phase + comb.period / 2);
    if (mid - comb.mean < 0.2 * (comb.best - comb.mean)) break;
    final faster = _bestComb(smooth, comb.period / 2);
    if (faster == null) break;
    comb = faster;
  }
  period = comb.period;
  final phase = comb.phase;

  // Confidence: how far the best phase stands above the others, and how
  // well the onsets repeat.
  final contrast = comb.mean <= 0 ? 0.0 : comb.best / comb.mean - 1;
  final repeat = _at(ac, period).clamp(0.0, 1.0);
  // The same beats all along: each third of the part finds its own best
  // phase at that tempo, close to the one of the whole part.
  final steady = _steadiness(smooth, period, phase);
  final confidence =
      ((0.6 * ((contrast - 0.45) / 1.2).clamp(0.0, 1.0) +
                  0.4 * ((repeat - 0.05) / 0.35).clamp(0.0, 1.0)) *
              steady)
          .clamp(0.0, 1.0);

  // 4. Downbeat: the beat of four with the most bass (or level).
  final beats = <double>[];
  for (var t = phase; t < n - 0.5; t += period) {
    beats.add(t);
  }
  if (beats.length < 8) return null;
  final accentSource = lowOnset ?? fullOnset;
  final accents = [for (final b in beats) _window(accentSource, b, 1.5)];
  final levelAt = [for (final b in beats) _window(full, b, 2, max: true)];
  final strongLevel = _percentile(levelAt, 0.7) - 6;
  final scores = List<double>.filled(4, 0);
  final counts = List<int>.filled(4, 0);
  for (var k = 0; k < beats.length; k++) {
    scores[k % 4] += accents[k];
    counts[k % 4]++;
  }
  for (var m = 0; m < 4; m++) {
    scores[m] = counts[m] == 0 ? 0 : scores[m] / counts[m];
  }
  final mean = scores.reduce((a, b) => a + b) / 4;
  // First strong beat (head) or last strong beat (tail): a downbeat.
  int? edgeBeat;
  if (edge == BeatEdge.head) {
    for (var k = 0; k < beats.length; k++) {
      if (levelAt[k] >= strongLevel) {
        edgeBeat = k;
        break;
      }
    }
  } else {
    for (var k = beats.length - 1; k >= 0; k--) {
      if (levelAt[k] >= strongLevel) {
        edgeBeat = k;
        break;
      }
    }
  }
  final edgePhase = edgeBeat == null ? null : edgeBeat % 4;
  var bar = 0;
  var barScore = -double.infinity;
  for (var m = 0; m < 4; m++) {
    final accent = mean <= 0 ? 0.0 : scores[m] / mean - 1;
    final score = accent + (m == edgePhase ? 0.12 : 0);
    if (score > barScore) {
      barScore = score;
      bar = m;
    }
  }

  // Window i holds the sound from i·w to (i+1)·w: an onset in it is
  // half a window in.
  double toMs(double index) => envelope.startMs + (index + 0.5) * w;
  return BeatGrid(
    bpm: 60000 / (period * w),
    beatMs: toMs(phase),
    downbeatMs: toMs(beats[bar]),
    confidence: confidence,
    fromMs: envelope.startMs,
    toMs: envelope.endMs,
  );
}

/// [analyseBeats] for `Isolate.run` / `compute`: a map in, a map out.
Map<String, num>? analyseBeatsMessage(Map<String, Object?> message) {
  final envelope = BeatEnvelope.fromMap(message['envelope']);
  if (envelope == null) return null;
  final edge = message['tail'] == true ? BeatEdge.tail : BeatEdge.head;
  return analyseBeats(envelope, edge: edge)?.toMap();
}

/// Mild preference for usual tempos: log-normal around 120 BPM, wide.
double _tempoPrior(double bpm) {
  final octaves = math.log(bpm / 120) / math.ln2;
  return math.exp(-0.5 * math.pow(octaves / 1.5, 2));
}

/// Levels with a floor 45 dB under the loud parts (the noise under the
/// music is not onsets); null when the part is silent.
Float64List? _floored(List<double> levels) {
  final reference = _reference(levels);
  if (reference < -60) return null;
  final floor = math.max(reference - 45, -80.0);
  return Float64List.fromList([for (final l in levels) math.max(l, floor)]);
}

/// The loud moments of a part (99th percentile), dBFS.
double _reference(List<double> levels) {
  final sorted = [...levels]..sort();
  return sorted[((sorted.length - 1) * 0.99).round()];
}

/// Rises of the level (dB) over the two windows before, less 1 dB (the
/// ripple of steady sound), weighted by how loud they end: a quiet hi-hat
/// counts less than a kick.
Float64List _flux(Float64List levels) {
  final reference = _reference(levels);
  final out = Float64List(levels.length);
  for (var i = 2; i < levels.length; i++) {
    final before = math.max(levels[i - 1], levels[i - 2]);
    final rise = levels[i] - before - 1;
    if (rise <= 0) continue;
    final loud = ((levels[i] - reference + 30) / 30).clamp(0.0, 1.0);
    out[i] = rise * loud * loud;
  }
  return out;
}

Float64List _detrend(Float64List x, int half) {
  final n = x.length;
  final prefix = Float64List(n + 1);
  for (var i = 0; i < n; i++) {
    prefix[i + 1] = prefix[i] + x[i];
  }
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final lo = math.max(0, i - half);
    final hi = math.min(n, i + half + 1);
    final mean = (prefix[hi] - prefix[lo]) / (hi - lo);
    final v = x[i] - mean;
    if (v > 0) out[i] = v;
  }
  return out;
}

Float64List _smooth(Float64List x) {
  final n = x.length;
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final a = i > 0 ? x[i - 1] : x[i];
    final b = i + 1 < n ? x[i + 1] : x[i];
    out[i] = 0.25 * a + 0.5 * x[i] + 0.25 * b;
  }
  return out;
}

/// Normalised autocorrelation (1 at lag 0) for lags under [top]; null for
/// a flat signal.
Float64List? _autocorrelation(Float64List x, int top) {
  final n = x.length;
  var mean = 0.0;
  for (final v in x) {
    mean += v;
  }
  mean /= n;
  final centred = Float64List(n);
  var energy = 0.0;
  for (var i = 0; i < n; i++) {
    centred[i] = x[i] - mean;
    energy += centred[i] * centred[i];
  }
  if (energy <= 1e-9) return null;
  final out = Float64List(top + 1);
  for (var lag = 0; lag <= top; lag++) {
    var sum = 0.0;
    for (var i = lag; i < n; i++) {
      sum += centred[i] * centred[i - lag];
    }
    // Unbiased: fewer products at long lags.
    out[lag] = sum / energy * n / (n - lag);
  }
  return out;
}

/// Linear interpolation of [x] at a fractional index.
double _at(Float64List x, double index) {
  if (index <= 0) return x[0];
  final i = index.floor();
  if (i >= x.length - 1) return x[x.length - 1];
  final f = index - i;
  return x[i] * (1 - f) + x[i + 1] * f;
}

/// Fractional position of the peak at [i] (parabola through 3 points).
double _peak(Float64List x, int i) {
  if (i <= 0 || i >= x.length - 1) return i.toDouble();
  final a = x[i - 1];
  final b = x[i];
  final c = x[i + 1];
  final d = a - 2 * b + c;
  if (d >= 0) return i.toDouble();
  return i + (0.5 * (a - c) / d).clamp(-0.5, 0.5);
}

class _Comb {
  const _Comb(this.period, this.phase, this.best, this.mean);
  final double period;
  final double phase;
  final double best;
  final double mean;
}

/// The period (±2.5 % of [around]) and phase whose beats land on the most
/// onsets over the whole part.
_Comb? _bestComb(Float64List x, double around) {
  final n = x.length;
  _Comb? best;
  final steps = 120;
  for (var s = 0; s <= steps; s++) {
    final period = around * (0.975 + 0.05 * s / steps);
    if (period < 2) continue;
    final beats = ((n - 1) / period).floor();
    if (beats < 6) continue;
    var top = -double.infinity;
    var topPhase = 0.0;
    var sum = 0.0;
    var count = 0;
    for (var phase = 0.0; phase < period; phase += 0.5) {
      var v = 0.0;
      var k = 0;
      for (var t = phase; t < n - 1; t += period) {
        v += _at(x, t);
        k++;
      }
      v /= k;
      sum += v;
      count++;
      if (v > top) {
        top = v;
        topPhase = phase;
      }
    }
    if (best == null || top > best.best) {
      best = _Comb(period, topPhase, top, sum / count);
    }
  }
  return best;
}

/// Mean of [x] on the beats every [period] from [phase].
double _combAt(Float64List x, double period, double phase) {
  var t = phase % period;
  var v = 0.0;
  var k = 0;
  for (; t < x.length - 1; t += period) {
    v += _at(x, t);
    k++;
  }
  return k == 0 ? 0 : v / k;
}

/// 1 when the three thirds of [x] keep the beats at [phase] every
/// [period], less for each third whose beats fall elsewhere.
double _steadiness(Float64List x, double period, double phase) {
  final n = x.length;
  final tolerance = math.max(1.5, period * 0.06);
  var agree = 0;
  for (var part = 0; part < 3; part++) {
    final from = n * part / 3;
    final to = n * (part + 1) / 3;
    var top = -double.infinity;
    var topPhase = 0.0;
    for (var p = 0.0; p < period; p += 0.5) {
      var v = 0.0;
      var k = 0;
      // Beats of this third at phase p (counted from the part's start).
      var t = phase + p + ((from - phase - p) / period).ceil() * period;
      for (; t < to && t < n - 1; t += period) {
        v += _at(x, t);
        k++;
      }
      if (k == 0) continue;
      v /= k;
      if (v > top) {
        top = v;
        topPhase = p;
      }
    }
    final off = math.min(topPhase, period - topPhase);
    if (off <= tolerance) agree++;
  }
  return switch (agree) {
    3 => 1.0,
    2 => 0.35,
    _ => 0.1,
  };
}

/// Mean (or max) of [x] within ±[radius] windows of [index].
double _window(Float64List x, double index, double radius, {bool max = false}) {
  final lo = math.max(0, (index - radius).round());
  final hi = math.min(x.length - 1, (index + radius).round());
  if (hi < lo) return 0;
  var v = max ? -double.infinity : 0.0;
  for (var i = lo; i <= hi; i++) {
    v = max ? math.max(v, x[i]) : v + x[i];
  }
  return max ? v : v / (hi - lo + 1);
}

double _percentile(List<double> values, double p) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * p).round()];
}

/// Breeze 3.0: what the native side computes, in Dart: level (dBFS, RMS)
/// of every [windowMs] of mono PCM samples ([-1, 1]) at [rate] Hz, for the
/// whole band and under [lowHz] (two one-pole low-pass filters). Used by
/// the tests to build envelopes from generated sound, and kept identical
/// to `OndeaPlayerBridge.kt`.
BeatEnvelope envelopeFromPcm(
  Float32List samples,
  int rate, {
  int windowMs = 10,
  double lowHz = 150,
  int startMs = 0,
}) {
  final per = math.max(1, rate * windowMs ~/ 1000);
  final count = samples.length ~/ per;
  final a = 1 - math.exp(-2 * math.pi * lowHz / rate);
  var y1 = 0.0;
  var y2 = 0.0;
  final levels = <double>[];
  final low = <double>[];
  for (var w = 0; w < count; w++) {
    var energy = 0.0;
    var lowEnergy = 0.0;
    for (var i = w * per; i < (w + 1) * per; i++) {
      final s = samples[i].toDouble();
      y1 += a * (s - y1);
      y2 += a * (y1 - y2);
      energy += s * s;
      lowEnergy += y2 * y2;
    }
    levels.add(10 * math.log(energy / per + 1e-12) / math.ln10);
    low.add(10 * math.log(lowEnergy / per + 1e-12) / math.ln10);
  }
  return BeatEnvelope(
    startMs: startMs,
    windowMs: windowMs,
    levels: levels,
    low: low,
  );
}
