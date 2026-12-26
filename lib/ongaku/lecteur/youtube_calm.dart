/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';

/// Breeze 3.3: YouTube limits the requests of an address that asks too
/// much, for a while. Going on asking keeps the limit on, so what nobody
/// waits for (Accueil's mixes, the songs ahead) stops for [rest], and what
/// is left goes to the song asked for now. A song that YouTube serves ends
/// the pause.
abstract final class BreezeYoutubeCalm {
  static const rest = Duration(minutes: 5);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static DateTime? _until;

  /// YouTube refused a request because there were too many.
  static void refused() => _until = clock().add(rest);

  /// YouTube served a song.
  static void served() => _until = null;

  /// Whether requests nobody waits for are paused.
  static bool get on {
    final until = _until;
    return until != null && clock().isBefore(until);
  }

  @visibleForTesting
  static void reset() {
    clock = DateTime.now;
    _until = null;
  }
}
