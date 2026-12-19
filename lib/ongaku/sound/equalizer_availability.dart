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
import 'package:musify/ongaku/lecteur/playback_device.dart';

/// Breeze 3.1.1: whether this device has Android's equalizer. Some TVs
/// (the owner's Philips) never create it; the player's native side says so
/// (`Equalizer` null), and then the « Égaliseur » row is hidden on a TV
/// (lib/ongaku/tv/tv_hidden_settings.dart). True until told otherwise.
/// Follows [BreezePlaybackDevice.equalizerAvailable] (asked to Android at
/// the sound start; null = not known yet, counted as available).
final ValueNotifier<bool> breezeEqualizerAvailable = _followPlaybackDevice();

ValueNotifier<bool> _followPlaybackDevice() {
  final device = BreezePlaybackDevice.equalizerAvailable;
  final notifier = ValueNotifier<bool>(device.value != false);
  device.addListener(() => notifier.value = device.value != false);
  return notifier;
}
