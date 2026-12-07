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

/// The parts of the space Ondéa uses, in the order of the bar.
enum StorageCategory { listenCache, downloads, artwork, lyrics, other }

/// Bytes used per category, measured on disk, and the phone's free space.
class StorageBreakdown {
  const StorageBreakdown(this.bytes, {this.freeBytes, this.totalBytes});

  static const empty = StorageBreakdown({});

  final Map<StorageCategory, int> bytes;

  /// Free space of the volume holding the app's data, when known.
  final int? freeBytes;
  final int? totalBytes;

  int operator [](StorageCategory category) => bytes[category] ?? 0;

  int get used => bytes.values.fold(0, (sum, b) => sum + b);

  /// Share of the bar for [category]: of the space used by Ondéa.
  double fraction(StorageCategory category) {
    final total = used;
    return total == 0 ? 0 : this[category] / total;
  }

  StorageBreakdown copyWith({
    Map<StorageCategory, int>? bytes,
    int? freeBytes,
    int? totalBytes,
  }) => StorageBreakdown(
    bytes ?? this.bytes,
    freeBytes: freeBytes ?? this.freeBytes,
    totalBytes: totalBytes ?? this.totalBytes,
  );
}

/// Where each category lives on disk.
///
/// A directory may sit inside another category's directory (the listening
/// cache inside the temporary directory, counted as "other"): the inner one
/// is counted once, for its own category.
class StorageLocations {
  const StorageLocations({
    this.directories = const {},
    this.files = const {},
    this.extraBytes = const {},
  });

  final Map<StorageCategory, List<String>> directories;
  final Map<StorageCategory, List<String>> files;

  /// Bytes measured elsewhere, such as lyrics kept inside a database file.
  /// They are added to their category and taken from [StorageCategory.other]
  /// (where the database file itself is counted), never below zero.
  final Map<StorageCategory, int> extraBytes;
}

/// Measures every category of [locations] on disk.
Future<StorageBreakdown> measureStorage(StorageLocations locations) async {
  final claimed = <String>{
    for (final dirs in locations.directories.values)
      for (final dir in dirs) _clean(dir),
  };
  final result = <StorageCategory, int>{};
  final counted = <String>{};

  for (final category in StorageCategory.values) {
    var total = 0;
    for (final dir in locations.directories[category] ?? const <String>[]) {
      final path = _clean(dir);
      if (!counted.add(path)) continue;
      total += await directorySize(
        Directory(path),
        skip: claimed.difference({path}),
      );
    }
    for (final file in locations.files[category] ?? const <String>[]) {
      final path = _clean(file);
      if (!counted.add(path)) continue;
      total += await fileSize(File(path));
    }
    result[category] = total;
  }

  var movedFromOther = 0;
  locations.extraBytes.forEach((category, bytes) {
    if (bytes <= 0 || category == StorageCategory.other) return;
    result[category] = (result[category] ?? 0) + bytes;
    movedFromOther += bytes;
  });
  final other = (result[StorageCategory.other] ?? 0) - movedFromOther;
  result[StorageCategory.other] = other < 0 ? 0 : other;
  return StorageBreakdown(result);
}

/// Size of the files under [dir], without following links, skipping the
/// directories in [skip]. Unreadable parts count as empty.
Future<int> directorySize(Directory dir, {Set<String> skip = const {}}) async {
  var total = 0;
  try {
    if (!await dir.exists()) return 0;
    final pending = <Directory>[dir];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      try {
        await for (final entity in current.list(followLinks: false)) {
          if (entity is File) {
            total += await fileSize(entity);
          } else if (entity is Directory) {
            if (!skip.contains(_clean(entity.path))) pending.add(entity);
          }
        }
      } on FileSystemException {
        continue;
      }
    }
  } on FileSystemException {
    return total;
  }
  return total;
}

Future<int> fileSize(File file) async {
  try {
    return await file.length();
  } on FileSystemException {
    return 0;
  }
}

/// Rough size of one entry of a key-value store: its key and its value as
/// JSON text. Used for lyrics kept in Hive's cache box.
int estimateEntryBytes(Object? key, Object? value) {
  int size(Object? v) {
    if (v == null) return 0;
    if (v is String) return utf8.encode(v).length;
    try {
      return utf8
          .encode(jsonEncode(v, toEncodable: (o) => o.toString()))
          .length;
    } catch (_) {
      return v.toString().length;
    }
  }

  return size(key) + size(value);
}

String _clean(String path) {
  var p = path.replaceAll(RegExp(r'[\\/]+$'), '');
  if (p.isEmpty) p = path;
  return p;
}

/// "0 o", "512 o", "1,2 Mo", "3,4 Go" in French, "1.2 MB" in English.
/// Decimal units, like Android's own storage screen.
String formatBytes(int bytes, {String language = 'en'}) {
  final french = language == 'fr';
  final units = french
      ? const ['o', 'ko', 'Mo', 'Go', 'To']
      : const ['B', 'kB', 'MB', 'GB', 'TB'];
  if (bytes < 1000) return '$bytes\u00a0${units[0]}';
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final digits = value >= 100 || unit == 1 ? 0 : 1;
  var text = value.toStringAsFixed(digits);
  if (text.endsWith('.0')) text = text.substring(0, text.length - 2);
  if (french) text = text.replaceAll('.', ',');
  return '$text\u00a0${units[unit]}';
}
