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

import 'package:musify/ongaku/reco/taste_signals.dart' show mainArtistKey;
import 'package:musify/ongaku/storage/title_cleaner.dart'
    show normalizeForMatch;

/// Breeze 2.3: « Radio hors ligne ». An endless, varied queue made only of
/// downloaded songs and phone files: no network at all.
///
/// Pure and seedable: everything it knows comes from [OfflineRadioTaste]
/// and the songs given; the same seed gives the same queue.

/// Songs heard less than this ago come late (only when nothing else is
/// left in a small library).
const offlineRadioRecentWindow = Duration(hours: 3);

/// What the phone knows about the listener, for the ranking. Every part is
/// optional: without it every song weighs the same.
class OfflineRadioTaste {
  const OfflineRadioTaste({
    this.liked = const {},
    this.affinity,
    this.lastPlayed,
    this.playWeight,
    this.now,
  });

  static const none = OfflineRadioTaste();

  /// Ytids of the favourite songs.
  final Set<String> liked;

  /// The taste profile's score of a song (0 unknown, about 0..1).
  final double Function(Map song)? affinity;

  /// When a song was last heard (null: never, or unknown).
  final DateTime? Function(String id)? lastPlayed;

  /// How much a song was heard (decayed plays; 0 never).
  final double Function(String id)? playWeight;

  final DateTime? now;
}

String _idOf(Map song) => song['ytid']?.toString() ?? '';

String _albumOf(Map song) {
  final album = song['album']?.toString() ?? '';
  return album.isEmpty ? '' : normalizeForMatch(album);
}

String _genreOf(Map song) {
  final genre = song['genre']?.toString() ?? '';
  return genre.isEmpty ? '' : normalizeForMatch(genre);
}

/// Picks the songs of the offline radio, one after the other, for ever.
///
/// - never the same song twice in a row (unless the library holds one
///   song), and a song comes back only once most of the others played;
/// - never the same artist twice in a row when another artist is there,
///   and albums are spread;
/// - favourites, songs close to the listener's taste and songs rarely
///   played come more often; songs heard in the last hours come late;
/// - with a [seed] song, its artist, album and genre come first, then the
///   radio opens up to the whole library.
class OfflineRadioPicker {
  OfflineRadioPicker({
    required List<Map> songs,
    this.taste = OfflineRadioTaste.none,
    this.seed,
    int? randomSeed,
    bool Function(Map song)? hidden,
  }) : _random = math.Random(randomSeed) {
    final seen = <String>{};
    for (final song in songs) {
      final id = _idOf(song);
      if (id.isEmpty || !seen.add(id)) continue;
      if (hidden != null && hidden(song)) continue;
      _pool.add(song);
    }
  }

  final OfflineRadioTaste taste;
  final Map? seed;
  final math.Random _random;
  final List<Map> _pool = [];

  /// Ids picked, most recent last (the songs already in the queue count
  /// too: see [remember]).
  final List<String> _history = [];
  final List<String> _artists = [];
  final List<String> _albums = [];
  int _picked = 0;

  /// Songs the radio may play.
  List<Map> get pool => List.unmodifiable(_pool);

  bool get isEmpty => _pool.isEmpty;

  /// Tells the picker that [songs] just played (oldest first), so the next
  /// picks keep away from them.
  void remember(Iterable<Map> songs) {
    for (final song in songs) {
      _note(song);
    }
  }

  void _note(Map song) {
    _history.add(_idOf(song));
    _artists.add(mainArtistKey(song));
    _albums.add(_albumOf(song));
    const keep = 400;
    if (_history.length > keep) {
      _history.removeAt(0);
      _artists.removeAt(0);
      _albums.removeAt(0);
    }
  }

  /// The next [count] songs (fewer only when the library is empty).
  List<Map> next(int count) => [for (var i = 0; i < count; i++) ?pick()];

  /// The next song; null when there is nothing to play.
  Map? pick() {
    if (_pool.isEmpty) return null;
    final candidates = _candidates();
    final chosen = _weighted(candidates);
    _note(chosen);
    _picked++;
    return chosen;
  }

  List<Map> _candidates() {
    final size = _pool.length;
    if (size == 1) return _pool;
    // A song comes back only once most of the library played since.
    final gap = math.min(size - 1, math.max(1, (size * 0.7).floor()));
    final recentIds = _history.length <= gap
        ? _history.toSet()
        : _history.sublist(_history.length - gap).toSet();
    var list = [
      for (final song in _pool)
        if (!recentIds.contains(_idOf(song))) song,
    ];
    if (list.isEmpty) {
      final last = _history.isEmpty ? '' : _history.last;
      list = [
        for (final song in _pool)
          if (_idOf(song) != last) song,
      ];
    }
    // Never the same artist twice in a row when someone else is there.
    final lastArtist = _artists.isEmpty ? '' : _artists.last;
    if (lastArtist.isNotEmpty) {
      final others = [
        for (final song in list)
          if (mainArtistKey(song) != lastArtist) song,
      ];
      if (others.isNotEmpty) list = others;
    }
    return list;
  }

  double _score(Map song) {
    final id = _idOf(song);
    final artist = mainArtistKey(song);
    final album = _albumOf(song);
    var score = 0.0;
    if (taste.liked.contains(id)) score += 0.8;
    final affinity = taste.affinity?.call(song) ?? 0;
    if (affinity.isFinite) score += 0.7 * affinity.clamp(-1.0, 2.0);
    final plays = taste.playWeight?.call(id) ?? 0;
    // Rarely played songs get their turn.
    if (plays.isFinite && plays >= 0) score += 0.5 / (1 + plays);
    final now = taste.now;
    final last = taste.lastPlayed?.call(id);
    if (now != null &&
        last != null &&
        now.difference(last) < offlineRadioRecentWindow) {
      score -= 2.5;
    }
    // The seed's neighbourhood first, the whole library after a while.
    var nearSeed = false;
    final seed = this.seed;
    if (seed != null) {
      final pull = (1 - _picked / 15).clamp(0.0, 1.0);
      if (pull > 0) {
        final seedArtist = mainArtistKey(seed);
        final seedAlbum = _albumOf(seed);
        final seedGenre = _genreOf(seed);
        if (seedArtist.isNotEmpty && artist == seedArtist) {
          score += 2 * pull;
          nearSeed = true;
        }
        if (seedAlbum.isNotEmpty && album == seedAlbum) score += 0.8 * pull;
        if (seedGenre.isNotEmpty && _genreOf(song) == seedGenre) {
          score += 1.6 * pull;
        }
      }
    }
    // Spread artists and albums over the last few songs (the seed's artist
    // still comes every other song at the start).
    final recentArtists = _tail(_artists, 4);
    final recentAlbums = _tail(_albums, 3);
    if (!nearSeed && artist.isNotEmpty && recentArtists.contains(artist)) {
      score -= 0.9;
    }
    if (album.isNotEmpty && recentAlbums.contains(album)) score -= 0.7;
    return score;
  }

  static List<String> _tail(List<String> list, int count) =>
      list.length <= count ? list : list.sublist(list.length - count);

  Map _weighted(List<Map> candidates) {
    if (candidates.length == 1) return candidates.first;
    final weights = [for (final song in candidates) math.exp(_score(song))];
    final total = weights.fold<double>(0, (a, b) => a + b);
    if (!total.isFinite || total <= 0) {
      return candidates[_random.nextInt(candidates.length)];
    }
    var target = _random.nextDouble() * total;
    for (var i = 0; i < candidates.length; i++) {
      target -= weights[i];
      if (target <= 0) return candidates[i];
    }
    return candidates.last;
  }
}
