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
import 'dart:typed_data';

/// Breeze 3.0 « Synchro entre appareils »: the files each device writes in
/// the shared folder (a Google Drive folder, or any folder a cloud app
/// keeps in step), and the rules to read them. No server of ours, no
/// Google key: the cloud app moves the files, Breeze only reads and writes
/// them through the folder the user picked.
///
/// One small file per device and per profile:
/// `breeze-sync-<profile>-<device>.json`, where `<profile>` is the
/// profile's name folded (`profilSyncKey`) and `<device>` 12 hex digits of
/// this installation's Local Sync id. A device writes only its own file
/// and reads the others' of the same profile; each holds the library as a
/// Local Sync document (one record per item, deletions kept as
/// tombstones, counters instead of clocks: a phone whose clock is wrong
/// cannot win every conflict). Merging the same file twice changes
/// nothing.

/// Name prefix of the synchro files.
const synchroPrefix = 'breeze-sync-';

/// A file larger than this is not read (a library is well under it).
const synchroMaxFileBytes = 16 * 1024 * 1024;

/// At most this many other devices are read per run.
const synchroMaxDevices = 12;

/// The synchro runs at most this often on its own (opening the app,
/// leaving it); « Synchroniser maintenant » does not wait.
const synchroMinInterval = Duration(minutes: 5);

const _format = 'breeze-sync';
const _version = 1;

final _device = RegExp(r'^[0-9a-f]{12}$');
final _profile = RegExp(r'^[a-z0-9]{1,24}$');
final _name = RegExp(r'^breeze-sync-([a-z0-9]{1,24})-([0-9a-f]{12})\.json$');

/// The 12 hex digits that stand for this device in file names.
String synchroDeviceTag(String deviceId) {
  final clean = deviceId.toLowerCase().replaceAll(RegExp('[^0-9a-f]'), '');
  return (clean + '0' * 12).substring(0, 12);
}

/// The file of [device] for [profile].
String synchroFileName(String profile, String device) {
  if (!_profile.hasMatch(profile) || !_device.hasMatch(device)) {
    throw ArgumentError('bad synchro name');
  }
  return '$synchroPrefix$profile-$device.json';
}

/// The device tag of [name] when it is a synchro file of [profile], else
/// null (another profile, another app's file, a `.part`).
String? synchroDeviceOf(String name, String profile) {
  final match = _name.firstMatch(name);
  if (match == null || match.group(1) != profile) return null;
  return match.group(2);
}

/// The profile key and device tag of a synchro file name, else null.
({String profile, String device})? synchroNameParts(String name) {
  final match = _name.firstMatch(name);
  if (match == null) return null;
  return (profile: match.group(1)!, device: match.group(2)!);
}

/// One device's file, read and checked.
class SynchroFile {
  const SynchroFile({
    required this.device,
    required this.profile,
    required this.writtenAt,
    required this.library,
    this.profileName = '',
  });

  final String device;
  final String profile;
  final String profileName;
  final DateTime writtenAt;

  /// The Local Sync payload (`schemaVersion`, `categories`, `document`),
  /// checked again, item by item, when merged.
  final Map<String, dynamic> library;

  Map<String, Object?> toJson() => {
    'format': _format,
    'version': _version,
    'device': device,
    'profile': profile,
    'profileName': profileName,
    'writtenAt': writtenAt.toUtc().toIso8601String(),
    'library': library,
  };

  Uint8List encode() => Uint8List.fromList(utf8.encode(jsonEncode(toJson())));
}

/// Why a file was left aside.
enum SynchroFileProblem { tooLarge, notJson, notSynchro, newer, mismatch }

class SynchroFileException implements Exception {
  const SynchroFileException(this.problem);
  final SynchroFileProblem problem;

  @override
  String toString() => 'SynchroFileException(${problem.name})';
}

/// Reads [bytes], the file [name] found in the folder, expected to belong
/// to [profile]. Throws [SynchroFileException]. Runs off the UI thread
/// (plain values in, plain values out).
SynchroFile decodeSynchroFile(
  Uint8List bytes, {
  required String name,
  required String profile,
  DateTime? now,
}) {
  if (bytes.length > synchroMaxFileBytes) {
    throw const SynchroFileException(SynchroFileProblem.tooLarge);
  }
  final device = synchroDeviceOf(name, profile);
  if (device == null) {
    throw const SynchroFileException(SynchroFileProblem.mismatch);
  }
  final Object? raw;
  try {
    raw = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const SynchroFileException(SynchroFileProblem.notJson);
  }
  if (raw is! Map || raw['format'] != _format) {
    throw const SynchroFileException(SynchroFileProblem.notSynchro);
  }
  final version = raw['version'];
  if (version is! int || version < 1) {
    throw const SynchroFileException(SynchroFileProblem.notSynchro);
  }
  if (version > _version) {
    throw const SynchroFileException(SynchroFileProblem.newer);
  }
  // The name and the inside must agree: a file copied under another name
  // is not another device.
  if (raw['device'] != device || raw['profile'] != profile) {
    throw const SynchroFileException(SynchroFileProblem.mismatch);
  }
  final library = raw['library'];
  if (library is! Map) {
    throw const SynchroFileException(SynchroFileProblem.notSynchro);
  }
  final written = DateTime.tryParse(raw['writtenAt']?.toString() ?? '');
  if (written == null) {
    throw const SynchroFileException(SynchroFileProblem.notSynchro);
  }
  // A date far ahead (a wrong clock) is shown as « now »; it decides
  // nothing in the merge.
  final reference = now ?? DateTime.now();
  final shown = written.isAfter(reference.add(const Duration(days: 1)))
      ? reference
      : written;
  final profileName = raw['profileName'];
  return SynchroFile(
    device: device,
    profile: profile,
    profileName: profileName is String && profileName.length <= 48
        ? profileName
        : '',
    writtenAt: shown.toLocal(),
    library: Map<String, dynamic>.from(library),
  );
}

/// Whether the synchro should run on its own now.
bool synchroDue({
  required DateTime? lastRun,
  required DateTime now,
  Duration interval = synchroMinInterval,
}) {
  if (lastRun == null) return true;
  final elapsed = now.difference(lastRun);
  // A clock put back: run rather than wait for days.
  if (elapsed.isNegative) return true;
  return elapsed >= interval;
}

/// A device seen in the folder, for the page.
class SynchroDevice {
  const SynchroDevice({required this.tag, required this.writtenAt});

  final String tag;
  final DateTime writtenAt;

  Map<String, Object?> toJson() => {
    'tag': tag,
    'writtenAt': writtenAt.toUtc().toIso8601String(),
  };

  static SynchroDevice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final tag = raw['tag'];
    final at = DateTime.tryParse(raw['writtenAt']?.toString() ?? '');
    if (tag is! String || !_device.hasMatch(tag) || at == null) return null;
    return SynchroDevice(tag: tag, writtenAt: at.toLocal());
  }

  /// « Appareil 3FA2 »: what the page calls it.
  String get shortName => tag.substring(0, 4).toUpperCase();
}
