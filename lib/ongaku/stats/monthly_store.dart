/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/reco/taste_signals.dart'
    show artistKey, songArtists;
import 'package:musify/utilities/listening_stats_utils.dart'
    show listeningStatsMonthKey;

/// Breeze 2.3: listening month by month, kept from 2.3 on.
///
/// Musify's statistics keep every song of the current month but only the
/// 15 most played of each earlier month: not enough for a month's recap or
/// an artist's listening. This store keeps, for each month (24 at most),
/// the time heard, each song's plays and seconds, the time by hour of the
/// day and by day of the month; and, once per song and per artist, the
/// title, the artwork and the first time it was heard. Local time
/// everywhere. Saved in the `user` box, so it is in backups.

/// Months kept, the current one included.
const monthlyKeptMonths = 24;

/// Songs kept in one month (the least heard go first).
const monthlyMaxSongsPerMonth = 2000;

/// Artists remembered (their name and the first time they were heard).
const monthlyMaxArtists = 5000;

const _maxText = 200;
const _maxPath = 1000;

String _cut(String text, [int max = _maxText]) {
  final trimmed = text.trim();
  return trimmed.length <= max ? trimmed : trimmed.substring(0, max);
}

final _monthKey = RegExp(r'^(\d{4})-(\d{2})$');

/// The `yyyy-mm` key of [date] in local time.
String monthKeyOf(DateTime date) =>
    listeningStatsMonthKey(date.isUtc ? date.toLocal() : date);

/// The first day of the month [key] (`2026-11`), or null.
DateTime? monthOfKey(String key) {
  final match = _monthKey.firstMatch(key);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  if (month < 1 || month > 12) return null;
  return DateTime(year, month);
}

/// The key of the month before [key].
String previousMonthKey(String key) {
  final month = monthOfKey(key)!;
  return monthKeyOf(DateTime(month.year, month.month - 1));
}

/// Number of days in the month [key].
int daysInMonthKey(String key) {
  final month = monthOfKey(key)!;
  return DateTime(month.year, month.month + 1, 0).day;
}

int _int(Object? value) =>
    value is int ? value : (value is num ? value.toInt() : 0);

List<int> _ints(Object? raw, int length) {
  final out = List<int>.filled(length, 0);
  if (raw is List) {
    for (var i = 0; i < raw.length && i < length; i++) {
      final v = _int(raw[i]);
      out[i] = v < 0 ? 0 : v;
    }
  }
  return out;
}

/// One song in one month.
class MonthSong {
  MonthSong({this.plays = 0, this.seconds = 0});

  int plays;
  int seconds;
}

/// One month of listening.
class MonthBucket {
  MonthBucket({
    this.seconds = 0,
    Map<String, MonthSong>? songs,
    List<int>? hours,
    List<int>? days,
  }) : songs = songs ?? {},
       hours = hours ?? List<int>.filled(24, 0),
       days = days ?? List<int>.filled(31, 0);

  /// Seconds heard in the month (every song, played through or not).
  int seconds;

  /// By ytid.
  final Map<String, MonthSong> songs;

  /// Seconds heard by hour of the day (0–23, local time).
  final List<int> hours;

  /// Seconds heard by day of the month (index 0 is the 1st).
  final List<int> days;

  bool get isEmpty => seconds == 0 && songs.isEmpty;

  Map<String, Object> toJson() => {
    's': seconds,
    'p': {
      for (final e in songs.entries) e.key: [e.value.plays, e.value.seconds],
    },
    'h': hours,
    'd': days,
  };

  static MonthBucket fromJson(Object? raw) {
    if (raw is! Map) return MonthBucket();
    final songs = <String, MonthSong>{};
    final p = raw['p'];
    if (p is Map) {
      for (final e in p.entries) {
        final id = e.key;
        final v = e.value;
        if (id is! String || !isSignalSongId(id) || v is! List) continue;
        if (v.length < 2) continue;
        final plays = _int(v[0]);
        final seconds = _int(v[1]);
        if (plays < 0 || seconds < 0) continue;
        songs[id] = MonthSong(plays: plays, seconds: seconds);
      }
    }
    final seconds = _int(raw['s']);
    return MonthBucket(
      seconds: seconds < 0 ? 0 : seconds,
      songs: songs,
      hours: _ints(raw['h'], 24),
      days: _ints(raw['d'], 31),
    );
  }
}

final _safeId = RegExp(r'^[A-Za-z0-9_\-.:]{1,160}$');

/// Whether [id] can be a song id here (YouTube ids, `local_...`,
/// `src:<source>:<id>`).
bool isSignalSongId(String id) => _safeId.hasMatch(id);

/// What is remembered of a song.
class SongInfo {
  SongInfo({
    required this.title,
    required this.artist,
    required this.first,
    this.album = '',
    this.image = '',
    this.lowResImage = '',
    this.artworkPath = '',
    this.duration = 0,
    List<String>? artistKeys,
  }) : artistKeys = artistKeys ?? keysOfArtist(artist, title);

  String title;
  String artist;
  String album;
  String image;
  String lowResImage;
  String artworkPath;
  int duration;

  /// First time heard (local time).
  final DateTime first;

  /// Keys ([artistKey]) of the song's artists, main one first.
  List<String> artistKeys;

  /// The song in Musify's format (to play it or show its artwork).
  Map<String, dynamic> toSong(String id) => {
    'ytid': id,
    'title': title,
    'artist': artist,
    if (album.isNotEmpty) 'album': album,
    if (image.isNotEmpty) 'image': image,
    if (lowResImage.isNotEmpty) 'lowResImage': lowResImage,
    if (artworkPath.isNotEmpty) ...{
      'artworkPath': artworkPath,
      'artWorkPath': artworkPath,
    },
    if (duration > 0) 'duration': duration,
    if (id.startsWith('local_')) 'isLocal': true,
  };

  Map<String, Object> toJson() => {
    't': title,
    'a': artist,
    if (album.isNotEmpty) 'al': album,
    if (image.isNotEmpty) 'i': image,
    if (lowResImage.isNotEmpty) 'li': lowResImage,
    if (artworkPath.isNotEmpty) 'ap': artworkPath,
    if (duration > 0) 'du': duration,
    'f': first.millisecondsSinceEpoch,
    'k': artistKeys,
  };

  static SongInfo? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['t'];
    final artist = raw['a'];
    final first = raw['f'];
    if (title is! String || artist is! String || first is! int) return null;
    String text(Object? v, [int max = _maxText]) =>
        v is String ? _cut(v, max) : '';
    final keys = raw['k'];
    return SongInfo(
      title: _cut(title),
      artist: _cut(artist),
      album: text(raw['al']),
      image: text(raw['i'], _maxPath),
      lowResImage: text(raw['li'], _maxPath),
      artworkPath: text(raw['ap'], _maxPath),
      duration: _int(raw['du']).clamp(0, 1 << 20),
      first: DateTime.fromMillisecondsSinceEpoch(first),
      artistKeys: keys is List
          ? [
              for (final k in keys.take(6))
                if (k is String && k.isNotEmpty && k.length <= _maxText) k,
            ]
          : null,
    );
  }
}

/// The artist keys of a song by [artist] called [title].
List<String> keysOfArtist(String artist, String title) => [
  for (final name in songArtists({'artist': artist, 'title': title}).take(6))
    if (artistKey(name).isNotEmpty) artistKey(name),
];

/// What is remembered of an artist.
class ArtistInfo {
  ArtistInfo({required this.name, required this.first});

  final String name;

  /// First time heard (local time).
  final DateTime first;
}

/// Everything kept: months, songs and artists. Changed by [addTime] and
/// [addSong]; pure (no Hive), so it is tested with plain dates.
class MonthlyStats {
  MonthlyStats({
    this.since,
    Map<String, MonthBucket>? months,
    Map<String, SongInfo>? songs,
    Map<String, ArtistInfo>? artists,
  }) : months = months ?? {},
       songs = songs ?? {},
       artists = artists ?? {};

  /// When the first listening was recorded (2.3 or later); null when
  /// nothing was recorded yet.
  DateTime? since;

  /// By key (`2026-11`).
  final Map<String, MonthBucket> months;

  /// By ytid.
  final Map<String, SongInfo> songs;

  /// By [artistKey].
  final Map<String, ArtistInfo> artists;

  bool get isEmpty => months.values.every((m) => m.isEmpty);

  /// The month of [since]: only partly recorded.
  String? get firstMonthKey => since == null ? null : monthKeyOf(since!);

  /// [seconds] of listening at [at] (any song).
  void addTime(int seconds, DateTime at) {
    if (seconds <= 0) return;
    final local = at.isUtc ? at.toLocal() : at;
    since ??= local;
    final month = months.putIfAbsent(monthKeyOf(local), MonthBucket.new);
    month.seconds += seconds;
    month.hours[local.hour] += seconds;
    month.days[local.day - 1] += seconds;
  }

  /// [seconds] more of [song] at [at]; [play] when it just counted as a
  /// play (heard long enough, as Musify's statistics count).
  void addSong(Map song, int seconds, DateTime at, {required bool play}) {
    final id = song['ytid']?.toString() ?? '';
    if (!isSignalSongId(id) || (seconds <= 0 && !play)) return;
    final title = _cut(song['title']?.toString() ?? '');
    final artist = _cut(song['artist']?.toString() ?? '');
    final local = at.isUtc ? at.toLocal() : at;
    since ??= local;
    final key = monthKeyOf(local);
    final month = months.putIfAbsent(key, MonthBucket.new);
    final entry = month.songs.putIfAbsent(id, MonthSong.new);
    if (play) entry.plays++;
    if (seconds > 0) entry.seconds += seconds;

    final info = songs[id];
    if (info == null) {
      songs[id] = SongInfo(title: title, artist: artist, first: local);
    } else if (title.isNotEmpty && artist.isNotEmpty) {
      if (info.artist != artist || info.title != title) {
        info.artistKeys = keysOfArtist(artist, title);
      }
      info
        ..title = title
        ..artist = artist;
    }
    final kept = songs[id]!;
    String text(Object? v, [int max = _maxText]) =>
        v is String ? _cut(v, max) : '';
    final album = text(song['album']);
    if (album.isNotEmpty) kept.album = album;
    final image = text(song['image'], _maxPath);
    if (image.isNotEmpty) kept.image = image;
    final low = text(song['lowResImage'], _maxPath);
    if (low.isNotEmpty) kept.lowResImage = low;
    final path = text(song['artworkPath'] ?? song['artWorkPath'], _maxPath);
    if (path.isNotEmpty) kept.artworkPath = path;
    final duration = song['duration'];
    if (duration is int && duration > 0 && duration < 1 << 20) {
      kept.duration = duration;
    }

    if (play) {
      final names = songArtists({'artist': artist, 'title': title});
      for (final name in names.take(6)) {
        final k = artistKey(name);
        if (k.isEmpty || artists.containsKey(k)) continue;
        artists[k] = ArtistInfo(name: _cut(name), first: local);
      }
    }
    if (month.songs.length > monthlyMaxSongsPerMonth + 50) {
      _trimMonth(month, keep: id);
    }
  }

  void _trimMonth(MonthBucket month, {String? keep}) {
    final sorted = month.songs.entries.toList()
      ..sort((a, b) {
        final bySeconds = b.value.seconds.compareTo(a.value.seconds);
        return bySeconds != 0
            ? bySeconds
            : b.value.plays.compareTo(a.value.plays);
      });
    for (final e in sorted.skip(monthlyMaxSongsPerMonth)) {
      if (e.key != keep) month.songs.remove(e.key);
    }
  }

  /// Keeps the last [monthlyKeptMonths] months up to [now], the songs they
  /// name and at most [monthlyMaxArtists] artists.
  void prune(DateTime now) {
    final local = now.isUtc ? now.toLocal() : now;
    final oldest = monthKeyOf(
      DateTime(local.year, local.month - (monthlyKeptMonths - 1)),
    );
    months.removeWhere(
      (key, month) => key.compareTo(oldest) < 0 || month.isEmpty,
    );
    for (final month in months.values) {
      if (month.songs.length > monthlyMaxSongsPerMonth) _trimMonth(month);
    }
    final named = <String>{for (final m in months.values) ...m.songs.keys};
    songs.removeWhere((id, _) => !named.contains(id));
    if (artists.length > monthlyMaxArtists) {
      final byAge = artists.entries.toList()
        ..sort((a, b) => b.value.first.compareTo(a.value.first));
      artists
        ..clear()
        ..addEntries(byAge.take(monthlyMaxArtists));
    }
  }

  Map<String, Object> toJson() => {
    'v': 1,
    if (since != null) 'since': since!.millisecondsSinceEpoch,
    'months': {for (final e in months.entries) e.key: e.value.toJson()},
    'songs': {for (final e in songs.entries) e.key: e.value.toJson()},
    'artists': {
      for (final e in artists.entries)
        e.key: {'n': e.value.name, 'f': e.value.first.millisecondsSinceEpoch},
    },
  };

  /// The store in [raw]; anything not as written by [toJson] is left out.
  static MonthlyStats fromJson(Object? raw) {
    if (raw is! Map) return MonthlyStats();
    final since = raw['since'];
    final months = <String, MonthBucket>{};
    final m = raw['months'];
    if (m is Map) {
      for (final e in m.entries) {
        final key = e.key;
        if (key is! String || monthOfKey(key) == null) continue;
        months[key] = MonthBucket.fromJson(e.value);
      }
    }
    final songs = <String, SongInfo>{};
    final s = raw['songs'];
    if (s is Map) {
      for (final e in s.entries) {
        final id = e.key;
        if (id is! String || !isSignalSongId(id)) continue;
        final info = SongInfo.fromJson(e.value);
        if (info != null) songs[id] = info;
      }
    }
    final artists = <String, ArtistInfo>{};
    final a = raw['artists'];
    if (a is Map) {
      for (final e in a.entries) {
        final key = e.key;
        final v = e.value;
        if (key is! String || key.isEmpty || key.length > _maxText) continue;
        if (v is! Map || v['n'] is! String || v['f'] is! int) continue;
        artists[key] = ArtistInfo(
          name: _cut(v['n'] as String),
          first: DateTime.fromMillisecondsSinceEpoch(v['f'] as int),
        );
      }
    }
    return MonthlyStats(
      since: since is int ? DateTime.fromMillisecondsSinceEpoch(since) : null,
      months: months,
      songs: songs,
      artists: artists,
    );
  }
}
