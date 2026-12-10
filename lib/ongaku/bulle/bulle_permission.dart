/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: « Paroles flottantes » needs Android's « Afficher par-dessus
/// les autres applis ». It is asked only when the switch is turned on, after
/// one sentence in a glass dialog; without it the switch goes back off.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/bulle/bulle_channel.dart';

/// Turns [setting] on if Android allows the overlay, asking for it when
/// needed. [explain] shows the dialog (true: « Continuer »); [waitForReturn]
/// completes when the user comes back from Android's page. Returns the
/// final value of [setting].
Future<bool> breezeEnableFloatingLyrics({
  required ValueNotifier<bool> setting,
  required BulleChannel channel,
  required Future<bool> Function() explain,
  required Future<void> Function() waitForReturn,
  Duration recheckDelay = const Duration(milliseconds: 400),
}) async {
  if (await _allowed(channel)) {
    setting.value = true;
    return true;
  }
  // The switch moves at once and goes back off when nothing is granted.
  setting.value = true;
  _asking = true;
  var granted = false;
  try {
    granted = await _ask(channel, explain, waitForReturn, recheckDelay);
  } finally {
    _asking = false;
  }
  setting.value = granted;
  return granted;
}

/// True while the dialog or Android's page is open: the check on return
/// leaves the switch alone meanwhile.
bool _asking = false;

Future<bool> _ask(
  BulleChannel channel,
  Future<bool> Function() explain,
  Future<void> Function() waitForReturn,
  Duration recheckDelay,
) async {
  var granted = false;
  if (await explain()) {
    var opened = false;
    try {
      opened = await channel.openOverlaySettings();
    } catch (_) {}
    if (opened) {
      await waitForReturn();
      granted = await _allowed(channel);
      // Some Android versions tell the new answer a moment late.
      for (var i = 0; !granted && i < 3; i++) {
        await Future<void>.delayed(recheckDelay);
        granted = await _allowed(channel);
      }
    }
  }
  return granted;
}

/// Turns [setting] off when the permission was taken back in Android's
/// settings (checked at start and when the app comes back).
Future<void> breezeCheckFloatingLyricsAllowed({
  required ValueNotifier<bool> setting,
  required BulleChannel channel,
}) async {
  if (!setting.value || _asking) return;
  if (!await _allowed(channel) && !_asking) setting.value = false;
}

Future<bool> _allowed(BulleChannel channel) async {
  try {
    return await channel.canDrawOverlays();
  } catch (_) {
    return false;
  }
}
