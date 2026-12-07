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

import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';

/// What the taste profile does with songs: mixes, weekly discoveries, the
/// next song of the endless radio, the order of "Reprendre". Pure
/// functions over plain song maps, all tested with made-up songs.

/// Share of discoveries in a mix by default (70 % familiar, 30 % new).
const defaultDiscoveryShare = 0.3;

/// Songs heard less than this ago stay out of the mixes.
const mixRecentWindow = Duration(hours: 4);

/// Songs heard less than this ago come last in the endless radio.
const radioRecentWindow = Duration(hours: 6);

/// Songs of the weekly discoveries.
const discoveriesSize = 30;

String _idOf(Map song) => song['ytid']?.toString() ?? '';

/// Main artist key of a song map ('' when unknown).
String songArtistOf(Map song) => mainArtistKey(song);

/// [items] in their order, never more than [maxRun] of the same artist in a
/// row: an item that would make the run too long waits for the next place
/// another artist leaves. What cannot be placed without breaking the rule
/// is left out. Items with no known artist always fit.
List<T> spreadArtists<T>(
  List<T> items,
  String Function(T item) artistOf, {
  int maxRun = 2,
}) {
  final pending = [...items];
  final result = <T>[];
  final artists = <String>[];
  bool fits(String artist) {
    if (artist.isEmpty || artists.length < maxRun) return true;
    for (var i = artists.length - maxRun; i < artists.length; i++) {
      if (artists[i] != artist) return true;
    }
    return false;
  }

  while (pending.isNotEmpty) {
    var index = -1;
    for (var i = 0; i < pending.length; i++) {
      if (fits(artistOf(pending[i]))) {
        index = i;
        break;
      }
    }
    if (index < 0) break;
    final item = pending.removeAt(index);
    result.add(item);
    artists.add(artistOf(item));
  }
  return result;
}

/// Interleaves [familiar] and [discovery] so that about [discoveryShare]
/// of the result are discoveries, spread evenly and never first (F F F D F
/// F D... for 30 %). When one list runs out the other fills the rest.
List<T> blendFamiliar<T>(
  List<T> familiar,
  List<T> discovery, {
  double discoveryShare = defaultDiscoveryShare,
  required int limit,
}) {
  final share = discoveryShare.clamp(0.0, 1.0);
  final result = <T>[];
  var f = 0;
  var d = 0;
  while (result.length < limit &&
      (f < familiar.length || d < discovery.length)) {
    final position = result.length + 1;
    final wanted = (position * share + 1e-9).floor();
    final takeDiscovery =
        d < discovery.length && (d < wanted || f >= familiar.length);
    if (takeDiscovery) {
      result.add(discovery[d++]);
    } else {
      result.add(familiar[f++]);
    }
  }
  return result;
}

/// Monday of the week of [now] (`yyyy-mm-dd`): the weekly discoveries
/// change when it does.
String weekKey(DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  return '${monday.year.toString().padLeft(4, '0')}-'
      '${monday.month.toString().padLeft(2, '0')}-'
      '${monday.day.toString().padLeft(2, '0')}';
}

/// Songs that are neither set aside, skipped often nor by a blocked artist.
List<T> withoutExcluded<T extends Map>(Iterable<T> songs, TasteProfile p) => [
  for (final song in songs)
    if (!p.isExcluded(song)) song,
];

/// Stable sort of [items] by [score], best first.
List<T> _rankStable<T>(List<T> items, double Function(T item) score) {
  final scored =
      [for (final (index, item) in items.indexed) (index, score(item), item)]
        ..sort((a, b) {
          final byScore = b.$2.compareTo(a.$2);
          return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
        });
  return [for (final entry in scored) entry.$3];
}

/// The songs the mixes grow from, best first for the moment [now]: each
/// song's score and its artist's, weighted by how the user listens at this
/// moment, the original order (most played first) breaking ties. Songs
/// set aside, skipped often or by a blocked artist are left out.
List<Map<String, dynamic>> personalSeeds({
  required List<Map<String, dynamic>> candidates,
  required TasteProfile profile,
  required DateTime now,
}) {
  final kept = withoutExcluded(candidates, profile);
  if (profile.isEmpty || kept.length < 2) return kept;
  final count = kept.length;
  final order = {for (final (i, song) in kept.indexed) _idOf(song): i};
  return _rankStable(
    kept,
    (song) =>
        profile.affinity(song, at: now) +
        0.6 * (1 - order[_idOf(song)]! / count),
  );
}

/// One "Mix pour toi": [seeds] and the songs of [familiarPool] by the same
/// artists (the familiar part, best for the moment first), and the
/// [related] songs YouTube Music suggested for the seeds (the discoveries
/// when the user does not know them yet), blended at [discoveryShare].
/// Songs set aside, skipped often, by a blocked artist or heard in the last
/// [recentWindow] are left out; never more than two songs of an artist in
/// a row.
List<Map<String, dynamic>> buildPersonalMix({
  required List<Map<String, dynamic>> seeds,
  required List<Map<String, dynamic>> related,
  required TasteProfile profile,
  required DateTime now,
  List<Map<String, dynamic>> familiarPool = const [],
  double discoveryShare = defaultDiscoveryShare,
  int limit = 30,
  Duration recentWindow = mixRecentWindow,
}) {
  final seen = <String>{};
  bool keep(Map<String, dynamic> song) {
    final id = _idOf(song);
    if (id.isEmpty || !seen.add(id)) return false;
    if (profile.isExcluded(song)) return false;
    return !profile.playedWithin(id, recentWindow);
  }

  final seedArtists = {for (final song in seeds) songArtistOf(song)}
    ..remove('');
  final familiar = <Map<String, dynamic>>[];
  final discovery = <Map<String, dynamic>>[];
  for (final song in seeds) {
    if (keep(song)) familiar.add(song);
  }
  for (final song in familiarPool) {
    if (seedArtists.contains(songArtistOf(song)) && keep(song)) {
      familiar.add(song);
    }
  }
  for (final song in related) {
    if (!keep(song)) continue;
    (profile.isFamiliar(song) ? familiar : discovery).add(song);
  }

  var rankedFamiliar = profile.isEmpty
      ? familiar
      : _rankStable(familiar, (song) => profile.affinity(song, at: now));
  // Too few songs of the seeds' artists: other songs the user knows, best
  // for the moment first, so the share of discoveries holds.
  final wanted = (limit * (1 - discoveryShare.clamp(0.0, 1.0))).ceil();
  if (rankedFamiliar.length < wanted && !profile.isEmpty) {
    final others = [
      for (final song in familiarPool)
        if (!seedArtists.contains(songArtistOf(song)) &&
            profile.isFamiliar(song) &&
            keep(song))
          song,
    ];
    rankedFamiliar = [
      ...rankedFamiliar,
      ..._rankStable(
        others,
        (song) => profile.affinity(song, at: now),
      ).take(wanted - rankedFamiliar.length),
    ];
  }
  // Discoveries keep YouTube Music's order, artists the user skips go last.
  final rankedDiscovery = profile.isEmpty
      ? discovery
      : _rankStable(discovery, (song) {
          final artist = profile.artistScoreOf(song);
          return artist < 0 ? artist : 0;
        });
  final blended = blendFamiliar(
    rankedFamiliar,
    rankedDiscovery,
    discoveryShare: discoveryShare,
    limit: limit * 2,
  );
  return spreadArtists(blended, songArtistOf).take(limit).toList();
}

/// Seeds of the weekly discoveries: the best known song of each favourite
/// artist (from [pool]: favourites, history, top songs), dealt into
/// [groups] groups so each request mixes a few favourites.
List<List<Map<String, dynamic>>> discoverySeedGroups({
  required List<Map<String, dynamic>> pool,
  required TasteProfile profile,
  required DateTime now,
  int groups = 4,
  int perGroup = 4,
}) {
  final usable = withoutExcluded(pool, profile);
  final byArtist = <String, List<Map<String, dynamic>>>{};
  for (final song in usable) {
    final artist = songArtistOf(song);
    if (artist.isEmpty) continue;
    byArtist.putIfAbsent(artist, () => []).add(song);
  }
  final seeds = <Map<String, dynamic>>[];
  final favorites = profile.favoriteArtists(limit: groups * perGroup);
  for (final favorite in favorites) {
    final songs = byArtist.remove(favorite.key);
    if (songs == null || songs.isEmpty) continue;
    seeds.add(
      _rankStable(songs, (song) => profile.affinity(song, at: now)).first,
    );
  }
  // Too few favourites yet: one song of each other artist, in order.
  for (final songs in byArtist.values) {
    if (seeds.length >= groups * perGroup) break;
    seeds.add(songs.first);
  }
  final count = math.min(groups, seeds.length);
  if (count == 0) return const [];
  final result = [for (var i = 0; i < count; i++) <Map<String, dynamic>>[]];
  for (final (index, seed) in seeds.take(groups * perGroup).indexed) {
    result[index % count].add(seed);
  }
  return result;
}

/// The weekly discoveries: songs suggested for the favourites ([answers],
/// one list per seed group, best first; [weights] how much each group
/// counts) by artists the user hears little or not at all. A song
/// suggested by several groups, or high in a list, comes first. Songs
/// already known ([known] ytids, or heard), set aside, skipped or by a
/// blocked artist are left out; at most [perArtist] songs per artist.
List<Map<String, dynamic>> pickDiscoveries({
  required List<List<Map<String, dynamic>>> answers,
  required TasteProfile profile,
  Set<String> known = const {},
  List<double>? weights,
  int limit = discoveriesSize,
  int perArtist = 2,
}) {
  final scores = <String, double>{};
  final songs = <String, Map<String, dynamic>>{};
  for (final (group, answer) in answers.indexed) {
    final weight = weights != null && group < weights.length
        ? weights[group]
        : 1.0;
    for (final (position, song) in answer.indexed) {
      final id = _idOf(song);
      if (id.isEmpty) continue;
      final score = weight * (1 - 0.5 * position / math.max(1, answer.length));
      scores[id] = (scores[id] ?? 0) + score;
      songs.putIfAbsent(id, () => song);
    }
  }
  final candidates = <Map<String, dynamic>>[];
  for (final entry in songs.entries) {
    final song = entry.value;
    if (known.contains(entry.key) || profile.isExcluded(song)) continue;
    if (profile.playWeight(entry.key) > 0 || profile.songScore(entry.key) > 0) {
      continue;
    }
    final artist = songArtistOf(song);
    if (artist.isNotEmpty &&
        profile.artistScore(artist) >= familiarArtistScore) {
      continue;
    }
    candidates.add(song);
  }
  final ranked = _rankStable(candidates, (song) => scores[_idOf(song)]!);
  final perArtistCount = <String, int>{};
  final capped = <Map<String, dynamic>>[];
  for (final song in ranked) {
    final artist = songArtistOf(song);
    final count = perArtistCount[artist] ?? 0;
    if (artist.isNotEmpty && count >= perArtist) continue;
    perArtistCount[artist] = count + 1;
    capped.add(song);
  }
  return spreadArtists(capped, songArtistOf).take(limit).toList();
}

/// The songs YouTube suggests after the current one ([items], in its
/// order), ranked for the endless radio: YouTube's order first, then the
/// taste profile and the moment; songs heard in the last [recentWindow]
/// and the artists just heard come later. Songs set aside, skipped often
/// or by a blocked artist are left out.
List<T> rankRelated<T>(
  List<T> items,
  Map Function(T item) songOf, {
  required TasteProfile profile,
  DateTime? now,
  Duration recentWindow = radioRecentWindow,
}) {
  final kept = [
    for (final item in items)
      if (!profile.isExcluded(songOf(item))) item,
  ];
  if (profile.isEmpty || kept.length < 2) return kept;
  final at = now ?? profile.now;
  final recentArtists = profile.recentArtists.take(2).toList();
  final count = kept.length;
  final scored = [
    for (final (index, item) in kept.indexed)
      (
        item,
        _relatedScore(
          songOf(item),
          index / count,
          profile,
          at,
          recentWindow,
          recentArtists,
        ),
      ),
  ];
  return [for (final entry in _rankStable(scored, (e) => e.$2)) entry.$1];
}

double _relatedScore(
  Map song,
  double place,
  TasteProfile profile,
  DateTime at,
  Duration recentWindow,
  List<String> recentArtists,
) {
  final id = _idOf(song);
  var score = 1 - place;
  // Taste: between −1 and 1 so YouTube's relevance still matters.
  score += 0.8 * _squash(profile.affinity(song, at: at));
  if (profile.playedWithin(id, recentWindow)) score -= 1.5;
  final artist = songArtistOf(song);
  if (artist.isNotEmpty) {
    for (final recent in recentArtists) {
      if (recent == artist) score -= 0.35;
    }
  }
  return score;
}

double _squash(double value) {
  // tanh(value / 3), written out.
  final x = value / 3;
  final e = math.exp(2 * x.clamp(-20.0, 20.0));
  return (e - 1) / (e + 1);
}

/// How fitting [songs] are at [at], as a group (a playlist, the
/// favourites): the mean of their moment, 1 when neutral.
double songsMoment(TasteProfile profile, Iterable songs, DateTime at) {
  var total = 0.0;
  var count = 0;
  for (final song in songs.take(40)) {
    if (song is! Map) continue;
    total += profile.songMoment(song, at);
    count++;
  }
  return count == 0 ? 1 : total / count;
}

/// [items] reordered for the moment: their place in the list counts, and
/// [moment] (1 neutral, 2 twice as fitting) moves them up or down.
List<T> rankForMoment<T>(
  List<T> items,
  double Function(T item) moment, {
  double strength = 0.6,
}) {
  if (items.length < 2) return [...items];
  final count = items.length;
  final positions = <T, int>{};
  for (final (index, item) in items.indexed) {
    positions.putIfAbsent(item, () => index);
  }
  return _rankStable(items, (item) {
    final factor = moment(item);
    final lift = factor > 0 ? math.log(factor) : 0.0;
    return (1 - positions[item]! / count) + strength * lift;
  });
}
