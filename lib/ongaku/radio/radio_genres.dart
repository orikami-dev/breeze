/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:ui' show Color;

/// A genre of the radio directory: its tag there, and two colours for the
/// gradient of its tile (the "Browse" grid of the search page).
class RadioGenre {
  const RadioGenre(this.tag, this.from, this.to);

  /// Tag as the directory writes it (lower case).
  final String tag;
  final Color from;
  final Color to;
}

/// Genres offered as chips on the radio page and tiles under "Browse",
/// the most listened first. Labels: `SourcesStrings.genre(tag)`.
const radioGenres = [
  RadioGenre('pop', Color(0xFFFF375F), Color(0xFFFF9F0A)),
  RadioGenre('rock', Color(0xFF3A3A3C), Color(0xFFD70015)),
  RadioGenre('jazz', Color(0xFF1E3A8A), Color(0xFF0EA5E9)),
  RadioGenre('electronic', Color(0xFF7C3AED), Color(0xFF22D3EE)),
  RadioGenre('hip hop', Color(0xFFB45309), Color(0xFFF59E0B)),
  RadioGenre('classical', Color(0xFF7F1D1D), Color(0xFFD4A373)),
  RadioGenre('news', Color(0xFF334155), Color(0xFF64748B)),
  RadioGenre('chillout', Color(0xFF0F766E), Color(0xFF5EEAD4)),
  RadioGenre('dance', Color(0xFFDB2777), Color(0xFF8B5CF6)),
  RadioGenre('talk', Color(0xFF475569), Color(0xFF0EA5E9)),
  RadioGenre('80s', Color(0xFFE11D48), Color(0xFF6D28D9)),
  RadioGenre('90s', Color(0xFF2563EB), Color(0xFFDB2777)),
  RadioGenre('oldies', Color(0xFF92400E), Color(0xFFFBBF24)),
  RadioGenre('lounge', Color(0xFF581C87), Color(0xFFC084FC)),
  RadioGenre('ambient', Color(0xFF0C4A6E), Color(0xFF7DD3FC)),
  RadioGenre('soul', Color(0xFF9A3412), Color(0xFFFB923C)),
  RadioGenre('funk', Color(0xFFCA8A04), Color(0xFFEC4899)),
  RadioGenre('reggae', Color(0xFF15803D), Color(0xFFEAB308)),
  RadioGenre('latin', Color(0xFFDC2626), Color(0xFFF97316)),
  RadioGenre('world', Color(0xFF0E7490), Color(0xFF84CC16)),
  RadioGenre('metal', Color(0xFF18181B), Color(0xFF71717A)),
  RadioGenre('blues', Color(0xFF1E40AF), Color(0xFF6366F1)),
  RadioGenre('country', Color(0xFF78350F), Color(0xFFD97706)),
  RadioGenre('indie', Color(0xFF065F46), Color(0xFFF472B6)),
  RadioGenre('sports', Color(0xFF166534), Color(0xFF22C55E)),
];

RadioGenre? radioGenreByTag(String tag) {
  final wanted = tag.trim().toLowerCase();
  for (final genre in radioGenres) {
    if (genre.tag == wanted) return genre;
  }
  return null;
}
