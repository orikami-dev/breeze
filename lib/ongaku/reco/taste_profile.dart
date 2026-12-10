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

import 'package:musify/ongaku/filtres/filtres_service.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';

/// The taste profile: a score per song and per artist, built from the
/// listening signals with a decay in time (half-life about 30 days), and
/// how each artist is heard by moment (morning, afternoon, evening, night;
/// week or weekend). Pure: built from plain lists, tested without Hive.

/// Half-life of a signal: one heard 30 days ago counts half.
const tasteHalfLife = Duration(days: 30);

/// Weight of a signal [age] old: 1 now, ½ after [halfLife], ¼ after two.
double decayWeight(Duration age, {Duration halfLife = tasteHalfLife}) {
  if (age <= Duration.zero) return 1;
  return math.pow(0.5, age.inMilliseconds / halfLife.inMilliseconds).toDouble();
}

/// What one signal says, before decay: a full listen +1, a repeat +0.6
/// more, a like +2, an add to a playlist +1.5, a skip −1, an unlike −2,
/// "Moins comme ça" −3.
double eventValue(TasteEvent event) {
  switch (event.kind) {
    case TasteKind.play:
      if (event.skip) return event.listenedSeconds < 10 ? -1.2 : -1.0;
      var value = event.complete
          ? 1.0
          : (event.end == PlayEnd.stopped && event.fraction < skipMinFraction
                ? 0.15
                : 0.3 + 0.5 * event.fraction);
      if (event.repeat) value += 0.6;
      return value;
    case TasteKind.like:
      return 2;
    case TasteKind.unlike:
      return -2;
    case TasteKind.playlistAdd:
      return 1.5;
    case TasteKind.less:
      return -3;
  }
}

/// A song's score at or above which it counts as known (heard fully at
/// least once lately, or liked).
const familiarSongScore = 0.5;

/// An artist's score at or above which the artist counts as known.
const familiarArtistScore = 1.5;

/// One moment of the week, for the profile by moment.
typedef Moment = ({DayPart part, bool weekend});

Moment momentOf(DateTime time) =>
    (part: dayPartOf(time), weekend: isWeekendDay(time.weekday));

/// An artist the profile finds among the favourites.
class FavoriteArtist {
  const FavoriteArtist({
    required this.key,
    required this.name,
    required this.score,
    this.part,
    this.weekend,
  });

  final String key;
  final String name;
  final double score;

  /// The part of the day the artist is heard most, when clearly so.
  final DayPart? part;

  /// True: mostly at the weekend; false: mostly in the week; null: both.
  final bool? weekend;
}

/// Liked songs and the month's top songs from Musify's statistics, so the
/// profile means something from the first day (they are read, never
/// copied into the signals).
class TastePriors {
  const TastePriors({this.liked = const [], this.topSongs = const []});

  /// The favourites, newest first.
  final List liked;

  /// Songs of the month from the statistics, with their `playCount`.
  final List topSongs;

  static const empty = TastePriors();
}

class _Moments {
  final parts = List<double>.filled(DayPart.values.length, 0);
  final kinds = List<double>.filled(2, 0);
  double total = 0;

  void add(int hour, int weekday, double value) {
    parts[dayPartOfHour(hour).index] += value;
    kinds[isWeekendDay(weekday) ? 1 : 0] += value;
    total += value;
  }
}

class TasteProfile {
  TasteProfile._(
    this._songs,
    this._artists,
    this._names,
    this._skips,
    this._plays,
    this._lastPlayed,
    this._songMoments,
    this._artistMoments,
    this._all,
    this._recentArtists, {
    required this.now,
    required this.halfLife,
    required this.lessLiked,
    required this.blockedArtists,
    Map<String, double> importedSongs = const {},
    // ignore: prefer_initializing_formals
  }) : _importedSongs = importedSongs;

  /// A profile with no taste in it: every song scores 0 and every moment is
  /// neutral. [lessLiked] and [blockedArtists] are the user's own choices
  /// and still apply.
  factory TasteProfile.empty({
    DateTime? now,
    Set<String> lessLiked = const {},
    Set<String> blockedArtists = const {},
  }) => TasteProfile.build(
    const [],
    now: now ?? DateTime.now(),
    lessLiked: lessLiked,
    blockedArtists: blockedArtists,
  );

  /// The profile at [now] from [events] (oldest first), [priors], the
  /// songs set aside ([lessLiked], ytids) and the artists blocked
  /// ([blockedArtists], keys of `artistKey`).
  factory TasteProfile.build(
    List<TasteEvent> events, {
    required DateTime now,
    TastePriors priors = TastePriors.empty,
    Set<String> lessLiked = const {},
    Set<String> blockedArtists = const {},
    Duration halfLife = tasteHalfLife,
    ImportedWeights imported = ImportedWeights.empty,
  }) {
    final songs = <String, double>{};
    final artists = <String, double>{};
    final names = <String, String>{};
    final skips = <String, double>{};
    final plays = <String, double>{};
    final lastPlayed = <String, DateTime>{};
    final songMoments = <String, _Moments>{};
    final artistMoments = <String, _Moments>{};
    final all = _Moments();
    final heard = <String>{};
    final recentArtists = <String>[];

    void addArtists(List<String> artistNames, double value) {
      for (final (index, name) in artistNames.indexed) {
        final key = artistKey(name);
        if (key.isEmpty) continue;
        // Guests count half.
        final share = index == 0 ? 1.0 : 0.5;
        artists[key] = (artists[key] ?? 0) + value * share;
        names.putIfAbsent(key, () => name);
      }
    }

    for (final event in events) {
      final weight = decayWeight(now.difference(event.at), halfLife: halfLife);
      var value = eventValue(event);
      songs[event.id] = (songs[event.id] ?? 0) + value * weight;
      // "Moins comme ça" is about the song more than about its artist.
      if (event.kind == TasteKind.less) value /= 3;
      addArtists(event.artists, value * weight);
      if (event.kind != TasteKind.play) continue;

      heard.add(event.id);
      plays[event.id] = (plays[event.id] ?? 0) + weight;
      if (event.skip) skips[event.id] = (skips[event.id] ?? 0) + weight;
      final last = lastPlayed[event.id];
      if (last == null || event.at.isAfter(last))
        lastPlayed[event.id] = event.at;
      final positive = value > 0 ? value * weight : 0.0;
      if (positive > 0) {
        songMoments
            .putIfAbsent(event.id, _Moments.new)
            .add(event.hour, event.weekday, positive);
        for (final name in event.artists.take(1)) {
          final key = artistKey(name);
          if (key.isEmpty) continue;
          artistMoments
              .putIfAbsent(key, _Moments.new)
              .add(event.hour, event.weekday, positive);
        }
        all.add(event.hour, event.weekday, positive);
      }
    }

    // The last artists heard, newest first (to vary what comes next).
    for (final event in events.reversed) {
      if (event.kind != TasteKind.play || event.skip) continue;
      final key = event.artistKeys.firstOrNull;
      if (key != null) recentArtists.add(key);
      if (recentArtists.length >= 5) break;
    }

    // Favourites: the most recent count most (a long list of old likes
    // does not drown the last ones).
    for (final (index, raw) in priors.liked.indexed) {
      if (raw is! Map) continue;
      final id = raw['ytid']?.toString() ?? '';
      if (id.isEmpty) continue;
      final value = 0.25 + 1.25 * math.pow(0.5, index / 150).toDouble();
      songs[id] = (songs[id] ?? 0) + value;
      addArtists(songArtists(raw), value * 0.8);
    }
    // The statistics' top songs: only for songs the signals have not seen
    // yet (the same plays must not count twice).
    for (final raw in priors.topSongs) {
      if (raw is! Map) continue;
      final id = raw['ytid']?.toString() ?? '';
      if (id.isEmpty || heard.contains(id)) continue;
      final count = raw['playCount'];
      final plays = count is num ? count.toDouble() : 1.0;
      final value = 0.6 * math.log(1 + math.max(1, plays)) / math.ln2;
      songs[id] = (songs[id] ?? 0) + value;
      addArtists(songArtists(raw), value * 0.7);
    }

    // Breeze 2.3: an import (Last.fm), its own source of signals.
    for (final entry in imported.artists.entries) {
      artists[entry.key] = (artists[entry.key] ?? 0) + entry.value;
      names.putIfAbsent(
        entry.key,
        () => imported.names[entry.key] ?? entry.key,
      );
    }

    return TasteProfile._(
      songs,
      artists,
      names,
      skips,
      plays,
      lastPlayed,
      songMoments,
      artistMoments,
      all,
      recentArtists,
      now: now,
      halfLife: halfLife,
      lessLiked: lessLiked,
      blockedArtists: blockedArtists,
      importedSongs: imported.songs,
    );
  }

  final DateTime now;
  final Duration halfLife;
  final Map<String, double> _songs;
  final Map<String, double> _artists;
  final Map<String, String> _names;
  final Map<String, double> _skips;
  final Map<String, double> _plays;
  final Map<String, DateTime> _lastPlayed;
  final Map<String, _Moments> _songMoments;
  final Map<String, _Moments> _artistMoments;
  final _Moments _all;
  final List<String> _recentArtists;

  /// Songs set aside with "Moins comme ça" (ytids).
  final Set<String> lessLiked;

  /// Artists no longer recommended (artist keys).
  final Set<String> blockedArtists;

  /// No signal and no prior: nothing personal to rank with.
  bool get isEmpty => _songs.isEmpty && _artists.isEmpty;

  /// Main artists of the last songs heard (not skipped), newest first.
  List<String> get recentArtists => List.unmodifiable(_recentArtists);

  double songScore(String id) => _songs[id] ?? 0;

  final Map<String, double> _importedSongs;
  final Map<String, double> _importedCache = {};

  /// What an import says of [song] (matched by title and artist).
  double importedSongScore(Map song) {
    if (_importedSongs.isEmpty) return 0;
    final id = '${song['ytid']}\u0000${song['title']}\u0000${song['artist']}';
    final cached = _importedCache[id];
    if (cached != null) return cached;
    final key = songMatchKey(
      song['title']?.toString() ?? '',
      song['artist']?.toString() ?? '',
    );
    final score = key.isEmpty ? 0.0 : _importedSongs[key] ?? 0.0;
    if (_importedCache.length > 4000) _importedCache.clear();
    return _importedCache[id] = score;
  }

  double artistScore(String key) => _artists[key] ?? 0;

  /// The best score among the artists of [song] (main artist full, guests
  /// half).
  double artistScoreOf(Map song) {
    final keys = songArtistKeys(song);
    if (keys.isEmpty) return 0;
    var best = artistScore(keys.first);
    for (final key in keys.skip(1)) {
      best = math.max(best, artistScore(key) * 0.5);
    }
    return best;
  }

  /// Decayed skips of [id] and decayed plays.
  double skipWeight(String id) => _skips[id] ?? 0;
  double playWeight(String id) => _plays[id] ?? 0;

  /// Skipped often lately: at least two skips (decayed) and half the plays.
  bool isFrequentlySkipped(String id) {
    final skips = skipWeight(id);
    if (skips < 1.5) return false;
    return skips >= 0.5 * playWeight(id);
  }

  DateTime? lastPlayed(String id) => _lastPlayed[id];

  /// Heard less than [window] ago.
  bool playedWithin(String id, Duration window) {
    final last = _lastPlayed[id];
    return last != null && now.difference(last) < window;
  }

  bool isBlocked(Map song) => songArtistKeys(song).any(blockedArtists.contains);

  /// Never recommended: an artist blocked, the song set aside or skipped
  /// often. Breeze 2.3: nor a song set to « Ne plus proposer », nor an
  /// explicit one while « Masquer les titres explicites » is on
  /// (`lib/ongaku/filtres/`).
  bool isExcluded(Map song) {
    final id = song['ytid']?.toString() ?? '';
    return lessLiked.contains(id) ||
        isFrequentlySkipped(id) ||
        isBlocked(song) ||
        OndeaFiltres.hides(song);
  }

  /// The song or its main artist is known.
  bool isFamiliar(Map song) {
    final id = song['ytid']?.toString() ?? '';
    if (songScore(id) + importedSongScore(song) >= familiarSongScore) {
      return true;
    }
    final main = songArtistKeys(song).firstOrNull;
    return main != null && artistScore(main) >= familiarArtistScore;
  }

  // ---------------------------------------------------------- moments

  /// How much more [moments] are heard at [moment] than the user's
  /// listening in general (1: as usual, 2: twice as much). Smoothed, so a
  /// few plays do not make an evening artist.
  double _lift(_Moments? moments, Moment moment) {
    if (moments == null || moments.total <= 0 || _all.total <= 0) return 1;
    const smoothing = 2.0;
    double ratio(double mine, double all, double count) {
      final general = (all + 1) / (_all.total + count);
      final share = (mine + smoothing * general) / (moments.total + smoothing);
      return share / general;
    }

    final part = ratio(
      moments.parts[moment.part.index],
      _all.parts[moment.part.index],
      DayPart.values.length.toDouble(),
    );
    final kind = ratio(
      moments.kinds[moment.weekend ? 1 : 0],
      _all.kinds[moment.weekend ? 1 : 0],
      2,
    );
    return (part * kind).clamp(0.35, 3.0);
  }

  /// How fitting the artist [key] is at [at] (1 neutral).
  double artistMoment(String key, DateTime at) =>
      _lift(_artistMoments[key], momentOf(at));

  /// How fitting [song] is at [at] (1 neutral): its own plays and its
  /// main artist's.
  double songMoment(Map song, DateTime at) {
    final moment = momentOf(at);
    final id = song['ytid']?.toString() ?? '';
    final own = _lift(_songMoments[id], moment);
    final main = songArtistKeys(song).firstOrNull;
    final artist = main == null ? 1.0 : _lift(_artistMoments[main], moment);
    return math.sqrt(own * artist);
  }

  /// Whether anything was heard at the moment of [at] (a moment with no
  /// history cannot say what fits it).
  bool knowsMoment(DateTime at) {
    final moment = momentOf(at);
    return _all.parts[moment.part.index] > 0;
  }

  // ---------------------------------------------------------- ranking

  /// How much [song] should be offered at [at]: its score and its main
  /// artist's, weighted by the moment, minus what was skipped.
  double affinity(Map song, {DateTime? at}) {
    final id = song['ytid']?.toString() ?? '';
    final base =
        songScore(id) + importedSongScore(song) + 0.5 * artistScoreOf(song);
    final moment = songMoment(song, at ?? now);
    // A good score grows with the moment; a bad one stays bad.
    final weighted = base > 0 ? base * moment : base;
    return weighted - 0.8 * skipWeight(id);
  }

  /// The artists heard most, best first, with when they are heard.
  List<FavoriteArtist> favoriteArtists({int limit = 12}) {
    final keys =
        _artists.entries
            .where((e) => e.value >= 1 && !blockedArtists.contains(e.key))
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final entry in keys.take(limit))
        FavoriteArtist(
          key: entry.key,
          name: _names[entry.key] ?? entry.key,
          score: entry.value,
          part: _strongPart(_artistMoments[entry.key]),
          weekend: _strongKind(_artistMoments[entry.key]),
        ),
    ];
  }

  /// The name the signals give the artist [key].
  String? artistName(String key) => _names[key];

  DayPart? _strongPart(_Moments? moments) {
    if (moments == null || moments.total < 2) return null;
    var best = 0;
    for (var i = 1; i < moments.parts.length; i++) {
      if (moments.parts[i] > moments.parts[best]) best = i;
    }
    return moments.parts[best] / moments.total >= 0.5
        ? DayPart.values[best]
        : null;
  }

  bool? _strongKind(_Moments? moments) {
    if (moments == null || moments.total < 2 || _all.total <= 0) return null;
    final weekendShare = moments.kinds[1] / moments.total;
    final usual = _all.kinds[1] / _all.total;
    if (weekendShare >= math.max(0.6, usual + 0.25)) return true;
    if (weekendShare <= math.min(0.1, usual - 0.2)) return false;
    return null;
  }
}
