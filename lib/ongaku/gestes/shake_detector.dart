/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.2: tells a real shake from walking, running or a bump. Pure:
/// it is fed accelerometer samples (without gravity, m/s²) and says when
/// a shake happened.
///
/// A shake is `strokes` strong jolts (above `threshold`) within `window`.
/// Walking with the phone in a hand or a pocket stays well under 15 m/s²;
/// a single bump (the phone put on a table) is one jolt only. After a
/// shake nothing counts for `cooldown`, so one long shake skips one song.
library;

import 'dart:math' as math;

class ShakeDetector {
  ShakeDetector({
    this.threshold = 22,
    this.strokes = 3,
    this.window = const Duration(milliseconds: 800),
    this.cooldown = const Duration(milliseconds: 1500),
  });

  /// m/s², gravity left out.
  final double threshold;
  final int strokes;
  final Duration window;
  final Duration cooldown;

  final _jolts = <Duration>[];
  bool _above = false;
  Duration? _lastShake;

  /// Adds a sample taken at [at] (any steady clock); true when it ends a
  /// shake.
  bool add(double x, double y, double z, Duration at) {
    final last = _lastShake;
    if (last != null && at - last < cooldown) {
      _above = false;
      return false;
    }
    final strength = math.sqrt(x * x + y * y + z * z);
    if (!strength.isFinite) return false;
    // A jolt is counted when the strength goes over the line, not for each
    // sample above it (one stroke lasts several samples).
    final above = strength >= threshold;
    final starts = above && !_above;
    // A little below the line before a new jolt counts (no flicker).
    _above = above || (_above && strength >= threshold * 0.7);
    if (!starts) return false;
    _jolts
      ..add(at)
      ..removeWhere((t) => at - t > window);
    if (_jolts.length < strokes) return false;
    _jolts.clear();
    _lastShake = at;
    return true;
  }

  /// Forgets the jolts (the player paused, the app went away).
  void reset() {
    _jolts.clear();
    _above = false;
  }
}
