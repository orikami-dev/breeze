/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.4: the settings of the lyrics outside the app. Both off by
/// default.
library;

import 'package:musify/ongaku/storage/storage_settings.dart';

/// « Paroles flottantes »: the bubble over other apps.
final breezeFloatingLyrics = StoredSetting<bool>('breezeFloatingLyrics', false);

/// The bubble's text size.
const breezeBubbleSizes = ['small', 'medium', 'large'];

final breezeFloatingLyricsSize = StoredSetting<String>(
  'breezeFloatingLyricsSize',
  'medium',
  isValid: breezeBubbleSizes.contains,
);

/// « Paroles sur l'écran verrouillé ».
final breezeLockScreenLyrics = StoredSetting<bool>(
  'breezeLockScreenLyrics',
  false,
);
