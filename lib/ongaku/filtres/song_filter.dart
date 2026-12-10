/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/reco/taste_signals.dart' show mainArtistKey;

/// Breeze 2.3: « Ne plus proposer » and « Masquer les titres explicites ».
///
/// One pure filter, used at every place where the app PROPOSES songs by
/// itself (autoplay, mixes, Home shelves, radio-like queues, related songs,
/// the offline radio). Songs the user looks for (search, an artist's page,
/// an album or playlist opened, likes) stay; only explicit songs are
/// greyed there when the explicit switch is on.
class SongFilter {
  const SongFilter({
    this.songIds = const {},
    this.artistKeys = const {},
    this.hideExplicit = false,
  });

  static const none = SongFilter();

  /// Songs never proposed again (ytids).
  final Set<String> songIds;

  /// Artists never proposed again (keys of `artistKey`).
  final Set<String> artistKeys;

  /// « Masquer les titres explicites ».
  final bool hideExplicit;

  bool get isEmpty => songIds.isEmpty && artistKeys.isEmpty && !hideExplicit;

  /// The song itself or its MAIN artist was set to « Ne plus proposer ».
  /// "A feat. B", "A, B", "A & B": only A counts, so a guest appearance of
  /// a blocked artist does not hide someone else's song.
  bool isBlocked(Map song) {
    if (songIds.isEmpty && artistKeys.isEmpty) return false;
    final id = song['ytid']?.toString() ?? '';
    if (id.isNotEmpty && songIds.contains(id)) return true;
    if (artistKeys.isEmpty) return false;
    final key = mainArtistKey(song);
    return key.isNotEmpty && artistKeys.contains(key);
  }

  /// Explicit and the switch is on: never proposed, never played.
  bool isLockedExplicit(Map song) => hideExplicit && isExplicitSong(song);

  /// Left out of everything the app proposes by itself.
  bool hidesFromProposals(Map song) =>
      isBlocked(song) || isLockedExplicit(song);

  /// [songs] without those [hidesFromProposals] (same list when nothing is
  /// filtered).
  List<T> proposals<T extends Map>(List<T> songs) {
    if (isEmpty) return songs;
    return [
      for (final song in songs)
        if (!hidesFromProposals(song)) song,
    ];
  }
}

/// The parser marked the song explicit (`explicit: true`). Unknown (phone
/// files, servers, free music, old data) counts as not explicit.
bool isExplicitSong(Map song) => song['explicit'] == true;
