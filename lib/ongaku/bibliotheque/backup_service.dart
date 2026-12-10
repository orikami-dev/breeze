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
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/brand.dart';
import 'package:musify/ongaku/securite/backup_schema.dart';
import 'package:musify/services/data_manager.dart' show validateHiveBackup;
import 'package:path_provider/path_provider.dart';

/// The whole library in one file: Musify's Hive boxes (`user` and
/// `settings`, where Musify and every Ondéa feature keep their data:
/// playlists, folders, likes, history, local files, listening statistics,
/// palettes, calibrated sound...), byte for byte, behind a small header.
///
///     ONDEA-BACKUP\n
///     header length (4 bytes, big endian)
///     header (UTF-8 JSON: format, version, date, boxes with length and
///     SHA-256)
///     the boxes, one after the other
///
/// Musify's own backups (`user.hive` and `settings.hive`) can be imported
/// too. Nothing is written before the whole file has been checked, and a
/// copy of the library as it was is kept to undo an import.

/// Extension of backup files. Breeze 2.3: `.breeze`; the inside is the
/// same as before, so files made by Breeze 2.0–2.2 (`.ondea`) still import.
const ondeaBackupExtension = 'breeze';

/// Extensions the import reads: this app's backups, Breeze 2.0–2.2's
/// (`.ondea`) and Musify/Ongaku's two `.hive` files. The file picker shows
/// every file (Android knows none of these types); the content decides.
const ondeaBackupImportExtensions = [ondeaBackupExtension, 'ondea', 'hive'];

/// Largest backup accepted (a library is a few megabytes).
const ondeaBackupMaxBytes = 200 * 1024 * 1024;

const _magic = 'ONDEA-BACKUP\n';
const _format = 'ondea-backup';
const _version = 1;
const _maxHeaderBytes = 64 * 1024;
const _maxBoxes = 16;

/// Boxes saved in a backup: Musify's two. Never `cache` (rebuilt from the
/// network) nor `userNoBackup` (this device's downloads and sync keys).
final List<String> _backupBoxes = ['user', 'settings'];

/// Settings that belong to this device and stay as they are on import:
/// Musify's Local Sync (as its own restore does), the last crash and the
/// downloads folder (a path on this phone's memory card).
const ondeaDeviceKeys = <String, Set<String>>{
  'settings': {
    'localSyncEnabled',
    'localSyncAutomatic',
    'localSyncCategories',
    'localSyncLastSyncedAt',
    'ongakuLastCrash',
    'ondeaDownloadRoot',
  },
};

final _boxName = RegExp(r'^[a-z][a-z0-9_]{0,39}$');

/// Adds a Hive box of another feature to backups (call once at start-up,
/// before the box is used). Keys in `user` and `settings` need nothing.
void registerOndeaBackupBox(String name) {
  if (!_boxName.hasMatch(name) || name == 'cache' || name == 'usernobackup') {
    throw ArgumentError.value(name, 'name', 'not a box to back up');
  }
  if (!_backupBoxes.contains(name)) _backupBoxes.add(name);
}

/// The boxes a backup holds.
List<String> get ondeaBackupBoxes => List.unmodifiable(_backupBoxes);

/// Where the copy kept to undo an import lives. Tests point it elsewhere.
@visibleForTesting
Future<Directory> Function() ondeaBackupDirectory =
    getApplicationSupportDirectory;

/// Never shown (app's private folder): kept as it was so that an import
/// made before 2.3 can still be undone after the update.
const _undoFileName = 'before-import.ondea';
const _lastBackupKey = 'ondeaLastBackupAt';

/// Why a file was refused.
enum OndeaBackupError {
  /// Neither an Ondéa backup nor Musify's `.hive` files.
  notBackup,
  tooLarge,

  /// Cut short or changed since it was made.
  corrupt,

  /// Made by a newer version of the app.
  newer,

  /// No library in it (`user` box missing or empty).
  noLibrary,
}

class OndeaBackupException implements Exception {
  const OndeaBackupException(this.error);

  final OndeaBackupError error;

  @override
  String toString() => 'OndeaBackupException(${error.name})';
}

/// What a backup holds, to show before it replaces the library.
class OndeaBackupSummary {
  const OndeaBackupSummary({
    required this.playlists,
    required this.folders,
    required this.likedSongs,
    required this.localSongs,
    required this.hasStats,
    required this.hasSettings,
  });

  factory OndeaBackupSummary.of(Map<String, Map> contents) {
    final user = contents['user'] ?? const {};
    int count(String key) {
      final value = user[key];
      return value is List ? value.length : (value is Map ? value.length : 0);
    }

    final stats = user['wrappedListeningStats'];
    return OndeaBackupSummary(
      playlists: count('customPlaylists') + count('playlists'),
      folders: count('playlistFolders'),
      likedSongs: count('likedSongs'),
      localSongs: count('ongakuLocalSongs'),
      hasStats: stats is Map && stats.isNotEmpty,
      hasSettings: (contents['settings'] ?? const {}).isNotEmpty,
    );
  }

  final int playlists;
  final int folders;
  final int likedSongs;
  final int localSongs;
  final bool hasStats;
  final bool hasSettings;
}

/// A checked backup, decoded and ready to replace the library.
class OndeaBackup {
  const OndeaBackup({
    required this.contents,
    this.createdAt,
    this.legacy = false,
  });

  /// Every box, key by key.
  final Map<String, Map> contents;

  /// When it was made; unknown for Musify's files.
  final DateTime? createdAt;

  /// Made by Musify (two `.hive` files).
  final bool legacy;

  OndeaBackupSummary get summary => OndeaBackupSummary.of(contents);
}

bool _startsWithMagic(Uint8List bytes) {
  final magic = ascii.encode(_magic);
  if (bytes.length < magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return false;
  }
  return true;
}

/// Whether [bytes] look like an Ondéa backup (checked fully on reading).
bool isOndeaBackup(Uint8List bytes) => _startsWithMagic(bytes);

/// Puts [boxes] (raw Hive files) in one backup file.
Uint8List encodeOndeaBackup(
  Map<String, Uint8List> boxes, {
  required DateTime createdAt,
}) {
  final header = utf8.encode(
    jsonEncode({
      'format': _format,
      'version': _version,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'app': '$appName $ongakuVersion',
      'boxes': [
        for (final entry in boxes.entries)
          {
            'name': entry.key,
            'length': entry.value.length,
            'sha256': sha256.convert(entry.value).toString(),
          },
      ],
    }),
  );
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode(_magic))
    ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
    ..add(header);
  for (final bytes in boxes.values) {
    out.add(bytes);
  }
  return out.takeBytes();
}

/// The current library as one backup file.
Future<Uint8List> createOndeaBackup({DateTime? now}) async => encodeOndeaBackup(
  await ondeaBackupBoxBytes(),
  createdAt: now ?? DateTime.now(),
);

/// Breeze 2.5: the boxes a backup holds, read and checked, before they are
/// put together ([encodeOndeaBackup]); the automatic backup encodes them
/// away from the UI thread.
Future<Map<String, Uint8List>> ondeaBackupBoxBytes() async {
  final boxes = <String, Uint8List>{};
  for (final name in _backupBoxes) {
    boxes[name] = await _boxBytes(name);
  }
  return boxes;
}

Future<Box> _open(String name) async =>
    Hive.isBoxOpen(name) ? Hive.box(name) : Hive.openBox(name);

/// The box's file, written out and compacted, checked like an import.
Future<Uint8List> _boxBytes(String name) async {
  final box = await _open(name);
  final path = box.path;
  if (path == null) throw StateError('Box $name has no file');
  for (var attempt = 0; ; attempt++) {
    await box.flush();
    try {
      await box.compact();
    } catch (_) {
      // Compacting only makes the file smaller.
    }
    final bytes = await File(path).readAsBytes();
    try {
      if (bytes.isNotEmpty || name == 'user') {
        await validateHiveBackup(name, bytes);
      }
      return bytes;
    } catch (_) {
      // A write may have been under way: read once more.
      if (attempt >= 1) rethrow;
    }
  }
}

/// Checks and decodes an Ondéa backup file. Throws [OndeaBackupException].
Future<OndeaBackup> readOndeaBackup(Uint8List bytes) async {
  if (bytes.length > ondeaBackupMaxBytes) {
    throw const OndeaBackupException(OndeaBackupError.tooLarge);
  }
  if (!_startsWithMagic(bytes)) {
    throw const OndeaBackupException(OndeaBackupError.notBackup);
  }
  final view = ByteData.sublistView(bytes);
  var offset = _magic.length;
  if (bytes.length < offset + 4) _corrupt();
  final headerLength = view.getUint32(offset);
  offset += 4;
  if (headerLength > _maxHeaderBytes || offset + headerLength > bytes.length) {
    _corrupt();
  }

  final Map header;
  try {
    final decoded = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, offset, offset + headerLength)),
    );
    if (decoded is! Map) _corrupt();
    header = decoded;
  } on FormatException {
    _corrupt();
  }
  offset += headerLength;

  if (header['format'] != _format) _corrupt();
  final version = header['version'];
  if (version is! int || version < 1) _corrupt();
  if (version > _version) {
    throw const OndeaBackupException(OndeaBackupError.newer);
  }
  final createdAt = DateTime.tryParse(header['createdAt']?.toString() ?? '')
      ?.toLocal();

  final list = header['boxes'];
  if (list is! List || list.isEmpty || list.length > _maxBoxes) _corrupt();
  final boxes = <String, Uint8List>{};
  for (final entry in list) {
    if (entry is! Map) _corrupt();
    final name = entry['name'];
    final length = entry['length'];
    final hash = entry['sha256'];
    if (name is! String ||
        !_boxName.hasMatch(name) ||
        boxes.containsKey(name) ||
        length is! int ||
        length < 0 ||
        hash is! String ||
        offset + length > bytes.length) {
      _corrupt();
    }
    final data = Uint8List.sublistView(bytes, offset, offset + length);
    offset += length;
    if (sha256.convert(data).toString() != hash.toLowerCase()) _corrupt();
    // Boxes this version does not know are left out, not guessed at.
    if (_backupBoxes.contains(name)) boxes[name] = data;
  }
  if (offset != bytes.length) _corrupt();

  return OndeaBackup(contents: await _decode(boxes), createdAt: createdAt);
}

/// Checks and decodes Musify's backup files (`user.hive`, and
/// `settings.hive` if given), by file name.
Future<OndeaBackup> readMusifyBackup(Map<String, Uint8List> files) async {
  final boxes = <String, Uint8List>{};
  var total = 0;
  for (final entry in files.entries) {
    final name = entry.key.toLowerCase();
    if (!name.endsWith('.hive')) continue;
    for (final box in const ['user', 'settings']) {
      // Breeze: also "user (1).hive" or "user-2.hive", as phones rename a
      // file saved twice (Ongaku's backup, imported into Breeze).
      if (RegExp('^$box(?:[ _\\-(].*)?\\.hive\$').hasMatch(name)) {
        boxes[box] = entry.value;
        total += entry.value.length;
      }
    }
  }
  if (!boxes.containsKey('user')) {
    throw const OndeaBackupException(OndeaBackupError.notBackup);
  }
  if (total > ondeaBackupMaxBytes) {
    throw const OndeaBackupException(OndeaBackupError.tooLarge);
  }
  return OndeaBackup(contents: await _decode(boxes), legacy: true);
}

/// Reads what the user picked: one backup file, whatever its extension or
/// name (`.breeze`, `.ondea`, or renamed by the phone, such as
/// `library (1).ondea`), or Musify/Ongaku's `.hive` files picked together.
/// [files] maps each file name to its bytes. Throws [OndeaBackupException].
Future<OndeaBackup> readPickedOndeaBackup(Map<String, Uint8List> files) {
  if (files.length == 1 && isOndeaBackup(files.values.single)) {
    return readOndeaBackup(files.values.single);
  }
  for (final bytes in files.values) {
    // A backup file picked with others: read it rather than refuse.
    if (isOndeaBackup(bytes)) return readOndeaBackup(bytes);
  }
  return readMusifyBackup(files);
}

Never _corrupt() => throw const OndeaBackupException(OndeaBackupError.corrupt);

var _decodeCount = 0;

/// Reads each box in memory, after Musify's own frame by frame check.
Future<Map<String, Map>> _decode(Map<String, Uint8List> boxes) async {
  final contents = <String, Map>{};
  for (final entry in boxes.entries) {
    if (entry.value.isEmpty && entry.key != 'user') {
      contents[entry.key] = {};
      continue;
    }
    try {
      await validateHiveBackup(entry.key, Uint8List.fromList(entry.value));
    } on FormatException catch (e) {
      if (entry.key == 'user' && e.message.startsWith('Empty backup')) {
        throw const OndeaBackupException(OndeaBackupError.noLibrary);
      }
      _corrupt();
    } catch (_) {
      _corrupt();
    }
    final box = await Hive.openBox(
      'ondea_backup_read_${_decodeCount++}',
      bytes: Uint8List.fromList(entry.value),
    );
    try {
      contents[entry.key] = Map.of(box.toMap());
      // A value Musify reads with another type would stop the app at every
      // start: left out, the key gets its default.
      ondeaDropUnreadableValues(entry.key, contents[entry.key]!);
    } finally {
      await box.close();
    }
  }
  if ((contents['user'] ?? const {}).isEmpty) {
    throw const OndeaBackupException(OndeaBackupError.noLibrary);
  }
  return contents;
}

/// Replaces the library with [backup]. Before that, the library as it was
/// is saved to undo the import ([undoOndeaRestore]). All boxes change or
/// none: on an error, those already changed are put back.
Future<void> restoreOndeaBackup(
  OndeaBackup backup, {
  bool keepUndo = true,
}) async {
  // Breeze: a fresh install (Ongaku's library imported into a new app) has
  // an empty library, which no backup can hold: nothing to undo then.
  if (keepUndo && (await _open('user')).isEmpty) keepUndo = false;
  if (keepUndo) {
    final before = await createOndeaBackup();
    final file = await _undoFile();
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(before, flush: true);
    await temporary.rename(file.path);
  }

  final previous = <String, Map>{};
  try {
    for (final entry in backup.contents.entries) {
      // An empty box (settings never changed) keeps this device's.
      if (entry.value.isEmpty) continue;
      final box = await _open(entry.key);
      previous[entry.key] = Map.of(box.toMap());
      await _replace(box, entry.value, keep: ondeaDeviceKeys[entry.key]);
    }
  } catch (_) {
    for (final entry in previous.entries) {
      try {
        await _replace(await _open(entry.key), entry.value);
      } catch (_) {}
    }
    rethrow;
  }
}

/// New values first, then the keys that are gone: an interruption leaves
/// extra keys at worst, never an empty box.
Future<void> _replace(Box box, Map next, {Set<String>? keep}) async {
  final kept = keep ?? const <String>{};
  await box.putAll({
    for (final entry in next.entries)
      if (!kept.contains(entry.key)) entry.key: entry.value,
  });
  final gone = [
    for (final key in box.keys)
      if (!next.containsKey(key) && !kept.contains(key)) key,
  ];
  if (gone.isNotEmpty) await box.deleteAll(gone);
  await box.flush();
}

Future<File> _undoFile() async =>
    File('${(await ondeaBackupDirectory()).path}/$_undoFileName');

/// When the library replaced by the last import was saved, if it can be
/// brought back.
Future<DateTime?> ondeaUndoAvailableSince() async {
  try {
    final file = await _undoFile();
    if (!await file.exists()) return null;
    return (await file.stat()).modified;
  } catch (_) {
    return null;
  }
}

/// Brings back the library as it was before the last import.
Future<void> undoOndeaRestore() async {
  final file = await _undoFile();
  final backup = await readOndeaBackup(await file.readAsBytes());
  await restoreOndeaBackup(backup, keepUndo: false);
  await file.delete();
}

/// When this device last made a backup (kept out of backups).
DateTime? ondeaLastBackupAt() {
  if (!Hive.isBoxOpen('userNoBackup')) return null;
  final value = Hive.box('userNoBackup').get(_lastBackupKey);
  return DateTime.tryParse(value?.toString() ?? '')?.toLocal();
}

Future<void> markOndeaBackupDone([DateTime? at]) async {
  final box = await _open('userNoBackup');
  await box.put(
    _lastBackupKey,
    (at ?? DateTime.now()).toUtc().toIso8601String(),
  );
}

/// File name for a backup made on [date].
String ondeaBackupFileName(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  final brand = appName
      .toLowerCase()
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[^a-z0-9]'), '');
  return '${brand.isEmpty ? 'library' : brand}-backup-'
      '${date.year}-${two(date.month)}-${two(date.day)}.$ondeaBackupExtension';
}

final _restoreListeners = <void Function()>[];

/// Called after an import or an undo replaced the library, for features
/// that keep a copy of their Hive data in memory.
void addOndeaRestoreListener(void Function() listener) =>
    _restoreListeners.add(listener);

void removeOndeaRestoreListener(void Function() listener) =>
    _restoreListeners.remove(listener);

/// Tells every listener that the library changed under it.
void notifyOndeaRestoreListeners() {
  for (final listener in List.of(_restoreListeners)) {
    try {
      listener();
    } catch (_) {
      // One feature failing to reload must not stop the others.
    }
  }
}
