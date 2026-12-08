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

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/scrobble/scrobble_track.dart';

/// Where listens can go.
enum ScrobbleService {
  listenBrainz('lb'),
  lastFm('lfm');

  const ScrobbleService(this.code);

  /// Short name stored with each waiting listen.
  final String code;

  static ScrobbleService? fromCode(Object? code) {
    for (final service in values) {
      if (service.code == code) return service;
    }
    return null;
  }
}

/// Listens kept while they wait to be sent; the oldest go past this.
const scrobbleQueueMax = 1000;

/// Small key-value store of the scrobbler: the `userNoBackup` Hive box in
/// the app, so tokens, session keys and waiting listens stay on this phone
/// (out of Android cloud backups and of the app's own backup file).
abstract class ScrobbleStore {
  Object? read(String key);
  Future<void> write(String key, Object? value);
}

/// [ScrobbleStore] on Hive's `userNoBackup` box. Reads nothing and writes
/// nothing while the box is closed.
class HiveScrobbleStore implements ScrobbleStore {
  const HiveScrobbleStore();

  static const box = 'userNoBackup';

  @override
  Object? read(String key) =>
      Hive.isBoxOpen(box) ? Hive.box(box).get(key) : null;

  @override
  Future<void> write(String key, Object? value) async {
    if (!Hive.isBoxOpen(box)) return;
    final b = Hive.box(box);
    await (value == null ? b.delete(key) : b.put(key, value));
  }
}

/// [ScrobbleStore] in memory (tests).
class MemoryScrobbleStore implements ScrobbleStore {
  final Map<String, Object?> values = {};

  @override
  Object? read(String key) => values[key];

  @override
  Future<void> write(String key, Object? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

/// One waiting listen and the services it still has to reach.
class QueuedScrobble {
  QueuedScrobble(this.track, Set<ScrobbleService> services)
    : services = {...services};

  final ScrobbleTrack track;
  final Set<ScrobbleService> services;

  Map<String, Object> toMap() => {
    't': track.toMap(),
    's': [for (final s in services) s.code],
  };

  static QueuedScrobble? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final track = ScrobbleTrack.fromMap(raw['t']);
    final list = raw['s'];
    if (track == null || list is! List) return null;
    final services = {for (final code in list) ?ScrobbleService.fromCode(code)};
    if (services.isEmpty) return null;
    return QueuedScrobble(track, services);
  }
}

/// Listens waiting to be sent, oldest first, saved after each change.
class ScrobbleQueue {
  ScrobbleQueue(this._store, {this.max = scrobbleQueueMax});

  static const storageKey = 'ondeaScrobbleQueue';

  final ScrobbleStore _store;
  final int max;
  final List<QueuedScrobble> _items = [];

  /// Waiting listens (each counted once, whatever its services).
  int get length => _items.length;

  bool get isEmpty => _items.isEmpty;

  /// Reads the saved queue, skipping anything that is not a listen.
  void load() {
    _items.clear();
    final raw = _store.read(storageKey);
    if (raw is! List) return;
    for (final entry in raw) {
      final item = QueuedScrobble.fromMap(entry);
      if (item != null) _items.add(item);
    }
    _trim();
  }

  Future<void> add(ScrobbleTrack track, Set<ScrobbleService> services) {
    if (services.isEmpty) return Future.value();
    _items.add(QueuedScrobble(track, services));
    _trim();
    return _save();
  }

  /// The oldest listens still waiting for [service], at most [limit].
  List<QueuedScrobble> waitingFor(ScrobbleService service, int limit) => [
    for (final item in _items)
      if (item.services.contains(service)) item,
  ].take(limit).toList();

  /// [items] reached [service] (or were refused by it for good).
  Future<void> done(ScrobbleService service, Iterable<QueuedScrobble> items) {
    final sent = items.toSet();
    for (final item in _items) {
      if (sent.contains(item)) item.services.remove(service);
    }
    _items.removeWhere((item) => item.services.isEmpty);
    return _save();
  }

  /// Forgets everything waiting for [service] (signed out).
  Future<void> dropService(ScrobbleService service) =>
      done(service, List.of(_items));

  int countFor(ScrobbleService service) =>
      _items.where((item) => item.services.contains(service)).length;

  void _trim() {
    if (_items.length > max) _items.removeRange(0, _items.length - max);
  }

  Future<void> _save() => _store.write(
    storageKey,
    _items.isEmpty ? null : [for (final item in _items) item.toMap()],
  );
}
