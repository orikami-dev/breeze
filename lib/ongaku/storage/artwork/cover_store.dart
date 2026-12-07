/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/storage/artwork/cover_lookup.dart';

/// Cover lookups kept in their own Hive box, `ondeaCovers`, so they never
/// mix with Musify's cache (emptied by "Vider") nor with backups.
class HiveCoverLookupStore implements CoverLookupStore {
  static const boxName = 'ondeaCovers';

  /// Old entries are dropped at start past this many.
  static const maxEntries = 5000;

  @override
  CoverLookupResult? read(String key) {
    if (!Hive.isBoxOpen(boxName)) return null;
    final raw = Hive.box(boxName).get(key);
    return raw is Map ? CoverLookupResult.fromJson(raw) : null;
  }

  @override
  Future<void> write(String key, CoverLookupResult result) async {
    if (!Hive.isBoxOpen(boxName)) return;
    await Hive.box(boxName).put(key, result.toJson());
  }
}

/// The app's cover lookup, with the persistent store.
final ondeaCoverLookup = CoverLookup(store: HiveCoverLookupStore());

/// Opens the store and trims expired or surplus entries.
Future<void> openCoverStore() async {
  try {
    final box = Hive.isBoxOpen(HiveCoverLookupStore.boxName)
        ? Hive.box(HiveCoverLookupStore.boxName)
        : await Hive.openBox(HiveCoverLookupStore.boxName);
    final now = DateTime.now();
    final stale = <Object?>[];
    final ages = <MapEntry<Object?, DateTime>>[];
    for (final key in box.keys) {
      final raw = box.get(key);
      final result = raw is Map ? CoverLookupResult.fromJson(raw) : null;
      if (result == null || !result.isFresh(now)) {
        stale.add(key);
      } else {
        ages.add(MapEntry(key, result.at));
      }
    }
    if (ages.length > HiveCoverLookupStore.maxEntries) {
      ages.sort((a, b) => a.value.compareTo(b.value));
      stale.addAll(
        ages
            .take(ages.length - HiveCoverLookupStore.maxEntries)
            .map((e) => e.key),
      );
    }
    if (stale.isNotEmpty) await box.deleteAll(stale);
  } catch (_) {
    // Lookups still work, only without memory between launches.
  }
}
