/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/recap/year_recap.dart' show OndeaPartOfDay;
import 'package:musify/ongaku/reco/taste_signals.dart' show artistKey;
import 'package:musify/ongaku/stats/monthly_store.dart';

/// Breeze 2.3: what the month recap and the artists' listening show, worked
/// out from [MonthlyStats]. Pure functions: tested with plain data.

/// A song with its plays and seconds over some period.
class RankedSong {
  const RankedSong(this.id, this.song, this.plays, this.seconds);

  final String id;

  /// In Musify's format.
  final Map<String, dynamic> song;
  final int plays;
  final int seconds;
}

/// An artist with their plays and seconds over some period.
class RankedArtist {
  const RankedArtist({
    required this.key,
    required this.name,
    required this.plays,
    required this.seconds,
    required this.song,
  });

  /// [artistKey] of the name.
  final String key;
  final String name;
  final int plays;
  final int seconds;

  /// Their most heard song, for the artwork.
  final Map<String, dynamic> song;
}

/// An album with the seconds heard.
class RankedAlbum {
  const RankedAlbum({
    required this.name,
    required this.artist,
    required this.seconds,
    required this.song,
  });

  final String name;
  final String artist;
  final int seconds;
  final Map<String, dynamic> song;
}

/// Most heard first; then most played; then by name, so ties always come
/// in the same order.
int _bySecondsThenPlays(int sa, int pa, String na, int sb, int pb, String nb) {
  final s = sb.compareTo(sa);
  if (s != 0) return s;
  final p = pb.compareTo(pa);
  if (p != 0) return p;
  return na.toLowerCase().compareTo(nb.toLowerCase());
}

int _minutes(int seconds) => (seconds / Duration.secondsPerMinute).round();

/// Songs of [months] summed, sorted (see [_bySecondsThenPlays]).
List<RankedSong> rankSongs(MonthlyStats stats, Iterable<MonthBucket> months) {
  final plays = <String, int>{};
  final seconds = <String, int>{};
  for (final month in months) {
    for (final e in month.songs.entries) {
      plays[e.key] = (plays[e.key] ?? 0) + e.value.plays;
      seconds[e.key] = (seconds[e.key] ?? 0) + e.value.seconds;
    }
  }
  final songs =
      <RankedSong>[
        for (final id in plays.keys)
          if (stats.songs[id] case final info?)
            RankedSong(id, info.toSong(id), plays[id]!, seconds[id]!),
      ]..sort(
        (a, b) => _bySecondsThenPlays(
          a.seconds,
          a.plays,
          '${a.song['title']}',
          b.seconds,
          b.plays,
          '${b.song['title']}',
        ),
      );
  return songs;
}

/// Artists of [songs] (each song counts for each of its artists, guests
/// included), sorted.
List<RankedArtist> rankArtists(MonthlyStats stats, List<RankedSong> songs) {
  final plays = <String, int>{};
  final seconds = <String, int>{};
  final top = <String, RankedSong>{};
  final names = <String, String>{};
  for (final song in songs) {
    final info = stats.songs[song.id];
    if (info == null) continue;
    for (final (i, key) in info.artistKeys.indexed) {
      plays[key] = (plays[key] ?? 0) + song.plays;
      seconds[key] = (seconds[key] ?? 0) + song.seconds;
      // [songs] is sorted: the first one seen is the most heard.
      top.putIfAbsent(key, () => song);
      if (i == 0) names.putIfAbsent(key, () => info.artist);
    }
  }
  final artists =
      [
        for (final key in plays.keys)
          RankedArtist(
            key: key,
            name: stats.artists[key]?.name ?? names[key] ?? key,
            plays: plays[key]!,
            seconds: seconds[key]!,
            song: top[key]!.song,
          ),
      ]..sort(
        (a, b) => _bySecondsThenPlays(
          a.seconds,
          a.plays,
          a.name,
          b.seconds,
          b.plays,
          b.name,
        ),
      );
  return artists;
}

// ------------------------------------------------------------ month recap

/// The cards of « Récap du mois », in order.
enum MonthRecapCard {
  intro,
  minutes,
  topSong,
  topSongs,
  topArtists,
  topAlbum,
  moment,
  discoveries,
  outro,
  notEnough,
}

/// « Votre mois de novembre »: one calendar month (local time).
class OndeaMonthRecap {
  const OndeaMonthRecap({
    required this.monthKey,
    required this.seconds,
    required this.plays,
    required this.topSongs,
    required this.topArtists,
    required this.distinctSongs,
    required this.distinctArtists,
    this.partialSince,
    this.running = false,
    this.topAlbum,
    this.newSongs,
    this.newArtists,
    this.busiestDay,
    this.favoriteHour,
    this.previousSeconds,
  });

  /// The recap of [monthKey] at [now].
  factory OndeaMonthRecap.of(
    MonthlyStats stats,
    String monthKey, {
    required DateTime now,
  }) {
    final month = stats.months[monthKey] ?? MonthBucket();
    final songs = rankSongs(stats, [month]);
    final artists = rankArtists(stats, songs);
    final first = stats.firstMonthKey;
    final since = stats.since;
    // The first month recorded began on the day 2.3 started counting.
    final partial = first == monthKey && since != null && since.day > 1;
    final running = monthKeyOf(now) == monthKey;

    int? newSongs;
    int? newArtists;
    // In the first month recorded every song is "new": no discovery count.
    if (first != null && monthKey.compareTo(first) > 0) {
      var songsCount = 0;
      for (final id in month.songs.keys) {
        final info = stats.songs[id];
        if (info != null &&
            monthKeyOf(info.first) == monthKey &&
            month.songs[id]!.plays > 0) {
          songsCount++;
        }
      }
      var artistsCount = 0;
      for (final artist in artists) {
        final info = stats.artists[artist.key];
        if (info != null && monthKeyOf(info.first) == monthKey) artistsCount++;
      }
      newSongs = songsCount;
      newArtists = artistsCount;
    }

    DateTime? busiestDay;
    var best = 0;
    final start = monthOfKey(monthKey)!;
    for (var d = 0; d < month.days.length; d++) {
      if (month.days[d] > best) {
        best = month.days[d];
        busiestDay = DateTime(start.year, start.month, d + 1);
      }
    }

    final previousKey = previousMonthKey(monthKey);
    final previous = stats.months[previousKey];
    // Only compared with a month recorded from its first day.
    final previousComplete =
        first != null &&
        (previousKey.compareTo(first) > 0 ||
            (previousKey == first && since != null && since.day == 1));

    return OndeaMonthRecap(
      monthKey: monthKey,
      seconds: month.seconds,
      plays: songs.fold(0, (sum, s) => sum + s.plays),
      topSongs: songs.take(topCount).toList(),
      topArtists: artists.take(topCount).toList(),
      distinctSongs: songs.where((s) => s.plays > 0).length,
      distinctArtists: artists.where((a) => a.plays > 0).length,
      partialSince: partial ? since : null,
      running: running,
      topAlbum: _topAlbum(songs),
      newSongs: newSongs,
      newArtists: newArtists,
      busiestDay: busiestDay,
      favoriteHour: _favoriteHour(month.hours),
      previousSeconds: previousComplete && previous != null
          ? previous.seconds
          : null,
    );
  }

  static const topCount = 5;

  /// Seconds needed before a favourite moment is shown (10 minutes).
  static const minMomentSeconds = 600;

  final String monthKey;
  final int seconds;
  final int plays;
  final List<RankedSong> topSongs;
  final List<RankedArtist> topArtists;
  final int distinctSongs;
  final int distinctArtists;

  /// When the month is the first one recorded, and recording began after
  /// its first day: that day.
  final DateTime? partialSince;

  /// The month is not over.
  final bool running;
  final RankedAlbum? topAlbum;

  /// Songs and artists heard for the first time this month; null for the
  /// first month recorded (everything would be new).
  final int? newSongs;
  final int? newArtists;

  /// The day with the most listening.
  final DateTime? busiestDay;

  /// 0–23, the hour with the most listening (smoothed); null with little
  /// listening.
  final int? favoriteHour;

  /// Seconds of the month before, when it was recorded in full.
  final int? previousSeconds;

  DateTime get month => monthOfKey(monthKey)!;

  int get minutes => _minutes(seconds);

  Map<String, dynamic>? get topSong =>
      topSongs.isEmpty ? null : topSongs.first.song;

  bool get isEmpty => seconds < Duration.secondsPerMinute && topSongs.isEmpty;

  /// Change of minutes from the month before, in percent (+12, -30), or
  /// null when that month is unknown or had no listening.
  int? get changePercent {
    final before = previousSeconds;
    if (before == null || before < Duration.secondsPerMinute) return null;
    return ((seconds - before) * 100 / before).round();
  }

  OndeaPartOfDay? get partOfDay {
    final hour = favoriteHour;
    if (hour == null) return null;
    if (hour >= 5 && hour < 12) return OndeaPartOfDay.morning;
    if (hour >= 12 && hour < 18) return OndeaPartOfDay.afternoon;
    if (hour >= 18 && hour < 23) return OndeaPartOfDay.evening;
    return OndeaPartOfDay.night;
  }

  static RankedAlbum? _topAlbum(List<RankedSong> songs) {
    final seconds = <String, int>{};
    final first = <String, RankedSong>{};
    for (final song in songs) {
      final album = song.song['album']?.toString().trim() ?? '';
      if (album.isEmpty) continue;
      final key =
          '${album.toLowerCase()}\u0000'
          '${artistKey('${song.song['artist']}')}';
      seconds[key] = (seconds[key] ?? 0) + song.seconds;
      first.putIfAbsent(key, () => song);
    }
    if (seconds.isEmpty) return null;
    String? bestKey;
    for (final key in seconds.keys) {
      if (bestKey == null || seconds[key]! > seconds[bestKey]!) bestKey = key;
    }
    final song = first[bestKey]!.song;
    return RankedAlbum(
      name: song['album'].toString().trim(),
      artist: song['artist']?.toString() ?? '',
      seconds: seconds[bestKey]!,
      song: song,
    );
  }

  /// The hour heard most, each hour helped by half of its neighbours so
  /// one late song does not decide alone; ties go to the earliest hour.
  static int? _favoriteHour(List<int> hours) {
    final total = hours.fold(0, (a, b) => a + b);
    if (total < minMomentSeconds) return null;
    double smoothed(int h) =>
        hours[h] + 0.5 * (hours[(h + 23) % 24] + hours[(h + 1) % 24]);
    var best = 0;
    for (var h = 1; h < 24; h++) {
      if (smoothed(h) > smoothed(best)) best = h;
    }
    return best;
  }
}

/// The cards to show for [recap]: only those with something to say.
List<MonthRecapCard> monthRecapCards(OndeaMonthRecap recap) {
  if (recap.isEmpty) return const [MonthRecapCard.notEnough];
  return [
    MonthRecapCard.intro,
    MonthRecapCard.minutes,
    if (recap.topSong != null) MonthRecapCard.topSong,
    if (recap.topSongs.length >= 2) MonthRecapCard.topSongs,
    if (recap.topArtists.length >= 2) MonthRecapCard.topArtists,
    if (recap.topAlbum != null) MonthRecapCard.topAlbum,
    if (recap.busiestDay != null && recap.favoriteHour != null)
      MonthRecapCard.moment,
    if ((recap.newSongs ?? 0) > 0) MonthRecapCard.discoveries,
    MonthRecapCard.outro,
  ];
}

/// Months that have some listening, newest first.
List<String> recordedMonthKeys(MonthlyStats stats) => [
  for (final e in stats.months.entries)
    if (!e.value.isEmpty) e.key,
]..sort((a, b) => b.compareTo(a));

/// The month the home card « Votre mois de … » is about on [now]: the
/// month just ended, during the first [days] days of a month, when it has
/// listening; else null.
String? monthToAnnounce(MonthlyStats stats, DateTime now, {int days = 7}) {
  final local = now.isUtc ? now.toLocal() : now;
  if (local.day > days) return null;
  final key = previousMonthKey(monthKeyOf(local));
  final month = stats.months[key];
  if (month == null || month.seconds < 10 * Duration.secondsPerMinute) {
    return null;
  }
  return key;
}

// ---------------------------------------------------------- artist stats

/// « Vos écoutes » of one artist.
class ArtistListeningStats {
  const ArtistListeningStats({
    required this.key,
    required this.name,
    required this.plays,
    required this.seconds,
    required this.topSongs,
    required this.playsByMonth,
    required this.rank,
    required this.artistCount,
    this.firstHeard,
  });

  final String key;
  final String name;
  final int plays;
  final int seconds;
  final List<RankedSong> topSongs;

  /// Plays of the last 12 months, oldest first, the current month last.
  final List<int> playsByMonth;

  /// 1 for the artist heard most (all months kept).
  final int rank;
  final int artistCount;

  /// The first time heard (since 2.3), when known.
  final DateTime? firstHeard;

  int get minutes => _minutes(seconds);
}

/// Months shown in an artist's sparkline.
const artistSparkMonths = 12;

/// Every artist over every month kept, sorted (see [rankArtists]).
List<RankedArtist> allTimeArtists(MonthlyStats stats) =>
    rankArtists(stats, rankSongs(stats, stats.months.values));

/// « Vos écoutes » of the artist [name] at [now]; null when never heard.
/// [ranking] is [allTimeArtists] (passed when already computed).
ArtistListeningStats? artistListening(
  MonthlyStats stats,
  String name, {
  required DateTime now,
  List<RankedArtist>? ranking,
}) {
  final key = artistKey(name);
  if (key.isEmpty) return null;
  final all = ranking ?? allTimeArtists(stats);
  final index = all.indexWhere((a) => a.key == key);
  if (index < 0) return null;
  final artist = all[index];
  if (artist.plays == 0 && artist.seconds == 0) return null;

  final ids = {
    for (final e in stats.songs.entries)
      if (e.value.artistKeys.contains(key)) e.key,
  };
  final songs = rankSongs(stats, [
    for (final month in stats.months.values)
      MonthBucket(
        songs: {
          for (final e in month.songs.entries)
            if (ids.contains(e.key)) e.key: e.value,
        },
      ),
  ]);

  final local = now.isUtc ? now.toLocal() : now;
  final byMonth = [
    for (var i = artistSparkMonths - 1; i >= 0; i--)
      () {
        final month =
            stats.months[monthKeyOf(DateTime(local.year, local.month - i))];
        if (month == null) return 0;
        var plays = 0;
        for (final e in month.songs.entries) {
          if (ids.contains(e.key)) plays += e.value.plays;
        }
        return plays;
      }(),
  ];

  return ArtistListeningStats(
    key: key,
    name: stats.artists[key]?.name ?? artist.name,
    plays: artist.plays,
    seconds: artist.seconds,
    topSongs: songs.take(5).toList(),
    playsByMonth: byMonth,
    rank: index + 1,
    artistCount: all.length,
    firstHeard: stats.artists[key]?.first,
  );
}
