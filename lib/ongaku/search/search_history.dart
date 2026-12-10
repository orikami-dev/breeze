/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/screens/search_page.dart' show searchHistoryNotifier;
import 'package:musify/services/data_manager.dart' show addOrUpdateData;

/// Most searches kept (Musify kept them all; the oldest now go).
const _maxHistory = 50;

/// Puts [query] first in the search history (Hive `user` box,
/// `searchHistory`, as in Musify).
void rememberSearch(String query) {
  final q = query.trim();
  // Breeze 2.5: a guest's searches are not kept.
  if (q.isEmpty || OndeaGuestMode.isGuest) return;
  final updated = [
    q,
    ...searchHistoryNotifier.value.where((item) => item != q),
  ].take(_maxHistory).toList();
  searchHistoryNotifier.value = updated;
  unawaited(addOrUpdateData<List>('user', 'searchHistory', updated));
}

/// Removes one past search.
void forgetSearch(Object? query) {
  final updated = List.of(searchHistoryNotifier.value)..remove(query);
  searchHistoryNotifier.value = updated;
  unawaited(addOrUpdateData<List>('user', 'searchHistory', updated));
}
