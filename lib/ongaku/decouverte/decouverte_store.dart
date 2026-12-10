/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';

import 'package:hive_ce/hive_ce.dart';

/// Where Breeze 2.3 « Découverte » keeps its state (seen releases, the
/// day's mix, the songs travel mode added): plain JSON values under a few
/// keys. Its own Hive box, opened when first needed; a memory store in
/// tests.
abstract class DecouverteStore {
  Object? read(String key);
  Future<void> write(String key, Object? value);
}

class MemoryDecouverteStore implements DecouverteStore {
  final values = <String, Object?>{};

  @override
  Object? read(String key) => values[key];

  @override
  Future<void> write(String key, Object? value) async {
    // Same round trip as the Hive store: JSON only.
    values[key] = value == null ? null : jsonDecode(jsonEncode(value));
  }
}

/// The Hive box `breezeDecouverte`: each value stored as a JSON string.
class HiveDecouverteStore implements DecouverteStore {
  HiveDecouverteStore._();

  static const boxName = 'breezeDecouverte';
  static final instance = HiveDecouverteStore._();

  Box? _box;
  Future<void>? _opening;

  /// Opens the box once; without it the values stay in memory for the
  /// session.
  Future<void> open() => _opening ??= () async {
    try {
      _box = Hive.isBoxOpen(boxName)
          ? Hive.box(boxName)
          : await Hive.openBox(boxName);
    } catch (_) {
      _opening = null;
    }
  }();

  final _memory = <String, Object?>{};

  @override
  Object? read(String key) {
    final box = _box;
    if (box == null) return _memory[key];
    try {
      final raw = box.get(key);
      return raw is String ? jsonDecode(raw) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, Object? value) async {
    final box = _box;
    if (box == null) {
      _memory[key] = value;
      return;
    }
    try {
      if (value == null) {
        await box.delete(key);
      } else {
        await box.put(key, jsonEncode(value));
      }
    } catch (_) {}
  }
}
