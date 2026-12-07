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

/// A cached directory answer: the validated items and when they were saved.
class RadioCacheEntry {
  const RadioCacheEntry(this.savedAt, this.items);

  final DateTime savedAt;
  final List<Object?> items;
}

/// Where the radio directory's answers are kept between launches, so the
/// pages open instantly and still show something without network.
abstract class RadioCache {
  Future<RadioCacheEntry?> read(String key);
  Future<void> write(String key, List<Object?> items, DateTime savedAt);
}

/// In memory only (tests, or when Hive is not open).
class MemoryRadioCache implements RadioCache {
  final _entries = <String, RadioCacheEntry>{};

  @override
  Future<RadioCacheEntry?> read(String key) async => _entries[key];

  @override
  Future<void> write(String key, List<Object?> items, DateTime savedAt) async {
    _entries[key] = RadioCacheEntry(savedAt, List.of(items));
  }
}

/// In Musify's Hive `cache` box, under `ondeaRadio:` keys. Entries are JSON
/// strings, read back through the same validation as network answers.
class HiveRadioCache implements RadioCache {
  HiveRadioCache({this.boxName = 'cache', this.maxEntries = 60});

  final String boxName;
  final int maxEntries;

  static const _prefix = 'ondeaRadio:';

  Box? get _box => Hive.isBoxOpen(boxName) ? Hive.box(boxName) : null;

  @override
  Future<RadioCacheEntry?> read(String key) async {
    final raw = _box?.get('$_prefix$key');
    if (raw is! Map) return null;
    final time = raw['t'];
    final body = raw['items'];
    if (time is! int || body is! String) return null;
    try {
      final items = jsonDecode(body);
      if (items is! List) return null;
      return RadioCacheEntry(DateTime.fromMillisecondsSinceEpoch(time), items);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(String key, List<Object?> items, DateTime savedAt) async {
    final box = _box;
    if (box == null) return;
    await box.put('$_prefix$key', {
      't': savedAt.millisecondsSinceEpoch,
      'items': jsonEncode(items),
    });
    await _prune(box);
  }

  /// Keeps the newest [maxEntries] answers (searches add a key each).
  Future<void> _prune(Box box) async {
    final keys = box.keys
        .whereType<String>()
        .where((k) => k.startsWith(_prefix))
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
