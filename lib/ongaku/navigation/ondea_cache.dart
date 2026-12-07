/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';

/// The last content of Home and Explore, kept as JSON in Hive's `cache` box
/// so a screen shows at once, then refreshes in the background. The date
/// sits next to it under `<key>_date`, like Musify's own cache entries, so
/// Musify's cleanup and "clear cache" treat it the same way.
abstract final class OndeaCache {
  static const _boxName = 'cache';

  static Box? get _box => Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : null;

  /// The decoded JSON saved under [key], or null.
  static Object? read(String key) {
    try {
      final raw = _box?.get(key);
      if (raw is! String || raw.isEmpty) return null;
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  /// When [key] was saved, or null.
  static DateTime? savedAt(String key) {
    try {
      final raw = _box?.get('${key}_date');
      if (raw is DateTime) return raw;
      if (raw is String) return DateTime.tryParse(raw);
    } catch (_) {}
    return null;
  }

  /// Whether [key] was saved less than [maxAge] ago.
  static bool isFresh(String key, Duration maxAge, {DateTime? now}) {
    final date = savedAt(key);
    if (date == null) return false;
    final age = (now ?? DateTime.now()).difference(date);
    return !age.isNegative && age < maxAge;
  }

  static Future<void> write(String key, Object value) async {
    final box = _box;
    if (box == null) return;
    try {
      await box.put(key, jsonEncode(value));
      await box.put('${key}_date', DateTime.now());
    } catch (_) {
      // A cache that cannot be written only costs a reload next time.
    }
  }
}
