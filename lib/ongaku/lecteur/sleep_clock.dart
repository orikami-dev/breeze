/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';

/// The state of the sleep timer, as the player shows it.
@immutable
sealed class SleepState {
  const SleepState();
}

class SleepOff extends SleepState {
  const SleepOff();
}

/// Music stops at [endsAt].
class SleepAt extends SleepState {
  const SleepAt(this.endsAt);

  final DateTime endsAt;

  /// Whole minutes left, rounded up: "1 min" until the very end.
  int minutesLeft(DateTime now) {
    final left = endsAt.difference(now);
    if (left <= Duration.zero) return 0;
    return (left.inSeconds / 60).ceil();
  }
}

/// Music stops when the song playing ends.
class SleepAtEndOfSong extends SleepState {
  const SleepAtEndOfSong();
}

/// Breeze 2.2: music stops at the end of the album or playlist playing
/// (the end of the queue when its source is unknown).
class SleepAtEndOfQueue extends SleepState {
  const SleepAtEndOfQueue();
}

/// The state of the sleep timer, for the player. Breeze 2.2: written by
/// the smart sleep timer (`smart_sleep.dart`), which lives with the audio
/// handler.
class OndeaSleepClock {
  OndeaSleepClock._();

  static final state = ValueNotifier<SleepState>(const SleepOff());

  /// Reads Musify's value: null or zero is off, negative is the end of the
  /// song, positive the length chosen [now].
  @visibleForTesting
  static SleepState fromTimer(Duration? value, {required DateTime now}) {
    if (value == null || value == Duration.zero) return const SleepOff();
    if (value.isNegative) return const SleepAtEndOfSong();
    return SleepAt(now.add(value));
  }
}
