/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Égaliseur automatique »: reads AutoEq's result files and
/// turns them into the gains of the app's own bands. Pure functions.
///
/// The files (github.com/jaakkopasanen/AutoEq, `results/<source>/<rig>/
/// <model>/`):
/// - `<model> FixedBandEQ.txt` and `<model> ParametricEQ.txt`:
///   `Preamp: -7.4 dB` then lines like
///   `Filter 1: ON PK Fc 31 Hz Gain 7.0 dB Q 1.41` (PK peaking, LSC low
///   shelf, HSC high shelf);
/// - `<model> GraphicEQ.txt`: one line
///   `GraphicEQ: 20 -0.2; 21 -0.2; ...` (frequency and gain).
library;

import 'dart:math' as math;

enum AutoEqFilterType { peaking, lowShelf, highShelf }

class AutoEqFilter {
  const AutoEqFilter({
    required this.type,
    required this.frequency,
    required this.gain,
    required this.q,
  });

  final AutoEqFilterType type;

  /// Centre or corner frequency, in Hz.
  final double frequency;

  /// In dB.
  final double gain;
  final double q;
}

/// A correction read from one file: filters, or the points of a graphic
/// equalizer.
class AutoEqCurve {
  const AutoEqCurve({
    this.preamp,
    this.filters = const [],
    this.points = const [],
  });

  /// The file's own preamp in dB (negative), when it gives one.
  final double? preamp;
  final List<AutoEqFilter> filters;

  /// (frequency in Hz, gain in dB), rising frequencies.
  final List<(double, double)> points;

  bool get isEmpty => filters.isEmpty && points.isEmpty;
}

/// Limits on what a file may hold: more is not an AutoEq result.
const autoEqMaxFilters = 40;
const autoEqMaxPoints = 400;
const _maxGain = 30.0;

final _preamp = RegExp(
  r'^Preamp:\s*(-?\d+(?:\.\d+)?)\s*dB',
  caseSensitive: false,
);
final _filter = RegExp(
  r'^Filter\s+\d+:\s*(ON|OFF)\s+([A-Z]+)\s+Fc\s+(\d+(?:\.\d+)?)\s*Hz\s+'
  r'Gain\s+(-?\d+(?:\.\d+)?)\s*dB(?:\s+Q\s+(\d+(?:\.\d+)?))?',
  caseSensitive: false,
);

bool _goodFrequency(double f) => f.isFinite && f >= 10 && f <= 24000;
bool _goodGain(double g) => g.isFinite && g.abs() <= _maxGain;

/// Reads a `FixedBandEQ.txt` or `ParametricEQ.txt`. Null when the text
/// holds no usable filter. Filters that are off, of an unknown type or
/// with values out of range are left out.
AutoEqCurve? parseAutoEqFilters(String text) {
  double? preamp;
  final filters = <AutoEqFilter>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final pre = _preamp.firstMatch(line);
    if (pre != null) {
      final value = double.tryParse(pre.group(1)!);
      if (value != null && _goodGain(value)) preamp = value;
      continue;
    }
    final match = _filter.firstMatch(line);
    if (match == null) continue;
    if (match.group(1)!.toUpperCase() != 'ON') continue;
    final type = switch (match.group(2)!.toUpperCase()) {
      'PK' => AutoEqFilterType.peaking,
      'LSC' || 'LS' => AutoEqFilterType.lowShelf,
      'HSC' || 'HS' => AutoEqFilterType.highShelf,
      _ => null,
    };
    final frequency = double.tryParse(match.group(3)!);
    final gain = double.tryParse(match.group(4)!);
    final q = double.tryParse(match.group(5) ?? '0.707');
    if (type == null || frequency == null || gain == null || q == null) {
      continue;
    }
    if (!_goodFrequency(frequency) || !_goodGain(gain)) continue;
    if (!q.isFinite || q < 0.1 || q > 30) continue;
    if (filters.length >= autoEqMaxFilters) break;
    filters.add(
      AutoEqFilter(type: type, frequency: frequency, gain: gain, q: q),
    );
  }
  if (filters.isEmpty) return null;
  return AutoEqCurve(preamp: preamp, filters: filters);
}

/// Reads a `GraphicEQ.txt`. Null when the text holds fewer than two
/// usable points.
AutoEqCurve? parseAutoEqGraphic(String text) {
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (!line.toLowerCase().startsWith('graphiceq:')) continue;
    final points = <(double, double)>[];
    for (final part in line.substring('graphiceq:'.length).split(';')) {
      final pair = part.trim().split(RegExp(r'\s+'));
      if (pair.length != 2) continue;
      final frequency = double.tryParse(pair[0]);
      final gain = double.tryParse(pair[1]);
      if (frequency == null || gain == null) continue;
      if (!_goodFrequency(frequency) || !_goodGain(gain)) continue;
      if (points.isNotEmpty && frequency <= points.last.$1) continue;
      if (points.length >= autoEqMaxPoints) break;
      points.add((frequency, gain));
    }
    if (points.length < 2) return null;
    return AutoEqCurve(points: points);
  }
  return null;
}

/// Reads any of the three files.
AutoEqCurve? parseAutoEq(String text) =>
    parseAutoEqFilters(text) ?? parseAutoEqGraphic(text);

/// Sample rate the filters are worked out at.
const _rate = 48000.0;

/// Gain in dB of one filter at [f] Hz (the usual "cookbook" biquads, as
/// AutoEq and Equalizer APO use them).
double _filterGain(AutoEqFilter filter, double f) {
  final a = math.pow(10, filter.gain / 40).toDouble();
  final w0 = 2 * math.pi * filter.frequency / _rate;
  final cosW0 = math.cos(w0);
  final alpha = math.sin(w0) / (2 * filter.q);
  final double b0, b1, b2, a0, a1, a2;
  switch (filter.type) {
    case AutoEqFilterType.peaking:
      b0 = 1 + alpha * a;
      b1 = -2 * cosW0;
      b2 = 1 - alpha * a;
      a0 = 1 + alpha / a;
      a1 = -2 * cosW0;
      a2 = 1 - alpha / a;
    case AutoEqFilterType.lowShelf:
      final s = 2 * math.sqrt(a) * alpha;
      b0 = a * ((a + 1) - (a - 1) * cosW0 + s);
      b1 = 2 * a * ((a - 1) - (a + 1) * cosW0);
      b2 = a * ((a + 1) - (a - 1) * cosW0 - s);
      a0 = (a + 1) + (a - 1) * cosW0 + s;
      a1 = -2 * ((a - 1) + (a + 1) * cosW0);
      a2 = (a + 1) + (a - 1) * cosW0 - s;
    case AutoEqFilterType.highShelf:
      final s = 2 * math.sqrt(a) * alpha;
      b0 = a * ((a + 1) + (a - 1) * cosW0 + s);
      b1 = -2 * a * ((a - 1) + (a + 1) * cosW0);
      b2 = a * ((a + 1) + (a - 1) * cosW0 - s);
      a0 = (a + 1) - (a - 1) * cosW0 + s;
      a1 = 2 * ((a - 1) - (a + 1) * cosW0);
      a2 = (a + 1) - (a - 1) * cosW0 - s;
  }
  final w = 2 * math.pi * f / _rate;
  final c1 = math.cos(w), s1 = math.sin(w);
  final c2 = math.cos(2 * w), s2 = math.sin(2 * w);
  final numRe = b0 + b1 * c1 + b2 * c2;
  final numIm = -(b1 * s1 + b2 * s2);
  final denRe = a0 + a1 * c1 + a2 * c2;
  final denIm = -(a1 * s1 + a2 * s2);
  final num = numRe * numRe + numIm * numIm;
  final den = denRe * denRe + denIm * denIm;
  if (den <= 0 || num <= 0) return 0;
  return 10 * math.log(num / den) / math.ln10;
}

/// What [curve] does at [f] Hz, in dB (the file's preamp left out).
double autoEqResponse(AutoEqCurve curve, double f) {
  if (curve.filters.isNotEmpty) {
    var total = 0.0;
    for (final filter in curve.filters) {
      total += _filterGain(filter, f);
    }
    return total;
  }
  final points = curve.points;
  if (points.isEmpty) return 0;
  if (f <= points.first.$1) return points.first.$2;
  if (f >= points.last.$1) return points.last.$2;
  // Straight lines between the points, on a logarithmic frequency scale.
  for (var i = 1; i < points.length; i++) {
    final (f1, g1) = points[i];
    if (f > f1) continue;
    final (f0, g0) = points[i - 1];
    final t = math.log(f / f0) / math.log(f1 / f0);
    return g0 + (g1 - g0) * t;
  }
  return points.last.$2;
}

/// A correction on the app's bands.
class AutoEqBands {
  const AutoEqBands({required this.gains, required this.preamp});

  /// Gain per band in dB, preamp included, inside the engine's range.
  final List<double> gains;

  /// What was taken off every band so that none is boosted (dB, zero or
  /// negative): a boost with no room above it would clip.
  final double preamp;
}

/// [curve] on the bands centred on [centres] (Hz, rising): each band takes
/// the mean of what the curve does around its centre (the middle half of
/// the band, which runs from halfway to the band below to halfway to the
/// band above on a logarithmic scale, between 20 Hz and 20 kHz). AutoEq's
/// fixed bands, which have the calibrated sound's own centres, come out
/// almost as written; other files and other centres are read from the
/// curve. Then the preamp: every band is lowered by the largest boost, so
/// the correction never raises the level above the original; and the
/// result is kept inside [min]..[max] dB.
AutoEqBands autoEqToBands(
  AutoEqCurve curve,
  List<double> centres, {
  double min = -12,
  double max = 12,
  int samples = 9,
}) {
  final raw = <double>[];
  for (var i = 0; i < centres.length; i++) {
    final low = i == 0 ? 20.0 : math.sqrt(centres[i - 1] * centres[i]);
    final high = i == centres.length - 1
        ? 20000.0
        : math.sqrt(centres[i] * centres[i + 1]);
    final from = math.sqrt(math.min(low, centres[i]) * centres[i]);
    final to = math.sqrt(math.max(high, centres[i]) * centres[i]);
    var total = 0.0;
    for (var s = 0; s < samples; s++) {
      final t = (s + 0.5) / samples;
      final f = from * math.pow(to / from, t);
      total += autoEqResponse(curve, f.toDouble());
    }
    raw.add(total / samples);
  }
  final boost = raw.fold<double>(0, math.max);
  final preamp = -boost;
  return AutoEqBands(
    gains: [
      for (final gain in raw)
        _round((gain + preamp).clamp(min, max).toDouble()),
    ],
    preamp: _round(preamp),
  );
}

double _round(double value) => (value * 10).roundToDouble() / 10;
