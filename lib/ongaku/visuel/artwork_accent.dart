/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Couleurs de la pochette »: the accent the app takes from a
/// cover's seed colour, readable on the theme's pages whatever the cover.
library;

import 'package:material_ui/material_ui.dart';
import 'package:musify/ongaku/android/widget_glass.dart' show widgetContrast;
import 'package:musify/ongaku/theme/ongaku_palettes.dart';

/// Contrast the accent keeps as a text or an icon on the page and on its
/// cards, and that texts and icons keep on an accent surface (WCAG AA).
const artworkAccentTextContrast = 4.5;

/// Contrast the accent keeps on the theme's fills (chips, soft buttons),
/// the WCAG level for parts of the interface.
const artworkAccentFillContrast = 3.0;

/// The accent of a cover and the colour of what is written on it.
@immutable
class ArtworkAccent {
  const ArtworkAccent(this.accent, this.onAccent);

  final Color accent;

  /// Black or white, whichever reads best on [accent].
  final Color onAccent;

  @override
  bool operator ==(Object other) =>
      other is ArtworkAccent &&
      other.accent == accent &&
      other.onAccent == onAccent;

  @override
  int get hashCode => Object.hash(accent, onAccent);
}

/// The soft accent surface (`primaryContainer`): the accent laid lightly
/// over the theme's cards.
Color artworkAccentSoft(Color accent, OngakuNeutrals neutrals, bool dark) =>
    Color.alphaBlend(
      accent.withValues(alpha: dark ? 0.22 : 0.12),
      neutrals.grouped,
    );

/// Black or white for what is written on [surface]: the one with the
/// higher contrast (always above 4.5 for an opaque colour).
Color readableOn(Color surface) =>
    widgetContrast(Colors.white, surface) >=
        widgetContrast(Colors.black, surface)
    ? Colors.white
    : Colors.black;

/// The accent for [seed] on a theme's day or night ([neutrals], [dark]).
///
/// The cover gives the hue; the saturation is kept lively (a pastel or a
/// dull cover still gives an accent that reads as one); the lightness is
/// moved, lighter by night and deeper by day, until the accent holds
/// [artworkAccentTextContrast] on the page and its cards and
/// [artworkAccentFillContrast] on the fills and on its own soft surface.
ArtworkAccent artworkAccent(
  Color seed, {
  required bool dark,
  required OngakuNeutrals neutrals,
}) {
  final hsl = HSLColor.fromColor(seed.withValues(alpha: 1));
  final base = hsl.withSaturation(
    hsl.saturation.clamp(dark ? 0.55 : 0.6, dark ? 0.9 : 0.85),
  );

  bool holds(Color accent) =>
      widgetContrast(accent, neutrals.background) >=
          artworkAccentTextContrast &&
      widgetContrast(accent, neutrals.grouped) >= artworkAccentTextContrast &&
      widgetContrast(accent, neutrals.fill) >=
          (dark ? artworkAccentTextContrast : artworkAccentFillContrast) &&
      widgetContrast(accent, artworkAccentSoft(accent, neutrals, dark)) >=
          artworkAccentFillContrast;

  // By night from a clear tone up to nearly white, by day from a deep tone
  // down to nearly black: the first that holds is the liveliest that does.
  final start = hsl.lightness.clamp(dark ? 0.6 : 0.3, dark ? 0.72 : 0.46);
  final step = dark ? 0.01 : -0.01;
  var accent = base.withLightness(start).toColor();
  for (var l = start; l > 0.04 && l < 0.96; l += step) {
    accent = base.withLightness(l).toColor();
    if (holds(accent)) break;
  }
  if (!holds(accent)) accent = dark ? Colors.white : Colors.black;
  return ArtworkAccent(accent, readableOn(accent));
}

/// The WCAG contrast of two opaque colours (1 to 21): the helper the
/// widgets' glass already uses.
double artworkContrast(Color a, Color b) => widgetContrast(a, b);
