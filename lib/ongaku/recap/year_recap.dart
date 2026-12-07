/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/home/you_stats.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/utilities/listening_stats_utils.dart';

/// When the listener mostly plays music.
enum OndeaPartOfDay { morning, afternoon, evening, night }

/// The cards of "Ton année en musique", in the order they are shown.
enum OndeaRecapCard {
  intro,
  minutes,
  topSong,
  topSongs,
  topArtists,
  moment,
  discoveries,
  genre,
  outro,

  /// Alone, when there is nothing to show yet.
  notEnough,
}

/// "Ton année en musique": a year of Musify's listening statistics (the
/// same data as the Vous page), summed month by month.
///
/// The statistics keep every song of the current month but only the 15
/// most played of each earlier month, and one "last played" time per song
/// and month: song counts are lower bounds and the favourite moment is an
/// estimate.
class OndeaYearRecap {
  const OndeaYearRecap({
    required this.year,
    required this.yearRunning,
    required this.totalSeconds,
    required this.minutes,
    required this.plays,
    required this.topSongs,
    required this.topArtists,
    required this.distinctSongs,
    required this.distinctArtists,
    required this.minutesByMonth,
    this.favoriteWeekday,
    this.favoriteHour,
    this.topGenre,
    this.topMonthKey,
  });

  /// Builds the recap of [year] from Musify's months (`{'2026-03': {
  /// 'totalSeconds': .., 'songs': {ytid: {...}}}}`). Months of other
  /// years are ignored.
  factory OndeaYearRecap.fromMonths(
    int year,
    Map<String, dynamic> months, {
    DateTime? now,
  }) {
    final yearMonths = <String, dynamic>{
      for (final entry in months.entries)
        if (_monthYear(entry.key) == year && entry.value is Map)
          entry.key: entry.value,
    };

    var totalSeconds = 0;
    final minutesByMonth = <String, int>{};
    for (final entry in yearMonths.entries) {
      final month = Map<String, dynamic>.from(entry.value as Map);
      final seconds = monthTotalSeconds(month);
      totalSeconds += seconds;
      final shown = monthDisplayMinutes(month);
      if (shown > 0) minutesByMonth[entry.key] = shown;
    }

    final songs = annualListeningSongsFromMonths(yearMonths, limit: 1 << 30);
    final minutes = listeningStatsDisplayMinutes(
      totalSeconds,
      hasQualifiedSongs: songs.isNotEmpty,
    );
    final listening = MonthListening(minutes, songs);

    final (weekday, hour) = _favoriteMoment(yearMonths);
    String? topMonth;
    if (minutesByMonth.length >= 2) {
      topMonth = minutesByMonth.entries
          .reduce((a, b) => b.value > a.value ? b : a)
          .key;
    }

    return OndeaYearRecap(
      year: year,
      yearRunning: (now ?? DateTime.now()).year <= year,
      totalSeconds: totalSeconds,
      minutes: minutes,
      plays: listening.plays,
      topSongs: songs.take(topCount).toList(),
      topArtists: listening.artists.take(topCount).toList(),
      distinctSongs: songs.length,
      distinctArtists: listening.artists.length,
      minutesByMonth: minutesByMonth,
      favoriteWeekday: weekday,
      favoriteHour: hour,
      topGenre: _topGenre(songs),
      topMonthKey: topMonth,
    );
  }

  /// Songs and artists in the top lists.
  static const topCount = 5;

  /// Listening times needed before a favourite day and hour are shown.
  static const minMomentSamples = 3;

  /// Songs with a genre needed before a genre of the year is shown.
  static const minGenreSongs = 3;

  final int year;

  /// True while the year is not over (the recap covers up to today).
  final bool yearRunning;
  final int totalSeconds;
  final int minutes;
  final int plays;
  final List<Map<String, dynamic>> topSongs;
  final List<ArtistListening> topArtists;
  final int distinctSongs;
  final int distinctArtists;

  /// Minutes of each month that has some, by key (`2026-03`).
  final Map<String, int> minutesByMonth;

  /// [DateTime.monday] to [DateTime.sunday].
  final int? favoriteWeekday;

  /// 0 to 23.
  final int? favoriteHour;
  final String? topGenre;

  /// The month with the most listening, when there are at least two.
  final String? topMonthKey;

  Map<String, dynamic>? get topSong => topSongs.isEmpty ? null : topSongs[0];

  /// Nothing worth a card: less than a minute and no song played through.
  bool get isEmpty =>
      totalSeconds < Duration.secondsPerMinute && topSongs.isEmpty;

  /// Some listening, but little: the last card says the recap will grow.
  bool get isThin => !isEmpty && (minutes < 30 || distinctSongs < 3);

  int get hours => minutes ~/ 60;
  int get days => minutes ~/ (60 * 24);

  OndeaPartOfDay? get partOfDay {
    final hour = favoriteHour;
    if (hour == null) return null;
    if (hour >= 5 && hour < 12) return OndeaPartOfDay.morning;
    if (hour >= 12 && hour < 18) return OndeaPartOfDay.afternoon;
    if (hour >= 18 && hour < 23) return OndeaPartOfDay.evening;
    return OndeaPartOfDay.night;
  }

  /// The year the recap is about on [now]: in January, the year that just
  /// ended (as Musify's annual recap).
  static int yearFor(DateTime now) => listeningStatsAnnualYear(now);

  /// The recap of the year shown on [now], from the app's statistics.
  static OndeaYearRecap load({DateTime? now, ListeningStatsService? service}) {
    final date = now ?? DateTime.now();
    final stats = service ?? listeningStatsService;
    final year = yearFor(date);
    final months = <String, dynamic>{};
    for (var m = 1; m <= 12; m++) {
      final key = '$year-${m.toString().padLeft(2, '0')}';
      final month = stats.monthStats(key);
      if (month != null) months[key] = month;
    }
    return OndeaYearRecap.fromMonths(year, months, now: date);
  }

  static int? _monthYear(String key) {
    final parts = key.split('-');
    if (parts.length != 2) return null;
    final month = int.tryParse(parts[1]);
    if (month == null || month < 1 || month > 12) return null;
    return int.tryParse(parts[0]);
  }

  /// Day of the week and hour when the most listening happened, weighted
  /// by the time each song was heard. Each song of each month carries its
  /// last listening time only, hence an estimate; hours are smoothed with
  /// their neighbours so one late night does not decide alone.
  static (int?, int?) _favoriteMoment(Map<String, dynamic> months) {
    final days = List<double>.filled(8, 0);
    final hours = List<double>.filled(24, 0);
    var samples = 0;
    for (final month in months.values) {
      final songs = (month as Map)['songs'];
      if (songs is! Map) continue;
      for (final song in songs.values) {
        if (song is! Map) continue;
        final date = DateTime.tryParse(song['lastPlayed']?.toString() ?? '');
        if (date == null) continue;
        final local = date.isUtc ? date.toLocal() : date;
        final seconds = _int(song['seconds']);
        final weight = seconds > 0 ? seconds.toDouble() : 1.0;
        days[local.weekday] += weight;
        hours[local.hour] += weight;
        samples++;
      }
    }
    if (samples < minMomentSamples) return (null, null);

    var bestDay = 1;
    for (var d = 2; d <= 7; d++) {
      if (days[d] > days[bestDay]) bestDay = d;
    }
    double smoothed(int h) =>
        hours[h] + 0.5 * (hours[(h + 23) % 24] + hours[(h + 1) % 24]);
    var bestHour = 0;
    for (var h = 1; h < 24; h++) {
      if (smoothed(h) > smoothed(bestHour)) bestHour = h;
    }
    return (bestDay, bestHour);
  }

  /// The genre heard the longest, when songs carry one (local files with
  /// tags, for instance); null otherwise.
  static String? _topGenre(List<Map<String, dynamic>> songs) {
    final seconds = <String, int>{};
    final names = <String, String>{};
    var tagged = 0;
    for (final song in songs) {
      final genre = song['genre']?.toString().trim() ?? '';
      if (genre.isEmpty) continue;
      tagged++;
      final key = genre.toLowerCase();
      names.putIfAbsent(key, () => genre);
      seconds[key] =
          (seconds[key] ?? 0) + _int(song['seconds']).clamp(1, 1 << 30);
    }
    if (tagged < minGenreSongs || seconds.isEmpty) return null;
    final best = seconds.entries.reduce((a, b) => b.value > a.value ? b : a);
    final name = names[best.key]!;
    // Tags are often all lower case: "jazz" is shown as "Jazz".
    return name == name.toLowerCase()
        ? name[0].toUpperCase() + name.substring(1)
        : name;
  }
}

/// The cards to show for [recap]: only those with something to say.
List<OndeaRecapCard> ondeaRecapCards(OndeaYearRecap recap) {
  if (recap.isEmpty) return const [OndeaRecapCard.notEnough];
  return [
    OndeaRecapCard.intro,
    OndeaRecapCard.minutes,
    if (recap.topSong != null) OndeaRecapCard.topSong,
    if (recap.topSongs.length >= 2) OndeaRecapCard.topSongs,
    if (recap.topArtists.length >= 2) OndeaRecapCard.topArtists,
    if (recap.favoriteWeekday != null && recap.favoriteHour != null)
      OndeaRecapCard.moment,
    if (recap.distinctSongs >= 3) OndeaRecapCard.discoveries,
    if (recap.topGenre != null) OndeaRecapCard.genre,
    OndeaRecapCard.outro,
  ];
}

/// Whether the home banner "Ton année" is due: in December and January
/// (in January, about the year that just ended).
bool ondeaRecapSeason(DateTime now) =>
    now.month == DateTime.december || now.month == DateTime.january;

int _int(dynamic value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '') ?? 0;
