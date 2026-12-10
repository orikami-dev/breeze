/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 2.3 « Dossiers »: Musify's folders hold the listener's own
/// playlists (moved inside `playlistFolders`). Smart playlists and the
/// YouTube playlists they follow (liked) go into folders too, by
/// reference: `{folderId: [playlist key, ...]}`, kept apart from Musify's
/// data so its code never meets them. A key is the item's `ytid`
/// (`smart:<id>` for a smart playlist).
///
/// Pure functions; one level only (a folder never holds a folder).

typedef FolderItems = Map<String, List<String>>;

/// Reads the stored map, dropping anything malformed.
FolderItems readFolderItems(Object? raw) {
  if (raw is! Map) return {};
  final items = <String, List<String>>{};
  final seen = <String>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    if (key is! String || key.isEmpty || value is! List) continue;
    final keys = <String>[
      for (final item in value)
        if (item is String && item.isNotEmpty && seen.add(item)) item,
    ];
    if (keys.isNotEmpty) items[key] = keys;
  }
  return items;
}

/// The folder holding [key], or null at the root.
String? folderOfItem(FolderItems items, String key) {
  for (final MapEntry(key: folder, value: keys) in items.entries) {
    if (keys.contains(key)) return folder;
  }
  return null;
}

/// [key] moved into [folderId] (null: back to the root). It leaves any
/// other folder first, and goes at the end of its new folder.
FolderItems moveFolderItem(FolderItems items, String key, String? folderId) {
  final result = <String, List<String>>{};
  for (final MapEntry(key: folder, value: keys) in items.entries) {
    final kept = keys.where((k) => k != key).toList();
    if (kept.isNotEmpty) result[folder] = kept;
  }
  if (folderId != null && folderId.isNotEmpty) {
    result[folderId] = [...?result[folderId], key];
  }
  return result;
}

/// Without the folders that no longer exist (their items are back at the
/// root) and the items that no longer exist (deleted, unliked).
FolderItems pruneFolderItems(
  FolderItems items, {
  required Set<String> folderIds,
  required bool Function(String key) exists,
}) {
  final result = <String, List<String>>{};
  for (final MapEntry(key: folder, value: keys) in items.entries) {
    if (!folderIds.contains(folder)) continue;
    final kept = keys.where(exists).toList();
    if (kept.isNotEmpty) result[folder] = kept;
  }
  return result;
}

/// Keys inside one of [folderIds] (the folders that exist).
Set<String> keysInFolders(FolderItems items, Set<String> folderIds) => {
  for (final MapEntry(key: folder, value: keys) in items.entries)
    if (folderIds.contains(folder)) ...keys,
};

/// Whether both maps hold the same folders and keys in the same order.
bool sameFolderItems(FolderItems a, FolderItems b) {
  if (a.length != b.length) return false;
  for (final MapEntry(:key, :value) in a.entries) {
    final other = b[key];
    if (other == null || other.length != value.length) return false;
    for (var i = 0; i < value.length; i++) {
      if (other[i] != value[i]) return false;
    }
  }
  return true;
}
