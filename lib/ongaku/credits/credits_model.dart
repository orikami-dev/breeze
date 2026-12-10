/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4 « Crédits »: who made a song, and its album, date, label and
/// duration. Every value is checked and capped on the way in (network,
/// file tags, cache), so the sheet can show it as it is.
library;

/// Characters kept of a name, an album, a label.
const creditsMaxName = 120;
const creditsMaxAlbum = 200;

/// Names kept per section, and roles per name.
const creditsMaxPeople = 30;
const creditsMaxRoles = 6;
const creditsMaxRole = 40;

/// Control characters and bidirectional overrides.
final _unsafe = RegExp(
  r'[\x00-\x1F\x7F-\x9F\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
);
final _spaces = RegExp(r'\s+');
final _date = RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$');

/// [value] as a clean line of text of at most [max] characters, or null.
String? creditsText(Object? value, {int max = creditsMaxName}) {
  if (value is! String) return null;
  var text = value.replaceAll(_unsafe, '').replaceAll(_spaces, ' ').trim();
  if (text.isEmpty) return null;
  if (text.runes.length > max) {
    text = String.fromCharCodes(text.runes.take(max)).trimRight();
  }
  return text;
}

/// A date as MusicBrainz gives it (`2019`, `2019-05`, `2019-05-17`), or null.
String? creditsDate(Object? value) {
  if (value is! String) return null;
  final text = value.trim();
  if (!_date.hasMatch(text)) return null;
  final year = int.parse(text.substring(0, 4));
  if (year < 1800 || year > 2100) return null;
  return text;
}

/// A duration in seconds, if it is a plausible song length.
int? creditsSeconds(Object? value) {
  final n = value is num ? value : num.tryParse('$value');
  if (n == null || !n.isFinite || n <= 0 || n > 6 * 3600) return null;
  return n.round();
}

/// The writing roles of a work.
abstract final class CreditRole {
  static const writer = 'writer';
  static const composer = 'composer';
  static const lyricist = 'lyricist';
  static const producer = 'producer';
  static const vocals = 'vocals';
}

/// One person (or group) and what they did.
class CreditPerson {
  const CreditPerson(this.name, [this.roles = const []]);

  final String name;

  /// [CreditRole] values, or an instrument for performers ("guitar").
  final List<String> roles;

  Map<String, Object> toJson() => {'name': name, 'roles': roles};

  static CreditPerson? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = creditsText(json['name']);
    if (name == null) return null;
    final roles = json['roles'];
    return CreditPerson(name, [
      if (roles is List)
        for (final r in roles.take(creditsMaxRoles))
          ?creditsText(r, max: creditsMaxRole),
    ]);
  }
}

/// Collects people by name, merging their roles, within the caps.
class CreditPeopleBuilder {
  final _roles = <String, List<String>>{};
  final _names = <String, String>{};

  void add(Object? name, [Object? role]) {
    final clean = creditsText(name);
    if (clean == null) return;
    final key = clean.toLowerCase();
    if (!_roles.containsKey(key)) {
      if (_roles.length >= creditsMaxPeople) return;
      _roles[key] = [];
      _names[key] = clean;
    }
    final r = creditsText(role, max: creditsMaxRole);
    final roles = _roles[key]!;
    if (r != null && !roles.contains(r) && roles.length < creditsMaxRoles) {
      roles.add(r);
    }
  }

  List<CreditPerson> build() => [
    for (final key in _roles.keys)
      CreditPerson(_names[key]!, List.unmodifiable(_roles[key]!)),
  ];
}

/// What the Crédits sheet shows.
class SongCredits {
  const SongCredits({
    this.artists = const [],
    this.writers = const [],
    this.producers = const [],
    this.performers = const [],
    this.album,
    this.releaseDate,
    this.label,
    this.duration,
    this.source = 'musicbrainz',
  });

  /// The song's artists, as credited.
  final List<String> artists;

  /// Songwriters, composers, lyricists (roles say which).
  final List<CreditPerson> writers;
  final List<CreditPerson> producers;

  /// Singers and musicians (roles: the instrument).
  final List<CreditPerson> performers;

  final String? album;

  /// `2019`, `2019-05` or `2019-05-17`.
  final String? releaseDate;
  final String? label;

  /// Seconds.
  final int? duration;

  /// 'musicbrainz', 'tags' (the file's own tags).
  final String source;

  /// Someone who made the song is known (beyond its artists).
  bool get hasPeople =>
      writers.isNotEmpty || producers.isNotEmpty || performers.isNotEmpty;

  /// Something worth a sheet.
  bool get isEmpty =>
      !hasPeople &&
      artists.isEmpty &&
      album == null &&
      releaseDate == null &&
      label == null;

  SongCredits copyWith({
    String? album,
    String? releaseDate,
    String? label,
    int? duration,
    List<String>? artists,
  }) => SongCredits(
    artists: artists ?? this.artists,
    writers: writers,
    producers: producers,
    performers: performers,
    album: album ?? this.album,
    releaseDate: releaseDate ?? this.releaseDate,
    label: label ?? this.label,
    duration: duration ?? this.duration,
    source: source,
  );

  Map<String, Object?> toJson() => {
    'artists': artists,
    'writers': [for (final p in writers) p.toJson()],
    'producers': [for (final p in producers) p.toJson()],
    'performers': [for (final p in performers) p.toJson()],
    'album': album,
    'releaseDate': releaseDate,
    'label': label,
    'duration': duration,
    'source': source,
  };

  /// Reads stored credits; anything odd is dropped.
  static SongCredits? fromJson(Object? json) {
    if (json is! Map) return null;
    List<CreditPerson> people(Object? list) => [
      if (list is List)
        for (final p in list.take(creditsMaxPeople)) ?CreditPerson.fromJson(p),
    ];
    final artists = json['artists'];
    final source = json['source'];
    return SongCredits(
      artists: [
        if (artists is List)
          for (final a in artists.take(creditsMaxPeople)) ?creditsText(a),
      ],
      writers: people(json['writers']),
      producers: people(json['producers']),
      performers: people(json['performers']),
      album: creditsText(json['album'], max: creditsMaxAlbum),
      releaseDate: creditsDate(json['releaseDate']),
      label: creditsText(json['label']),
      duration: creditsSeconds(json['duration']),
      source: source == 'tags' ? 'tags' : 'musicbrainz',
    );
  }
}

/// What a lookup gives.
enum CreditsStatus {
  /// Credits for this very song.
  found,

  /// No credits matched the song closely enough.
  notFound,

  /// The service could not be reached, or asked to slow down.
  unavailable,
}

class CreditsResult {
  const CreditsResult(this.status, [this.credits]);

  const CreditsResult.notFound() : this(CreditsStatus.notFound);
  const CreditsResult.unavailable() : this(CreditsStatus.unavailable);

  final CreditsStatus status;
  final SongCredits? credits;
}
