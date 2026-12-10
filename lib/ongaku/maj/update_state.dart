/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:musify/ongaku/maj/update_check.dart';

/// Breeze 2.3 « Mises à jour »: what the app remembers about updates, and
/// the decisions taken from it (pure, so tests give their own clock).
///
/// Kept in the `userNoBackup` box: it belongs to this phone (an ignored
/// version, a file downloaded here, the version last opened here), so it is
/// neither in the app's backups nor in Android's.
class BreezeUpdateState {
  const BreezeUpdateState({
    this.lastCheck,
    this.lastInfo,
    this.ignoredVersion,
    this.snoozedVersion,
    this.snoozeUntil,
    this.waitWifiVersion,
    this.readyVersion,
    this.readySha256,
    this.lastRunVersion,
  });

  /// When check.json was last asked for (answered or not).
  final DateTime? lastCheck;

  /// The last release found, so the pop-up can come back without asking
  /// the network again within 12 hours.
  final BreezeUpdateInfo? lastInfo;

  /// « Ignorer cette version ».
  final String? ignoredVersion;

  /// « Plus tard »: not before [snoozeUntil] for [snoozedVersion].
  final String? snoozedVersion;
  final DateTime? snoozeUntil;

  /// « Attendre le Wi-Fi »: downloaded in the background on Wi-Fi.
  final String? waitWifiVersion;

  /// A downloaded and verified update waiting to be installed.
  final String? readyVersion;
  final String? readySha256;

  /// The app's version at its last start (« Quoi de neuf »).
  final String? lastRunVersion;

  static const _keys = (
    lastCheck: 'lastCheck',
    lastInfo: 'lastInfo',
    ignored: 'ignored',
    snoozed: 'snoozed',
    snoozeUntil: 'snoozeUntil',
    waitWifi: 'waitWifi',
    ready: 'ready',
    readySha: 'readySha',
    lastRun: 'lastRun',
  );

  static BreezeUpdateState fromJson(Object? value) {
    if (value is! Map) return const BreezeUpdateState();
    DateTime? time(Object? v) =>
        v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    String? text(Object? v) => v is String && v.length <= 32 ? v : null;
    return BreezeUpdateState(
      lastCheck: time(value[_keys.lastCheck]),
      lastInfo: breezeUpdateInfoFrom(value[_keys.lastInfo]),
      ignoredVersion: text(value[_keys.ignored]),
      snoozedVersion: text(value[_keys.snoozed]),
      snoozeUntil: time(value[_keys.snoozeUntil]),
      waitWifiVersion: text(value[_keys.waitWifi]),
      readyVersion: text(value[_keys.ready]),
      readySha256: value[_keys.readySha] is String
          ? value[_keys.readySha] as String
          : null,
      lastRunVersion: text(value[_keys.lastRun]),
    );
  }

  Map<String, Object?> toJson() => {
    if (lastCheck != null) _keys.lastCheck: lastCheck!.millisecondsSinceEpoch,
    if (lastInfo != null) _keys.lastInfo: lastInfo!.toJson(),
    if (ignoredVersion != null) _keys.ignored: ignoredVersion,
    if (snoozedVersion != null) _keys.snoozed: snoozedVersion,
    if (snoozeUntil != null)
      _keys.snoozeUntil: snoozeUntil!.millisecondsSinceEpoch,
    if (waitWifiVersion != null) _keys.waitWifi: waitWifiVersion,
    if (readyVersion != null) _keys.ready: readyVersion,
    if (readySha256 != null) _keys.readySha: readySha256,
    if (lastRunVersion != null) _keys.lastRun: lastRunVersion,
  };

  BreezeUpdateState copyWith({
    DateTime? lastCheck,
    BreezeUpdateInfo? lastInfo,
    bool clearLastInfo = false,
    String? ignoredVersion,
    String? snoozedVersion,
    DateTime? snoozeUntil,
    bool clearSnooze = false,
    String? waitWifiVersion,
    bool clearWaitWifi = false,
    String? readyVersion,
    String? readySha256,
    bool clearReady = false,
    String? lastRunVersion,
  }) => BreezeUpdateState(
    lastCheck: lastCheck ?? this.lastCheck,
    lastInfo: clearLastInfo ? null : lastInfo ?? this.lastInfo,
    ignoredVersion: ignoredVersion ?? this.ignoredVersion,
    snoozedVersion: clearSnooze ? null : snoozedVersion ?? this.snoozedVersion,
    snoozeUntil: clearSnooze ? null : snoozeUntil ?? this.snoozeUntil,
    waitWifiVersion: clearWaitWifi
        ? null
        : waitWifiVersion ?? this.waitWifiVersion,
    readyVersion: clearReady ? null : readyVersion ?? this.readyVersion,
    readySha256: clearReady ? null : readySha256 ?? this.readySha256,
    lastRunVersion: lastRunVersion ?? this.lastRunVersion,
  );
}

/// At most one quiet check in this time.
const breezeUpdateCheckEvery = Duration(hours: 12);

/// Whether the quiet check at start may ask the network now.
bool breezeShouldCheckNow({
  required DateTime? lastCheck,
  required DateTime now,
  required bool checksOn,
  required bool online,
  required bool savingData,
}) {
  if (!checksOn || !online || savingData) return false;
  if (lastCheck == null || lastCheck.isAfter(now)) return true;
  return now.difference(lastCheck) >= breezeUpdateCheckEvery;
}

/// What to do with a release at start.
enum BreezeUpdateAction {
  /// Nothing: no release, not newer, ignored or later.
  none,

  /// The pop-up: a new version to download.
  offer,

  /// The pop-up « Prête à installer ».
  offerReady,

  /// « Attendre le Wi-Fi » and on Wi-Fi now: download quietly.
  downloadInBackground,

  /// « Attendre le Wi-Fi » and still on mobile data.
  waitForWifi,
}

/// What to do at start with [info] (null: nothing known), given what the
/// app remembers. [readyOnDisk] says whether the downloaded file is still
/// there. [manual]: « Rechercher une mise à jour » (ignores « Plus tard »
/// and « Ignorer cette version »).
BreezeUpdateAction breezeUpdateDecision({
  required BreezeUpdateInfo? info,
  required String currentVersion,
  required BreezeUpdateState state,
  required DateTime now,
  required bool metered,
  bool readyOnDisk = false,
  bool manual = false,
}) {
  final ready = state.readyVersion;
  final readyUsable =
      ready != null &&
      readyOnDisk &&
      breezeVersionIsNewer(currentVersion, ready) &&
      (info == null || breezeCompareVersions(ready, info.version) >= 0);
  final version = readyUsable ? ready : info?.version;
  if (version == null || !breezeVersionIsNewer(currentVersion, version)) {
    return BreezeUpdateAction.none;
  }
  if (!manual) {
    if (state.ignoredVersion != null &&
        breezeCompareVersions(state.ignoredVersion!, version) == 0) {
      return BreezeUpdateAction.none;
    }
    final until = state.snoozeUntil;
    if (until != null &&
        now.isBefore(until) &&
        state.snoozedVersion != null &&
        breezeCompareVersions(state.snoozedVersion!, version) == 0) {
      return BreezeUpdateAction.none;
    }
  }
  if (readyUsable) return BreezeUpdateAction.offerReady;
  if (!manual &&
      state.waitWifiVersion != null &&
      breezeCompareVersions(state.waitWifiVersion!, version) == 0) {
    return metered
        ? BreezeUpdateAction.waitForWifi
        : BreezeUpdateAction.downloadInBackground;
  }
  return BreezeUpdateAction.offer;
}

/// The version the settings button's dot stands for: a downloaded update,
/// or a newer version that was not ignored (even while « Plus tard »
/// holds the pop-up back). Null: no dot.
String? breezePendingVersion({
  required BreezeUpdateInfo? info,
  required String currentVersion,
  required BreezeUpdateState state,
  bool readyOnDisk = false,
}) {
  final ready = state.readyVersion;
  if (readyOnDisk &&
      ready != null &&
      breezeVersionIsNewer(currentVersion, ready)) {
    return ready;
  }
  if (info == null || !breezeVersionIsNewer(currentVersion, info.version)) {
    return null;
  }
  final ignored = state.ignoredVersion;
  if (ignored != null && breezeCompareVersions(ignored, info.version) == 0) {
    return null;
  }
  return info.version;
}

/// « Plus tard » choices.
enum BreezeLater { tonight, tomorrow, nextWeek }

/// The hour « Ce soir » means.
const breezeTonightHour = 20;

/// The hour « Demain » means.
const breezeTomorrowHour = 9;

/// Whether « Ce soir » still makes sense at [now].
bool breezeTonightAvailable(DateTime now) => now.hour < breezeTonightHour;

/// When the pop-up may come back after [choice] made at [now]. A plain
/// close (no choice) waits for the next check, 12 hours.
DateTime breezeSnoozeUntil(BreezeLater? choice, DateTime now) {
  switch (choice) {
    case BreezeLater.tonight:
      final tonight = DateTime(now.year, now.month, now.day, breezeTonightHour);
      return tonight.isAfter(now) ? tonight : now.add(breezeUpdateCheckEvery);
    case BreezeLater.tomorrow:
      return DateTime(now.year, now.month, now.day + 1, breezeTomorrowHour);
    case BreezeLater.nextWeek:
      return now.add(const Duration(days: 7));
    case null:
      return now.add(breezeUpdateCheckEvery);
  }
}

/// Whether « Quoi de neuf » shows at this start: only after an update
/// (a previous version ran here), never on a fresh install, once.
bool breezeShouldShowWhatsNew({
  required String? lastRunVersion,
  required String currentVersion,
  required bool hasNotes,
}) {
  if (lastRunVersion == null || !hasNotes) return false;
  return breezeVersionIsNewer(lastRunVersion, currentVersion);
}

/// What a start changes: the version that runs now is remembered, a
/// downloaded file of this version or older is dropped (`dropFile`), and
/// « Quoi de neuf » shows when the app was just updated and the bundled
/// notes ([notesVersion]) are this version's.
({BreezeUpdateState state, bool whatsNew, bool dropFile}) breezeStateAtStart(
  BreezeUpdateState state, {
  required String currentVersion,
  required String notesVersion,
}) {
  final whatsNew = breezeShouldShowWhatsNew(
    lastRunVersion: state.lastRunVersion,
    currentVersion: currentVersion,
    hasNotes: breezeCompareVersions(notesVersion, currentVersion) == 0,
  );
  final ready = state.readyVersion;
  final dropFile =
      ready != null && !breezeVersionIsNewer(currentVersion, ready);
  return (
    state: state.copyWith(lastRunVersion: currentVersion, clearReady: dropFile),
    whatsNew: whatsNew,
    dropFile: dropFile,
  );
}
