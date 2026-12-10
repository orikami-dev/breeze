/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Concentration »: the focus timer's rules, pure (tests).
///
/// The timer is made of timestamps, never of ticks: where the session is
/// comes from the time it started, so it is right after the app slept, was
/// in the background or was killed and opened again.
library;

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/reco/reco_engine.dart';
import 'package:musify/ongaku/reco/taste_profile.dart';
import 'package:musify/ongaku/reco/taste_signals.dart' show mainArtistKey;

int _int(Object? value, int fallback, int min, int max) =>
    value is num ? value.toInt().clamp(min, max) : fallback;

/// Work and break lengths, and how many rounds.
@immutable
class FocusPlan {
  const FocusPlan({this.work = 25, this.rest = 5, this.rounds = 4});

  static const classic = FocusPlan();
  static const long = FocusPlan(work: 50, rest: 10, rounds: 2);
  static const presets = [classic, long];

  static const workRange = (min: 5, max: 120);
  static const restRange = (min: 1, max: 30);
  static const roundsRange = (min: 1, max: 8);

  /// Minutes of work.
  final int work;

  /// Minutes of break.
  final int rest;
  final int rounds;

  Duration get workLength => Duration(minutes: work);
  Duration get restLength => Duration(minutes: rest);

  /// From the start to the end (no break after the last round).
  Duration get total => workLength * rounds + restLength * (rounds - 1);

  bool get isPreset => presets.contains(this);

  FocusPlan copyWith({int? work, int? rest, int? rounds}) => FocusPlan(
    work: (work ?? this.work).clamp(workRange.min, workRange.max),
    rest: (rest ?? this.rest).clamp(restRange.min, restRange.max),
    rounds: (rounds ?? this.rounds).clamp(roundsRange.min, roundsRange.max),
  );

  Map<String, dynamic> toJson() => {
    'work': work,
    'rest': rest,
    'rounds': rounds,
  };

  static FocusPlan fromJson(Object? raw) {
    if (raw is! Map) return classic;
    return FocusPlan(
      work: _int(raw['work'], 25, workRange.min, workRange.max),
      rest: _int(raw['rest'], 5, restRange.min, restRange.max),
      rounds: _int(raw['rounds'], 4, roundsRange.min, roundsRange.max),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FocusPlan &&
      other.work == work &&
      other.rest == rest &&
      other.rounds == rounds;

  @override
  int get hashCode => Object.hash(work, rest, rounds);
}

/// What plays while one works.
enum FocusMusicKind {
  /// Calm songs of the library, chosen by the recommendations.
  calm,
  playlist,
  radio,

  /// What already plays (or silence).
  keep;

  static FocusMusicKind byName(Object? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return calm;
  }
}

@immutable
class FocusMusic {
  const FocusMusic(this.kind, {this.id = '', this.name = ''});

  static const calm = FocusMusic(FocusMusicKind.calm);
  static const keep = FocusMusic(FocusMusicKind.keep);

  final FocusMusicKind kind;

  /// The playlist's or the station's id.
  final String id;
  final String name;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    if (id.isNotEmpty) 'id': id,
    if (name.isNotEmpty) 'name': name,
  };

  static FocusMusic fromJson(Object? raw) {
    if (raw is! Map) return calm;
    String text(Object? v, int max) =>
        v is String ? (v.length > max ? v.substring(0, max) : v) : '';
    return FocusMusic(
      FocusMusicKind.byName(raw['kind']),
      id: text(raw['id'], 200),
      name: text(raw['name'], 120),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FocusMusic &&
      other.kind == kind &&
      other.id == id &&
      other.name == name;

  @override
  int get hashCode => Object.hash(kind, id, name);
}

/// During breaks the music pauses, or plays quieter.
enum FocusBreakMode { pause, lower }

/// The volume of the music during a break, with [FocusBreakMode.lower].
const focusBreakLevel = 0.3;

enum FocusPhase { work, rest, done }

/// A change of period: when, and what starts (`break`, `work`, `done`,
/// as the chime knows them).
typedef FocusPoint = ({DateTime at, String kind});

/// Where a session is at a given time.
@immutable
class FocusMoment {
  const FocusMoment({
    required this.phase,
    required this.round,
    required this.left,
    required this.length,
    required this.endsAt,
  });

  final FocusPhase phase;

  /// 1 for the first round.
  final int round;

  /// What is left of the current period.
  final Duration left;

  /// The current period's length.
  final Duration length;

  /// The end of the current period.
  final DateTime endsAt;

  /// 0 at the start of the period, 1 at its end.
  double get progress {
    if (length <= Duration.zero) return 1;
    return (1 - left.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      other is FocusMoment &&
      other.phase == phase &&
      other.round == round &&
      other.left == left &&
      other.length == length;

  @override
  int get hashCode => Object.hash(phase, round, left, length);
}

/// One session: its plan, what plays, and when it started. Paused, it
/// also keeps when ([pausedAt]); going on moves [startedAt] by the pause.
@immutable
class FocusSession {
  const FocusSession({
    required this.plan,
    required this.startedAt,
    this.music = FocusMusic.calm,
    this.breakMode = FocusBreakMode.pause,
    this.pausedAt,
  });

  final FocusPlan plan;
  final DateTime startedAt;
  final FocusMusic music;
  final FocusBreakMode breakMode;
  final DateTime? pausedAt;

  bool get paused => pausedAt != null;

  DateTime get endsAt => startedAt.add(plan.total);

  /// Every change of period, in order: the work of round 1 ends (`break`),
  /// the break ends (`work`), …, the last work ends (`done`).
  List<FocusPoint> get points {
    final list = <FocusPoint>[];
    var at = startedAt;
    for (var round = 1; round <= plan.rounds; round++) {
      at = at.add(plan.workLength);
      if (round == plan.rounds) {
        list.add((at: at, kind: 'done'));
        break;
      }
      list.add((at: at, kind: 'break'));
      at = at.add(plan.restLength);
      list.add((at: at, kind: 'work'));
    }
    return list;
  }

  /// Where the session is at [now] (at [pausedAt] while paused).
  FocusMoment at(DateTime now) {
    final seen = pausedAt ?? now;
    var start = startedAt;
    for (var round = 1; round <= plan.rounds; round++) {
      final workEnd = start.add(plan.workLength);
      if (seen.isBefore(workEnd)) {
        return FocusMoment(
          phase: FocusPhase.work,
          round: round,
          left: _left(workEnd, seen, plan.workLength),
          length: plan.workLength,
          endsAt: workEnd,
        );
      }
      if (round == plan.rounds) break;
      final restEnd = workEnd.add(plan.restLength);
      if (seen.isBefore(restEnd)) {
        return FocusMoment(
          phase: FocusPhase.rest,
          round: round,
          left: _left(restEnd, seen, plan.restLength),
          length: plan.restLength,
          endsAt: restEnd,
        );
      }
      start = restEnd;
    }
    return FocusMoment(
      phase: FocusPhase.done,
      round: plan.rounds,
      left: Duration.zero,
      length: Duration.zero,
      endsAt: endsAt,
    );
  }

  static Duration _left(DateTime end, DateTime now, Duration length) {
    final left = end.difference(now);
    if (left > length) return length;
    return left.isNegative ? Duration.zero : left;
  }

  /// The next change of period after [now], if any (none while paused).
  FocusPoint? nextPoint(DateTime now) {
    if (paused) return null;
    for (final point in points) {
      if (point.at.isAfter(now)) return point;
    }
    return null;
  }

  FocusSession pause(DateTime now) => paused
      ? this
      : FocusSession(
          plan: plan,
          startedAt: startedAt,
          music: music,
          breakMode: breakMode,
          pausedAt: now,
        );

  FocusSession resume(DateTime now) {
    final since = pausedAt;
    if (since == null) return this;
    final pause = now.difference(since);
    return FocusSession(
      plan: plan,
      startedAt: startedAt.add(pause.isNegative ? Duration.zero : pause),
      music: music,
      breakMode: breakMode,
    );
  }

  /// The rest of the current period is skipped: the next one starts now.
  FocusSession skip(DateTime now) {
    final moment = at(now);
    if (moment.phase == FocusPhase.done) return this;
    final seen = pausedAt ?? now;
    final ahead = moment.endsAt.difference(seen);
    return FocusSession(
      plan: plan,
      startedAt: startedAt.subtract(ahead),
      music: music,
      breakMode: breakMode,
      pausedAt: pausedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'plan': plan.toJson(),
    'startedAt': startedAt.millisecondsSinceEpoch,
    'music': music.toJson(),
    'break': breakMode.name,
    if (pausedAt != null) 'pausedAt': pausedAt!.millisecondsSinceEpoch,
  };

  /// Null when [raw] is not a session, or one that ended long ago.
  static FocusSession? fromJson(Object? raw, {required DateTime now}) {
    if (raw is! Map) return null;
    final started = raw['startedAt'];
    if (started is! int) return null;
    final paused = raw['pausedAt'];
    final session = FocusSession(
      plan: FocusPlan.fromJson(raw['plan']),
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      music: FocusMusic.fromJson(raw['music']),
      breakMode: raw['break'] == FocusBreakMode.lower.name
          ? FocusBreakMode.lower
          : FocusBreakMode.pause,
      pausedAt: paused is int
          ? DateTime.fromMillisecondsSinceEpoch(paused)
          : null,
    );
    // A session from another day is not resumed.
    if (session.startedAt.isAfter(now.add(const Duration(minutes: 1)))) {
      return null;
    }
    if (!session.paused && now.difference(session.endsAt).inHours >= 1) {
      return null;
    }
    if (session.paused && now.difference(session.pausedAt!).inHours >= 12) {
      return null;
    }
    return session;
  }
}

// ------------------------------------------------------------ calm mix

/// Words of calm music (titles, artists, albums), in a few languages.
const _calmWords = [
  'piano',
  'acoustic',
  'acoustique',
  'unplugged',
  'lofi',
  'lo-fi',
  'chill',
  'ambient',
  'calm',
  'calme',
  'relax',
  'instrumental',
  'study',
  'focus',
  'jazz',
  'classical',
  'classique',
  'nocturne',
  'sonata',
  'sonate',
  'prelude',
  'prélude',
  'adagio',
  'ballad',
  'ballade',
  'soft',
  'peaceful',
  'meditation',
  'méditation',
  'sleep',
  'rain',
  'pluie',
  'guitar',
  'guitare',
  'strings',
  'quartet',
  'bossa',
  'orchestra',
  'symphony',
  'soundtrack',
  'ost',
  'cinematic',
];

/// Words of loud music: these songs come last.
const _loudWords = [
  'remix',
  'bass boosted',
  'hardstyle',
  'dubstep',
  'metal',
  'trap',
  'drill',
  'edm',
  'party',
  'club',
  'hard rock',
  'hype',
  'workout',
  'nightcore',
  'speed up',
  'sped up',
];

final _wordSplit = RegExp(r'[^a-z0-9àâäéèêëîïôöùûüç\-]+');

/// How calm [song] looks from its words: above 0 calm, below 0 loud.
double focusCalmScore(Map song) {
  final text = [
    song['title'],
    song['artist'],
    song['album'],
    song['genre'],
  ].whereType<String>().join(' ').toLowerCase();
  if (text.isEmpty) return 0;
  final words = text.split(_wordSplit).toSet();
  var score = 0.0;
  for (final word in _calmWords) {
    if (word.contains(' ') ? text.contains(word) : words.contains(word)) {
      score += 1;
    }
  }
  for (final word in _loudWords) {
    if (word.contains(' ') ? text.contains(word) : words.contains(word)) {
      score -= 1.5;
    }
  }
  // Very short songs (jingles, intros) do not help to focus.
  final duration = song['duration'];
  if (duration is num && duration > 0 && duration < 90) score -= 1;
  return score;
}

/// « Mix calme »: songs of the library ([pool]: favourites, downloads,
/// history), calm ones first, then what the user likes most; songs set
/// aside, skipped often or by a blocked artist are left out, and never more
/// than two songs of an artist in a row. [onlyIds]: the songs that can be
/// played now (the downloads, offline).
List<Map> focusCalmMix({
  required List<Map> pool,
  TasteProfile? profile,
  required DateTime now,
  Set<String>? onlyIds,
  int limit = 40,
}) {
  final seen = <String>{};
  final songs = <Map>[];
  for (final song in pool) {
    final id = '${song['ytid'] ?? ''}';
    if (id.isEmpty || !seen.add(id)) continue;
    if (onlyIds != null && !onlyIds.contains(id)) continue;
    if (profile != null && profile.isExcluded(song)) continue;
    songs.add(song);
  }
  if (songs.isEmpty) return const [];
  // The day's order: the same songs do not always come first.
  final day = now.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  final shift = day % songs.length;
  final rotated = [...songs.skip(shift), ...songs.take(shift)];
  double liking(Map song) {
    if (profile == null || profile.isEmpty) return 0;
    try {
      return profile.affinity(song, at: now).clamp(-2.0, 2.0);
    } catch (_) {
      return 0;
    }
  }

  final ranked = rankForMoment<Map>(rotated, (song) {
    final calm = focusCalmScore(song);
    // 1 neutral; each calm word lifts, each loud one lowers a lot.
    final factor = calm >= 0 ? 1 + calm : 1 / (1 + 3 * -calm);
    final taste = liking(song);
    return factor * (taste >= 0 ? 1 + 0.3 * taste : 1 / (1 - 0.6 * taste));
  }, strength: 1.4);
  return spreadArtists<Map>(ranked, mainArtistKey).take(limit).toList();
}
