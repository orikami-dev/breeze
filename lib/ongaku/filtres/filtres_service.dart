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

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:musify/ongaku/bibliotheque/backup_service.dart'
    show addOndeaRestoreListener, registerOndeaBackupBox;
import 'package:musify/ongaku/filtres/filtres_store.dart';
import 'package:musify/ongaku/filtres/song_filter.dart';
import 'package:musify/ongaku/invite/guest_mode.dart';
import 'package:musify/ongaku/reco/reco_service.dart' show OndeaReco;
import 'package:musify/ongaku/reco/taste_signals.dart'
    show artistKey, songArtists;

/// The state of « Ne plus proposer » and « Masquer les titres explicites ».
///
/// Songs live in their own box ([filtresBoxName]); artists are the ones of
/// « Vos goûts » (`OndeaReco.store.blockedArtists`), so one list serves
/// both the recommendations and this filter.
abstract final class OndeaFiltres {
  static final FiltresStore store = FiltresStore();

  /// Replaced in tests.
  static DateTime Function() clock = DateTime.now;

  /// Changes whenever the filter may change.
  static final Listenable changes = Listenable.merge([store, OndeaReco.store]);

  static Future<void>? _opening;
  static bool _listening = false;

  /// Opens the box (once) and adds it to backups.
  static Future<void> open() => _opening ??= _open();

  static Future<void> _open() async {
    try {
      registerOndeaBackupBox(filtresBoxName);
      if (!_listening) {
        _listening = true;
        addOndeaRestoreListener(store.reload);
      }
      final box = Hive.isBoxOpen(filtresBoxName)
          ? Hive.box(filtresBoxName)
          : await Hive.openBox(filtresBoxName);
      store.attach(box);
    } catch (_) {
      _opening = null;
    }
  }

  static SongFilter? _filter;
  static (int, int)? _filterKey;

  /// The filter now (rebuilt only when a choice changed).
  static SongFilter get filter {
    final key = (store.version, OndeaReco.store.version);
    final cached = _filter;
    if (cached != null && _filterKey == key) return cached;
    final built = SongFilter(
      songIds: store.songs.keys.toSet(),
      artistKeys: OndeaReco.store.blockedArtists.keys.toSet(),
      hideExplicit: store.hideExplicit,
    );
    _filter = built;
    _filterKey = key;
    return built;
  }

  /// [song] is left out of what the app proposes. Never throws.
  static bool hides(Map song) {
    try {
      return filter.hidesFromProposals(song);
    } catch (_) {
      return false;
    }
  }

  /// [songs] without those the app must not propose.
  static List<T> proposals<T extends Map>(List<T> songs) {
    try {
      return filter.proposals(songs);
    } catch (_) {
      return songs;
    }
  }

  /// Explicit and the switch is on: greyed in lists, not played.
  static bool locked(Map song) {
    try {
      return filter.isLockedExplicit(song);
    } catch (_) {
      return false;
    }
  }

  static bool get hideExplicit => store.hideExplicit;
  static set hideExplicit(bool value) => store.hideExplicit = value;

  static bool isSongHidden(Map song) =>
      store.contains(song['ytid']?.toString() ?? '');

  /// « Ne plus proposer ce titre ».
  static void hideSong(Map song) {
    if (OndeaGuestMode.isGuest) return; // Breeze 2.5: not the owner's
    store.hide(song, at: clock());
  }

  static void showSong(String id) => store.show(id);

  /// The main artist's name of [song] ('' when unknown).
  static String mainArtist(Map song) => songArtists(song).firstOrNull ?? '';

  static bool isArtistHidden(String name) =>
      OndeaReco.store.blockedArtists.containsKey(artistKey(name));

  /// « Ne plus proposer cet artiste » (the main artist of the song).
  static void hideArtist(String name) => OndeaReco.blockArtist(name);

  static void showArtist(String key) => OndeaReco.unblockArtist(key);

  /// Hidden artists, newest first: (key, name shown).
  static List<(String, String)> hiddenArtists() => [
    for (final entry
        in OndeaReco.store.blockedArtists.entries.toList().reversed)
      (entry.key, entry.value),
  ];

  @visibleForTesting
  static void resetForTests() {
    clock = DateTime.now;
    _filter = null;
    _filterKey = null;
    store.resetForTests();
  }
}
