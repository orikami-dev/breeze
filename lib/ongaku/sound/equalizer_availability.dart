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

/// Breeze 3.1.1: whether this device has Android's equalizer. Some TVs
/// (the owner's Philips) never create it; the player's native side says so
/// (`Equalizer` null), and then the « Égaliseur » row is hidden on a TV
/// (lib/ongaku/tv/tv_hidden_settings.dart). True until told otherwise.
final ValueNotifier<bool> breezeEqualizerAvailable = ValueNotifier<bool>(true);
