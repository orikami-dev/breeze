/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:io';

import 'package:hive_ce/hive_ce.dart';

/// Ongaku 1.3 (Musify 10.5) kept its data in the app's documents folder:
/// the Hive boxes, downloads (`tracks/`, `artworks/`), lyrics and local
/// file copies. Musify 10.7, and so Ondéa, keeps it in `<documents>/Musify`.
/// Without this move an update from Ongaku opens an empty library.
///
/// Moves everything of the documents folder into [target] once. When Ondéa
/// already started there before this move, its own boxes are set aside in
/// `<target>/ondea-avant-reprise/` (nothing is deleted). Returns true when
/// data was moved; then call [ondeaFixMovedPaths] once the boxes are open.
Future<bool> ondeaMoveOngakuData(String documents, String target) async {
  final marker = File('$target/$_markerName');
  try {
    if (marker.existsSync()) return false;
    final source = Directory(documents);
    final hasOldData = _boxNames.any(
      (box) => File('$documents/$box.hive').existsSync(),
    );
    await Directory(target).create(recursive: true);
    if (!hasOldData || !source.existsSync()) {
      await marker.writeAsString('none');
      return false;
    }

    final aside = '$target/$_asideName';
    final targetName = target.split('/').last;
    for (final entry in source.listSync(followLinks: false)) {
      final name = entry.path.split('/').last;
      if (name == targetName) continue;
      await _moveInto(entry, '$target/$name', aside);
    }
    await marker.writeAsString('moved');
    return true;
  } catch (_) {
    // A half move leaves the rest where it was; the next start tries again
    // (no marker), and whatever moved already is in place.
    return false;
  }
}

/// Saved absolute paths (downloads, local copies, artwork) that pointed
/// into the documents folder now point into [target].
Future<void> ondeaFixMovedPaths(String documents, String target) async {
  final oldPrefix = '$documents/';
  final newPrefix = '$target/';
  for (final name in _boxNames) {
    if (!Hive.isBoxOpen(name)) continue;
    final box = Hive.box(name);
    for (final key in box.keys.toList()) {
      final value = box.get(key);
      final (fixed, changed) = _fix(value, oldPrefix, newPrefix);
      if (changed) await box.put(key, fixed);
    }
  }
}

const _markerName = '.ongaku-data-moved';
const _asideName = 'ondea-avant-reprise';
const _boxNames = ['settings', 'user', 'usernobackup', 'cache'];

Future<void> _moveInto(FileSystemEntity entry, String to, String aside) async {
  final type = FileSystemEntity.typeSync(to, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    await entry.rename(to);
    return;
  }
  if (entry is Directory && type == FileSystemEntityType.directory) {
    // Both have the folder (Ondéa created an empty tracks/, say): merge,
    // the old content wins and Ondéa's own files are set aside.
    for (final child in entry.listSync(followLinks: false)) {
      final name = child.path.split('/').last;
      final folder = to.split('/').last;
      await _moveInto(child, '$to/$name', '$aside/$folder');
    }
    try {
      await entry.delete();
    } catch (_) {}
    return;
  }
  // Ondéa's own file of that name is kept aside, then the old one moves in.
  await Directory(aside).create(recursive: true);
  final name = to.split('/').last;
  await FileSystemEntity.isDirectory(to)
      ? await Directory(to).rename('$aside/$name')
      : await File(to).rename('$aside/$name');
  await entry.rename(to);
}

(Object?, bool) _fix(Object? value, String oldPrefix, String newPrefix) {
  if (value is String) {
    if (value.startsWith(oldPrefix) && !value.startsWith(newPrefix)) {
      return ('$newPrefix${value.substring(oldPrefix.length)}', true);
    }
    return (value, false);
  }
  if (value is List) {
    var changed = false;
    final out = [
      for (final item in value)
        () {
          final (fixed, c) = _fix(item, oldPrefix, newPrefix);
          if (c) changed = true;
          return fixed;
        }(),
    ];
    return changed ? (out, true) : (value, false);
  }
  if (value is Map) {
    var changed = false;
    final out = <dynamic, dynamic>{};
    value.forEach((k, v) {
      final (fixed, c) = _fix(v, oldPrefix, newPrefix);
      if (c) changed = true;
      out[k] = fixed;
    });
    return changed ? (out, true) : (value, false);
  }
  return (value, false);
}
