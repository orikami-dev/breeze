/*
 *     Ondéa — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/transfert/transfer_links.dart';

/// A playlist already transferred: which library playlist it became.
class TransferRecord {
  const TransferRecord({
    required this.key,
    required this.playlistId,
    required this.name,
    required this.service,
    required this.at,
    this.found = 0,
    this.total = 0,
  });

  /// [PlaylistLink.key] of the source playlist.
  final String key;

  /// `ytid` of the custom playlist created in the library.
  final String playlistId;
  final String name;
  final MusicService service;
  final DateTime at;
  final int found;
  final int total;

  Map<String, Object> toMap() => {
    'playlistId': playlistId,
    'name': name,
    'service': service.name,
    'at': at.millisecondsSinceEpoch,
    'found': found,
    'total': total,
  };

  /// Null when [value] is not a record (a damaged or foreign entry).
  static TransferRecord? fromMap(String key, Object? value) {
    if (value is! Map) return null;
    final playlistId = value['playlistId'];
    final at = value['at'];
    final service = MusicService.values
        .where((s) => s.name == value['service'])
        .firstOrNull;
    if (playlistId is! String || playlistId.isEmpty || service == null) {
      return null;
    }
    final name = value['name'];
    final found = value['found'];
    final total = value['total'];
    return TransferRecord(
      key: key,
      playlistId: playlistId,
      name: name is String ? name : '',
      service: service,
      at: DateTime.fromMillisecondsSinceEpoch(at is int ? at : 0),
      found: found is int ? found : 0,
      total: total is int ? total : 0,
    );
  }
}

/// What the transfer remembers between launches.
abstract class TransferStore {
  TransferRecord? record(String key);
  List<TransferRecord> get records;
  Future<void> saveRecord(TransferRecord record);

  /// Whether the clipboard prompt was already shown for this link.
  bool wasOffered(String key);
  Future<void> markOffered(String key);

  /// The "Tu as Spotify" card was closed.
  bool get cardHidden;
  Future<void> hideCard();
}

/// Keeps everything in memory (tests, and before Hive is open).
class MemoryTransferStore implements TransferStore {
  final _records = <String, TransferRecord>{};
  final _offered = <String>{};
  bool _hidden = false;

  @override
  TransferRecord? record(String key) => _records[key];

  @override
  List<TransferRecord> get records => _records.values.toList();

  @override
  Future<void> saveRecord(TransferRecord record) async {
    _records[record.key] = record;
  }

  @override
  bool wasOffered(String key) => _offered.contains(key);

  @override
  Future<void> markOffered(String key) async {
    _offered.add(key);
  }

  @override
  bool get cardHidden => _hidden;

  @override
  Future<void> hideCard() async {
    _hidden = true;
  }
}

/// Hive keys (new keys, nothing existing is changed):
/// * `user` / `ondeaTransferImports`: source key -> record. In the `user`
///   box, so a library backup keeps which playlist came from where.
/// * `userNoBackup` / `ondeaTransferOffered`: links already offered from
///   the clipboard (the last [_maxOffered]).
/// * `settings` / `ondeaTransferCardHidden`.
class HiveTransferStore implements TransferStore {
  static const importsKey = 'ondeaTransferImports';
  static const offeredKey = 'ondeaTransferOffered';
  static const cardHiddenKey = 'ondeaTransferCardHidden';
  static const _maxOffered = 50;

  final _fallback = MemoryTransferStore();

  Box? _box(String name) => Hive.isBoxOpen(name) ? Hive.box(name) : null;

  Map<String, TransferRecord> _all() {
    final raw = _box('user')?.get(importsKey);
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String)
          if (TransferRecord.fromMap(entry.key as String, entry.value)
              case final record?)
            record.key: record,
    };
  }

  @override
  TransferRecord? record(String key) =>
      _box('user') == null ? _fallback.record(key) : _all()[key];

  @override
  List<TransferRecord> get records =>
      _box('user') == null ? _fallback.records : _all().values.toList();

  @override
  Future<void> saveRecord(TransferRecord record) async {
    final box = _box('user');
    if (box == null) return _fallback.saveRecord(record);
    final raw = box.get(importsKey);
    final next = <String, Object>{
      if (raw is Map)
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is Map)
            entry.key as String: entry.value as Object,
      record.key: record.toMap(),
    };
    await box.put(importsKey, next);
  }

  List<String> _offered() {
    final raw = _box('userNoBackup')?.get(offeredKey);
    return raw is List ? raw.whereType<String>().toList() : <String>[];
  }

  @override
  bool wasOffered(String key) => _box('userNoBackup') == null
      ? _fallback.wasOffered(key)
      : _offered().contains(key);

  @override
  Future<void> markOffered(String key) async {
    final box = _box('userNoBackup');
    if (box == null) return _fallback.markOffered(key);
    final list = _offered()
      ..remove(key)
      ..add(key);
    await box.put(
      offeredKey,
      list.length > _maxOffered
          ? list.sublist(list.length - _maxOffered)
          : list,
    );
  }

  @override
  bool get cardHidden {
    final box = _box('settings');
    if (box == null) return _fallback.cardHidden;
    return box.get(cardHiddenKey) == true;
  }

  @override
  Future<void> hideCard() async {
    final box = _box('settings');
    if (box == null) return _fallback.hideCard();
    await box.put(cardHiddenKey, true);
  }
}
