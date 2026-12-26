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

/// Why a song could not start or went on failing (Breeze 3.1.1).
enum LoadFailureKind {
  /// YouTube (or the file) says it cannot be played: skip it.
  unplayable,

  /// The lookup or the load ran out of time: the device or the network is
  /// slow. Worth another try.
  slow,

  /// No connection, an HTTP error: worth another try later.
  network,

  /// Breeze 3.3: YouTube limits the requests of this address. The next
  /// songs would be refused too, and asking on keeps the limit on.
  refused;

  bool get transient => this != unplayable;
}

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

  /// Loads the current song again from the start (Breeze 3.1.1: after a
  /// slow or network failure). A failure is reported again through
  /// [PlaybackRecovery.onLoadFailed].
  Future<void> retryCurrent();

  /// What [error] (reported for the current song) says (Breeze 3.1.1).
  LoadFailureKind failureKind(Object? error);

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

  /// Breeze 3.1.1: the same song is loaded again after a pause (slow or
  /// network failure).
  reloading,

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
///
/// Breeze 3.1.1 (a slow Android TV stopped a big playlist in 22 seconds):
/// * A song that could not start because the device or the network was
///   slow ([LoadFailureKind.transient]) is loaded once more after a pause
///   ([retryPause], « Nouvel essai… »), before being given up.
/// * Such songs count half toward [maxFailuresInARow], and they never stop
///   the queue before [minStreakBeforeStop] has passed since the first
///   failure in a row.
/// * Breeze 3.3: when YouTube limits the requests
///   ([LoadFailureKind.refused]), the same song is tried once more after
///   [refusedPause], then playback stops and says why: going through the
///   queue would have every song refused.
/// * Between songs given up in a row the next one waits a little
///   ([pauseBeforeNext]): a broken network is no longer burnt through in
///   seconds.
class PlaybackRecovery {
  PlaybackRecovery(
    this.player, {
    required this.notify,
    this.log,
    DateTime Function()? clock,
    Future<void> Function(Duration)? wait,
    this.maxFailuresInARow = 4,
    this.duplicateWindow = const Duration(seconds: 4),
    this.healthyAfter = const Duration(seconds: 15),
    this.minStreakBeforeStop = const Duration(seconds: 60),
    this.retryPause = const Duration(seconds: 3),
    this.refusedPause = const Duration(seconds: 15),
  }) : _clock = clock ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  final RecoveryPlayer player;

  /// Shows a short message to the user.
  final void Function(RecoveryMessage message) notify;

  /// Writes to the app's log (no personal data: keys only).
  final void Function(String message, [Object? error])? log;

  final DateTime Function() _clock;
  final Future<void> Function(Duration) _wait;
  final int maxFailuresInARow;
  final Duration duplicateWindow;
  final Duration healthyAfter;
  final Duration minStreakBeforeStop;
  final Duration retryPause;
  final Duration refusedPause;

  int _failuresInARow = 0;
  int _slowInARow = 0;
  DateTime? _streakStart;
  String? _retriedKey;
  String? _handledKey;
  DateTime? _handledAt;
  bool _busy = false;
  String? _reloadedKey;
  String? _reloadingKey;
  bool _retryNoticeShown = false;

  /// Unplayable songs given up in a row, for tests and the log.
  int get failuresInARow => _failuresInARow;

  /// Slow or network failures given up in a row (count half).
  int get slowFailuresInARow => _slowInARow;

  /// The pause before the next song after the [n]-th song given up in a
  /// row: none after the first, then a little longer each time (up to 3 s
  /// for unplayable songs, 15 s for slow or network failures).
  static Duration pauseBeforeNext(int n, {required bool transient}) {
    if (n <= 1) return Duration.zero;
    if (transient) {
      const steps = [2, 4, 8, 15];
      return Duration(seconds: steps[(n - 2).clamp(0, steps.length - 1)]);
    }
    return Duration(seconds: (n - 1).clamp(1, 3));
  }

  /// True while a fresh stream is being loaded: errors raised by that load
  /// belong to it.
  bool get busy => _busy;

  /// A song failed while it was playing.
  Future<RecoveryOutcome> onPlaybackError(Object? error) async {
    final key = player.currentKey;
    if (key == null || _busy) return RecoveryOutcome.ignored;
    if (_isDuplicate(key)) return RecoveryOutcome.ignored;
    _remember(key);
    log?.call('Breeze recovery: playback error, stage=play', _cause(error));

    if (player.canRefreshStream && _retriedKey != key) {
      _retriedKey = key;
      _busy = true;
      var ok = false;
      try {
        ok = await player.reloadWithFreshStream(player.position);
      } catch (e) {
        log?.call('Breeze recovery: fresh stream failed', _cause(e));
      } finally {
        _busy = false;
        // Errors of the reload itself arrive around now: same song.
        _remember(key);
      }
      if (ok) {
        log?.call('Breeze recovery: plays again from a fresh stream');
        return RecoveryOutcome.retried;
      }
    }
    return _giveUp(key, player.failureKind(error));
  }

  /// A song could not start: Musify's loader already tried a fresh URL
  /// (and its fallback clients), so it goes straight to the next song.
  ///
  /// Breeze 3.1.1: when it failed for a slow device or network, the same
  /// song is loaded once more after [retryPause] first.
  Future<RecoveryOutcome> onLoadFailed(Object? error) async {
    final key = player.currentKey;
    if (key == null || _busy) return RecoveryOutcome.ignored;
    // The report of our own reload is not a duplicate.
    final reloadResult = key == _reloadingKey;
    _reloadingKey = null;
    if (!reloadResult && _isDuplicate(key)) return RecoveryOutcome.ignored;
    _remember(key);
    final kind = player.failureKind(error);
    log?.call(
      'Breeze recovery: could not start, kind=${kind.name} '
      'streak=$_failuresInARow+$_slowInARow',
      _cause(error),
    );
    if (kind.transient && player.canRefreshStream && _reloadedKey != key) {
      return _reload(key, kind);
    }
    return _giveUp(key, kind);
  }

  Future<RecoveryOutcome> _reload(String key, LoadFailureKind kind) async {
    final refused = kind == LoadFailureKind.refused;
    _reloadedKey = key;
    _streakStart ??= _clock();
    if (!_retryNoticeShown) {
      _retryNoticeShown = true;
      notify(RecoveryMessage.retrying(refused: refused));
    }
    await _wait(refused ? refusedPause : retryPause);
    // The user moved on meanwhile: nothing to do.
    if (player.currentKey != key) return RecoveryOutcome.ignored;
    log?.call('Breeze recovery: loading the same song again');
    _reloadingKey = key;
    await player.retryCurrent();
    return RecoveryOutcome.reloading;
  }

  /// The current song has played for [played]: once it is long enough the
  /// count of failures starts again.
  void onProgress(Duration played) {
    if (played >= healthyAfter &&
        (_failuresInARow > 0 || _slowInARow > 0 || _streakStart != null)) {
      _resetStreak();
    }
  }

  void _resetStreak() {
    _failuresInARow = 0;
    _slowInARow = 0;
    _streakStart = null;
    _retryNoticeShown = false;
  }

  /// A new song started: its fresh-stream retry is available again.
  void onSongChanged(String? key) {
    if (key != _retriedKey) _retriedKey = null;
    if (key != _reloadedKey) _reloadedKey = null;
  }

  Future<RecoveryOutcome> _giveUp(String key, LoadFailureKind kind) async {
    if (kind == LoadFailureKind.refused) {
      log?.call('Breeze recovery: YouTube limits the requests, stopping');
      _resetStreak();
      // Play again asks for this song again, with its own second try.
      _reloadedKey = null;
      await player.stop();
      notify(const RecoveryMessage.refused());
      return RecoveryOutcome.stopped;
    }
    final title = player.currentTitle;
    final now = _clock();
    final start = _streakStart ??= now;
    if (kind.transient) {
      _slowInARow++;
    } else {
      _failuresInARow++;
    }
    final inARow = _failuresInARow + _slowInARow;
    // Slow or network failures count half, and never stop the queue before
    // [minStreakBeforeStop].
    final score = _failuresInARow + _slowInARow / 2;
    final stop =
        _failuresInARow > maxFailuresInARow ||
        (score > maxFailuresInARow &&
            now.difference(start) >= minStreakBeforeStop);
    if (stop) {
      final slow = _slowInARow > _failuresInARow;
      log?.call(
        'Breeze recovery: $inARow songs failed in a row '
        '($_slowInARow slow or network) in '
        '${now.difference(start).inSeconds}s, stopping',
      );
      _resetStreak();
      await player.stop();
      notify(RecoveryMessage.stopped(slow: slow));
      return RecoveryOutcome.stopped;
    }
    if (!player.canSkip) {
      log?.call('Breeze recovery: nothing to play next, stopping');
      await player.stop();
      notify(RecoveryMessage.notPlayable(title));
      return RecoveryOutcome.stopped;
    }
    notify(RecoveryMessage.skipped(title));
    final pause = pauseBeforeNext(inARow, transient: kind.transient);
    if (pause > Duration.zero) {
      log?.call(
        'Breeze recovery: next song in ${pause.inSeconds}s '
        '(failure $inARow in a row)',
      );
      await _wait(pause);
      // The user chose another song meanwhile.
      if (player.currentKey != key) return RecoveryOutcome.skipped;
    }
    await player.skipToNext();
    // Repeat all on a single song, or a queue that did not move: stop
    // rather than fail on the same song again and again.
    if (player.currentKey == key) {
      log?.call('Breeze recovery: still on the same song after skipping');
      await player.stop();
      return RecoveryOutcome.stopped;
    }
    return RecoveryOutcome.skipped;
  }

  /// The exception type only: messages can hold ids or addresses.
  static String? _cause(Object? error) {
    if (error == null) return null;
    if (error is String) {
      // Musify's `_lastError` strings: keep the first word (a type name or
      // « Failed »), never the rest.
      final first = error.split(RegExp(r'[\s:(]')).first;
      return first.isEmpty ? 'error' : first;
    }
    return '${error.runtimeType}';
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
  const RecoveryMessage.stopped({bool slow = false})
    : kind = slow
          ? RecoveryMessageKind.stoppedSlow
          : RecoveryMessageKind.stopped,
      title = '';

  /// Breeze 3.1.1: « Nouvel essai… » before a song is loaded again.
  const RecoveryMessage.retrying({bool refused = false})
    : kind = refused
          ? RecoveryMessageKind.retryingRefused
          : RecoveryMessageKind.retrying,
      title = '';

  /// Breeze 3.3: stopped, YouTube limits the requests.
  const RecoveryMessage.refused()
    : kind = RecoveryMessageKind.stoppedRefused,
      title = '';

  final RecoveryMessageKind kind;
  final String title;
}

enum RecoveryMessageKind {
  skipped,
  notPlayable,
  stopped,

  /// Breeze 3.1.1: stopped after slow or network failures.
  stoppedSlow,

  /// Breeze 3.1.1: the song is loaded again.
  retrying,

  /// Breeze 3.3: the same, YouTube limits the requests.
  retryingRefused,

  /// Breeze 3.3: stopped, YouTube limits the requests.
  stoppedRefused,
}
