/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/main.dart' show logger;
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener;
import 'package:musify/ongaku/local/local_library.dart' show localSongs;
import 'package:musify/ongaku/playlists/folder_items.dart';
import 'package:musify/ongaku/playlists/library_pool.dart';
import 'package:musify/ongaku/playlists/smart_rules.dart';
import 'package:musify/ongaku/storage/optimiser/download_usage.dart'
    show DownloadPlays;
import 'package:musify/ongaku/storage/storage_hooks.dart'
    show ondeaOfflineSongsView;
import 'package:musify/services/common_services.dart'
    show userLikedSongsList, userOfflineSongs, userRecentlyPlayed;
import 'package:musify/services/listening_stats_service.dart'
    show listeningStatsService;
import 'package:musify/services/playlists_manager.dart'
    show
        getUserCustomPlaylists,
        userCustomPlaylists,
        userLikedPlaylists,
        userPlaylistFolders;

/// Breeze 2.3: where smart playlists, the folder places of smart and
/// followed playlists, and the dates songs entered the library are kept.
/// All in Musify's `user` box, so the app's backup file holds them.

/// `user` box keys.
const smartPlaylistsKey = 'breezeSmartPlaylists';
const folderItemsKey = 'breezeFolderItems';
const librarySeenKey = 'breezeLibrarySeen';

/// Most smart playlists kept.
const maxSmartPlaylists = 200;

/// Most song dates kept (the oldest go first).
const maxSeenSongs = 20000;

Box? get _box => Hive.isBoxOpen('user') ? Hive.box('user') : null;

List<SmartPlaylist> _readSmart() {
  final raw = _box?.get(smartPlaylistsKey);
  if (raw is! List) return [];
  final ids = <String>{};
  return [
    for (final item in raw.take(maxSmartPlaylists))
      if (SmartPlaylist.fromJson(item) case final p? when ids.add(p.id)) p,
  ];
}

/// The listener's smart playlists, oldest first.
final smartPlaylists = ValueNotifier<List<SmartPlaylist>>(_readSmart());

/// Smart and followed playlists placed in folders ([FolderItems]).
final folderItems = ValueNotifier<FolderItems>(
  readFolderItems(_box?.get(folderItemsKey)),
);

void _writeSmart() => unawaited(
  _box
      ?.put(smartPlaylistsKey, [
        for (final p in smartPlaylists.value) p.toJson(),
      ])
      .catchError((Object e) => logger.log('Breeze smart: save failed')),
);

void _writeFolderItems() => unawaited(
  _box
      ?.put(folderItemsKey, {
        for (final MapEntry(:key, :value) in folderItems.value.entries)
          key: List<String>.of(value),
      })
      .catchError((Object e) => logger.log('Breeze folders: save failed')),
);

/// A new id for a smart playlist.
String newSmartPlaylistId([DateTime? now]) {
  final base = (now ?? DateTime.now()).microsecondsSinceEpoch.toRadixString(36);
  var id = base;
  var n = 1;
  while (smartPlaylists.value.any((p) => p.id == id)) {
    id = '$base${n++}';
  }
  return id;
}

/// The smart playlist with [id] (with or without `smart:`), if any.
SmartPlaylist? smartPlaylistById(String id) {
  final bare = id.startsWith(smartPlaylistPrefix)
      ? id.substring(smartPlaylistPrefix.length)
      : id;
  return smartPlaylists.value.where((p) => p.id == bare).firstOrNull;
}

/// Adds [playlist], or replaces the one with its id.
void saveSmartPlaylist(SmartPlaylist playlist) {
  final list = [...smartPlaylists.value];
  final index = list.indexWhere((p) => p.id == playlist.id);
  if (index == -1) {
    if (list.length >= maxSmartPlaylists) return;
    list.add(playlist);
  } else {
    list[index] = playlist;
  }
  smartPlaylists.value = list;
  _writeSmart();
}

/// Deletes the smart playlist [id] and its place in a folder.
void deleteSmartPlaylist(String id) {
  smartPlaylists.value = [
    for (final p in smartPlaylists.value)
      if (p.id != id) p,
  ];
  _writeSmart();
  moveItemToFolder(smartPlaylistKey(id), null);
}

/// Moves a smart or followed playlist ([key] is its `ytid`) into
/// [folderId], or back to the root (null).
void moveItemToFolder(String key, String? folderId) {
  final next = moveFolderItem(folderItems.value, key, folderId);
  if (sameFolderItems(next, folderItems.value)) return;
  folderItems.value = next;
  _writeFolderItems();
}

Set<String> _folderIds() => {
  for (final f in userPlaylistFolders.value)
    if (f['id'] != null) f['id'].toString(),
};

/// Whether a smart or followed playlist [key] still exists.
bool folderItemExists(String key) {
  if (key.startsWith(smartPlaylistPrefix)) {
    return smartPlaylistById(key) != null;
  }
  return userLikedPlaylists.value.any((p) => p['ytid']?.toString() == key);
}

/// The folder (Musify's map) holding [key], if it still exists.
Map? folderOfKey(String key) {
  final id = folderOfItem(folderItems.value, key);
  if (id == null) return null;
  return userPlaylistFolders.value
      .where((f) => f['id']?.toString() == id)
      .firstOrNull;
}

/// Keys of the smart and followed playlists in an existing folder.
Set<String> keysInSomeFolder() =>
    keysInFolders(folderItems.value, _folderIds());

/// Keys placed in [folderId] that still exist, in order.
List<String> keysInFolder(String folderId) => [
  for (final key in folderItems.value[folderId] ?? const <String>[])
    if (folderItemExists(key)) key,
];

/// Forgets deleted folders and playlists (their places only).
void pruneFolderItemsNow() {
  final next = pruneFolderItems(
    folderItems.value,
    folderIds: _folderIds(),
    exists: folderItemExists,
  );
  if (sameFolderItems(next, folderItems.value)) return;
  folderItems.value = next;
  _writeFolderItems();
}

// ---------------------------------------------------------------------------
// When songs entered the library.

Map<String, DateTime> _seen = {};

Map<String, DateTime> _readSeen() {
  final raw = _box?.get(librarySeenKey);
  if (raw is! Map) return {};
  return {
    for (final MapEntry(:key, :value) in raw.entries)
      if (key is String && value is int && value > 0)
        key: DateTime.fromMillisecondsSinceEpoch(value),
  };
}

Iterable<String> _libraryIds() sync* {
  for (final song in userLikedSongsList.value) {
    if (song is Map && song['ytid'] != null) yield song['ytid'].toString();
  }
  for (final playlist in getUserCustomPlaylists()) {
    for (final song in playlist['list'] as List? ?? const []) {
      if (song is Map && song['ytid'] != null) yield song['ytid'].toString();
    }
  }
}

/// Notes the date of every song new to the library. The first time, the
/// songs already there get no date (unknown, never « récent »).
void _noteNewSongs() {
  final box = _box;
  if (box == null) return;
  final first = !box.containsKey(librarySeenKey);
  final stored = box.get(librarySeenKey);
  final raw = stored is Map ? Map<String, int>.from(stored) : <String, int>{};
  final now = DateTime.now().millisecondsSinceEpoch;
  var changed = first;
  for (final id in _libraryIds()) {
    if (raw.containsKey(id)) continue;
    raw[id] = first ? 0 : now;
    changed = true;
  }
  if (!changed) return;
  if (raw.length > maxSeenSongs) {
    final keys = raw.keys.toList()..sort((a, b) => raw[a]!.compareTo(raw[b]!));
    for (final key in keys.take(raw.length - maxSeenSongs)) {
      raw.remove(key);
    }
  }
  _seen = {
    for (final MapEntry(:key, :value) in raw.entries)
      if (value > 0) key: DateTime.fromMillisecondsSinceEpoch(value),
  };
  unawaited(
    box
        .put(librarySeenKey, raw)
        .catchError((Object e) => logger.log('Breeze seen: save failed')),
  );
}

// ---------------------------------------------------------------------------
// The library pool, rebuilt when the library changes.

List<LibrarySong>? _pool;

/// Changes each time the library changes (likes, playlists, downloads,
/// phone files, history).
final libraryPoolVersion = ValueNotifier<int>(0);

void _libraryChanged() {
  _pool = null;
  libraryPoolVersion.value++;
}

/// The listener's songs now.
List<LibrarySong> currentLibraryPool() => _pool ??= _buildPool();

List<LibrarySong> _buildPool() {
  List<Map> stats;
  try {
    stats = listeningStatsService.yearTopSongs(limit: 5000);
  } catch (_) {
    stats = const [];
  }
  Map<String, PlayFacts> plays;
  try {
    plays = {
      for (final MapEntry(:key, :value) in DownloadPlays.read().entries)
        key: (plays: value.plays, lastPlayed: value.lastPlayed),
    };
  } catch (_) {
    plays = const {};
  }
  return buildLibraryPool(
    liked: userLikedSongsList.value,
    playlists: [
      for (final p in getUserCustomPlaylists())
        (p['list'] as List? ?? const []),
    ],
    downloaded: userOfflineSongs.value,
    phone: localSongs.value,
    history: [...userRecentlyPlayed.value, ...stats],
    plays: plays,
    seen: _seen,
  );
}

final _evaluated = Expando<(int, List<LibrarySong>)>();

/// The songs of [playlist] now (worked out once per library change).
List<LibrarySong> smartPlaylistSongs(SmartPlaylist playlist) {
  final version = libraryPoolVersion.value;
  final cached = _evaluated[playlist];
  if (cached != null && cached.$1 == version) return cached.$2;
  final songs = evaluateSmartPlaylist(playlist, currentLibraryPool());
  _evaluated[playlist] = (version, songs);
  return songs;
}

/// Song maps of [songs], with string keys (for the player and Musify).
List<Map<String, dynamic>> librarySongMaps(Iterable<LibrarySong> songs) => [
  for (final s in songs)
    {for (final e in s.song.entries) e.key.toString(): e.value},
];

/// A smart playlist as an item of the library lists (`ytid` `smart:<id>`).
Map<String, dynamic> smartLibraryItem(SmartPlaylist playlist) => {
  'ytid': smartPlaylistKey(playlist.id),
  'title': playlist.name,
  'source': smartPlaylistSource,
  'smartId': playlist.id,
};

/// `source` of a smart playlist's library item.
const smartPlaylistSource = 'breeze-smart';

/// Whether a library item is a smart playlist.
bool isSmartLibraryItem(Map item) => item['source'] == smartPlaylistSource;

/// The smart playlist id of a library item (`smartId`, or its `ytid`
/// without `smart:`: a downloaded copy keeps only the `ytid`).
String smartIdOfItem(Map item) {
  final id = item['smartId']?.toString();
  if (id != null && id.isNotEmpty) return id;
  final ytid = item['ytid']?.toString() ?? '';
  return ytid.startsWith(smartPlaylistPrefix)
      ? ytid.substring(smartPlaylistPrefix.length)
      : ytid;
}

bool _started = false;

/// Starts listening to the library (once, at start).
void startBreezePlaylists() {
  if (_started) return;
  _started = true;
  _seen = _readSeen();
  _noteNewSongs();
  void songsChanged() {
    _noteNewSongs();
    _libraryChanged();
  }

  userLikedSongsList.addListener(songsChanged);
  userCustomPlaylists.addListener(songsChanged);
  userPlaylistFolders.addListener(songsChanged);
  // Breeze 2.3: once per 2 s during a batch of downloads.
  ondeaOfflineSongsView.addListener(_libraryChanged);
  userRecentlyPlayed.addListener(_libraryChanged);
  localSongs.addListener(_libraryChanged);
  addOndeaRestoreListener(reloadBreezePlaylists);
  pruneFolderItemsNow();
}

/// Reads everything again (after a backup was restored).
void reloadBreezePlaylists() {
  smartPlaylists.value = _readSmart();
  folderItems.value = readFolderItems(_box?.get(folderItemsKey));
  _seen = _readSeen();
  _libraryChanged();
}

// ---------------------------------------------------------------------------
// Library items of smart and followed playlists.

/// The library item of [key]: a smart playlist or a followed (liked)
/// playlist; null when it no longer exists.
Map? libraryItemForKey(String key) {
  if (key.startsWith(smartPlaylistPrefix)) {
    final playlist = smartPlaylistById(key);
    return playlist == null ? null : smartLibraryItem(playlist);
  }
  return userLikedPlaylists.value
      .where((p) => p['ytid']?.toString() == key)
      .firstOrNull;
}

/// Smart and followed playlists placed in [folderId], in order.
List<Map> extraItemsInFolder(String folderId) => [
  for (final key in keysInFolder(folderId)) ?libraryItemForKey(key),
];

/// Smart playlists not in a folder.
List<Map> smartItemsAtRoot() {
  final placed = keysInSomeFolder();
  return [
    for (final p in smartPlaylists.value)
      if (!placed.contains(smartPlaylistKey(p.id))) smartLibraryItem(p),
  ];
}

/// Whether [item] goes into folders by reference: a smart playlist, or a
/// followed YouTube playlist (not an album, not an artist).
bool isFolderReferenceItem(Map item) {
  if (isSmartLibraryItem(item)) return true;
  final id = item['ytid']?.toString() ?? '';
  if (id.isEmpty || item['isAlbum'] == true) return false;
  final source = item['source']?.toString();
  if (source == 'user-created' || source == 'user-youtube') return false;
  if (source == 'youtube-artist' || item['isArtist'] == true) return false;
  return userLikedPlaylists.value.any((p) => p['ytid']?.toString() == id);
}

/// Number of playlists in a folder (Musify's and the references).
int folderPlaylistCount(Map folder) =>
    (folder['playlists'] as List? ?? const []).length +
    keysInFolder(folder['id']?.toString() ?? '').length;
