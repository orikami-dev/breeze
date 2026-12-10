/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Couleurs de la pochette »: the one colour a cover gives to
/// the app's accent. Pure functions on pixels, no Flutter binding.
library;

import 'dart:math' as math;
import 'dart:ui' show Color;

/// A pixel counts as coloured from this chroma on (0 to 1: the gap between
/// its strongest and weakest channel). Greys, near-whites and near-blacks
/// stay under it whatever their tint.
const artworkSeedMinChroma = 0.10;

/// A cover has a colour when its coloured pixels weigh this much, per
/// pixel. A grey photo, a white sleeve or a black one stay under it, and a
/// logo covering about a twentieth of a white sleeve passes.
const artworkSeedMinStrength = 0.02;

const _hueBins = 24;

/// The seed colour of a cover from its pixels ([rgba]: four bytes per
/// pixel, a small copy of the picture is enough), or null when the cover
/// has no colour to give (grey, near-white, near-black): the theme then
/// keeps its own accent.
///
/// The hues are counted in [_hueBins] sectors, each pixel weighing by its
/// chroma (to the power 1.5: a large soft area wins over a few vivid
/// pixels, a vivid area wins over a large dull one). The seed is the mean
/// colour of the heaviest sector and its two neighbours.
Color? artworkSeedFromPixels(List<int> rgba) {
  final weight = List<double>.filled(_hueBins, 0);
  final red = List<double>.filled(_hueBins, 0);
  final green = List<double>.filled(_hueBins, 0);
  final blue = List<double>.filled(_hueBins, 0);
  var pixels = 0;

  for (var i = 0; i + 3 < rgba.length; i += 4) {
    if (rgba[i + 3] < 128) continue;
    pixels++;
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final high = math.max(r, math.max(g, b));
    final low = math.min(r, math.min(g, b));
    final chroma = (high - low) / 255;
    if (chroma < artworkSeedMinChroma) continue;
    final double sector;
    if (high == r) {
      sector = ((g - b) / (high - low)) % 6;
    } else if (high == g) {
      sector = (b - r) / (high - low) + 2;
    } else {
      sector = (r - g) / (high - low) + 4;
    }
    final bin = (sector / 6 * _hueBins).floor() % _hueBins;
    final w = chroma * math.sqrt(chroma);
    weight[bin] += w;
    red[bin] += r * w;
    green[bin] += g * w;
    blue[bin] += b * w;
  }
  if (pixels == 0) return null;

  var total = 0.0;
  for (final w in weight) {
    total += w;
  }
  if (total / pixels < artworkSeedMinStrength) return null;

  var best = 0;
  var bestScore = -1.0;
  for (var i = 0; i < _hueBins; i++) {
    final score =
        weight[i] +
        0.5 * (weight[(i + 1) % _hueBins] + weight[(i - 1) % _hueBins]);
    if (score > bestScore) {
      bestScore = score;
      best = i;
    }
  }

  var w = 0.0, r = 0.0, g = 0.0, b = 0.0;
  for (final (offset, share) in const [(-1, 0.5), (0, 1.0), (1, 0.5)]) {
    final i = (best + offset) % _hueBins;
    w += weight[i] * share;
    r += red[i] * share;
    g += green[i] * share;
    b += blue[i] * share;
  }
  if (w <= 0) return null;
  return Color.fromARGB(
    255,
    (r / w).round().clamp(0, 255),
    (g / w).round().clamp(0, 255),
    (b / w).round().clamp(0, 255),
  );
}

/// Whether two seeds give the same accent to the eye: the theme is not
/// changed for so little (two songs of one album, two prints of a cover).
bool sameArtworkSeed(Color? a, Color? b) {
  if (a == null || b == null) return a == b;
  final dr = (a.r - b.r) * 255;
  final dg = (a.g - b.g) * 255;
  final db = (a.b - b.b) * 255;
  return dr * dr + dg * dg + db * db < 14 * 14;
}
