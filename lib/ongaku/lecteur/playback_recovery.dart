/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

/// What [PlaybackRecovery] needs from the player. The app binds it to
/// Musify's audio handler (`playback_recovery_binding.dart`); the tests use
/// a fake.
abstract class RecoveryPlayer {
  /// Identifies the song playing now (its queue entry), null when none.
  String? get currentKey;

  /// Title of the song playing now, for the toast.
  String get currentTitle;

  /// Position in the song playing now.
  Duration get position;

  /// Whether a fresh stream can be asked for this song: an online song
  /// (not a downloaded or local file, not a radio) and not in offline mode.
  bool get canRefreshStream;

  /// Whether another song can follow: one is queued, repeat all is on, or
  /// autoplay can find one.
  bool get canSkip;

  /// Loads the current song again from a new stream URL, at [position].
  /// True when it plays again.
  Future<bool> reloadWithFreshStream(Duration position);

  /// Moves on to the next song.
  Future<void> skipToNext();

  /// Stops playback.
  Future<void> stop();
}

/// What was done about an error.
enum RecoveryOutcome {
  /// The same song plays again from a new stream.
  retried,

  /// The song was given up and the next one starts.
  skipped,

  /// Too many songs failed in a row, or no song can follow: stopped.
  stopped,

  /// Nothing to do: a duplicate report, or no song.
  ignored,
}

/// Keeps the music going when a song cannot be played.
///
/// * A song that fails while playing (stream cut, URL expired, HTTP 403)
///   is loaded once more from a fresh stream, where it stopped.
/// * A song that still fails, or that cannot start (Musify's loader has
///   already tried a fresh URL and its fallback clients), is given up: a
///   discreet toast names it and the next song starts.
/// * After [maxFailuresInARow] songs given up in a row, playback stops with
///   a toast: no endless loop through a broken queue or a dead network.
///   The count starts again once a song has played [healthyAfter].
class PlaybackRecovery {
  PlaybackRecovery(
    this.player, {
    required this.notify,
    this.log,
    DateTime Function()? clock,
    this.maxFailuresInARow = 4,
    this.duplicateWindow = const Duration(seconds: 4),
    this.healthyAfter = const Duration(seconds: 15),
  }) : _clock = clock ?? DateTime.now;

  final RecoveryPlayer player;

  /// Shows a short message to the user.
  final void Function(RecoveryMessage message) notify;

  /// Writes to the app's log (no personal data: keys only).
  final void Function(String message, [Object? error])? log;

  final DateTime Function() _clock;
  final int maxFailuresInARow;
  final Duration duplicateWindow;
  final Duration healthyAfter;

  int _failuresInARow = 0;
  String? _retriedKey;
  String? _handledKey;
  DateTime? _handledAt;
  bool _busy = false;

  /// Songs given up in a row, for tests and the log.
  int get failuresInARow => _failuresInARow;

  /// True while a fresh stream is being loaded: errors raised by that load
  /// belong to it.
  bool get busy => _busy;

  /// A song failed while it was playing.
  Future<RecoveryOutcome> onPlaybackError(Object? error) async {
    final key = player.currentKey;
    if (key == null || _busy) return RecoveryOutcome.ignored;
    if (_isDuplicate(key)) return RecoveryOutcome.ignored;
    _remember(key);
    log?.call('Breeze recovery: playback error on $key', error);

    if (player.canRefreshStream && _retriedKey != key) {
      _retriedKey = key;
      _busy = true;
      var ok = false;
      try {
        ok = await player.reloadWithFreshStream(player.position);
      } catch (e) {
        log?.call('Breeze recovery: fresh stream failed on $key', e);
      } finally {
        _busy = false;
        // Errors of the reload itself arrive around now: same song.
        _remember(key);
      }
      if (ok) {
        log?.call('Breeze recovery: $key plays again from a fresh stream');
        return RecoveryOutcome.retried;
      }
    }
    return _giveUp(key);
  }

  /// A song could not start: Musify's loader already tried a fresh URL
  /// (and its fallback clients), so it goes straight to the next song.
  Future<RecoveryOutcome> onLoadFailed(Object? error) async {
    final key = player.currentKey;
    if (key == null || _busy) return RecoveryOutcome.ignored;
    if (_isDuplicate(key)) return RecoveryOutcome.ignored;
    _remember(key);
    log?.call('Breeze recovery: $key could not start', error);
    return _giveUp(key);
  }

  /// The current song has played for [played]: once it is long enough the
  /// count of failures starts again.
  void onProgress(Duration played) {
    if (played >= healthyAfter && _failuresInARow > 0) {
      _failuresInARow = 0;
    }
  }

  /// A new song started: its fresh-stream retry is available again.
  void onSongChanged(String? key) {
    if (key != _retriedKey) _retriedKey = null;
  }

  Future<RecoveryOutcome> _giveUp(String key) async {
    final title = player.currentTitle;
    _failuresInARow++;
    if (_failuresInARow > maxFailuresInARow) {
      log?.call(
        'Breeze recovery: $_failuresInARow songs failed in a row, stopping',
      );
      _failuresInARow = 0;
      await player.stop();
      notify(const RecoveryMessage.stopped());
      return RecoveryOutcome.stopped;
    }
    if (!player.canSkip) {
      log?.call('Breeze recovery: nothing after $key, stopping');
      await player.stop();
      notify(RecoveryMessage.notPlayable(title));
      return RecoveryOutcome.stopped;
    }
    notify(RecoveryMessage.skipped(title));
    await player.skipToNext();
    // Repeat all on a single song, or a queue that did not move: stop
    // rather than fail on the same song again and again.
    if (player.currentKey == key) {
      log?.call('Breeze recovery: still on $key after skipping, stopping');
      await player.stop();
      return RecoveryOutcome.stopped;
    }
    return RecoveryOutcome.skipped;
  }

  bool _isDuplicate(String key) {
    final at = _handledAt;
    return key == _handledKey &&
        at != null &&
        _clock().difference(at) < duplicateWindow;
  }

  void _remember(String key) {
    _handledKey = key;
    _handledAt = _clock();
  }
}

/// The toast shown after an error.
class RecoveryMessage {
  const RecoveryMessage.skipped(this.title)
    : kind = RecoveryMessageKind.skipped;
  const RecoveryMessage.notPlayable(this.title)
    : kind = RecoveryMessageKind.notPlayable;
  const RecoveryMessage.stopped()
    : kind = RecoveryMessageKind.stopped,
      title = '';

  final RecoveryMessageKind kind;
  final String title;
}

enum RecoveryMessageKind { skipped, notPlayable, stopped }
