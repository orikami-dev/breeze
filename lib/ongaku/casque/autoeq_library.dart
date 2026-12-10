/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.5 « Égaliseur automatique »: the list of models the app holds
/// (bundled, 40 kB; a newer one fetched on request is kept in the 'cache'
/// box) and the making of a device's profile.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/casque/audio_device.dart';
import 'package:musify/ongaku/casque/autoeq_client.dart';
import 'package:musify/ongaku/casque/autoeq_curve.dart';
import 'package:musify/ongaku/casque/autoeq_index.dart';
import 'package:musify/ongaku/sound/sound_math.dart' show bandCentres;

const autoEqIndexAsset = 'assets/casque/autoeq_index.txt.gz';
const autoEqLicenseAsset = 'assets/casque/AUTOEQ_LICENSE.txt';
const _cacheKey = 'breezeAutoEqIndex';

abstract final class AutoEqLibrary {
  // Replaced in tests.
  static AutoEqClient Function() newClient = AutoEqClient.new;
  static Future<List<int>> Function() loadBundled = _loadBundled;

  static List<AutoEqEntry>? _entries;
  static Future<List<AutoEqEntry>>? _loading;

  static Future<List<int>> _loadBundled() async {
    final data = await rootBundle.load(autoEqIndexAsset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  /// The models: the list fetched last when there is one, else the
  /// bundled one. Empty when neither reads (never throws).
  static Future<List<AutoEqEntry>> entries() {
    final known = _entries;
    if (known != null) return Future.value(known);
    return _loading ??= _load();
  }

  static Future<List<AutoEqEntry>> _load() async {
    var entries = const <AutoEqEntry>[];
    try {
      final cached = Hive.box('cache').get(_cacheKey);
      if (cached is String) entries = decodeAutoEqIndex(cached);
    } catch (_) {}
    if (entries.isEmpty) {
      try {
        entries = decodeAutoEqIndex(
          utf8.decode(gzip.decode(await loadBundled())),
        );
      } catch (e) {
        logger.log('Breeze AutoEq: bundled list unreadable', error: e);
      }
    }
    _entries = entries;
    _loading = null;
    return entries;
  }

  /// Fetches AutoEq's current list and keeps it. Throws [AutoEqException].
  static Future<List<AutoEqEntry>> refresh() async {
    final client = newClient();
    try {
      final entries = await client.fetchList();
      _entries = entries;
      try {
        await Hive.box('cache').put(_cacheKey, encodeAutoEqIndex(entries));
      } catch (_) {}
      return entries;
    } finally {
      client.close();
    }
  }

  /// The profile of [entry] on the calibrated sound's bands, fetched now.
  /// Throws [AutoEqException].
  static Future<DeviceProfile> profileFor(AutoEqEntry entry) async {
    final client = newClient();
    try {
      final curve = await client.fetchCurve(entry);
      final bands = autoEqToBands(curve, bandCentres);
      return DeviceProfile(
        model: entry.name,
        folder: entry.folder,
        gains: bands.gains,
        preamp: bands.preamp,
      );
    } finally {
      client.close();
    }
  }

  /// Forgets what is in memory (tests).
  static void reset() {
    _entries = null;
    _loading = null;
  }
}
