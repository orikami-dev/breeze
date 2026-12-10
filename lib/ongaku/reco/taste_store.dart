/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/reco/imported_taste.dart';
import 'package:musify/ongaku/reco/taste_signals.dart';

/// Name of the Hive box of the taste signals. Saved in backups (registered
/// with `registerOndeaBackupBox`), never sent anywhere.
const tasteBoxName = 'ondea_reco';

/// Most signals kept: the oldest go first (a year of daily listening is
/// well under it, and old signals weigh almost nothing after decay).
const maxTasteEvents = 2500;

/// Most songs set aside with "Moins comme ça" and artists no longer
/// recommended.
const maxLessLiked = 400;
const maxBlockedArtists = 200;

const _lessKey = 'less';
const _blockedKey = 'blocked';
const _importedKey = 'imported';

/// A song set aside with "Moins comme ça".
class LessLiked {
  const LessLiked({
    required this.id,
    required this.at,
    this.title = '',
    this.artist = '',
  });

  final String id;
  final DateTime at;
  final String title;
  final String artist;

  Map<String, Object> toJson() => {
    'ts': at.millisecondsSinceEpoch,
    if (title.isNotEmpty) 't': title,
    if (artist.isNotEmpty) 'a': artist,
  };

  static LessLiked? fromJson(String id, Object? raw) {
    if (!isSignalId(id) || raw is! Map || raw['ts'] is! int) return null;
    final title = raw['t'];
    final artist = raw['a'];
    return LessLiked(
      id: id,
      at: DateTime.fromMillisecondsSinceEpoch(raw['ts'] as int),
      title: title is String ? title : '',
      artist: artist is String ? artist : '',
    );
  }
}

/// The signals, the songs set aside and the artists no longer recommended.
///
/// Signals sit under growing integer keys (one small entry
/// written per signal, so the file grows by a few dozen bytes per song,
/// not by the whole history); the two lists sit under `less` and
/// `blocked`. Without a box (tests, or before the box is open) everything
/// stays in memory.
class TasteStore extends ChangeNotifier {
  TasteStore({Box? box, this.maxEvents = maxTasteEvents}) {
    if (box != null) attach(box);
  }

  final int maxEvents;
  Box? _box;
  final List<(Object?, TasteEvent)> _events = [];
  final Map<String, LessLiked> _less = {};
  final Map<String, String> _blocked = {};
  ImportedTaste? _imported;
  int _version = 0;
  int _nextKey = 0;

  /// Changes each time the store changes (profiles are cached on it).
  int get version => _version;

  bool get isPersistent => _box != null;

  /// The signals, oldest first.
  List<TasteEvent> get events => [for (final entry in _events) entry.$2];

  /// Songs set aside, by ytid.
  Map<String, LessLiked> get lessLiked => Map.unmodifiable(_less);

  /// Artists no longer recommended: key ([artistKey]) to the name shown.
  Map<String, String> get blockedArtists => Map.unmodifiable(_blocked);

  /// Breeze 2.3: tastes imported from Last.fm, if any.
  ImportedTaste? get imported => _imported;

  /// Keeps [taste] (replaces an earlier import).
  void setImported(ImportedTaste taste) {
    _imported = taste;
    _box?.put(_importedKey, taste.toJson()).ignore();
    _changed();
  }

  /// « Retirer l'import ».
  void removeImported() {
    if (_imported == null) return;
    _imported = null;
    _box?.delete(_importedKey).ignore();
    _changed();
  }

  /// Reads [box] and keeps writing to it. Signals recorded in memory before
  /// (while the box was opening) are written to it.
  void attach(Box box) {
    final pending = [
      for (final entry in _events)
        if (entry.$1 == null) entry.$2,
    ];
    final pendingLess = Map.of(_less);
    final pendingBlocked = Map.of(_blocked);
    final pendingImported = _imported;
    _box = box;
    _load();
    if (pendingImported != null) setImported(pendingImported);
    for (final event in pending) {
      _write(event);
    }
    if (pendingLess.isNotEmpty || pendingBlocked.isNotEmpty) {
      _less.addAll(pendingLess);
      _blocked.addAll(pendingBlocked);
      _saveLess();
      _saveBlocked();
    }
    _trim();
    _changed();
  }

  /// Reads the box again (after a backup was restored into it).
  void reload() {
    if (_box == null) return;
    _load();
    _changed();
  }

  void _load() {
    final box = _box!;
    _events.clear();
    _less.clear();
    _blocked.clear();
    _imported = ImportedTaste.fromJson(box.get(_importedKey));
    final entries = <(int, TasteEvent)>[];
    for (final key in box.keys) {
      if (key is! int) continue;
      final event = TasteEvent.fromJson(box.get(key));
      if (event != null) entries.add((key, event));
    }
    // Keys grow with time: their order is the order of the signals.
    entries.sort((a, b) => a.$1.compareTo(b.$1));
    _events.addAll(entries);
    var next = 0;
    for (final key in box.keys) {
      if (key is int && key >= next) next = key + 1;
    }
    _nextKey = next;
    final less = box.get(_lessKey);
    if (less is Map) {
      for (final entry in less.entries) {
        final item = LessLiked.fromJson('${entry.key}', entry.value);
        if (item != null) _less[item.id] = item;
      }
    }
    final blocked = box.get(_blockedKey);
    if (blocked is Map) {
      for (final entry in blocked.entries) {
        final key = entry.key;
        final name = entry.value;
        if (key is String && key.isNotEmpty && key.length <= 200) {
          _blocked[key] = name is String ? name : key;
        }
      }
    }
  }

  /// Keeps [event]; the oldest signals go past [maxEvents].
  void add(TasteEvent event) {
    if (!isSignalId(event.id)) return;
    _write(event);
    _trim();
    _changed();
  }

  void _write(TasteEvent event) {
    final box = _box;
    if (box == null) {
      _events.add((null, event));
      return;
    }
    // Growing integer keys: in memory at once, on disk soon.
    final key = _nextKey++;
    try {
      box.put(key, event.toJson()).ignore();
      _events.add((key, event));
    } catch (_) {
      _events.add((null, event));
    }
  }

  void _trim() {
    // A small margin, so the deletes go by batches.
    if (_events.length <= maxEvents + 50) return;
    final extra = _events.length - maxEvents;
    final gone = _events.sublist(0, extra);
    _events.removeRange(0, extra);
    final box = _box;
    if (box == null) return;
    final keys = [for (final entry in gone) ?entry.$1];
    if (keys.isNotEmpty) box.deleteAll(keys).ignore();
  }

  /// Sets [song] aside ("Moins comme ça").
  void addLess(Map song, {required DateTime at}) {
    final id = song['ytid']?.toString() ?? '';
    if (!isSignalId(id)) return;
    _less.remove(id);
    _less[id] = LessLiked(
      id: id,
      at: at,
      title: _short(song['title']?.toString() ?? ''),
      artist: _short(songArtists(song).firstOrNull ?? ''),
    );
    while (_less.length > maxLessLiked) {
      _less.remove(_less.keys.first);
    }
    _saveLess();
    _changed();
  }

  void removeLess(String id) {
    if (_less.remove(id) == null) return;
    _saveLess();
    _changed();
  }

  void clearLess() {
    if (_less.isEmpty) return;
    _less.clear();
    _saveLess();
    _changed();
  }

  /// No more recommendations of the artist [name].
  void block(String name) {
    final key = artistKey(name);
    if (key.isEmpty) return;
    _blocked.remove(key);
    _blocked[key] = _short(name.trim());
    while (_blocked.length > maxBlockedArtists) {
      _blocked.remove(_blocked.keys.first);
    }
    _saveBlocked();
    _changed();
  }

  void unblock(String key) {
    if (_blocked.remove(key) == null) return;
    _saveBlocked();
    _changed();
  }

  /// Forgets everything: signals, songs set aside, artists blocked.
  Future<void> clear() async {
    _events.clear();
    _less.clear();
    _blocked.clear();
    _imported = null;
    _changed();
    final box = _box;
    if (box != null) await box.clear();
    _nextKey = 0;
  }

  void _saveLess() {
    _box?.put(_lessKey, {
      for (final entry in _less.entries) entry.key: entry.value.toJson(),
    }).ignore();
  }

  void _saveBlocked() {
    _box?.put(_blockedKey, Map<String, String>.of(_blocked)).ignore();
  }

  void _changed() {
    _version++;
    notifyListeners();
  }

  static String _short(String text) =>
      text.length <= 200 ? text : text.substring(0, 200);
}
