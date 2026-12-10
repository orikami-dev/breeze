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
import 'package:musify/ongaku/invite/guest_session.dart';
import 'package:musify/ongaku/radio/radio_library.dart' show ondeaRadioRecents;
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/common_services.dart' show userRecentlyPlayed;

/// Breeze 2.5: what guest mode puts back at the end, as a second safety
/// behind the recorders' own switch: « Récemment écoutés », the search
/// history, the recent radios (a swipe or a « Tout effacer » of the guest
/// is undone too) and « Reprendre la lecture ».
List<GuestKeeper> breezeGuestKeepers() => [
  _userList('recentlyPlayedSongs', userRecentlyPlayed),
  _userList('searchHistory', searchHistoryNotifier),
  _userList('ondeaRadioRecents', ondeaRadioRecents),
  GuestKeeper(
    name: 'resume',
    capture: () {
      if (!Hive.isBoxOpen(_resumeBox)) return null;
      final box = Hive.box(_resumeBox);
      return {'queue': box.get('queue'), 'spot': box.get('spot')};
    },
    restore: (value) async {
      if (value is! Map || !Hive.isBoxOpen(_resumeBox)) return;
      final box = Hive.box(_resumeBox);
      for (final key in const ['queue', 'spot']) {
        final before = value[key];
        if (before == null) {
          await box.delete(key);
        } else {
          await box.put(key, before);
        }
      }
    },
  ),
];

/// The box of « Reprendre la lecture » (`HiveResumeStore`).
const _resumeBox = 'ondea_resume';

GuestKeeper _userList<T>(String key, ValueNotifier<List<T>> notifier) =>
    GuestKeeper(
      name: key,
      capture: () => List<Object?>.of(notifier.value),
      restore: (value) async {
        final list = value is List ? value : const [];
        notifier.value = List<T>.of(list.whereType<T>());
        if (Hive.isBoxOpen('user')) {
          await Hive.box('user').put(key, notifier.value);
        }
      },
    );
