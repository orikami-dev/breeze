/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Réveil »: the music alarm's rules, pure (tests).
///
/// The same rules are written in Kotlin
/// (`packages/ongaku_android/.../ReveilLogic.kt`): that copy schedules the
/// alarms, because it must work with the app killed. This one tells the
/// pages when each alarm rings next, and decides what plays.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// What an alarm plays.
enum ReveilSourceKind {
  favorites,
  downloads,
  dailyMix,
  playlist,
  radio;

  static ReveilSourceKind byName(Object? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return favorites;
  }
}

@immutable
class ReveilSource {
  const ReveilSource(this.kind, {this.id = '', this.name = ''});

  static const favorites = ReveilSource(ReveilSourceKind.favorites);
  static const downloads = ReveilSource(ReveilSourceKind.downloads);
  static const dailyMix = ReveilSource(ReveilSourceKind.dailyMix);

  final ReveilSourceKind kind;

  /// The playlist's or the station's id (empty for the others).
  final String id;

  /// Its name, kept so the alarm can be read with no network.
  final String name;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (id.isNotEmpty) 'id': id,
    if (name.isNotEmpty) 'name': name,
  };

  static ReveilSource fromJson(Object? raw) {
    if (raw is! Map) return favorites;
    return ReveilSource(
      ReveilSourceKind.byName(raw['kind']),
      id: _text(raw['id'], 200),
      name: _text(raw['name'], 120),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReveilSource &&
      other.kind == kind &&
      other.id == id &&
      other.name == name;

  @override
  int get hashCode => Object.hash(kind, id, name);
}

String _text(Object? value, int max) {
  if (value is! String) return '';
  return value.length > max ? value.substring(0, max) : value;
}

int _int(Object? value, int fallback, int min, int max) =>
    value is num ? value.toInt().clamp(min, max) : fallback;

/// Days of the week as bits: bit 0 Monday … bit 6 Sunday.
abstract final class ReveilDays {
  static const none = 0;
  static const weekdays = 31;
  static const weekend = 96;
  static const every = 127;

  static bool has(int days, int index) => days & (1 << index) != 0;
  static int toggled(int days, int index) => (days ^ (1 << index)) & every;
  static int count(int days) {
    var n = 0;
    for (var i = 0; i < 7; i++) {
      if (has(days, i)) n++;
    }
    return n;
  }
}

@immutable
class ReveilAlarm {
  const ReveilAlarm({
    required this.id,
    required this.hour,
    required this.minute,
    this.enabled = true,
    this.days = ReveilDays.none,
    this.armedAt = 0,
    this.source = ReveilSource.favorites,
    this.rampSeconds = 60,
    this.volume = 70,
    this.snoozeMinutes = 5,
  });

  static const rampChoices = [30, 60, 120, 180, 300];
  static const snoozeChoices = [0, 5, 10];
  static const maxAlarms = 20;

  /// Positive and stable: Android's trigger is found by it.
  final int id;
  final int hour;
  final int minute;
  final bool enabled;

  /// [ReveilDays] bits; 0: rings once.
  final int days;

  /// When a once-only alarm was turned on (ms since the epoch): it rings
  /// at the first [hour]:[minute] after that, never a day later.
  final int armedAt;
  final ReveilSource source;

  /// The rise, from near silence to [volume].
  final int rampSeconds;

  /// End volume, percent of the phone's alarm volume.
  final int volume;

  /// 0: no « Répéter ».
  final int snoozeMinutes;

  bool get once => days == ReveilDays.none;

  ReveilAlarm copyWith({
    int? hour,
    int? minute,
    bool? enabled,
    int? days,
    int? armedAt,
    ReveilSource? source,
    int? rampSeconds,
    int? volume,
    int? snoozeMinutes,
  }) => ReveilAlarm(
    id: id,
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    enabled: enabled ?? this.enabled,
    days: days ?? this.days,
    armedAt: armedAt ?? this.armedAt,
    source: source ?? this.source,
    rampSeconds: rampSeconds ?? this.rampSeconds,
    volume: volume ?? this.volume,
    snoozeMinutes: snoozeMinutes ?? this.snoozeMinutes,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'hour': hour,
    'minute': minute,
    'enabled': enabled,
    'days': days,
    'armedAt': armedAt,
    'source': source.toJson(),
    'ramp': rampSeconds,
    'volume': volume,
    'snooze': snoozeMinutes,
  };

  /// Null when [raw] is not an alarm (a broken backup never crashes).
  static ReveilAlarm? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! int || id <= 0) return null;
    return ReveilAlarm(
      id: id,
      hour: _int(raw['hour'], 7, 0, 23),
      minute: _int(raw['minute'], 0, 0, 59),
      enabled: raw['enabled'] == true,
      days: _int(raw['days'], 0, 0, ReveilDays.every),
      armedAt: raw['armedAt'] is int ? raw['armedAt'] as int : 0,
      source: ReveilSource.fromJson(raw['source']),
      rampSeconds: _int(raw['ramp'], 60, 0, 600),
      volume: _int(raw['volume'], 70, 10, 100),
      snoozeMinutes: _int(raw['snooze'], 5, 0, 30),
    );
  }

  static List<ReveilAlarm> listFromJson(Object? raw) {
    if (raw is! List) return const [];
    final seen = <int>{};
    return [
      for (final item in raw.take(maxAlarms))
        if (fromJson(item) case final alarm? when seen.add(alarm.id)) alarm,
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is ReveilAlarm &&
      other.id == id &&
      other.hour == hour &&
      other.minute == minute &&
      other.enabled == enabled &&
      other.days == days &&
      other.armedAt == armedAt &&
      other.source == source &&
      other.rampSeconds == rampSeconds &&
      other.volume == volume &&
      other.snoozeMinutes == snoozeMinutes;

  @override
  int get hashCode => Object.hash(
    id,
    hour,
    minute,
    enabled,
    days,
    armedAt,
    source,
    rampSeconds,
    volume,
    snoozeMinutes,
  );
}

/// A new id: one more than the largest in [alarms].
int reveilNewId(Iterable<ReveilAlarm> alarms) =>
    alarms.fold<int>(0, (most, alarm) => math.max(most, alarm.id)) + 1;

/// How a place writes its clock: the moment a civil time happens.
///
/// The phone's own zone is [LocalReveilZone]; tests use zones with known
/// summer-time rules.
abstract class ReveilZone {
  const ReveilZone();

  /// The moment this zone's clock shows the given civil time. A time the
  /// clock skips gives the moment it jumps to; a time it shows twice gives
  /// one of the two.
  DateTime instant(int year, int month, int day, int hour, int minute);

  /// The civil date of [moment] here, as a UTC date (only its year, month
  /// and day are read).
  DateTime civilDate(DateTime moment);
}

class LocalReveilZone extends ReveilZone {
  const LocalReveilZone();

  @override
  DateTime instant(int year, int month, int day, int hour, int minute) =>
      DateTime(year, month, day, hour, minute);

  @override
  DateTime civilDate(DateTime moment) {
    final local = moment.toLocal();
    return DateTime.utc(local.year, local.month, local.day);
  }
}

/// The first time strictly after [after] when the clock of [zone] shows
/// [hour]:[minute] on one of [days] (any day when 0).
DateTime reveilNextOccurrence({
  required int hour,
  required int minute,
  required int days,
  required DateTime after,
  ReveilZone zone = const LocalReveilZone(),
}) {
  final start = zone.civilDate(after);
  for (var offset = 0; offset <= 8; offset++) {
    // UTC dates: adding days never meets a clock change.
    final date = DateTime.utc(start.year, start.month, start.day + offset);
    final at = zone.instant(date.year, date.month, date.day, hour, minute);
    if (!at.isAfter(after)) continue;
    if (days != 0 && !ReveilDays.has(days, date.weekday - 1)) continue;
    return at;
  }
  return after.add(const Duration(days: 1));
}

/// When [alarm] rings next, seen at [now]; null when it is off, or a
/// once-only alarm whose time has passed.
DateTime? reveilNextRing(
  ReveilAlarm alarm,
  DateTime now, {
  ReveilZone zone = const LocalReveilZone(),
}) {
  if (!alarm.enabled) return null;
  if (alarm.once) {
    final at = reveilNextOccurrence(
      hour: alarm.hour,
      minute: alarm.minute,
      days: 0,
      after: DateTime.fromMillisecondsSinceEpoch(alarm.armedAt),
      zone: zone,
    );
    return at.isAfter(now) ? at : null;
  }
  return reveilNextOccurrence(
    hour: alarm.hour,
    minute: alarm.minute,
    days: alarm.days,
    after: now,
    zone: zone,
  );
}

/// The alarm that rings first among [alarms], with its time.
(ReveilAlarm, DateTime)? reveilSoonest(
  Iterable<ReveilAlarm> alarms,
  DateTime now, {
  ReveilZone zone = const LocalReveilZone(),
  Map<int, DateTime> known = const {},
}) {
  (ReveilAlarm, DateTime)? best;
  for (final alarm in alarms) {
    final at = known[alarm.id] ?? reveilNextRing(alarm, now, zone: zone);
    if (at == null || !alarm.enabled) continue;
    if (best == null || at.isBefore(best.$2)) best = (alarm, at);
  }
  return best;
}

/// « Répéter »: when a snoozed alarm rings again.
DateTime reveilSnoozeTime(DateTime now, int minutes) =>
    now.add(Duration(minutes: minutes.clamp(1, 30)));

/// Where the rise starts: close to silence.
const reveilStartGain = 0.02;

/// The player's gain [elapsed] into a rise of [ramp]: from
/// [reveilStartGain] to 1, slow at first (a straight line of amplitude is
/// heard as a jump, then nothing).
double reveilRampGain(Duration elapsed, Duration ramp) {
  if (ramp <= Duration.zero || elapsed >= ramp) return 1;
  final x = (math.max(0, elapsed.inMilliseconds) / ramp.inMilliseconds).clamp(
    0.0,
    1.0,
  );
  return reveilStartGain + (1 - reveilStartGain) * x * x;
}

/// A downloaded song the alarm can play with no network and no app.
@immutable
class ReveilTrack {
  const ReveilTrack({required this.path, this.title = '', this.artist = ''});

  final String path;
  final String title;
  final String artist;

  Map<String, dynamic> toJson() => {
    'path': path,
    'title': title,
    'artist': artist,
  };

  @override
  bool operator ==(Object other) => other is ReveilTrack && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// What an alarm can always play ([tracks], files on the phone) and
/// whether the chosen music needs the app and the network ([needsApp]).
@immutable
class ReveilFallback {
  const ReveilFallback({this.tracks = const [], this.needsApp = false});

  final List<ReveilTrack> tracks;
  final bool needsApp;
}

String _songId(Map song) => (song['ytid'] ?? song['id'] ?? '').toString();

/// The offline plan of an alarm.
///
/// [chosen]: the songs of the chosen music, in the order they play (empty
/// for a radio). [downloads]: the downloaded songs (`audioPath`).
/// The list is the downloaded songs of the chosen music first (20 at
/// most), then other downloads (10 at most): something familiar always
/// plays. With no download at all the list is empty and Android's alarm
/// sound rings.
ReveilFallback reveilFallback({
  required List<Map> chosen,
  required List<Map> downloads,
  bool stream = false,
  bool Function(String path)? exists,
  int ownLimit = 20,
  int otherLimit = 10,
}) {
  final paths = <String, Map>{};
  for (final song in downloads) {
    final id = _songId(song);
    final path = song['audioPath'];
    if (id.isEmpty || path is! String || !path.startsWith('/')) continue;
    if (exists != null && !exists(path)) continue;
    paths.putIfAbsent(id, () => song);
  }
  ReveilTrack track(Map song, Map file) => ReveilTrack(
    path: file['audioPath'] as String,
    title: _text((song['title'] ?? file['title'] ?? '').toString(), 200),
    artist: _text((song['artist'] ?? file['artist'] ?? '').toString(), 200),
  );

  final tracks = <ReveilTrack>[];
  final used = <String>{};
  var needsApp = stream;
  for (final song in chosen) {
    final id = _songId(song);
    if (id.isEmpty) continue;
    final file = paths[id];
    if (file == null) {
      needsApp = true;
      continue;
    }
    if (tracks.length < ownLimit && used.add(id)) tracks.add(track(song, file));
  }
  var others = 0;
  for (final entry in paths.entries) {
    if (others >= otherLimit) break;
    if (!used.add(entry.key)) continue;
    tracks.add(track(entry.value, entry.value));
    others++;
  }
  return ReveilFallback(tracks: tracks, needsApp: needsApp);
}

/// What the app plays when the alarm asks it: [chosen] starting at a
/// song that changes every day, or nothing (the alarm's own player rings)
/// when there is no network or nothing to play.
List<Map> reveilQueue({
  required List<Map> chosen,
  required bool online,
  required DateTime now,
  int limit = 50,
}) {
  final songs = [
    for (final song in chosen)
      if (_songId(song).isNotEmpty) song,
  ];
  if (!online || songs.isEmpty) return const [];
  final first =
      (now.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay) %
      songs.length;
  return [...songs.skip(first), ...songs.take(first)].take(limit).toList();
}

/// What the app answers when the alarm asks it to play.
enum ReveilAnswer {
  /// Music already plays: it becomes the alarm (the queue is kept).
  playing,

  /// The app starts the chosen music.
  trying,

  /// The alarm's own player rings.
  no,
}

/// [alreadyPlaying]: the app's player plays right now. [needsApp]: the
/// chosen music is not all on the phone. [online]: a network is there.
ReveilAnswer reveilAnswer({
  required bool alreadyPlaying,
  required bool needsApp,
  required bool online,
}) {
  if (alreadyPlaying) return ReveilAnswer.playing;
  if (needsApp && online) return ReveilAnswer.trying;
  return ReveilAnswer.no;
}

/// The alarms as the Android side keeps them: each with its offline plan.
String reveilNativeJson(
  List<ReveilAlarm> alarms,
  ReveilFallback Function(ReveilAlarm alarm) fallback,
  String Function(ReveilAlarm alarm) label,
) => jsonEncode([
  for (final alarm in alarms)
    () {
      final plan = fallback(alarm);
      return {
        'id': alarm.id,
        'enabled': alarm.enabled,
        'hour': alarm.hour,
        'minute': alarm.minute,
        'days': alarm.days,
        'armedAt': alarm.armedAt,
        'ramp': alarm.rampSeconds,
        'volume': alarm.volume,
        'snooze': alarm.snoozeMinutes,
        'label': label(alarm),
        'needsApp': plan.needsApp,
        'tracks': [for (final track in plan.tracks) track.toJson()],
      };
    }(),
]);
