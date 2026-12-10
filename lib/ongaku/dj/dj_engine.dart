/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:math' as math;

import 'package:musify/ongaku/dj/dj_plan.dart';

/// Breeze 3.0 « Mix DJ »: runs one beat-matched transition on two players.
///
/// The crossfade (`lib/ongaku/sound/crossfade.dart`) has already handed the
/// ending song to its second player ([DjMixRun.out]) and moved Musify's
/// player to the next song ([DjMixRun.into]), muted. From there:
///
/// 1. wait: until a moment before the incoming song must start;
/// 2. sync: the incoming song gets its speed and is sent where it must be
///    (a seek that aims at where it should be once the seek is done, the
///    seek's own delay measured and corrected, three tries at most);
/// 3. mix: every 30 ms the two positions are compared, and the incoming
///    song's speed is nudged (4 % at most, pitch kept) so its beats stay
///    on the outgoing ones; the volumes and the bass follow the beats;
/// 4. back to speed: after the mix the incoming song returns to its own
///    speed over eight beats.
///
/// When the beats cannot be lined up by the downbeat, the transition goes
/// on as a plain crossfade over the same beats ([DjOutcome.unsynced]).

/// One player, as the mix sees it. Speeds are absolute (the user's speed
/// included).
abstract class DjDeck {
  Duration get position;
  double get speed;

  /// Playing, with its sound ready.
  bool get running;

  /// The song has played to its end.
  bool get completed;

  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);
  Future<void> seek(Duration position);

  /// Whether [setBassCut] works on this player (the user's equalizer on).
  bool get canCutBass;

  /// Lowers the bass by [db] from the user's sound (0: the user's sound).
  Future<void> setBassCut(double db);
}

/// Time, real or simulated (tests).
abstract class DjClock {
  Future<void> sleep(Duration duration);
}

class _RealClock implements DjClock {
  const _RealClock();
  @override
  Future<void> sleep(Duration duration) => Future<void>.delayed(duration);
}

enum DjOutcome {
  /// Beat-matched to the end.
  mixed,

  /// The beats could not be lined up: a plain crossfade was done instead.
  unsynced,

  /// The incoming song was not ready in time: nothing was done, the usual
  /// crossfade takes over.
  notReady,

  /// Paused or skipped: everything is back to the user's sound and speed.
  cancelled,
}

/// The state the mix is in (tests and logs).
enum DjPhase { wait, sync, mix, plainFade, restore, done }

class DjMixRun {
  DjMixRun({
    required this.out,
    required this.into,
    required this.plan,
    required this.volume,
    required this.speed,
    this.clock = const _RealClock(),
    this.cancelled,
    this.onProgress,
    this.tick = const Duration(milliseconds: 30),
  });

  /// The ending song and the next one.
  final DjDeck out;
  final DjDeck into;
  final DjTransition plan;

  /// The user's gain and speed.
  final double volume;
  final double speed;

  final DjClock clock;

  /// True once the user paused or skipped.
  final bool Function()? cancelled;

  /// 0 to 1 along the mix (the player's indicator).
  final void Function(double progress)? onProgress;

  final Duration tick;

  DjPhase phase = DjPhase.wait;

  /// Largest gap between the beats (ms) once they were lined up.
  double worstLockedError = 0;

  /// Seeks needed to line the incoming song up.
  int seeks = 0;

  double _intoSpeed = 1;
  bool _bassCut = false;
  bool _swapped = false;

  bool get _stopped => cancelled?.call() ?? false;

  /// Song time of the incoming song minus where it should be (ms).
  double _error() =>
      (into.position - plan.expectedIn(out.position)).inMicroseconds / 1000;

  Future<DjOutcome> run() async {
    try {
      return await _run();
    } catch (_) {
      await _restoreAll();
      rethrow;
    }
  }

  Future<DjOutcome> _run() async {
    final rate = plan.rate;
    _intoSpeed = into.speed;
    // 1. Wait until a moment before the incoming song starts, and until it
    // can start from where it must (not before its beginning).
    const lead = Duration(milliseconds: 2000);
    var syncFrom = plan.fadeAt - lead;
    final earliest =
        plan.outAlign -
        Duration(microseconds: (plan.inAlign.inMicroseconds / rate).round());
    if (syncFrom < earliest) syncFrom = earliest;
    while (out.position < syncFrom) {
      if (_stopped) return _cancel();
      if (out.completed || out.position >= plan.mixEnd) {
        return DjOutcome.notReady;
      }
      await clock.sleep(tick);
    }
    // The incoming song must play (muted) by the time it starts.
    while (!into.running) {
      if (_stopped) return _cancel();
      if (out.position >= plan.fadeAt + plan.outBeat || out.completed) {
        return DjOutcome.notReady;
      }
      await clock.sleep(tick);
    }

    // 2. Sync.
    phase = DjPhase.sync;
    await into.setVolume(0);
    final bassSwap = out.canCutBass && into.canCutBass;
    if (bassSwap) {
      await into.setBassCut(djBassCut);
      _bassCut = true;
    }
    await _setIntoSpeed(speed * rate);
    var latency = const Duration(milliseconds: 200);
    var synced = false;
    while (seeks < 3) {
      if (_stopped) return _cancel();
      final target = plan.expectedIn(out.position + latency * speed);
      seeks++;
      final asked = out.position;
      await into.seek(target < Duration.zero ? Duration.zero : target);
      await _untilMoving();
      final error = _error();
      if (error.abs() <= 120) {
        synced = true;
        break;
      }
      // Behind: the seek took longer than thought (and the reverse).
      final took = out.position - asked;
      latency = Duration(
        microseconds: math.max(
          0,
          math.min(
            1500000,
            (latency.inMicroseconds - error * 1000 / (rate * speed)).round(),
          ),
        ),
      );
      if (took > const Duration(seconds: 3)) break;
    }
    if (!synced) return _plainFade();

    // 3. Mix, with the phase lock.
    phase = DjPhase.mix;
    var locked = false;
    while (true) {
      if (_stopped) return _cancel();
      final position = out.position;
      final beat = plan.beatOf(position);
      if (out.completed || beat >= plan.beats) break;
      final error = _error();
      if (error.abs() <= 25) locked = true;
      if (locked) {
        worstLockedError = math.max(worstLockedError, error.abs());
      }
      // At the downbeat the beats must be together, else a plain fade; a
      // big jump once together is a seek by the user: a plain fade too.
      if (!locked && beat >= 0) return _plainFade();
      if (locked && error.abs() > 250) return _plainFade();
      // Ahead: slower for a moment; behind: faster (about 1.5 s to close),
      // more freely while it is still muted.
      var nudge = 0.0;
      if (error.abs() > 8) {
        final most = locked ? 0.04 : 0.12;
        nudge = (-error / (locked ? 1500 : 400)).clamp(-most, most);
      }
      await _setIntoSpeed(speed * rate * (1 + nudge));
      await into.setVolume(
        locked ? volume * plan.incomingVolume(beat, bassSwap: bassSwap) : 0,
      );
      await out.setVolume(volume * plan.outgoingVolume(beat));
      if (bassSwap && !_swapped && beat >= plan.beats / 2) {
        _swapped = true;
        await into.setBassCut(0);
        _bassCut = false;
        await out.setBassCut(djBassCut);
      }
      onProgress?.call(
        ((beat + plan.preroll) / (plan.beats + plan.preroll)).clamp(0.0, 1.0),
      );
      await clock.sleep(tick);
    }
    await out.setVolume(0);
    await into.setVolume(volume);
    if (_bassCut) {
      await into.setBassCut(0);
      _bassCut = false;
    }
    onProgress?.call(1);

    // 4. Back to the user's speed, smoothly, beat by beat of the incoming
    // song.
    phase = DjPhase.restore;
    if ((rate - 1).abs() > 0.0005 || (_intoSpeed - speed).abs() > 0.0005) {
      final from = into.position;
      final beat = plan.inBeat;
      while (true) {
        if (_stopped) return _cancel();
        final beats =
            (into.position - from).inMicroseconds / beat.inMicroseconds;
        if (beats >= DjTransition.restoreBeats) break;
        await _setIntoSpeed(speed * plan.speedAt(plan.beats + beats));
        await clock.sleep(const Duration(milliseconds: 100));
      }
    }
    await _setIntoSpeed(speed, force: true);
    phase = DjPhase.done;
    return DjOutcome.mixed;
  }

  /// The beats could not be lined up: the incoming song at its own speed,
  /// a plain crossfade over what is left of the mix.
  Future<DjOutcome> _plainFade() async {
    phase = DjPhase.plainFade;
    await _setIntoSpeed(speed, force: true);
    if (_bassCut) {
      await into.setBassCut(0);
      _bassCut = false;
    }
    final from = out.position;
    var length = plan.mixEnd - from;
    if (length < const Duration(seconds: 2)) {
      length = const Duration(seconds: 2);
    }
    while (true) {
      if (_stopped) return _cancel();
      final u = ((out.position - from).inMicroseconds / length.inMicroseconds)
          .clamp(0.0, 1.0);
      await into.setVolume(volume * math.sin(u * math.pi / 2));
      await out.setVolume(volume * math.cos(u * math.pi / 2));
      onProgress?.call(u);
      if (u >= 1 || out.completed) break;
      await clock.sleep(tick);
    }
    await into.setVolume(volume);
    await out.setVolume(0);
    phase = DjPhase.done;
    return DjOutcome.unsynced;
  }

  Future<DjOutcome> _cancel() async {
    await _restoreAll();
    phase = DjPhase.done;
    return DjOutcome.cancelled;
  }

  /// The user's speed, sound and gain on the incoming song.
  Future<void> _restoreAll() async {
    try {
      await _setIntoSpeed(speed, force: true);
      if (_bassCut) await into.setBassCut(0);
      _bassCut = false;
      if (_swapped) await out.setBassCut(0);
      await into.setVolume(volume);
    } catch (_) {}
  }

  /// Speeds in steps of 0.2 %, sent only when they change.
  Future<void> _setIntoSpeed(double value, {bool force = false}) async {
    final stepped = force ? value : (value / 0.002).round() * 0.002;
    if (!force && (stepped - _intoSpeed).abs() < 1e-9) return;
    _intoSpeed = stepped;
    await into.setSpeed(stepped);
  }

  /// Until the incoming song plays again after a seek (1.5 s at most).
  Future<void> _untilMoving() async {
    Duration? from;
    for (var i = 0; i < 75; i++) {
      await clock.sleep(const Duration(milliseconds: 20));
      if (!into.running) continue;
      final now = into.position;
      if (from == null) {
        from = now;
        continue;
      }
      if (now - from > const Duration(milliseconds: 20)) return;
    }
  }
}
