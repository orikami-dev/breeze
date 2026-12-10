/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/filtres/filtres_service.dart';

/// Breeze 2.3: the small calls Musify's files make (`// Breeze 2.3:`).

/// Musify's recommendations ([songs], any list) without the songs set to
/// « Ne plus proposer » or explicit while the explicit switch is on.
List ondeaProposals(List songs) {
  try {
    final filter = OndeaFiltres.filter;
    if (filter.isEmpty) return songs;
    return [
      for (final song in songs)
        if (song is! Map || !filter.hidesFromProposals(song)) song,
    ];
  } catch (_) {
    return songs;
  }
}

/// A song of a list put in the queue is left out: explicit while the
/// explicit switch is on (greyed in lists, never played).
bool ondeaSkipInQueue(Map song) => OndeaFiltres.locked(song);
