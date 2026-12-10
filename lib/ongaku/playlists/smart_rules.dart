/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math';

import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/storage/title_cleaner.dart' show foldText;

/// Breeze 2.3 « Playlist intelligente »: a playlist made of rules over the
/// listener's library ([LibrarySong]s), worked out again each time it
/// opens. Pure: the model, its JSON and [evaluateSmartPlaylist].

/// What a rule looks at.
enum SmartField {
  /// [SmartRule.flag]: liked (true) or not liked (false).
  liked,
  artistIs,
  artistContains,
  titleContains,
  albumContains,

  /// Entered the library in the last [SmartRule.number] days.
  addedWithin,
  playsAtLeast,
  playsAtMost,

  /// Not played for [SmartRule.number] days (never played counts too).
  notPlayedFor,
  neverPlayed,

  /// [SmartRule.flag]: downloaded (true) or not (false).
  downloaded,

  /// [SmartRule.origin].
  source,

  /// Shorter than [SmartRule.number] minutes.
  shorterThan,

  /// Longer than [SmartRule.number] minutes.
  longerThan,
}

/// Fields whose value is a text.
const smartTextFields = {
  SmartField.artistIs,
  SmartField.artistContains,
  SmartField.titleContains,
  SmartField.albumContains,
};

/// Fields whose value is a number (days, plays, minutes).
const smartNumberFields = {
  SmartField.addedWithin,
  SmartField.playsAtLeast,
  SmartField.playsAtMost,
  SmartField.notPlayedFor,
  SmartField.shorterThan,
  SmartField.longerThan,
};

/// Fields whose value is yes or no.
const smartFlagFields = {SmartField.liked, SmartField.downloaded};

/// The order of a smart playlist.
enum SmartOrder {
  recentlyAdded,
  mostPlayed,
  leastRecentlyPlayed,
  random,
  title,
}

/// Largest number a rule or a limit takes.
const smartMaxNumber = 9999;

/// Longest text of a rule.
const smartMaxText = 80;

/// Most rules in one playlist.
const smartMaxRules = 12;

/// One rule.
class SmartRule {
  const SmartRule(
    this.field, {
    this.text = '',
    this.number = 0,
    this.flag = true,
    this.origin = SongOrigin.youtube,
  });

  /// A new rule of [field] with a sensible value.
  factory SmartRule.initial(SmartField field) => SmartRule(
    field,
    number: switch (field) {
      SmartField.addedWithin => 30,
      SmartField.playsAtLeast => 5,
      SmartField.playsAtMost => 2,
      SmartField.notPlayedFor => 90,
      SmartField.shorterThan => 4,
      SmartField.longerThan => 6,
      _ => 0,
    },
  );

  final SmartField field;
  final String text;
  final int number;
  final bool flag;
  final SongOrigin origin;

  SmartRule copyWith({
    SmartField? field,
    String? text,
    int? number,
    bool? flag,
    SongOrigin? origin,
  }) => SmartRule(
    field ?? this.field,
    text: text ?? this.text,
    number: number ?? this.number,
    flag: flag ?? this.flag,
    origin: origin ?? this.origin,
  );

  /// Whether the rule says something (an empty text matches every song
  /// and is ignored).
  bool get isActive =>
      !smartTextFields.contains(field) || foldText(text).trim().isNotEmpty;

  Map<String, Object> toJson() => {
    'f': field.name,
    if (smartTextFields.contains(field)) 't': text,
    if (smartNumberFields.contains(field)) 'n': number,
    if (smartFlagFields.contains(field)) 'b': flag,
    if (field == SmartField.source) 's': origin.name,
  };

  /// Null when [raw] is not a rule this version knows.
  static SmartRule? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final field = SmartField.values.asNameMap()[raw['f']];
    if (field == null) return null;
    final text = raw['t'];
    final number = raw['n'];
    final flag = raw['b'];
    final origin = SongOrigin.values.asNameMap()[raw['s']];
    return SmartRule(
      field,
      text: text is String
          ? (text.length > smartMaxText
                ? text.substring(0, smartMaxText)
                : text)
          : '',
      number: number is int ? number.clamp(0, smartMaxNumber) : 0,
      flag: flag is! bool || flag,
      origin: origin ?? SongOrigin.youtube,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SmartRule &&
      other.field == field &&
      other.text == text &&
      other.number == number &&
      other.flag == flag &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(field, text, number, flag, origin);
}

/// A smart playlist.
class SmartPlaylist {
  const SmartPlaylist({
    required this.id,
    required this.name,
    this.matchAll = true,
    this.rules = const [],
    this.limit,
    this.order = SmartOrder.recentlyAdded,
    this.createdAt = 0,
  });

  /// Without the `smart:` prefix ([smartPlaylistKey]).
  final String id;
  final String name;

  /// Every rule (true) or any rule (false).
  final bool matchAll;
  final List<SmartRule> rules;

  /// Most songs, or null for all.
  final int? limit;
  final SmartOrder order;

  /// Milliseconds since epoch.
  final int createdAt;

  SmartPlaylist copyWith({
    String? name,
    bool? matchAll,
    List<SmartRule>? rules,
    int? Function()? limit,
    SmartOrder? order,
  }) => SmartPlaylist(
    id: id,
    name: name ?? this.name,
    matchAll: matchAll ?? this.matchAll,
    rules: rules ?? this.rules,
    limit: limit == null ? this.limit : limit(),
    order: order ?? this.order,
    createdAt: createdAt,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'all': matchAll,
    'rules': [for (final rule in rules) rule.toJson()],
    'limit': ?limit,
    'order': order.name,
    'at': createdAt,
  };

  /// Null when [raw] is not a smart playlist. Unknown rules are dropped.
  static SmartPlaylist? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    if (id is! String || !_idPattern.hasMatch(id)) return null;
    if (name is! String || name.trim().isEmpty) return null;
    final rules = raw['rules'];
    final limit = raw['limit'];
    final at = raw['at'];
    return SmartPlaylist(
      id: id,
      name: name.length > 60 ? name.substring(0, 60) : name,
      matchAll: raw['all'] != false,
      rules: [
        if (rules is List)
          for (final rule in rules.take(smartMaxRules))
            ?SmartRule.fromJson(rule),
      ],
      limit: limit is int && limit > 0 ? min(limit, smartMaxNumber) : null,
      order:
          SmartOrder.values.asNameMap()[raw['order']] ??
          SmartOrder.recentlyAdded,
      createdAt: at is int ? at : 0,
    );
  }
}

final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,40}$');

/// Prefix of a smart playlist's `ytid` in the library lists.
const smartPlaylistPrefix = 'smart:';

/// `smart:<id>`.
String smartPlaylistKey(String id) => '$smartPlaylistPrefix$id';

/// Whether [rule] keeps [song] at [now].
bool smartRuleMatches(SmartRule rule, LibrarySong song, DateTime now) {
  int daysSince(DateTime date) => now.difference(date).inDays;
  switch (rule.field) {
    case SmartField.liked:
      return song.liked == rule.flag;
    case SmartField.downloaded:
      return song.downloaded == rule.flag;
    case SmartField.artistIs:
      final wanted = _fold(rule.text);
      return _artistNames(song.artist).contains(wanted) ||
          _fold(song.artist) == wanted;
    case SmartField.artistContains:
      return _fold(song.artist).contains(_fold(rule.text));
    case SmartField.titleContains:
      return _fold(song.title).contains(_fold(rule.text));
    case SmartField.albumContains:
      return _fold(song.album).contains(_fold(rule.text));
    case SmartField.addedWithin:
      final added = song.addedAt;
      return added != null && daysSince(added) < rule.number;
    case SmartField.playsAtLeast:
      return song.plays >= rule.number;
    case SmartField.playsAtMost:
      return song.plays <= rule.number;
    case SmartField.notPlayedFor:
      final last = song.lastPlayed;
      return last == null || daysSince(last) >= rule.number;
    case SmartField.neverPlayed:
      return song.plays == 0 && song.lastPlayed == null;
    case SmartField.source:
      return song.origin == rule.origin;
    case SmartField.shorterThan:
      final seconds = song.seconds;
      return seconds != null && seconds < rule.number * 60;
    case SmartField.longerThan:
      final seconds = song.seconds;
      return seconds != null && seconds > rule.number * 60;
  }
}

String _fold(String text) =>
    foldText(text).replaceAll(RegExp(r'\s+'), ' ').trim();

/// "A, B & C feat. D" → each name, folded.
Set<String> _artistNames(String artist) => {
  for (final name in artist.split(
    RegExp(r'\s*(?:,|&|/|;|\bfeat\.?|\bft\.?|\bet\b|\band\b)\s*'),
  ))
    if (_fold(name).isNotEmpty) _fold(name),
};

/// The songs of [playlist] among [pool] at [now], in its order, cut at its
/// limit. Without an active rule, every song of the pool. [random] shuffles
/// the « Aléatoire » order (one fixed by the day by default, so the
/// playlist does not change at every look).
List<LibrarySong> evaluateSmartPlaylist(
  SmartPlaylist playlist,
  List<LibrarySong> pool, {
  DateTime? now,
  Random? random,
}) {
  final at = now ?? DateTime.now();
  final rules = playlist.rules.where((r) => r.isActive).toList();
  final kept = [
    for (final song in pool)
      if (rules.isEmpty ||
          (playlist.matchAll
              ? rules.every((r) => smartRuleMatches(r, song, at))
              : rules.any((r) => smartRuleMatches(r, song, at))))
        song,
  ];
  _sort(
    kept,
    playlist.order,
    random ?? Random(at.year * 10000 + at.month * 100 + at.day),
  );
  final limit = playlist.limit;
  return limit != null && limit < kept.length ? kept.sublist(0, limit) : kept;
}

void _sort(List<LibrarySong> songs, SmartOrder order, Random random) {
  final position = {for (var i = 0; i < songs.length; i++) songs[i]: i};
  int stable(LibrarySong a, LibrarySong b) =>
      position[a]!.compareTo(position[b]!);
  // Unknown dates go last.
  int newer(DateTime? a, DateTime? b) =>
      a == null ? (b == null ? 0 : 1) : (b == null ? -1 : b.compareTo(a));
  switch (order) {
    case SmartOrder.recentlyAdded:
      songs.sort((a, b) {
        final c = newer(a.addedAt, b.addedAt);
        return c != 0 ? c : stable(a, b);
      });
    case SmartOrder.mostPlayed:
      songs.sort((a, b) {
        final c = b.plays.compareTo(a.plays);
        if (c != 0) return c;
        final d = newer(a.lastPlayed, b.lastPlayed);
        return d != 0 ? d : stable(a, b);
      });
    case SmartOrder.leastRecentlyPlayed:
      // Never played first, then the oldest last play.
      songs.sort((a, b) {
        final la = a.lastPlayed;
        final lb = b.lastPlayed;
        if (la == null && lb == null) return stable(a, b);
        if (la == null) return -1;
        if (lb == null) return 1;
        final c = la.compareTo(lb);
        return c != 0 ? c : stable(a, b);
      });
    case SmartOrder.random:
      songs.shuffle(random);
    case SmartOrder.title:
      songs.sort((a, b) {
        final c = _fold(a.title).compareTo(_fold(b.title));
        return c != 0 ? c : stable(a, b);
      });
  }
}

/// Ready-made smart playlists.
enum SmartTemplate { neverPlayed, mostPlayed, recentlyAdded, forgotten }

/// The rules of [template] (the name comes from the strings).
SmartPlaylist smartTemplate(
  SmartTemplate template, {
  required String id,
  required String name,
  int createdAt = 0,
}) => switch (template) {
  SmartTemplate.neverPlayed => SmartPlaylist(
    id: id,
    name: name,
    rules: const [SmartRule(SmartField.neverPlayed)],
    order: SmartOrder.random,
    limit: 100,
    createdAt: createdAt,
  ),
  SmartTemplate.mostPlayed => SmartPlaylist(
    id: id,
    name: name,
    rules: const [SmartRule(SmartField.playsAtLeast, number: 3)],
    order: SmartOrder.mostPlayed,
    limit: 50,
    createdAt: createdAt,
  ),
  SmartTemplate.recentlyAdded => SmartPlaylist(
    id: id,
    name: name,
    rules: const [SmartRule(SmartField.addedWithin, number: 30)],
    limit: 100,
    createdAt: createdAt,
  ),
  SmartTemplate.forgotten => SmartPlaylist(
    id: id,
    name: name,
    rules: const [
      SmartRule(SmartField.liked),
      SmartRule(SmartField.notPlayedFor, number: 90),
    ],
    order: SmartOrder.leastRecentlyPlayed,
    limit: 100,
    createdAt: createdAt,
  ),
};
