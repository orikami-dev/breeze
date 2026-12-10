/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.3 « Mix du jour »: the pure choice of the day's songs. The
/// same inputs on the same day give the same mix (the random order is
/// seeded by the date); the next day gives another one, and yesterday's
/// songs are left for later when there is enough else.
library;

import 'dart:math' as math;

/// Songs in a full mix.
const dailyMixSize = 30;

/// Shares of the mix: favourites, liked songs not heard for a while,
/// discoveries (songs not in the library). What a group cannot fill goes
/// to the others.
const dailyMixShares = (favourites: 0.4, forgotten: 0.25, discoveries: 0.35);

/// A liked song not played for this long is « forgotten ».
const forgottenAfter = Duration(days: 30);

/// How many of the best songs of a group the day's random pick is made
/// from (a few times what is needed, so the best come back more often but
/// not always).
const _window = 3;

/// The groups a song of the mix comes from.
enum DailyMixGroup { favourite, forgotten, discovery }

/// The date as a key and a seed: 2026-12-10 gives 20261210.
int dailySeed(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

String dailyKey(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

String _id(Map song) => song['ytid']?.toString() ?? '';

String _norm(Object? text) => (text?.toString() ?? '')
    .toLowerCase()
    .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// The same song uploaded twice: same main artist and title.
String _songKey(Map song) {
  final artist = _norm(song['artist']).split(' ').take(3).join(' ');
  final title = _norm(song['title']);
  return title.isEmpty ? '' : '$artist|$title';
}

String _artistOf(Map song) {
  final artist = (song['artist']?.toString() ?? '').toLowerCase();
  final main = artist.split(RegExp(r',|&| feat\.? | ft\.? | x ')).first;
  return main.trim();
}

/// The three groups of candidates, from the library and the listening.
///
/// * favourites: the songs heard most ([topSongs], in their order), then
///   the liked songs heard in the last 30 days;
/// * forgotten: liked songs not heard for 30 days (or never);
/// * discoveries: [discoveries] that are not in the library (not liked,
///   not among the songs heard).
///
/// A song is in one group only.
({List<Map> favourites, List<Map> forgotten, List<Map> discoveries})
dailyMixPools({
  required List liked,
  required List topSongs,
  required List recent,
  required List discoveries,
  required DateTime? Function(String id) lastPlayed,
  required DateTime now,
}) {
  final used = <String>{};
  bool take(Map song) {
    final id = _id(song);
    return id.isNotEmpty && used.add(id);
  }

  final recentIds = {
    for (final song in recent)
      if (song is Map) _id(song),
  };
  bool heardLately(Map song) {
    final last = lastPlayed(_id(song));
    if (last != null) return now.difference(last) < forgottenAfter;
    return recentIds.contains(_id(song));
  }

  final favourites = <Map>[
    for (final song in topSongs)
      if (song is Map && take(song)) song,
  ];
  final forgotten = <Map>[];
  for (final song in liked) {
    if (song is! Map || used.contains(_id(song))) continue;
    if (heardLately(song)) {
      if (take(song)) favourites.add(song);
    } else if (take(song)) {
      forgotten.add(song);
    }
  }
  final known = {...used, ...recentIds};
  final fresh = <Map>[];
  for (final song in discoveries) {
    if (song is! Map) continue;
    final id = _id(song);
    if (id.isEmpty || known.contains(id) || !used.add(id)) continue;
    fresh.add(song);
  }
  return (favourites: favourites, forgotten: forgotten, discoveries: fresh);
}

/// How many songs each group gives for a mix of [size]: the shares, then
/// what a short group leaves to the others (discoveries first, then the
/// favourites, then the forgotten songs).
({int favourites, int forgotten, int discoveries}) dailyMixQuotas({
  required int favourites,
  required int forgotten,
  required int discoveries,
  int size = dailyMixSize,
}) {
  final available = [favourites, forgotten, discoveries];
  final total = available.fold<int>(0, (a, b) => a + b);
  final target = math.min(size, total);
  final quotas = [
    (size * dailyMixShares.favourites).round(),
    (size * dailyMixShares.forgotten).round(),
    0,
  ];
  quotas[2] = size - quotas[0] - quotas[1];
  for (var i = 0; i < 3; i++) {
    quotas[i] = math.min(quotas[i], available[i]);
  }
  var left = target - quotas.fold<int>(0, (a, b) => a + b);
  for (final i in const [2, 0, 1]) {
    if (left <= 0) break;
    final extra = math.min(left, available[i] - quotas[i]);
    quotas[i] += extra;
    left -= extra;
  }
  return (favourites: quotas[0], forgotten: quotas[1], discoveries: quotas[2]);
}

/// [count] songs of [pool] for the day: drawn with [random] among the
/// best ([score], ties in the pool's order) within a window a few times
/// [count] wide, the higher ranked more often; songs of [yesterday], of [taken] or that are the same song
/// as one taken come last or not at all.
List<Map> _pick(
  List<Map> pool,
  int count, {
  required math.Random random,
  required double Function(Map song) score,
  required Set<String> yesterday,
  required Set<String> taken,
  required Set<String> takenKeys,
}) {
  if (count <= 0) return const [];
  final ranked = [...pool.indexed]
    ..sort((a, b) {
      final byScore = score(b.$2).compareTo(score(a.$2));
      return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
    });
  final usable = [
    for (final (_, song) in ranked)
      if (!taken.contains(_id(song)) &&
          (_songKey(song).isEmpty || !takenKeys.contains(_songKey(song))))
        song,
  ];
  final notYesterday = [
    for (final song in usable)
      if (!yesterday.contains(_id(song))) song,
  ];
  final wasYesterday = [
    for (final song in usable)
      if (yesterday.contains(_id(song))) song,
  ];
  // A weighted draw: a song high in the ranking is drawn first more often
  // (weight 1 at the top, 1/4 at the edge of the window).
  final window = [
    for (final (rank, song) in notYesterday.take(count * _window).indexed)
      (song, math.pow(random.nextDouble(), (1 + rank / count)).toDouble()),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  final rest = [
    ...notYesterday.skip(count * _window),
    ...wasYesterday..shuffle(random),
  ];
  final result = <Map>[];
  for (final song in [for (final (song, _) in window) song, ...rest]) {
    if (result.length >= count) break;
    final key = _songKey(song);
    if (!taken.add(_id(song))) continue;
    if (key.isNotEmpty && !takenKeys.add(key)) continue;
    result.add(song);
  }
  return result;
}

/// Songs of [songs] in an order where one artist does not play twice in a
/// row when it can be helped; nothing is dropped.
List<Map> spreadDailyMix(List<Map> songs) {
  final pending = [...songs];
  final result = <Map>[];
  String? last;
  while (pending.isNotEmpty) {
    var index = pending.indexWhere((s) {
      final artist = _artistOf(s);
      return artist.isEmpty || artist != last;
    });
    if (index < 0) index = 0;
    final song = pending.removeAt(index);
    result.add(song);
    last = _artistOf(song);
  }
  return result;
}

/// The day's mix: about [size] songs from the three [dailyMixPools]
/// groups, in the [dailyMixShares], chosen and ordered with a random seeded
/// by [day] (same day, same mix), [yesterday]'s songs avoided when
/// possible, no song twice. [excluded] songs (set aside, blocked artist)
/// never come. Groups alternate in the order (a favourite, a discovery, a
/// forgotten song...), then artists are spread.
List<Map> pickDailyMix({
  required DateTime day,
  required List<Map> favourites,
  required List<Map> forgotten,
  required List<Map> discoveries,
  Set<String> yesterday = const {},
  double Function(Map song)? score,
  bool Function(Map song)? excluded,
  int size = dailyMixSize,
}) {
  final random = math.Random(dailySeed(day));
  final rank = score ?? (_) => 0.0;
  List<Map> clean(List<Map> pool) => [
    for (final song in pool)
      if (_id(song).isNotEmpty && !(excluded?.call(song) ?? false)) song,
  ];
  final fav = clean(favourites);
  final old = clean(forgotten);
  final fresh = clean(discoveries);
  final quotas = dailyMixQuotas(
    favourites: fav.length,
    forgotten: old.length,
    discoveries: fresh.length,
    size: size,
  );
  final taken = <String>{};
  final takenKeys = <String>{};
  List<Map> pick(List<Map> pool, int count) => _pick(
    pool,
    count,
    random: random,
    score: rank,
    yesterday: yesterday,
    taken: taken,
    takenKeys: takenKeys,
  );
  final groups = [
    pick(fav, quotas.favourites),
    pick(fresh, quotas.discoveries),
    pick(old, quotas.forgotten),
  ];
  // A pool that lost songs to duplicates: top up from the others.
  var missing =
      math.min(size, fav.length + old.length + fresh.length) -
      groups.fold<int>(0, (sum, g) => sum + g.length);
  for (final (index, pool) in [(1, fresh), (0, fav), (2, old)]) {
    if (missing <= 0) break;
    final more = pick(pool, missing);
    groups[index] = [...groups[index], ...more];
    missing -= more.length;
  }
  // Interleave the groups in proportion, so each part of the mix mixes.
  final total = groups.fold<int>(0, (sum, g) => sum + g.length);
  final woven = <Map>[];
  final positions = [0, 0, 0];
  for (var i = 0; i < total; i++) {
    var best = -1;
    var bestLag = -double.infinity;
    for (var g = 0; g < 3; g++) {
      if (positions[g] >= groups[g].length) continue;
      final lag = (i + 1) * groups[g].length / total - positions[g];
      if (lag > bestLag) {
        bestLag = lag;
        best = g;
      }
    }
    woven.add(groups[best][positions[best]++]);
  }
  return spreadDailyMix(woven);
}

/// The day's mix as kept: its day, its songs, and the songs of the mix
/// before it (to avoid them).
class DailyMix {
  const DailyMix({
    required this.day,
    required this.songs,
    this.previous = const {},
    this.offline = false,
  });

  /// `yyyy-mm-dd`.
  final String day;
  final List<Map<String, dynamic>> songs;

  /// Ids of the mix of the day before.
  final Set<String> previous;

  /// Made offline from the downloads only (not kept: made again online).
  final bool offline;

  Set<String> get ids => {for (final s in songs) _id(s)};

  Map<String, dynamic> toJson() => {
    'v': 1,
    'day': day,
    'songs': songs,
    'previous': previous.toList(),
  };

  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Reads a kept mix; [cleanSong] checks each song (null drops it).
  static DailyMix? fromJson(
    Object? raw,
    Map<String, dynamic>? Function(Object? song) cleanSong,
  ) {
    if (raw is! Map || raw['v'] != 1) return null;
    final day = raw['day'];
    final songs = raw['songs'];
    if (day is! String || !_day.hasMatch(day) || songs is! List) return null;
    final previous = raw['previous'];
    final list = [for (final s in songs.take(100)) ?cleanSong(s)];
    if (list.isEmpty) return null;
    return DailyMix(
      day: day,
      songs: list,
      previous: {
        if (previous is List)
          for (final id in previous.take(100))
            if (id is String) id,
      },
    );
  }
}
