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
import 'dart:math' as math;

import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/lecteur/gain_ramp.dart';
import 'package:musify/ongaku/lecteur/player_fader.dart';
import 'package:musify/ongaku/lecteur/sleep_clock.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/settings_manager.dart' show sleepTimerNotifier;

/// Breeze 2.2: the smart sleep timer. A length, the end of the song, or
/// the end of the album or playlist; the music fades out over its last
/// seconds, then pauses, and the player's gain is given back as it was.
///
/// It lives with the audio handler (started with it), so it keeps running
/// while the app is in the background.

/// The sleep timer's maths, pure (tests).
class OndeaSleepPlan {
  OndeaSleepPlan._();

  /// Fade of a timer: its last 20 seconds.
  static const timerFade = Duration(seconds: 20);

  /// The crossfade is not started this close to the end of a timer: the
  /// music then fades out alone.
  static const crossfadeGuard = Duration(seconds: 60);

  /// Level (0 to 1) of a timer ending at [endsAt], at [now].
  static double timerLevel(DateTime endsAt, DateTime now) =>
      _level(endsAt.difference(now), timerFade);

  /// Fade at the end of a song of [length]: its last 10 seconds, a quarter
  /// of a short song.
  static Duration songFade(Duration length) {
    final quarter = length ~/ 4;
    const most = Duration(seconds: 10);
    return quarter < most ? quarter : most;
  }

  /// Level at the end of the song: [position] in a song of [length]
  /// played at [speed].
  static double songLevel({
    required Duration position,
    required Duration length,
    double speed = 1,
  }) {
    if (length <= Duration.zero) return 1;
    final left = length - position;
    final real = Duration(
      microseconds: (left.inMicroseconds / math.max(0.25, speed)).round(),
    );
    return _level(real, songFade(length));
  }

  static double _level(Duration left, Duration fade) {
    if (fade <= Duration.zero || left >= fade) return 1;
    if (left <= Duration.zero) return 0;
    return ondeaEase(left.inMicroseconds / fade.inMicroseconds);
  }

  /// The song at [current] is the last of the album or playlist: only
  /// songs added by autoplay come after it.
  static bool isLastOfList(List<Map> queue, int current) {
    if (current < 0 || current >= queue.length) return true;
    return queue.skip(current + 1).every((s) => s['isAutoPicked'] == true);
  }

  /// "12:05" or "45 s" for a time left; minutes rounded up above 1 min.
  static String shortLeft(Duration left) {
    if (left <= Duration.zero) return '0 s';
    if (left < const Duration(minutes: 1)) return '${left.inSeconds} s';
    return '${(left.inSeconds / 60).ceil()} min';
  }
}

class OndeaSmartSleep {
  OndeaSmartSleep._();

  static MusifyAudioHandler? _handler;
  static Timer? _ticker;
  static bool _ending = false;

  /// Follows the audio handler (start of the app).
  static void start(MusifyAudioHandler handler) {
    if (identical(_handler, handler)) return;
    _handler = handler;
    sleepTimerNotifier.addListener(_onMusifyTimer);
  }

  static SleepState get state => OndeaSleepClock.state.value;

  /// The crossfade waits: the timer ends soon. (At the end of the song or
  /// of the list, Musify's end-of-song flag already keeps it off.)
  static bool get blocksCrossfade {
    final s = state;
    return s is SleepAt &&
        s.endsAt.difference(DateTime.now()) < OndeaSleepPlan.crossfadeGuard;
  }

  /// Music pauses after [length].
  static void setTimer(Duration length) {
    final handler = _handler;
    if (handler == null || length <= Duration.zero) return;
    _reset(handler);
    OndeaSleepClock.state.value = SleepAt(DateTime.now().add(length));
    sleepTimerNotifier.value = length;
    _run();
  }

  /// Music stops when the song playing ends.
  static void endOfSong() {
    final handler = _handler;
    if (handler == null) return;
    _reset(handler);
    OndeaSleepClock.state.value = const SleepAtEndOfSong();
    unawaited(handler.setSleepTimerEndOfSong());
    _run();
  }

  /// Music stops after the last song of the album or playlist.
  static void endOfList() {
    final handler = _handler;
    if (handler == null) return;
    _reset(handler);
    OndeaSleepClock.state.value = const SleepAtEndOfQueue();
    sleepTimerNotifier.value = const Duration(milliseconds: -1);
    _run();
  }

  /// Five more minutes (a timer that runs).
  static void addFiveMinutes() {
    final s = state;
    if (s is! SleepAt) return;
    final now = DateTime.now();
    final from = s.endsAt.isBefore(now) ? now : s.endsAt;
    final endsAt = from.add(const Duration(minutes: 5));
    OndeaSleepClock.state.value = SleepAt(endsAt);
    sleepTimerNotifier.value = endsAt.difference(now);
  }

  /// Off, the music goes on as it was.
  static void cancel() {
    final handler = _handler;
    if (handler != null) _reset(handler);
    OndeaSleepClock.state.value = const SleepOff();
    sleepTimerNotifier.value = null;
  }

  static void _reset(MusifyAudioHandler handler) {
    _ticker?.cancel();
    _ticker = null;
    _ending = false;
    // Musify's own timer and flags off, ours replaces them.
    handler.cancelSleepTimer();
    OndeaPlayerFader.current?.restore();
  }

  static void _run() {
    _ticker ??= Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _tick(),
    );
  }

  static void _tick() {
    final handler = _handler;
    if (handler == null) return;
    final player = handler.audioPlayer;
    final fader = OndeaPlayerFader.of(player);
    final s = state;
    switch (s) {
      case SleepOff():
        _ticker?.cancel();
        _ticker = null;
        return;
      case SleepAt(:final endsAt):
        final now = DateTime.now();
        if (!now.isBefore(endsAt)) {
          unawaited(_finish(pause: true));
          return;
        }
        final level = OndeaSleepPlan.timerLevel(endsAt, now);
        if (level < 1 || fader.control.sleepLevel < 1) {
          fader.setSleepLevel(level);
        }
      case SleepAtEndOfSong():
        _songFade(handler, fader);
      case SleepAtEndOfQueue():
        final queue = handler.browserQueue;
        final last = OndeaSleepPlan.isLastOfList(
          queue,
          handler.currentQueueIndex,
        );
        // Musify stops at the end of the song while the flag is up.
        handler.sleepTimerEndOfSong = last;
        if (last) {
          _songFade(handler, fader);
        } else if (fader.control.sleepLevel < 1) {
          fader.setSleepLevel(1);
        }
    }
  }

  static void _songFade(MusifyAudioHandler handler, OndeaPlayerFader fader) {
    final player = handler.audioPlayer;
    final length = player.duration;
    if (length == null || !player.playing) return;
    final level = OndeaSleepPlan.songLevel(
      position: player.position,
      length: length,
      speed: player.speed,
    );
    if (level < 1 || fader.control.sleepLevel < 1) {
      fader.setSleepLevel(level);
    }
  }

  /// Musify stopped at the end of the song (its flag): gain back, off.
  static void _onMusifyTimer() {
    final s = state;
    if (sleepTimerNotifier.value != null) return;
    if (s is SleepAtEndOfSong || s is SleepAtEndOfQueue) {
      unawaited(_finish(pause: false));
    }
  }

  static Future<void> _finish({required bool pause}) async {
    if (_ending) return;
    _ending = true;
    _ticker?.cancel();
    _ticker = null;
    final handler = _handler;
    try {
      if (pause && handler != null && handler.audioPlayer.playing) {
        await handler.pause();
      }
      logger.log('Breeze sleep timer: music paused');
    } catch (e) {
      logger.log('Breeze sleep timer: pause failed', error: e);
    } finally {
      // Always the gain back, even if the pause failed.
      OndeaPlayerFader.current?.restore();
      handler?.sleepTimerEndOfSong = false;
      OndeaSleepClock.state.value = const SleepOff();
      sleepTimerNotifier.value = null;
      _ending = false;
    }
  }
}
