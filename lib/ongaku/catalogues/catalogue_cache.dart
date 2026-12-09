/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';

/// Catalogue answers kept between launches: pages open at once, offline
/// shows the last ones, and Jamendo's monthly request quota lasts.
abstract class CatalogueCache {
  /// The value saved under [key] and when, or null.
  Future<(DateTime, Object?)?> read(String key);
  Future<void> write(String key, Object? value, DateTime savedAt);
  Future<void> remove(String key);
}

/// In memory only (tests, or before Hive opens).
class MemoryCatalogueCache implements CatalogueCache {
  final _entries = <String, (DateTime, Object?)>{};

  @override
  Future<(DateTime, Object?)?> read(String key) async => _entries[key];

  @override
  Future<void> write(String key, Object? value, DateTime savedAt) async {
    _entries[key] = (savedAt, value);
  }

  @override
  Future<void> remove(String key) async => _entries.remove(key);
}

/// In Musify's Hive `cache` box, under `ondeaCat:` keys, as JSON strings
/// read back through the same checks as network answers. Keeps the newest
/// [maxEntries] (every search adds one). Falls back to memory while the
/// box is closed.
class HiveCatalogueCache implements CatalogueCache {
  HiveCatalogueCache({this.boxName = 'cache', this.maxEntries = 120});

  final String boxName;
  final int maxEntries;
  final _memory = MemoryCatalogueCache();

  static const prefix = 'ondeaCat:';

  Box? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  @override
  Future<(DateTime, Object?)?> read(String key) async {
    final box = _box;
    if (box == null) return _memory.read(key);
    final raw = box.get('$prefix$key');
    if (raw is! Map || raw['t'] is! int || raw['v'] is! String) return null;
    try {
      return (
        DateTime.fromMillisecondsSinceEpoch(raw['t'] as int),
        jsonDecode(raw['v'] as String),
      );
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value, DateTime savedAt) async {
    final box = _box;
    if (box == null) return _memory.write(key, value, savedAt);
    await box.put('$prefix$key', {
      't': savedAt.millisecondsSinceEpoch,
      'v': jsonEncode(value),
    });
    await _prune(box);
  }

  @override
  Future<void> remove(String key) async {
    await _memory.remove(key);
    await _box?.delete('$prefix$key');
  }

  Future<void> _prune(Box box) async {
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith(prefix))
        .toList();
    if (keys.length <= maxEntries) return;
    int timeOf(String key) {
      final v = box.get(key);
      return v is Map && v['t'] is int ? v['t'] as int : 0;
    }

    keys.sort((a, b) => timeOf(a).compareTo(timeOf(b)));
    await box.deleteAll(keys.take(keys.length - maxEntries));
  }
}
