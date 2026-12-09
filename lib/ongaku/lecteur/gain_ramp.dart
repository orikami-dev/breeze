/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:math' as math;

/// Breeze 2.2: the player's own gain, moved smoothly for the pause and
/// resume fades and the sleep timer. Pure Dart, no timer: whoever owns it
/// calls [OndeaGainControl.tick] (every ~15 ms while a ramp runs).
///
/// The phone's media volume is never touched: only the player's gain,
/// given back exactly as it was once the fade is over.

/// A level from 0 to 1 that moves to a target over a set time.
class OndeaGainRamp {
  OndeaGainRamp([double level = 1]) : _level = _unit(level), _to = _unit(level);

  double _level;
  double _from = 1;
  double _to;
  Duration _length = Duration.zero;
  DateTime? _start;

  double get level => _level;
  double get target => _to;
  bool get running => _start != null;

  /// Moves from the current level to [to] over [over], from [now].
  void start({
    required double to,
    required Duration over,
    required DateTime now,
  }) {
    _from = _level;
    _to = _unit(to);
    _length = over;
    _start = now;
    if (over <= Duration.zero || (_from - _to).abs() < 0.0005) finish();
  }

  /// The level at [now]; the ramp ends once its time is over.
  double tick(DateTime now) {
    final start = _start;
    if (start == null) return _level;
    final t = now.difference(start).inMicroseconds / _length.inMicroseconds;
    if (t >= 1) {
      finish();
    } else {
      _level = _from + (_to - _from) * ondeaEase(math.max(0, t));
    }
    return _level;
  }

  /// Cancels the ramp: straight to its target.
  void finish() {
    _level = _to;
    _start = null;
  }

  /// Puts the level at [level] at once, no ramp.
  void set(double level) {
    _level = _to = _unit(level);
    _start = null;
  }

  /// The levels of a ramp from [from] to [to] seen every [step]: what the
  /// player hears. For tests and the docs.
  static List<double> steps({
    required double from,
    required double to,
    required Duration over,
    Duration step = const Duration(milliseconds: 50),
  }) {
    final t0 = DateTime(2026);
    final ramp = OndeaGainRamp(from)..start(to: to, over: over, now: t0);
    final out = <double>[ramp.level];
    var at = t0;
    while (ramp.running) {
      at = at.add(step);
      out.add(ramp.tick(at));
    }
    return out;
  }
}

/// Soft start and soft end (smoothstep), so no click at either end.
double ondeaEase(double t) {
  final u = t.clamp(0.0, 1.0);
  return u * u * (3 - 2 * u);
}

double _unit(double v) => v.isNaN ? 1 : v.clamp(0.0, 1.0);

/// The player's gain while Breeze lowers it: the gain the user had
/// ([resting]) times the pause/resume ramp times the sleep timer's level.
///
/// [read] and [write] are the player's gain; [persist] keeps the resting
/// gain somewhere safe while it is lowered (null once given back), so a
/// crash never leaves the player quiet.
class OndeaGainControl {
  OndeaGainControl({
    required this.read,
    required this.write,
    required this.now,
    this.persist,
  });

  final double Function() read;
  final void Function(double volume) write;
  final DateTime Function() now;
  final void Function(double? resting)? persist;

  final _ramp = OndeaGainRamp();
  double _sleep = 1;
  double? _resting;
  int _generation = 0;
  double? _written;

  /// The user's gain while Breeze holds it lower, else null.
  double? get resting => _resting;

  /// The gain to give back: the resting one, or the player's own.
  double get restingOrCurrent => _resting ?? read();

  bool get rampRunning => _ramp.running;
  bool get fadingOut => _ramp.running && _ramp.target < 1;
  bool get fadingIn => _ramp.running && _ramp.target >= 1;
  double get rampLevel => _ramp.level;
  double get sleepLevel => _sleep;

  /// Changes each time a fade starts or is cancelled: a pause waiting for
  /// its fade checks it is still the latest.
  int get generation => _generation;

  void _own() {
    if (_resting != null) return;
    final r = _unit(read());
    _resting = r;
    _written = r;
    persist?.call(r);
  }

  void _apply() {
    final resting = _resting;
    if (resting == null) return;
    if (!_ramp.running && _ramp.level >= 1 && _sleep >= 1) {
      _release();
      return;
    }
    final v = resting * _ramp.level * _sleep;
    if (_written == null || (v - _written!).abs() > 0.0005) {
      _written = v;
      write(v);
    }
  }

  void _release() {
    final resting = _resting;
    if (resting == null) return;
    _resting = null;
    _written = null;
    write(resting);
    persist?.call(null);
  }

  /// Starts the fade before a pause; returns its generation.
  int fadeOut(Duration over) {
    _own();
    _generation++;
    _ramp.start(to: 0, over: over, now: now());
    _apply();
    return _generation;
  }

  /// Starts the fade after play: from silence when [fromSilence].
  int fadeIn(Duration over, {required bool fromSilence}) {
    _own();
    _generation++;
    if (fromSilence) _ramp.set(0);
    _ramp.start(to: 1, over: over, now: now());
    _apply();
    return _generation;
  }

  /// Moves the running ramp on; call it every few milliseconds.
  void tick() {
    if (_ramp.running) _ramp.tick(now());
    _apply();
  }

  /// Cancels any ramp: straight back to the full gain (the sleep level
  /// stays). A pause waiting for its fade will not happen.
  void cancelRamp() {
    _generation++;
    _ramp.set(1);
    _apply();
  }

  /// The sleep timer's level (1: not lowered).
  void setSleepLevel(double level) {
    final l = _unit(level);
    if (l >= 1 && _resting == null) {
      _sleep = 1;
      return;
    }
    _own();
    _sleep = l;
    _apply();
  }

  /// The sleep level back to full. A pause or resume fade still moving
  /// goes on (a pause waiting for its fade still happens); the gain is
  /// given back once it is over.
  void restore() {
    _sleep = 1;
    _apply();
  }

  /// Everything back as it was, at once: no ramp, no sleep level.
  void reset() {
    _generation++;
    _ramp.set(1);
    _sleep = 1;
    _apply();
  }
}
