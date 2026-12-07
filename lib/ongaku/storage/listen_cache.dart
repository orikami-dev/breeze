/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One song kept in the listening cache.
class ListenCacheEntry {
  ListenCacheEntry({
    required this.id,
    required this.file,
    required this.bytes,
    required this.cachedAt,
    DateTime? lastPlayed,
    this.plays = 0,
  }) : lastPlayed = lastPlayed ?? cachedAt;

  static ListenCacheEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final file = json['file'];
    if (id is! String || !isSafeCacheId(id)) return null;
    if (file is! String || !_safeFileName.hasMatch(file)) return null;
    int number(Object? v) => v is int && v >= 0 ? v : 0;
    return ListenCacheEntry(
      id: id,
      file: file,
      bytes: number(json['bytes']),
      plays: number(json['plays']),
      cachedAt: DateTime.fromMillisecondsSinceEpoch(number(json['cachedAt'])),
      lastPlayed: DateTime.fromMillisecondsSinceEpoch(
        number(json['lastPlayed']),
      ),
    );
  }

  final String id;

  /// File name inside the cache directory.
  final String file;
  int bytes;
  int plays;
  DateTime lastPlayed;
  final DateTime cachedAt;

  Map<String, Object> toJson() => {
    'id': id,
    'file': file,
    'bytes': bytes,
    'plays': plays,
    'cachedAt': cachedAt.millisecondsSinceEpoch,
    'lastPlayed': lastPlayed.millisecondsSinceEpoch,
  };
}

final _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final _safeFileName = RegExp(r'^[A-Za-z0-9_-]{1,64}\.[a-z0-9]{1,8}$');

/// Song ids become file names: only plain characters, no path.
bool isSafeCacheId(String id) => _safeId.hasMatch(id);

/// Songs to delete so the cache fits in [maxBytes]: the least played first,
/// then, between songs played as often, the ones heard longest ago (then
/// the oldest in the cache). Songs in [keep] (the one playing) stay.
List<ListenCacheEntry> planEviction(
  Iterable<ListenCacheEntry> entries,
  int maxBytes, {
  Set<String> keep = const {},
}) {
  var total = entries.fold<int>(0, (sum, e) => sum + e.bytes);
  if (total <= maxBytes) return const [];
  final candidates = entries.where((e) => !keep.contains(e.id)).toList()
    ..sort((a, b) {
      final byPlays = a.plays.compareTo(b.plays);
      if (byPlays != 0) return byPlays;
      final byPlayed = a.lastPlayed.compareTo(b.lastPlayed);
      if (byPlayed != 0) return byPlayed;
      return a.cachedAt.compareTo(b.cachedAt);
    });
  final evicted = <ListenCacheEntry>[];
  for (final entry in candidates) {
    if (total <= maxBytes) break;
    evicted.add(entry);
    total -= entry.bytes;
  }
  return evicted;
}

/// Songs heard while streaming, kept on disk so they play again without
/// the network. Bounded by a size chosen in Stockage: the least played and
/// oldest songs leave first. An index file keeps plays and dates; it is
/// rebuilt from the files when missing or damaged.
class ListenCache {
  ListenCache(this.directory, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Directory directory;
  final DateTime Function() _now;
  final Map<String, ListenCacheEntry> _entries = {};
  bool _loaded = false;
  Future<void> _saving = Future.value();

  static const _indexName = 'index.json';

  File get _index => File('${directory.path}/$_indexName');

  bool get isLoaded => _loaded;

  Iterable<ListenCacheEntry> get entries => _entries.values;

  int get totalBytes => _entries.values.fold(0, (sum, e) => sum + e.bytes);

  bool contains(String id) => _entries.containsKey(id);

  /// Reads the index and reconciles it with the files on disk: entries
  /// without a file are dropped, files without an entry are adopted,
  /// unfinished downloads (`.part`) are deleted.
  Future<void> load() async {
    _entries.clear();
    await directory.create(recursive: true);
    try {
      final raw = jsonDecode(await _index.readAsString());
      if (raw is List) {
        for (final item in raw) {
          final entry = ListenCacheEntry.fromJson(item);
          if (entry != null) _entries[entry.id] = entry;
        }
      }
    } catch (_) {
      // Missing or damaged index: rebuilt from the files below.
    }

    final onDisk = <String, File>{};
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name == _indexName || name == '$_indexName.tmp') continue;
      if (name.endsWith('.part') || !_safeFileName.hasMatch(name)) {
        await _deleteQuietly(entity);
        continue;
      }
      onDisk[name] = entity;
    }

    _entries.removeWhere((_, e) => !onDisk.containsKey(e.file));
    final known = {for (final e in _entries.values) e.file};
    for (final MapEntry(key: name, value: file) in onDisk.entries) {
      if (known.contains(name)) continue;
      final id = name.substring(0, name.lastIndexOf('.'));
      final stat = await file.stat();
      _entries[id] = ListenCacheEntry(
        id: id,
        file: name,
        bytes: stat.size,
        cachedAt: stat.modified,
      );
    }
    for (final entry in _entries.values) {
      entry.bytes = (await onDisk[entry.file]!.stat()).size;
    }
    _loaded = true;
    await _save();
  }

  /// The cached file of [id] when it is still on disk.
  Future<File?> fileFor(String id) async {
    final entry = _entries[id];
    if (entry == null) return null;
    final file = File('${directory.path}/${entry.file}');
    if (await file.exists()) return file;
    _entries.remove(id);
    unawaited(_save());
    return null;
  }

  /// Counts one more listen of [id], if it is cached.
  Future<void> recordPlay(String id) async {
    final entry = _entries[id];
    if (entry == null) return;
    entry
      ..plays += 1
      ..lastPlayed = _now();
    await _save();
  }

  /// Where a download of [id] is written before [commit].
  File partFileFor(String id) => File('${directory.path}/$id.part');

  /// Moves a finished download into the cache as the file of [id].
  Future<ListenCacheEntry?> commit(
    String id,
    File part, {
    String extension = 'm4a',
    int plays = 1,
  }) async {
    if (!isSafeCacheId(id) || !RegExp(r'^[a-z0-9]{1,8}$').hasMatch(extension)) {
      await _deleteQuietly(part);
      return null;
    }
    final name = '$id.$extension';
    final target = File('${directory.path}/$name');
    final old = _entries.remove(id);
    if (old != null && old.file != name) {
      await _deleteQuietly(File('${directory.path}/${old.file}'));
    }
    final moved = await part.rename(target.path);
    final now = _now();
    final entry = ListenCacheEntry(
      id: id,
      file: name,
      bytes: await moved.length(),
      cachedAt: now,
      lastPlayed: now,
      plays: old?.plays ?? plays,
    );
    _entries[id] = entry;
    await _save();
    return entry;
  }

  /// Deletes songs until the cache fits in [maxBytes] (see [planEviction]).
  /// Returns the bytes freed.
  Future<int> enforce(int maxBytes, {Set<String> keep = const {}}) async {
    final evicted = planEviction(_entries.values, maxBytes, keep: keep);
    var freed = 0;
    for (final entry in evicted) {
      await _deleteQuietly(File('${directory.path}/${entry.file}'));
      _entries.remove(entry.id);
      freed += entry.bytes;
    }
    if (evicted.isNotEmpty) await _save();
    return freed;
  }

  Future<void> remove(String id) async {
    final entry = _entries.remove(id);
    if (entry == null) return;
    await _deleteQuietly(File('${directory.path}/${entry.file}'));
    await _save();
  }

  /// Empties the cache. Returns the bytes freed.
  Future<int> clear({Set<String> keep = const {}}) async {
    return enforce(0, keep: keep);
  }

  Future<void> _save() {
    // Writes one after the other, each to a temporary file then renamed, so
    // a crash never leaves half an index.
    final snapshot = jsonEncode([
      for (final e in _entries.values) e.toJson(),
    ]);
    return _saving = _saving.then((_) async {
      try {
        await directory.create(recursive: true);
        final tmp = File('${_index.path}.tmp');
        await tmp.writeAsString(snapshot, flush: true);
        await tmp.rename(_index.path);
      } catch (_) {
        // The index is rebuilt from the files at the next start.
      }
    });
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
