/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Mode soirée »: the « File de la soirée », the songs friends
/// add from the host's little web page. Pure: the host's player is told
/// through [PartyQueue.onAdded] / [PartyQueue.onRemoved].
library;

import 'package:flutter/foundation.dart';
import 'package:musify/ongaku/ensemble/protocol.dart';

enum PartyItemState { waiting, playing, played }

class PartyItem {
  PartyItem({
    required this.id,
    required this.song,
    required this.by,
    required this.client,
  });

  final int id;
  final EnsembleSong song;

  /// The name the friend typed (may be empty).
  final String by;

  /// Who added it: a random key the page keeps, tied to the address.
  final String client;
  PartyItemState state = PartyItemState.waiting;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': song.title,
    'artist': song.artist,
    'by': by,
    'image': song.playable
        ? 'https://i.ytimg.com/vi/${song.id}/mqdefault.jpg'
        : null,
    'state': state.name,
  };
}

enum PartyAddResult { added, paused, limit, duplicate, full, invalid }

class PartyQueue extends ChangeNotifier {
  PartyQueue({this.perGuestLimit = 3});

  /// Songs one friend may have waiting at once; 0 for no limit.
  int perGuestLimit;

  /// While true, nobody can add.
  bool addsPaused = false;

  /// Items kept, played ones included (the oldest played go first).
  static const int maxItems = 200;

  final List<PartyItem> _items = [];
  int _nextId = 1;

  /// Told when a song was added, to put it in the host's queue.
  void Function(PartyItem item)? onAdded;

  /// Told when the host took a song out.
  void Function(PartyItem item)? onRemoved;

  List<PartyItem> get items => List.unmodifiable(_items);

  List<PartyItem> get waiting =>
      _items.where((i) => i.state == PartyItemState.waiting).toList();

  int waitingFor(String client) => _items
      .where((i) => i.client == client && i.state == PartyItemState.waiting)
      .length;

  /// How many more songs [client] may add now; null for no limit.
  int? leftFor(String client) => perGuestLimit <= 0
      ? null
      : (perGuestLimit - waitingFor(client)).clamp(0, perGuestLimit);

  PartyAddResult add(EnsembleSong song, {required String client, String? by}) {
    if (!song.playable || song.title.isEmpty) return PartyAddResult.invalid;
    if (addsPaused) return PartyAddResult.paused;
    if (_items.any(
      (i) => i.song.id == song.id && i.state != PartyItemState.played,
    )) {
      return PartyAddResult.duplicate;
    }
    if (perGuestLimit > 0 && waitingFor(client) >= perGuestLimit) {
      return PartyAddResult.limit;
    }
    if (_items.length >= maxItems) {
      final oldPlayed = _items.indexWhere(
        (i) => i.state == PartyItemState.played,
      );
      if (oldPlayed == -1) return PartyAddResult.full;
      _items.removeAt(oldPlayed);
    }
    final item = PartyItem(
      id: _nextId++,
      song: song,
      by: ensembleText(by, max: 30) ?? '',
      client: client,
    );
    _items.add(item);
    onAdded?.call(item);
    notifyListeners();
    return PartyAddResult.added;
  }

  bool remove(int id) {
    final index = _items.indexWhere((i) => i.id == id);
    if (index == -1) return false;
    final item = _items.removeAt(index);
    onRemoved?.call(item);
    notifyListeners();
    return true;
  }

  /// The host's player moved to the song [songId]: the item it belongs to
  /// plays, the one before has played.
  void nowPlaying(String? songId) {
    var changed = false;
    for (final item in _items) {
      if (item.state == PartyItemState.playing && item.song.id != songId) {
        item.state = PartyItemState.played;
        changed = true;
      }
    }
    final match = _items
        .where((i) => i.song.id == songId && i.state == PartyItemState.waiting)
        .firstOrNull;
    if (match != null) {
      match.state = PartyItemState.playing;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void setPaused(bool paused) {
    if (addsPaused == paused) return;
    addsPaused = paused;
    notifyListeners();
  }

  void setLimit(int limit) {
    if (perGuestLimit == limit) return;
    perGuestLimit = limit;
    notifyListeners();
  }

  void clear() {
    _items.clear();
    notifyListeners();
  }
}
