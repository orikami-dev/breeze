/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Lecture à la connexion »: what to do when a known device
/// connects. Pure.
library;

import 'package:musify/ongaku/casque/audio_device.dart';

enum ConnectOutcome {
  /// Leave the player alone.
  nothing,

  /// Go on with what was playing.
  resume,

  /// Play what the device's rule says.
  start,
}

/// What a connection of a device asks for.
///
/// - Music already plays: nothing.
/// - The car resumes by itself (« Reprise en voiture » with Android Auto
///   connected): nothing, so the two never start together.
/// - The device is back after its removal paused the music
///   ([returnedAfterRemoval]): go on with it, if « Reprise au retour » is
///   on or the device has a rule (a rule's playlist is not started over
///   for a short break).
/// - Otherwise the device's rule.
ConnectOutcome decideOnConnect({
  required ConnectRule rule,
  required bool returnedAfterRemoval,
  required bool resumeOnReturn,
  required bool playing,
  required bool carResumes,
}) {
  if (playing || carResumes) return ConnectOutcome.nothing;
  if (returnedAfterRemoval && (resumeOnReturn || rule.action.plays)) {
    return ConnectOutcome.resume;
  }
  return switch (rule.action) {
    ConnectAction.nothing => ConnectOutcome.nothing,
    ConnectAction.resume => ConnectOutcome.resume,
    _ => ConnectOutcome.start,
  };
}

/// Android's `AudioManager.MODE_NORMAL`: no call, no ringing.
const casqueModeNormal = 0;

/// The last check before any automatic start: never in a call or while
/// the phone rings ([audioMode] is not normal), never over another app's
/// music ([otherMusic]), never while another app holds the audio focus
/// ([focusLost]).
bool casqueMayStart({
  required int audioMode,
  required bool otherMusic,
  required bool focusLost,
}) => audioMode == casqueModeNormal && !otherMusic && !focusLost;
