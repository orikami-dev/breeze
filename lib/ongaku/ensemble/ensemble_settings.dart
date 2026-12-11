/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Ensemble »: the few choices, kept in Hive's `settings` box
/// (the phone's random id in `userNoBackup`, out of backups).
library;

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/brand.dart' show appName;
import 'package:musify/ongaku/ensemble/ensemble_links.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

class EnsembleSettings {
  EnsembleSettings._();

  static const _nameKey = 'breezeEnsembleName';
  static const _controlKey = 'breezeEnsembleGuestControl';
  static const _limitKey = 'breezeEnsemblePartyLimit';
  static const _latencyKey = 'breezeEnsembleLatency';
  static const _deviceKey = 'breezeEnsembleDevice';

  /// Choices for « Ajouts par personne »; 0 is no limit.
  static const limits = [1, 3, 5, 0];

  /// The name other phones see; empty for the default.
  static final name = ValueNotifier<String>(_read(_nameKey, ''));

  /// Guests may play, pause, seek and skip.
  static final guestControl = ValueNotifier<bool>(_read(_controlKey, false));

  /// Songs one friend may have waiting at once in Party Mode.
  static final partyLimit = ValueNotifier<int>(_read(_limitKey, 3));

  /// How much later this phone's sound comes out (Bluetooth), in ms.
  static final latencyMs = ValueNotifier<int>(_read(_latencyKey, 0));

  static T _read<T>(String key, T fallback) {
    try {
      final value = Hive.box('settings').get(key);
      return value is T ? value : fallback;
    } catch (_) {
      return fallback;
    }
  }

  static void _write(String key, Object value) {
    try {
      Hive.box('settings').put(key, value);
    } catch (_) {}
  }

  static void setName(String value) {
    name.value = ensembleText(value, max: 40) ?? '';
    _write(_nameKey, name.value);
  }

  static void setGuestControl(bool value) {
    guestControl.value = value;
    _write(_controlKey, value);
  }

  static void setPartyLimit(int value) {
    partyLimit.value = limits.contains(value) ? value : 3;
    _write(_limitKey, partyLimit.value);
  }

  static void setLatency(int value) {
    latencyMs.value = value.clamp(-300, 600);
    _write(_latencyKey, latencyMs.value);
  }

  /// This phone's random id for sessions (not the local sync id).
  static String deviceId() {
    try {
      final box = Hive.box('userNoBackup');
      final existing = box.get(_deviceKey);
      if (isEnsembleDeviceId(existing)) return existing as String;
      final id = ensembleRandomToken();
      box.put(_deviceKey, id);
      return id;
    } catch (_) {
      return ensembleRandomToken();
    }
  }

  /// The name shown to others: the chosen one, or « Breeze ABCD ».
  static String displayName() {
    final chosen = name.value.trim();
    if (chosen.isNotEmpty) return chosen;
    final id = deviceId();
    return '$appName ${id.substring(0, 4).toUpperCase()}';
  }
}
