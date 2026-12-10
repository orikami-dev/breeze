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
import 'package:musify/ongaku/reco/taste_signals.dart'
    show isSignalId, songArtists;

/// Name of the Hive box of « Ne plus proposer » and the explicit switch.
/// Saved in backups (`registerOndeaBackupBox`).
const filtresBoxName = 'ondea_filtres';

/// Most songs kept as « Ne plus proposer ce titre » (the oldest go first).
const maxHiddenSongs = 1000;

const _songsKey = 'songs';
const _explicitKey = 'hideExplicit';

/// A song set to « Ne plus proposer ce titre ». Title and artist are kept
/// so the « Titres et artistes masqués » page can name it.
class HiddenSong {
  const HiddenSong({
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

  static HiddenSong? fromJson(String id, Object? raw) {
    if (!isSignalId(id) || raw is! Map || raw['ts'] is! int) return null;
    final title = raw['t'];
    final artist = raw['a'];
    return HiddenSong(
      id: id,
      at: DateTime.fromMillisecondsSinceEpoch(raw['ts'] as int),
      title: title is String ? _short(title) : '',
      artist: artist is String ? _short(artist) : '',
    );
  }
}

String _short(String text) =>
    text.length <= 200 ? text : text.substring(0, 200);

/// The songs never proposed again and the explicit switch. Without a box
/// (tests, or before it is open) everything stays in memory.
class FiltresStore extends ChangeNotifier {
  FiltresStore({Box? box}) {
    if (box != null) attach(box);
  }

  Box? _box;
  final Map<String, HiddenSong> _songs = {};
  bool _hideExplicit = false;
  int _version = 0;

  int get version => _version;

  /// Hidden songs, oldest first.
  Map<String, HiddenSong> get songs => Map.unmodifiable(_songs);

  bool get hideExplicit => _hideExplicit;

  set hideExplicit(bool value) {
    if (value == _hideExplicit) return;
    _hideExplicit = value;
    _box?.put(_explicitKey, value).ignore();
    _changed();
  }

  /// Reads [box] and keeps writing to it; choices made before stay.
  void attach(Box box) {
    final pending = Map.of(_songs);
    final pendingExplicit = _hideExplicit;
    _box = box;
    _load();
    if (pending.isNotEmpty) {
      _songs.addAll(pending);
      _save();
    }
    if (pendingExplicit && !_hideExplicit) {
      _hideExplicit = true;
      box.put(_explicitKey, true).ignore();
    }
    _changed();
  }

  /// Reads the box again (after a backup was restored).
  void reload() {
    if (_box == null) return;
    _load();
    _changed();
  }

  void _load() {
    final box = _box!;
    _songs.clear();
    final raw = box.get(_songsKey);
    if (raw is Map) {
      final items = <HiddenSong>[
        for (final entry in raw.entries)
          ?HiddenSong.fromJson('${entry.key}', entry.value),
      ]..sort((a, b) => a.at.compareTo(b.at));
      for (final item in items) {
        _songs[item.id] = item;
      }
    }
    _hideExplicit = box.get(_explicitKey) == true;
  }

  bool contains(String id) => _songs.containsKey(id);

  /// « Ne plus proposer ce titre ».
  void hide(Map song, {required DateTime at}) {
    final id = song['ytid']?.toString() ?? '';
    if (!isSignalId(id)) return;
    _songs
      ..remove(id)
      ..[id] = HiddenSong(
        id: id,
        at: at,
        title: _short(song['title']?.toString() ?? ''),
        artist: _short(songArtists(song).firstOrNull ?? ''),
      );
    while (_songs.length > maxHiddenSongs) {
      _songs.remove(_songs.keys.first);
    }
    _save();
    _changed();
  }

  /// Puts back a song removed by mistake ([HiddenSong] kept by the undo).
  void restore(HiddenSong song) {
    _songs[song.id] = song;
    _save();
    _changed();
  }

  void show(String id) {
    if (_songs.remove(id) == null) return;
    _save();
    _changed();
  }

  void _save() {
    _box?.put(_songsKey, {
      for (final entry in _songs.entries) entry.key: entry.value.toJson(),
    }).ignore();
  }

  void _changed() {
    _version++;
    notifyListeners();
  }

  /// Forgets everything and the box (tests).
  void resetForTests() {
    _box = null;
    _songs.clear();
    _hideExplicit = false;
    _changed();
  }
}
