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
import 'package:musify/services/settings_manager.dart' show sleepTimerNotifier;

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

/// Musify's sleep timer only keeps the length chosen, not when it ends.
/// This keeps the end time, so the player can show the minutes left.
class OndeaSleepClock {
  OndeaSleepClock._();

  static final state = ValueNotifier<SleepState>(const SleepOff());

  static bool _started = false;

  /// Follows Musify's timer from the start of the app.
  static void start() {
    if (_started) return;
    _started = true;
    sleepTimerNotifier.addListener(_sync);
    _sync();
  }

  static void _sync() =>
      state.value = fromTimer(sleepTimerNotifier.value, now: DateTime.now());

  /// To call after setting Musify's timer: the same length chosen again
  /// does not notify, yet the timer starts over.
  static void restarted() => _sync();

  /// Reads Musify's value: null or zero is off, negative is the end of the
  /// song, positive the length chosen [now].
  @visibleForTesting
  static SleepState fromTimer(Duration? value, {required DateTime now}) {
    if (value == null || value == Duration.zero) return const SleepOff();
    if (value.isNegative) return const SleepAtEndOfSong();
    return SleepAt(now.add(value));
  }
}
