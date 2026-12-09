/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/scrobble/scrobble_track.dart';

/// A song is scrobbled after half its length or this, whichever comes
/// first.
const scrobbleMaxWait = Duration(minutes: 4);

/// Listening time after which a track of [length] counts as a listen, or
/// null when it never does (30 seconds or less, or unknown).
Duration? scrobbleThreshold(Duration? length) {
  if (length == null || length <= scrobbleMinTrackLength) return null;
  final half = Duration(milliseconds: length.inMilliseconds ~/ 2);
  return half < scrobbleMaxWait ? half : scrobbleMaxWait;
}

/// Breeze 2.1: follows the player like the taste recorder does (current
/// song, playing or not, end of a song) and says when to send "now
/// playing" and when the song counts as a listen.
///
/// Only time actually spent playing counts: paused or buffering time does
/// not, and a seek moves the position without adding time, so jumping to
/// the end does not scrobble. Each play of a queue entry scrobbles at most
/// once; the same entry played again after its end (repeat one, "play
/// again") is a new play and counts again.
class ScrobbleTracker {
  ScrobbleTracker({
    required this.onNowPlaying,
    required this.onScrobble,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final void Function(ScrobbleTrack track) onNowPlaying;
  final void Function(ScrobbleTrack track) onScrobble;
  final DateTime Function() _clock;

  _Play? _play;

  /// The queue entry followed, if any.
  String? get currentKey => _play?.key;

  /// Time heard of the current play.
  Duration get listened {
    final play = _play;
    if (play == null) return Duration.zero;
    return play.listened + _running(play);
  }

  /// [song] (queue entry [key]) became the current song. Calling it again
  /// for the same entry only updates its length.
  void onSong(Map song, {required String key, Duration? duration}) {
    final play = _play;
    if (play != null && play.key == key) {
      if (duration != null &&
          duration > Duration.zero &&
          duration != play.duration) {
        play.duration = duration;
        play.track = scrobbleTrackFromSong(
          song,
          startedAt: play.startedAt,
          duration: duration,
        );
        _announce(play);
      }
      check();
      return;
    }
    _finish();
    final now = _clock();
    _play = _Play(key, song, now, duration)
      ..track = scrobbleTrackFromSong(song, startedAt: now, duration: duration);
  }

  /// The player plays (ready and playing) or not.
  void onPlaying(bool playing, {double speed = 1}) {
    final play = _play;
    if (play == null) return;
    _settle(play);
    play
      ..playingSince = playing ? _clock() : null
      ..speed = speed > 0 && speed.isFinite ? speed : 1;
    if (playing) _announce(play);
    check();
  }

  /// The song reached its end: its play is over, and the same entry
  /// starting again is a new play (repeat one).
  void onCompleted() {
    final play = _play;
    if (play == null) return;
    _finish();
    final now = _clock();
    _play = _Play(play.key, play.song, now, play.duration)
      ..track = scrobbleTrackFromSong(
        play.song,
        startedAt: now,
        duration: play.duration,
      );
  }

  /// Playback stopped.
  void onStopped() => _finish();

  /// Forgets the current play without scrobbling it (scrobbling paused).
  void reset() => _play = null;

  /// Scrobbles the current play when it has been heard long enough.
  /// Returns how long it still has to play before that, while it plays
  /// (to check again then); null otherwise.
  Duration? check() {
    final play = _play;
    if (play == null || play.scrobbled) return null;
    final track = play.track;
    final threshold = scrobbleThreshold(play.duration ?? _songLength(play));
    if (track == null || threshold == null) return null;
    final heard = play.listened + _running(play);
    if (heard >= threshold) {
      play.scrobbled = true;
      onScrobble(track);
      return null;
    }
    if (play.playingSince == null) return null;
    final left = threshold - heard;
    return Duration(microseconds: (left.inMicroseconds / play.speed).ceil());
  }

  void _announce(_Play play) {
    final track = play.track;
    if (play.announced || track == null || play.playingSince == null) return;
    play.announced = true;
    onNowPlaying(track);
  }

  void _finish() {
    final play = _play;
    if (play == null) return;
    _settle(play);
    play.playingSince = null;
    check();
    _play = null;
  }

  Duration _running(_Play play) {
    final since = play.playingSince;
    if (since == null) return Duration.zero;
    final elapsed = _clock().difference(since);
    if (elapsed <= Duration.zero) return Duration.zero;
    return elapsed * play.speed;
  }

  void _settle(_Play play) {
    play.listened += _running(play);
    if (play.playingSince != null) play.playingSince = _clock();
  }

  static Duration? _songLength(_Play play) {
    final seconds = play.track?.duration;
    return seconds == null ? null : Duration(seconds: seconds);
  }
}

class _Play {
  _Play(this.key, this.song, this.startedAt, Duration? duration)
    : duration = duration != null && duration > Duration.zero ? duration : null;

  final String key;
  final Map song;
  final DateTime startedAt;
  Duration? duration;
  ScrobbleTrack? track;
  Duration listened = Duration.zero;
  DateTime? playingSince;
  double speed = 1;
  bool announced = false;
  bool scrobbled = false;
}
