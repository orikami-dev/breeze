/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/storage/title_cleaner.dart';

/// Listening signals: what was played, how far, at what moment, and what
/// was liked, added to a playlist or pushed away. Everything stays on the
/// phone (Hive box `ondea_reco`, see `taste_store.dart`).
///
/// Musify's listening statistics already keep play counts and minutes per
/// song and month: these signals keep what they do not, one small line per
/// play (how it ended, the share heard, the hour and day).

/// What a taste event says about a song.
enum TasteKind {
  /// A play, with how far it went.
  play('p'),

  /// Added to the favourites.
  like('l'),

  /// Taken out of the favourites.
  unlike('u'),

  /// Added to one of the user's playlists.
  playlistAdd('a'),

  /// "Moins comme ça" in the song's menu.
  less('x');

  const TasteKind(this.code);

  final String code;

  static TasteKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// How a play ended.
enum PlayEnd {
  /// The song reached its end (or the fade into the next one).
  natural('n'),

  /// The user moved to another song.
  manual('m'),

  /// Playback stopped (stop button, sleep timer, app closed).
  stopped('s');

  const PlayEnd(this.code);

  final String code;

  static PlayEnd? fromCode(Object? code) {
    for (final end in values) {
      if (end.code == code) return end;
    }
    return null;
  }
}

/// The four parts of the day the profile tells apart.
enum DayPart { morning, afternoon, evening, night }

/// Morning 5–12 h, afternoon 12–18 h, evening 18–23 h, night 23–5 h.
DayPart dayPartOfHour(int hour) {
  if (hour >= 5 && hour < 12) return DayPart.morning;
  if (hour >= 12 && hour < 18) return DayPart.afternoon;
  if (hour >= 18 && hour < 23) return DayPart.evening;
  return DayPart.night;
}

DayPart dayPartOf(DateTime time) => dayPartOfHour(time.hour);

/// Saturday and Sunday.
bool isWeekendDay(int weekday) =>
    weekday == DateTime.saturday || weekday == DateTime.sunday;

/// A play shorter than this, ended by the user, is a skip.
const skipMinListened = Duration(seconds: 30);

/// A play below this share of the song, ended by the user, is a skip.
const skipMinFraction = 0.4;

/// Whether a play is a skip: ended by the user (not at the song's end, not
/// by a stop) before 30 s or before 40 % of the song.
bool isSkip({
  required Duration listened,
  required Duration? duration,
  required PlayEnd end,
}) {
  if (end != PlayEnd.manual) return false;
  if (listened < skipMinListened) return true;
  final total = duration;
  if (total == null || total <= Duration.zero) return false;
  return listened.inMilliseconds / total.inMilliseconds < skipMinFraction;
}

/// Whether a song left at [position] of [duration] reached its end: the
/// smooth mode moves to the next song up to 20 s early, so the last 15 %
/// (at most 25 s, at least 2 s) count as the end.
bool reachedEnd(Duration position, Duration? duration) {
  final total = duration;
  if (total == null || total <= Duration.zero) return false;
  final tail = Duration(
    milliseconds: (total.inMilliseconds * 0.15).round().clamp(2000, 25000),
  );
  return total - position <= tail;
}

/// Key of an artist name: "Adele - Topic", "AdeleVEVO" and "adèle" are one.
String artistKey(String name) => normalizeForMatch(cleanArtistName(name));

/// The artists of [song]: the main one first, then the guests found in the
/// artist name or the title ("A feat. B", "A & B").
List<String> songArtists(Map song) {
  final artist = song['artist']?.toString().trim() ?? '';
  final title = song['title']?.toString() ?? '';
  if (artist.isEmpty) return const [];
  final clean = cleanTrackTitle(title, artist: artist);
  final names = <String>[];
  final seen = <String>{};
  for (final name in [
    ...splitArtistNames(clean.artist.isEmpty ? artist : clean.artist),
    ...clean.featured,
  ]) {
    final key = artistKey(name);
    if (key.isNotEmpty && seen.add(key)) names.add(name.trim());
  }
  if (names.isEmpty) {
    final key = artistKey(artist);
    if (key.isNotEmpty) names.add(cleanArtistName(artist));
  }
  return names;
}

final _artistKeysCache = <String, List<String>>{};

/// Keys of [songArtists], main artist first (remembered for the last
/// songs asked, ranking asks often).
List<String> songArtistKeys(Map song) {
  final cacheKey = '${song['artist']}\u0000${song['title']}';
  final cached = _artistKeysCache.remove(cacheKey);
  if (cached != null) {
    _artistKeysCache[cacheKey] = cached;
    return cached;
  }
  final keys = List<String>.unmodifiable([
    for (final name in songArtists(song)) artistKey(name),
  ]);
  _artistKeysCache[cacheKey] = keys;
  if (_artistKeysCache.length > 3000) {
    _artistKeysCache.remove(_artistKeysCache.keys.first);
  }
  return keys;
}

/// Key of the main artist of [song] ('' when unknown).
String mainArtistKey(Map song) {
  final keys = songArtistKeys(song);
  return keys.isEmpty ? '' : keys.first;
}

/// Where a song plays from: `local` (a file on the phone), `download`,
/// `radio` (a live stream) or `youtube`.
String songSource(Map song, {bool downloaded = false}) {
  final id = song['ytid']?.toString() ?? '';
  if (id.startsWith('local_') || song['isLocal'] == true) return 'local';
  if (song['isLive'] == true) return 'radio';
  if (downloaded) return 'download';
  return 'youtube';
}

/// Longest title or artist name kept in a signal.
const _maxText = 200;

String _cut(String text) =>
    text.length <= _maxText ? text : text.substring(0, _maxText);

final _safeId = RegExp(r'^[A-Za-z0-9_\-.:]{1,120}$');

/// Whether [id] can name a song in the signals (YouTube ids, `local_...`).
bool isSignalId(String id) =>
    // Breeze 2.1: podcast episodes say nothing about musical taste.
    _safeId.hasMatch(id) && !id.startsWith('src:podcast:');

/// One taste signal, stored as a small map of plain values.
class TasteEvent {
  TasteEvent({
    required this.kind,
    required this.id,
    required this.at,
    this.title = '',
    this.artists = const [],
    this.source = 'youtube',
    this.fraction = 0,
    this.listenedSeconds = 0,
    this.end,
    this.skip = false,
    this.repeat = false,
    int? hour,
    int? weekday,
  }) : hour = hour ?? at.hour,
       weekday = weekday ?? at.weekday;

  /// A play of [song] that lasted [listened] of [duration].
  factory TasteEvent.play(
    Map song, {
    required DateTime at,
    required Duration listened,
    required Duration? duration,
    required PlayEnd end,
    bool repeat = false,
    bool downloaded = false,
  }) {
    final total = duration;
    final fraction = total == null || total <= Duration.zero
        ? (end == PlayEnd.natural ? 1.0 : 0.0)
        : (listened.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return TasteEvent(
      kind: TasteKind.play,
      id: song['ytid']?.toString() ?? '',
      at: at,
      title: _cut(song['title']?.toString() ?? ''),
      artists: [for (final a in songArtists(song).take(4)) _cut(a)],
      source: songSource(song, downloaded: downloaded),
      fraction: end == PlayEnd.natural ? 1.0 : fraction,
      listenedSeconds: listened.inSeconds,
      end: end,
      skip: isSkip(listened: listened, duration: duration, end: end),
      repeat: repeat,
    );
  }

  /// Any other signal about [song].
  factory TasteEvent.about(TasteKind kind, Map song, {required DateTime at}) =>
      TasteEvent(
        kind: kind,
        id: song['ytid']?.toString() ?? '',
        at: at,
        title: _cut(song['title']?.toString() ?? ''),
        artists: [for (final a in songArtists(song).take(4)) _cut(a)],
        source: songSource(song),
      );

  final TasteKind kind;

  /// The song's ytid (`local_...` for files on the phone).
  final String id;
  final DateTime at;
  final String title;

  /// Main artist first, then guests.
  final List<String> artists;
  final String source;

  /// Share of the song heard, 0 to 1 (plays).
  final double fraction;
  final int listenedSeconds;

  /// How the play ended (plays).
  final PlayEnd? end;

  /// Ended by the user early ([isSkip]).
  final bool skip;

  /// The same song again right after itself (repeat one, "play again").
  final bool repeat;

  /// Local hour (0–23) and weekday (1 Monday – 7 Sunday) of [at].
  final int hour;
  final int weekday;

  DayPart get dayPart => dayPartOfHour(hour);
  bool get weekend => isWeekendDay(weekday);

  /// Whether the song was heard to its end (or nearly).
  bool get complete =>
      kind == TasteKind.play && (end == PlayEnd.natural || fraction >= 0.8);

  List<String> get artistKeys => [
    for (final name in artists)
      if (artistKey(name).isNotEmpty) artistKey(name),
  ];

  Map<String, Object> toJson() => {
    'k': kind.code,
    'id': id,
    'ts': at.millisecondsSinceEpoch,
    'h': hour,
    'wd': weekday,
    if (title.isNotEmpty) 't': title,
    if (artists.isNotEmpty) 'ar': artists,
    's': source,
    if (kind == TasteKind.play) ...{
      'f': (fraction * 100).round() / 100,
      'ls': listenedSeconds,
      'e': ?end?.code,
      'sk': skip,
      if (repeat) 'r': true,
    },
  };

  /// The event in [raw], or null when anything in it is not as written by
  /// [toJson] (a damaged or foreign entry is skipped, never trusted).
  static TasteEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = TasteKind.fromCode(raw['k']);
    final id = raw['id'];
    final ts = raw['ts'];
    if (kind == null || id is! String || !isSignalId(id) || ts is! int) {
      return null;
    }
    final hour = raw['h'];
    final weekday = raw['wd'];
    final title = raw['t'];
    final artists = raw['ar'];
    final source = raw['s'];
    final fraction = raw['f'];
    final listened = raw['ls'];
    return TasteEvent(
      kind: kind,
      id: id,
      at: DateTime.fromMillisecondsSinceEpoch(ts),
      hour: hour is int && hour >= 0 && hour < 24 ? hour : null,
      weekday: weekday is int && weekday >= 1 && weekday <= 7 ? weekday : null,
      title: title is String ? _cut(title) : '',
      artists: artists is List
          ? [
              for (final a in artists.take(4))
                if (a is String) _cut(a),
            ]
          : const [],
      source: source is String && source.length <= 12 ? source : 'youtube',
      fraction: fraction is num ? fraction.toDouble().clamp(0.0, 1.0) : 0,
      listenedSeconds: listened is int && listened >= 0 ? listened : 0,
      end: PlayEnd.fromCode(raw['e']),
      skip: kind == TasteKind.play && raw['sk'] == true,
      repeat: raw['r'] == true,
    );
  }
}

// ---------------------------------------------------------------- sessions

/// A finished play, as [PlaySessionTracker] saw it.
class PlayRecord {
  const PlayRecord({
    required this.song,
    required this.startedAt,
    required this.listened,
    required this.duration,
    required this.end,
    required this.repeat,
  });

  final Map song;
  final DateTime startedAt;
  final Duration listened;
  final Duration? duration;
  final PlayEnd end;
  final bool repeat;

  bool get skip => isSkip(listened: listened, duration: duration, end: end);

  TasteEvent toEvent({bool downloaded = false}) => TasteEvent.play(
    song,
    at: startedAt,
    listened: listened,
    duration: duration,
    end: end,
    repeat: repeat,
    downloaded: downloaded,
  );
}

class _Session {
  _Session(this.key, this.song, this.startedAt, {required this.repeat});

  final String key;
  final Map song;
  final DateTime startedAt;
  final bool repeat;

  Duration listened = Duration.zero;
  Duration? duration;
  Duration position = Duration.zero;
  DateTime? playingSince;
  double speed = 1;
}

/// Follows the songs of the player and tells, for each one, how long it was
/// heard and how it ended. Pure: fed with events and a clock, so it is
/// tested without a player.
///
/// Time counts while the player really plays (ready and playing), times
/// the speed. A song that comes back after its natural end (repeat one,
/// "play again") is a repeat.
class PlaySessionTracker {
  PlaySessionTracker({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  _Session? _session;
  String? _endedKey;

  /// The song being followed (its ytid), if any.
  String? get currentId => _session?.song['ytid']?.toString();

  /// [song] (queue entry [key]) became the current song. Returns the play
  /// of the song before it, if any. Calling it again for the same entry
  /// only updates its length.
  PlayRecord? onSong(Map song, {required String key, Duration? duration}) {
    final current = _session;
    if (current != null && current.key == key) {
      if (duration != null && duration > Duration.zero) {
        current.duration = duration;
      }
      return null;
    }
    final finished = _finish(PlayEnd.manual);
    final repeat = _endedKey == key;
    _endedKey = null;
    _session = _Session(key, song, _clock(), repeat: repeat)
      ..duration = duration != null && duration > Duration.zero
          ? duration
          : _durationOf(song);
    return finished;
  }

  /// The player plays (ready and playing) or not.
  void onPlaying(bool playing, {double speed = 1}) {
    final session = _session;
    if (session == null) return;
    _tick(session);
    session
      ..playingSince = playing ? _clock() : null
      ..speed = speed > 0 ? speed : 1;
  }

  /// Where the player is in the song.
  void onPosition(Duration position) {
    final session = _session;
    if (session == null || position.isNegative) return;
    session.position = position;
  }

  /// The song reached its end. Returns its play; the same entry starting
  /// over right after is a repeat.
  PlayRecord? onCompleted() {
    final session = _session;
    if (session == null) return null;
    final record = _finish(PlayEnd.natural);
    _endedKey = session.key;
    // Repeat one and "play again" keep the same entry: follow it again.
    _session = _Session(session.key, session.song, _clock(), repeat: true)
      ..duration = session.duration;
    return record;
  }

  /// Playback stopped. Returns the play of the song, if any.
  PlayRecord? onStopped() {
    final record = _finish(PlayEnd.stopped);
    _endedKey = null;
    return record;
  }

  /// Forgets the song being followed without a record (signals switched
  /// off).
  void reset() {
    _session = null;
    _endedKey = null;
  }

  void _tick(_Session session) {
    final since = session.playingSince;
    if (since == null) return;
    final now = _clock();
    final elapsed = now.difference(since);
    if (elapsed > Duration.zero) {
      session.listened += elapsed * session.speed;
    }
    session.playingSince = now;
  }

  PlayRecord? _finish(PlayEnd how) {
    final session = _session;
    _session = null;
    if (session == null) return null;
    _tick(session);
    final listened = session.listened;
    final duration = session.duration;
    var end = how;
    if (end != PlayEnd.natural) {
      final heardAll =
          duration != null &&
          duration > Duration.zero &&
          listened.inMilliseconds >= duration.inMilliseconds * 0.9;
      if (reachedEnd(session.position, duration) || heardAll) {
        end = PlayEnd.natural;
      }
    }
    // Nothing heard: a song passed over while loading or that failed to
    // play, or the entry followed again after its end and then left.
    if (listened < const Duration(seconds: 1)) return null;
    if (session.repeat && listened < const Duration(seconds: 3)) return null;
    return PlayRecord(
      song: session.song,
      startedAt: session.startedAt,
      listened: listened,
      duration: duration,
      end: end,
      repeat: session.repeat,
    );
  }

  static Duration? _durationOf(Map song) {
    final value = song['duration'];
    if (value is int && value > 0) return Duration(seconds: value);
    if (value is num && value > 0) return Duration(seconds: value.toInt());
    if (value is Duration && value > Duration.zero) return value;
    return null;
  }
}
