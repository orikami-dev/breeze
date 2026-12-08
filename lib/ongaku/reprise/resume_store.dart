/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';

/// Where the session is kept (« Reprendre la lecture »).
abstract interface class ResumeStore {
  /// The queue record and the spot record, null when missing.
  Future<(Object?, Object?)> read();
  Future<void> writeQueue(Map<String, dynamic> record);
  Future<void> writeSpot(Map<String, dynamic> record);
  Future<void> clear();
}

/// A Hive box of its own: the spot written every few seconds never
/// rewrites the settings or the library, and the box stays out of the
/// app's Sauvegarde file (which takes 'user' and 'settings').
class HiveResumeStore implements ResumeStore {
  HiveResumeStore({this.boxName = 'ondea_resume'});

  final String boxName;
  Future<Box>? _box;

  Future<Box> _open() => _box ??= Hive.openBox(boxName);

  @override
  Future<(Object?, Object?)> read() async {
    final box = await _open();
    return (box.get('queue'), box.get('spot'));
  }

  @override
  Future<void> writeQueue(Map<String, dynamic> record) async =>
      (await _open()).put('queue', record);

  @override
  Future<void> writeSpot(Map<String, dynamic> record) async =>
      (await _open()).put('spot', record);

  @override
  Future<void> clear() async {
    final box = await _open();
    if (box.isNotEmpty) await box.clear();
  }
}
