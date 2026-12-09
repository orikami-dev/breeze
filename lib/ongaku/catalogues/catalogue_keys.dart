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

/// A Jamendo client id given at build time
/// (`--dart-define=JAMENDO_CLIENT_ID=...`), used only while the user has
/// not entered their own. Empty in normal builds: each user enters theirs.
const jamendoBuildClientId = String.fromEnvironment('JAMENDO_CLIENT_ID');

/// Where users create their client id (checked 2026-12).
const jamendoDevPortalUrl = 'https://devportal.jamendo.com/';

/// Jamendo's client ids are short hexadecimal strings (`709fa152`); a
/// little room is left in case the format grows.
final _jamendoClientId = RegExp(r'^[A-Za-z0-9]{6,40}$');

/// [raw] trimmed when it looks like a Jamendo client id, else null.
String? cleanJamendoClientId(String raw) {
  final text = raw.trim();
  return _jamendoClientId.hasMatch(text) ? text : null;
}

/// A key shown after it is saved: its last 4 characters only.
String maskApiKey(String key) {
  final text = key.trim();
  if (text.length <= 8) return '••••';
  return '•••• ${text.substring(text.length - 4)}';
}

/// Breeze 2.1 « Chacun entre ses clés »: the Jamendo client id the user
/// entered in Settings > Sources > Musique libre. Kept in the
/// `userNoBackup` box (out of Android backups and of the app's own backup
/// file), never logged, never shown in full. Everything Jamendo listens to
/// [changes]: the shelf, the page, the search and playback follow at once.
class CatalogueKeys {
  CatalogueKeys._();

  static const boxName = 'userNoBackup';
  static const jamendoKey = 'ondeaJamendoClientId';

  /// The client id the user saved, or null (read on first use).
  static final ValueNotifier<String?> jamendoUserId = ValueNotifier(
    _read(jamendoKey),
  );

  /// The client id requests use: the user's, else the build's (may be '').
  static String get jamendoClientId =>
      jamendoUserId.value ?? jamendoBuildClientId;

  /// Jamendo can be used (a client id is known).
  static bool get jamendoReady => jamendoClientId.isNotEmpty;

  static Listenable get changes => jamendoUserId;

  static String? _read(String key) {
    if (!Hive.isBoxOpen(boxName)) return null;
    final value = Hive.box(boxName).get(key);
    return value is String ? cleanJamendoClientId(value) : null;
  }

  /// Keeps [clientId] (checked first by the caller). Throws an
  /// [ArgumentError] when it does not look like a client id.
  static Future<void> saveJamendo(String clientId) async {
    final clean = cleanJamendoClientId(clientId);
    if (clean == null) throw ArgumentError('not a client id');
    if (Hive.isBoxOpen(boxName)) {
      await Hive.box(boxName).put(jamendoKey, clean);
    }
    jamendoUserId.value = clean;
  }

  /// Forgets the user's client id.
  static Future<void> removeJamendo() async {
    if (Hive.isBoxOpen(boxName)) await Hive.box(boxName).delete(jamendoKey);
    jamendoUserId.value = null;
  }

  /// Reads the box again (tests, through `FreeMusicSettings.reset`).
  static void reset() => jamendoUserId.value = _read(jamendoKey);
}
