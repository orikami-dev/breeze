/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

import 'package:musify/ongaku/reco/taste_profile.dart' show decayWeight;
import 'package:musify/ongaku/reco/taste_signals.dart' show artistKey;
import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Breeze 2.3: tastes imported from another service (Last.fm): a source of
/// signals of its own, kept apart from the listening signals so it can be
/// removed in one go (« Retirer l'import »). Its weight is moderate and
/// fades (half-life [importedHalfLife]): what is heard in the app soon
/// counts more.

/// Most artists, top tracks and loved tracks kept from an import.
const maxImportedArtists = 200;
const maxImportedTracks = 500;
const maxImportedLoved = 500;

/// An imported signal counts half after 90 days.
const importedHalfLife = Duration(days: 90);

/// Highest score an import gives one artist (a few full listens) and one
/// song.
const maxImportedArtistScore = 3.0;
const maxImportedSongScore = 2.0;

const _maxText = 300;

String _cut(String text) {
  final t = text.trim();
  return t.length <= _maxText ? t : t.substring(0, _maxText);
}

/// One imported song.
class ImportedSong {
  const ImportedSong(this.title, this.artist, {this.plays = 0, this.at});

  final String title;
  final String artist;
  final int plays;

  /// When it was loved (loved tracks).
  final DateTime? at;

  Map<String, Object> toJson() => {
    't': title,
    'a': artist,
    if (plays > 0) 'p': plays,
    if (at != null) 'ts': at!.millisecondsSinceEpoch,
  };

  static ImportedSong? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final title = raw['t'];
    final artist = raw['a'];
    if (title is! String || artist is! String) return null;
    if (title.trim().isEmpty || artist.trim().isEmpty) return null;
    final plays = raw['p'];
    final ts = raw['ts'];
    return ImportedSong(
      _cut(title),
      _cut(artist),
      plays: plays is int && plays > 0 ? plays : 0,
      at: ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : null,
    );
  }
}

/// One imported artist, in the order of the service's top list.
class ImportedArtist {
  const ImportedArtist(this.name, {this.plays = 0});

  final String name;
  final int plays;

  Map<String, Object> toJson() => {'n': name, if (plays > 0) 'p': plays};

  static ImportedArtist? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['n'];
    if (name is! String || name.trim().isEmpty) return null;
    final plays = raw['p'];
    return ImportedArtist(
      _cut(name),
      plays: plays is int && plays > 0 ? plays : 0,
    );
  }
}

/// What an import brought: the top artists and tracks (best first) and
/// the loved tracks.
class ImportedTaste {
  ImportedTaste({
    required this.source,
    required this.user,
    required this.at,
    List<ImportedArtist> artists = const [],
    List<ImportedSong> tracks = const [],
    List<ImportedSong> loved = const [],
  }) : artists = List.unmodifiable(artists.take(maxImportedArtists)),
       tracks = List.unmodifiable(tracks.take(maxImportedTracks)),
       loved = List.unmodifiable(loved.take(maxImportedLoved));

  /// `lastfm`.
  final String source;

  /// The user name on the service (shown on the page, never logged).
  final String user;
  final DateTime at;
  final List<ImportedArtist> artists;
  final List<ImportedSong> tracks;
  final List<ImportedSong> loved;

  bool get isEmpty => artists.isEmpty && tracks.isEmpty && loved.isEmpty;

  Map<String, Object> toJson() => {
    's': source,
    'u': user,
    'ts': at.millisecondsSinceEpoch,
    'ar': [for (final a in artists) a.toJson()],
    'tr': [for (final t in tracks) t.toJson()],
    'lv': [for (final t in loved) t.toJson()],
  };

  /// The import in [raw], or null when it is not one written by [toJson].
  static ImportedTaste? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final source = raw['s'];
    final user = raw['u'];
    final ts = raw['ts'];
    if (source is! String || user is! String || ts is! int) return null;
    List<T> list<T>(Object? value, T? Function(Object?) read) => [
      if (value is List)
        for (final item in value) ?read(item),
    ];
    return ImportedTaste(
      source: _cut(source),
      user: _cut(user),
      at: DateTime.fromMillisecondsSinceEpoch(ts),
      artists: list(raw['ar'], ImportedArtist.fromJson),
      tracks: list(raw['tr'], ImportedSong.fromJson),
      loved: list(raw['lv'], ImportedSong.fromJson),
    );
  }
}

/// Key of a song by its title and artist, whatever the source: "Hello
/// (Official Video)" by "Adele - Topic" and "hello" by "ADELE" are one.
String songMatchKey(String title, String artist) {
  final clean = cleanTrackTitle(title, artist: artist);
  final name = normalizeForMatch(clean.title.isEmpty ? title : clean.title);
  final main = splitArtistNames(clean.artist.isEmpty ? artist : clean.artist);
  final key = artistKey(main.isEmpty ? artist : main.first);
  if (name.isEmpty || key.isEmpty) return '';
  return '$key|$name';
}

/// What an import says, as scores to add to the taste profile.
class ImportedWeights {
  const ImportedWeights({
    this.artists = const {},
    this.names = const {},
    this.songs = const {},
  });

  /// By [artistKey].
  final Map<String, double> artists;

  /// The names shown, by [artistKey].
  final Map<String, String> names;

  /// By [songMatchKey].
  final Map<String, double> songs;

  static const empty = ImportedWeights();

  bool get isEmpty => artists.isEmpty && songs.isEmpty;
}

/// The scores [taste] gives at [now]:
/// * artist n of the top list: 2.5 × ½^(n/40) + 0.3 (the first ≈ 2.8, the
///   40th ≈ 1.55, the 200th ≈ 0.4);
/// * each top track: 1.2 × ½^(n/100) to the song, a tenth of it to its
///   artist; each loved track: +1 to the song, +0.3 to its artist;
/// * capped at [maxImportedArtistScore] and [maxImportedSongScore], then
///   all faded by the import's age (half-life [importedHalfLife]).
ImportedWeights importedWeights(ImportedTaste? taste, DateTime now) {
  if (taste == null || taste.isEmpty) return ImportedWeights.empty;
  final fade = decayWeight(
    now.difference(taste.at),
    halfLife: importedHalfLife,
  );
  final artists = <String, double>{};
  final names = <String, String>{};
  final songs = <String, double>{};

  void addArtist(String name, double value) {
    final key = artistKey(name);
    if (key.isEmpty) return;
    artists[key] = (artists[key] ?? 0) + value;
    names.putIfAbsent(key, () => cleanArtistName(name));
  }

  void addSong(ImportedSong song, double value) {
    final key = songMatchKey(song.title, song.artist);
    if (key.isEmpty) return;
    songs[key] = (songs[key] ?? 0) + value;
  }

  for (final (n, artist) in taste.artists.indexed) {
    addArtist(artist.name, 2.5 * math.pow(0.5, n / 40) + 0.3);
  }
  for (final (n, track) in taste.tracks.indexed) {
    final value = 1.2 * math.pow(0.5, n / 100);
    addSong(track, value);
    addArtist(track.artist, value / 10);
  }
  for (final track in taste.loved) {
    addSong(track, 1);
    addArtist(track.artist, 0.3);
  }

  return ImportedWeights(
    artists: {
      for (final e in artists.entries)
        e.key: math.min(e.value, maxImportedArtistScore) * fade,
    },
    names: names,
    songs: {
      for (final e in songs.entries)
        e.key: math.min(e.value, maxImportedSongScore) * fade,
    },
  );
}
