/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Pause au retrait » / « Reprise au retour »: what the
/// player does when headphones leave and come back. Pure: every event
/// comes with its time, so it is tested with a fake clock.
library;

/// What an output change asks of the player.
class OutputChange {
  const OutputChange({
    this.pauseNow = false,
    this.returnedAfterRemoval = false,
  });

  /// The headphones left while the music played: pause at once, the
  /// phone's speaker must not take over.
  final bool pauseNow;

  /// The same headphones are back, in time, after a pause their removal
  /// caused, and nothing happened since that forbids going on.
  final bool returnedAfterRemoval;
}

class RemovalMachine {
  RemovalMachine({
    this.returnWindow = const Duration(minutes: 5),
    this.grace = const Duration(seconds: 10),
    this.link = const Duration(seconds: 3),
  });

  /// How long after their removal the headphones may come back.
  final Duration returnWindow;

  /// Earbuds taken out of the ears pause first (their sensor sends a
  /// pause key) and disconnect a little later, in their case: a pause
  /// this long before the disconnection still is the removal's.
  final Duration grace;

  /// A pause this close to Android's « becoming noisy » signal or to a
  /// pause key was caused by it.
  final Duration link;

  bool _playing = false;
  String? _output;
  bool _headphones = false;

  DateTime? _pausedAt;
  String? _pausedOn;
  DateTime? _noisyAt;
  DateTime? _keyPauseAt;

  String? _armedOutput;
  DateTime? _armedAt;
  bool _focusLost = false;

  /// The output a « Reprise au retour » waits for, if any.
  String? get armedOutput => _armedOutput;

  /// Another app holds the audio focus for a moment (a call, a voice
  /// message): nothing may start.
  bool get focusLost => _focusLost;

  void _disarm() {
    _armedOutput = null;
    _armedAt = null;
  }

  bool _near(DateTime? a, DateTime? b) =>
      a != null && b != null && a.difference(b).abs() <= link;

  /// The player started or stopped playing, whoever asked.
  void playingChanged(bool playing, DateTime now) {
    if (playing == _playing) return;
    _playing = playing;
    if (playing) {
      // Music plays again (the user, a button, another output): there is
      // nothing left to resume.
      _disarm();
      _pausedAt = null;
      _pausedOn = null;
    } else {
      _pausedAt = now;
      _pausedOn = _output;
    }
  }

  /// Android said the output is about to change to the speaker (a wired
  /// plug pulled, a Bluetooth link lost); the player pauses on it.
  void becomingNoisy(DateTime now) => _noisyAt = now;

  /// A pause key came from the headphones (a button, or the sensor of
  /// earbuds taken out of the ears).
  void pauseKey(DateTime now) => _keyPauseAt = now;

  /// Another app took the audio focus ([lost]), or gave it back. A loss
  /// for good ([permanent]: another player started) ends the wait.
  void focusChanged({required bool lost, bool permanent = false}) {
    if (lost && permanent) {
      _disarm();
      _focusLost = false;
      return;
    }
    _focusLost = lost;
  }

  /// The output is now [id] ([headphones]: Bluetooth or wired; [speaker]:
  /// the phone's own).
  OutputChange outputChanged(
    String id, {
    required bool headphones,
    required bool speaker,
    required DateTime now,
  }) {
    final previous = _output;
    final wasHeadphones = _headphones;
    _output = id;
    _headphones = headphones;
    if (previous == null || previous == id) return const OutputChange();

    var pauseNow = false;
    if (wasHeadphones) {
      // The headphones [previous] left.
      if (_playing) {
        // Only the phone's speaker must stay silent: music going on to
        // other headphones or to the car just goes on.
        if (speaker) {
          pauseNow = true;
          _armedOutput = previous;
          _armedAt = now;
        } else {
          _disarm();
        }
      } else {
        final paused = _pausedAt;
        final byRemoval =
            paused != null &&
            _pausedOn == previous &&
            !now.isBefore(paused) &&
            now.difference(paused) <= grace &&
            (_near(_noisyAt, paused) || _near(_keyPauseAt, paused));
        if (byRemoval) {
          _armedOutput = previous;
          _armedAt = now;
        } else {
          _disarm();
        }
      }
    }

    var returned = false;
    if (headphones) {
      final armedAt = _armedAt;
      if (_armedOutput == id && armedAt != null) {
        returned =
            !_playing &&
            !_focusLost &&
            !now.isBefore(armedAt) &&
            now.difference(armedAt) <= returnWindow;
      }
      // Back or not, other headphones or too late: the wait is over.
      _disarm();
    }
    return OutputChange(pauseNow: pauseNow, returnedAfterRemoval: returned);
  }
}
