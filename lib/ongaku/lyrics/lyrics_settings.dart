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
import 'package:hive_ce/hive_ce.dart';

/// Breeze 2.4: « Mot à mot », the one lyrics setting; its switch is in the
/// lyrics view's ⋯ menu. On by default, kept in Hive's `settings` box.
const lyricsWordByWordKey = 'breezeLyricsWordByWord';

bool _saved() {
  try {
    if (!Hive.isBoxOpen('settings')) return true;
    return Hive.box('settings').get(lyricsWordByWordKey) != false;
  } catch (_) {
    return true;
  }
}

/// Whether the line being sung lights up word by word.
final ValueNotifier<bool> lyricsWordByWord = ValueNotifier<bool>(_saved());

void setLyricsWordByWord(bool value) {
  lyricsWordByWord.value = value;
  try {
    if (Hive.isBoxOpen('settings')) {
      Hive.box('settings').put(lyricsWordByWordKey, value);
    }
  } catch (_) {
    // Kept for this session only.
  }
}
